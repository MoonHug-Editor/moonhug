package physics3d

// Effectors: components that push the dynamic bodies in an area each fixed
// tick, before the physics step.
//
// - AreaEffector pushes every body in a box with one force: wind, a
//   current, a conveyor area.
// - PointEffector pushes every body in a sphere away from the object's
//   position, or pulls it in: a magnet, a gravity well, a repulsor.
// - BuoyancyEffector floats every body in a box of fluid: water, lava, a
//   pool. The surface is the top of the box.
// - An effector finds the bodies with the plugin's overlap queries
//   (queries.odin), so it needs no collider of its own. A body is found when
//   one of its colliders touches the area and is on one of the effector's
//   `layers`. Triggers are left out, as for every query.
// - Only dynamic bodies move. Static and kinematic bodies are left alone.
// - The effector's own object and the objects under it are left out.
// - The area is in world axes from the object's position: the object's
//   rotation and scale do not turn or size it.
// - A body is pushed once per tick, however many of its colliders touch.
// - Buoyancy lifts each collider by the weight of the fluid it pushes aside:
//   the fluid's density times the collider's volume under the surface,
//   against gravity, times the body's gravity scale. The lift pushes at the
//   middle of that volume, so a floating body turns upright.
// - A convex hull (box and convex mesh colliders) is clipped at the surface
//   exactly. A sphere is cut exactly, a capsule as six spheres along its
//   axis. Other shapes (a compound) take their volume from their mass and
//   density, and the share under the surface from their bounding box.
// - A body heavier than the fluid its colliders' volume would push aside
//   sinks. A lighter one floats with that share of its volume under the
//   surface.
// - Under the surface is under the box's top wherever the body touches the
//   box: the box's sides and bottom do not cut the volume.
// - `drag` slows each body inside, as the body's own linear damping does: a
//   force against its velocity of drag times its mass. A drag at or above
//   the tick rate stops the body in one tick, never turns it back.

import "core:math"
import "core:math/linalg"
import b3 "vendor:box3d"
import "moonhug:packages/engine"

// How a point effector's force changes with distance.
Effector_Falloff :: enum {
	// The same force everywhere inside the radius.
	Constant,
	// The full force at the center, down to 0 at the radius.
	Linear,
}

// Pushes every dynamic body in a box with one force, each fixed tick.
@(component={menu="Physics/AreaEffector", icon="WAVES"})
@(typ_guid={guid = "324ab1ef-1635-41ed-908d-c59e02cee653"})
AreaEffector :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The box's center, from the object's position, in world axes.
	offset:     [3]f32,
	// The box's size, in world axes.
	size:       [3]f32,
	// Newtons on each body inside, in world axes.
	force:      [3]f32,
	// Slows each body inside, per second, as linear damping does. 0 is none.
	drag:       f32 `decor:min(0)`,
	// The physics3d layers whose bodies it pushes.
	layers:     u32 `decor:layers(domain="physics3d")`,
}

type_reset_AreaEffector :: proc(e: ^AreaEffector) {
	engine.comp_zero(e)
	e.size = {1, 1, 1}
	e.force = {0, 10, 0}
	e.layers = ~u32(0)
}

// Pushes every dynamic body in a sphere away from the object's position, or
// pulls it in, each fixed tick.
@(component={menu="Physics/PointEffector", icon="RADIO_BUTTON_CHECKED"})
@(typ_guid={guid = "ee7b0fbf-f5ef-4d23-abef-c463e51d59a3"})
PointEffector :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The sphere's radius, around the object's position.
	radius:     f32 `decor:min(0)`,
	// Newtons on each body inside. Positive pushes away from the center, negative pulls in.
	force:      f32,
	// How the force changes with the distance from the center.
	falloff:    Effector_Falloff,
	// Slows each body inside, per second, as linear damping does. 0 is none.
	drag:       f32 `decor:min(0)`,
	// The physics3d layers whose bodies it pushes.
	layers:     u32 `decor:layers(domain="physics3d")`,
}

type_reset_PointEffector :: proc(e: ^PointEffector) {
	engine.comp_zero(e)
	e.radius = 1
	e.force = -10
	e.layers = ~u32(0)
}

// Floats every dynamic body in a box of fluid, each fixed tick: lifts it by
// the weight of the fluid it pushes aside, slows it, and carries it along the
// flow.
@(component={menu="Physics/BuoyancyEffector", icon="WATER"})
@(typ_guid={guid = "d7941fed-bc9e-44f9-b358-984cda16478a"})
BuoyancyEffector :: struct {
	using base:   engine.CompData `inspect:"-"`,
	// The box's center, from the object's position, in world axes.
	offset:       [3]f32,
	// The box's size, in world axes. The fluid's surface is its top.
	size:         [3]f32,
	// The fluid's mass per cubic metre. A body heavier than this times its colliders' volume sinks.
	density:      f32 `decor:min(0)`,
	// Slows each body's motion through the fluid, per second, times the share of its volume under the surface.
	linear_drag:  f32 `decor:min(0)`,
	// Slows each body's turning, per second, times the share of its volume under the surface.
	angular_drag: f32 `decor:min(0)`,
	// The fluid's velocity, in metres per second. Drag carries the bodies along it.
	flow:         [3]f32,
	// The physics3d layers whose bodies it floats.
	layers:       u32 `decor:layers(domain="physics3d")`,
}

type_reset_BuoyancyEffector :: proc(e: ^BuoyancyEffector) {
	engine.comp_zero(e)
	e.size = {4, 2, 4}
	e.density = 2
	e.linear_drag = 1
	e.angular_drag = 1
	e.layers = ~u32(0)
}

// The fluid box of a buoyancy effector in the world: its center and half
// size. The surface is at center.y + half_extents.y.
buoyancy_effector_box :: proc(e: ^BuoyancyEffector) -> (center, half_extents: [3]f32) {
	return engine.transform_world(e.owner).position + e.offset, linalg.abs(e.size) * 0.5
}

// The box of an area effector in the world: its center and half size.
area_effector_box :: proc(e: ^AreaEffector) -> (center, half_extents: [3]f32) {
	return engine.transform_world(e.owner).position + e.offset, linalg.abs(e.size) * 0.5
}

@(comp_fixed_update={component=AreaEffector})
comp_fixed_update_AreaEffector :: proc(fixed_dt: f32, e: ^AreaEffector) {
	center, half := area_effector_box(e)
	touched := overlap_box(center, half, layers = e.layers, ignore = e.owner)
	for body in _effector_bodies(touched) {
		b3.Body_ApplyForceToCenter(body, e.force + _drag_force(body, e.drag, fixed_dt), true)
	}
}

@(comp_fixed_update={component=PointEffector})
comp_fixed_update_PointEffector :: proc(fixed_dt: f32, e: ^PointEffector) {
	if e.radius <= 0 do return
	center := engine.transform_world(e.owner).position
	touched := overlap_sphere(center, e.radius, layers = e.layers, ignore = e.owner)
	for body in _effector_bodies(touched) {
		f := _drag_force(body, e.drag, fixed_dt)
		away := b3.Body_GetPosition(body) - center
		distance := linalg.length(away)
		// A body right on the center has no direction to go: drag only.
		if distance > 1e-6 {
			scale := f32(1)
			if e.falloff == .Linear do scale = max(1 - distance / e.radius, 0)
			f += away / distance * e.force * scale
		}
		b3.Body_ApplyForceToCenter(body, f, true)
	}
}

@(comp_fixed_update={component=BuoyancyEffector})
comp_fixed_update_BuoyancyEffector :: proc(fixed_dt: f32, e: ^BuoyancyEffector) {
	assert(fixed_dt > 0, "physics3d: a buoyancy effector needs a fixed step above 0")
	center, half := buoyancy_effector_box(e)
	surface := center.y + half.y
	touched := overlap_box(center, half, layers = e.layers, ignore = e.owner)
	for body in _effector_bodies(touched) {
		xf := b3.Body_GetTransform(body)
		weight := -_state.gravity * b3.Body_GetGravityScale(body) * e.density
		shapes := make([]b3.ShapeId, b3.Body_GetShapeCount(body), context.temp_allocator)
		shapes = shapes[:b3.Body_GetShapes(body, raw_data(shapes), i32(len(shapes)))]
		total, under: f32
		for shape in shapes {
			if b3.Shape_IsSensor(shape) do continue
			full, volume, middle := _submerged(shape, xf, surface)
			total += full
			if volume <= 0 do continue
			under += volume
			b3.Body_ApplyForce(body, weight * volume, middle, true)
		}
		if under <= 0 || total <= 0 do continue
		share := min(under / total, 1)
		rate := min(e.linear_drag * share, 1 / fixed_dt)
		b3.Body_ApplyForceToCenter(body, (e.flow - b3.Body_GetLinearVelocity(body)) * b3.Body_GetMass(body) * rate, true)
		spin := min(e.angular_drag * share, 1 / fixed_dt)
		if spin > 0 {
			// The body's angular momentum, from its inertia in its own axes.
			local := b3.Body_GetLocalRotationalInertia(body) * b3.InvRotateVector(xf.q, b3.Body_GetAngularVelocity(body))
			b3.Body_ApplyTorque(body, -b3.RotateVector(xf.q, local) * spin, true)
		}
	}
}

@(private = "file")
_world_point :: proc(xf: b3.WorldTransform, local: [3]f32) -> [3]f32 {
	return xf.p + b3.RotateVector(xf.q, local)
}

// A shape's whole volume, its volume under the surface, and the middle of
// that (its centroid), in the world.
@(private = "file")
_submerged :: proc(shape: b3.ShapeId, xf: b3.WorldTransform, surface: f32) -> (full, volume: f32, middle: [3]f32) {
	#partial switch b3.Shape_GetType(shape) {
	case .sphereShape:
		s := b3.Shape_GetSphere(shape)
		return _sphere_submerged(_world_point(xf, s.center), s.radius, surface)
	case .capsuleShape:
		c := b3.Shape_GetCapsule(shape)
		a, b := _world_point(xf, c.center1), _world_point(xf, c.center2)
		r := c.radius
		full = math.PI * r * r * linalg.length(b - a) + 4.0 / 3.0 * math.PI * r * r * r
		// Six spheres along the axis, each carrying a sixth of the volume.
		SPHERES :: 6
		sphere := 4.0 / 3.0 * math.PI * r * r * r
		sum: [3]f32
		for i in 0 ..< SPHERES {
			_, v, m := _sphere_submerged(linalg.lerp(a, b, f32(i) / (SPHERES - 1)), r, surface)
			part := v / sphere * full / SPHERES
			volume += part
			sum += m * part
		}
		if volume > 0 do middle = sum / volume
		return
	case .hullShape:
		return _hull_submerged(b3.Shape_GetHull(shape), xf, surface)
	}
	density := b3.Shape_GetDensity(shape)
	if density <= 0 do return
	full = b3.Shape_ComputeMassData(shape).mass / density
	box := b3.Shape_GetAABB(shape)
	lo, hi := box.lowerBound, box.upperBound
	top := min(surface, hi.y)
	if top <= lo.y do return
	volume = full * (top - lo.y) / max(hi.y - lo.y, 1e-6)
	middle = {(lo.x + hi.x) * 0.5, (lo.y + top) * 0.5, (lo.z + hi.z) * 0.5}
	return
}

// A sphere's part under the surface: a cap, exactly.
@(private = "file")
_sphere_submerged :: proc(center: [3]f32, r, surface: f32) -> (full, volume: f32, middle: [3]f32) {
	full = 4.0 / 3.0 * math.PI * r * r * r
	h := clamp(surface - (center.y - r), 0, 2 * r)
	if h <= 0 do return
	volume = math.PI * h * h * (3 * r - h) / 3
	// The cap's centroid lies this far below the center.
	middle = center - {0, 3 * (2 * r - h) * (2 * r - h) / (4 * (3 * r - h)), 0}
	return
}

// A convex hull's part under the surface, exactly: each face clipped at the
// surface and split into tetrahedra with a point on the surface. The cap the
// clip leaves lies in the surface, so its tetrahedra have no volume.
@(private = "file")
_hull_submerged :: proc(hull: ^b3.HullData, xf: b3.WorldTransform, surface: f32) -> (full, volume: f32, middle: [3]f32) {
	full = hull.volume
	points_ptr, has_points := b3.GetHullPoints(hull).?
	edges_ptr, has_edges := b3.GetHullEdges(hull).?
	faces_ptr, has_faces := b3.GetHullFaces(hull).?
	assert(has_points && has_edges && has_faces, "physics3d: a hull with no points, edges or faces")
	points := ([^]b3.Vec3)(points_ptr)
	edges := ([^]b3.HullHalfEdge)(edges_ptr)
	faces := ([^]b3.HullFace)(faces_ptr)

	world: [256][3]f32
	lo, hi := max(f32), min(f32)
	for i in 0 ..< int(hull.vertexCount) {
		world[i] = _world_point(xf, points[i])
		lo, hi = min(lo, world[i].y), max(hi, world[i].y)
	}
	if lo >= surface do return
	center := _world_point(xf, hull.center)
	if hi <= surface do return full, full, center

	ref := [3]f32{center.x, surface, center.z}
	signed: f32
	sum: [3]f32
	for f in 0 ..< int(hull.faceCount) {
		poly: [257][3]f32
		n := 0
		start := faces[f].edge
		e := start
		for {
			a, b := world[edges[e].origin], world[edges[edges[e].next].origin]
			a_in, b_in := a.y <= surface, b.y <= surface
			if a_in {
				poly[n] = a
				n += 1
			}
			if a_in != b_in {
				poly[n] = linalg.lerp(a, b, (surface - a.y) / (b.y - a.y))
				n += 1
			}
			e = edges[e].next
			if e == start do break
		}
		for i in 1 ..< n - 1 {
			a, b, c := poly[0] - ref, poly[i] - ref, poly[i + 1] - ref
			v := linalg.dot(a, linalg.cross(b, c)) / 6
			signed += v
			sum += v * (ref + poly[0] + poly[i] + poly[i + 1]) / 4
		}
	}
	if abs(signed) < 1e-9 do return full, 0, {}
	return full, abs(signed), sum / signed
}

// The dynamic bodies the touched objects' colliders belong to, each once,
// in the temporary allocator.
@(private = "file")
_effector_bodies :: proc(touched: []engine.Transform_Handle) -> []b3.BodyId {
	w := engine.ctx_world()
	bodies := make([dynamic]b3.BodyId, 0, len(touched), context.temp_allocator)
	next: for tH in touched {
		body, _, ok := _ancestor_body(w, tH)
		if !ok || b3.Body_GetType(body) != .dynamicBody do continue
		for b in bodies do if b == body do continue next
		append(&bodies, body)
	}
	return bodies[:]
}

// A force against the body's velocity that takes `drag` of it away per
// second, at most all of it in one tick.
@(private = "file")
_drag_force :: proc(body: b3.BodyId, drag, fixed_dt: f32) -> [3]f32 {
	if drag <= 0 do return {}
	assert(fixed_dt > 0, "physics3d: an effector's drag needs a fixed step above 0")
	rate := min(drag, 1 / fixed_dt)
	return -b3.Body_GetLinearVelocity(body) * b3.Body_GetMass(body) * rate
}
