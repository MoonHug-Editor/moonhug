package physics2d

// Effectors: components that push the dynamic bodies in an area each fixed
// tick, before the physics step.
//
// - AreaEffector2D pushes every body in a box with one force: wind, a
//   current, a conveyor area.
// - PointEffector2D pushes every body in a circle away from the object's
//   position, or pulls it in: a magnet, a gravity well, a repulsor.
// - BuoyancyEffector2D floats every body in a box of fluid: water, lava,
//   a pool. The surface is the top of the box.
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
//   the fluid's density times the collider's area under the surface, against
//   gravity, times the body's gravity scale. The lift pushes at the middle of
//   that area, so a floating body turns upright. A polygon is clipped
//   exactly, a circle and a capsule as 16-sided polygons. Edges have no area
//   and get no lift.
// - A body heavier than the fluid its colliders' area would push aside
//   sinks. A lighter one floats with that share of its area under the
//   surface.
// - Under the surface is under the box's top wherever the body touches the
//   box: the box's sides and bottom do not cut the area.
// - `drag` slows each body inside, as the body's own linear damping does: a
//   force against its velocity of drag times its mass. A drag at or above
//   the tick rate stops the body in one tick, never turns it back.

import "core:math"
import "core:math/linalg"
import b2 "vendor:box2d"
import "moonhug:packages/engine"

// How a point effector's force changes with distance.
Effector_Falloff :: enum {
	// The same force everywhere inside the radius.
	Constant,
	// The full force at the center, down to 0 at the radius.
	Linear,
}

// Pushes every dynamic body in a box with one force, each fixed tick.
@(component={menu="Physics2D/AreaEffector2D", icon="WAVES"})
@(typ_guid={guid = "045643aa-2c30-4146-8589-b130f5b9787f"})
AreaEffector2D :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The box's center, from the object's position, in world axes.
	offset:     [2]f32,
	// The box's width and height, in world axes.
	size:       [2]f32,
	// Newtons on each body inside, in world axes.
	force:      [2]f32,
	// Slows each body inside, per second, as linear damping does. 0 is none.
	drag:       f32 `decor:min(0)`,
	// The physics2d layers whose bodies it pushes.
	layers:     u32 `decor:layers(domain="physics2d")`,
}

type_reset_AreaEffector2D :: proc(e: ^AreaEffector2D) {
	engine.comp_zero(e)
	e.size = {1, 1}
	e.force = {0, 10}
	e.layers = ~u32(0)
}

// Pushes every dynamic body in a circle away from the object's position, or
// pulls it in, each fixed tick.
@(component={menu="Physics2D/PointEffector2D", icon="RADIO_BUTTON_CHECKED"})
@(typ_guid={guid = "c168943e-b06d-4302-b433-35ebb8fdfc32"})
PointEffector2D :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The circle's radius, around the object's position.
	radius:     f32 `decor:min(0)`,
	// Newtons on each body inside. Positive pushes away from the center, negative pulls in.
	force:      f32,
	// How the force changes with the distance from the center.
	falloff:    Effector_Falloff,
	// Slows each body inside, per second, as linear damping does. 0 is none.
	drag:       f32 `decor:min(0)`,
	// The physics2d layers whose bodies it pushes.
	layers:     u32 `decor:layers(domain="physics2d")`,
}

type_reset_PointEffector2D :: proc(e: ^PointEffector2D) {
	engine.comp_zero(e)
	e.radius = 1
	e.force = -10
	e.layers = ~u32(0)
}

// Floats every dynamic body in a box of fluid, each fixed tick: lifts it by
// the weight of the fluid it pushes aside, slows it, and carries it along the
// flow.
@(component={menu="Physics2D/BuoyancyEffector2D", icon="WATER"})
@(typ_guid={guid = "a0a2a64a-b54c-4369-9ba1-c98ab325cdcf"})
BuoyancyEffector2D :: struct {
	using base:   engine.CompData `inspect:"-"`,
	// The box's center, from the object's position, in world axes.
	offset:       [2]f32,
	// The box's width and height, in world axes. The fluid's surface is its top.
	size:         [2]f32,
	// The fluid's mass per square metre. A body heavier than this times its colliders' area sinks.
	density:      f32 `decor:min(0)`,
	// Slows each body's motion through the fluid, per second, times the share of its area under the surface.
	linear_drag:  f32 `decor:min(0)`,
	// Slows each body's turning, per second, times the share of its area under the surface.
	angular_drag: f32 `decor:min(0)`,
	// The fluid's velocity, in metres per second. Drag carries the bodies along it.
	flow:         [2]f32,
	// The physics2d layers whose bodies it floats.
	layers:       u32 `decor:layers(domain="physics2d")`,
}

type_reset_BuoyancyEffector2D :: proc(e: ^BuoyancyEffector2D) {
	engine.comp_zero(e)
	e.size = {4, 2}
	e.density = 2
	e.linear_drag = 1
	e.angular_drag = 1
	e.layers = ~u32(0)
}

// The box of an area effector in the world: its center and half size.
area_effector_2d_box :: proc(e: ^AreaEffector2D) -> (center, half_extents: [2]f32) {
	return engine.transform_world(e.owner).position.xy + e.offset, linalg.abs(e.size) * 0.5
}

// The fluid box of a buoyancy effector in the world: its center and half
// size. The surface is at center.y + half_extents.y.
buoyancy_effector_2d_box :: proc(e: ^BuoyancyEffector2D) -> (center, half_extents: [2]f32) {
	return engine.transform_world(e.owner).position.xy + e.offset, linalg.abs(e.size) * 0.5
}

@(comp_fixed_update={component=AreaEffector2D})
comp_fixed_update_AreaEffector2D :: proc(fixed_dt: f32, e: ^AreaEffector2D) {
	center, half := area_effector_2d_box(e)
	touched := overlap_box(center, half, layers = e.layers, ignore = e.owner)
	for body in _effector_bodies(touched) {
		b2.Body_ApplyForceToCenter(body, e.force + _drag_force(body, e.drag, fixed_dt), true)
	}
}

@(comp_fixed_update={component=PointEffector2D})
comp_fixed_update_PointEffector2D :: proc(fixed_dt: f32, e: ^PointEffector2D) {
	if e.radius <= 0 do return
	center := engine.transform_world(e.owner).position.xy
	touched := overlap_circle(center, e.radius, layers = e.layers, ignore = e.owner)
	for body in _effector_bodies(touched) {
		f := _drag_force(body, e.drag, fixed_dt)
		away := b2.Body_GetPosition(body) - center
		distance := linalg.length(away)
		// A body right on the center has no direction to go: drag only.
		if distance > 1e-6 {
			scale := f32(1)
			if e.falloff == .Linear do scale = max(1 - distance / e.radius, 0)
			f += away / distance * e.force * scale
		}
		b2.Body_ApplyForceToCenter(body, f, true)
	}
}

@(comp_fixed_update={component=BuoyancyEffector2D})
comp_fixed_update_BuoyancyEffector2D :: proc(fixed_dt: f32, e: ^BuoyancyEffector2D) {
	assert(fixed_dt > 0, "physics2d: a buoyancy effector needs a fixed step above 0")
	center, half := buoyancy_effector_2d_box(e)
	surface := center.y + half.y
	touched := overlap_box(center, half, layers = e.layers, ignore = e.owner)
	for body in _effector_bodies(touched) {
		xf := b2.Body_GetTransform(body)
		weight := -_state.gravity * b2.Body_GetGravityScale(body) * e.density
		shapes := b2.Body_GetShapes(body, make([]b2.ShapeId, b2.Body_GetShapeCount(body), context.temp_allocator))
		total, under: f32
		for shape in shapes {
			if b2.Shape_IsSensor(shape) do continue
			outline := _shape_outline(shape, xf)
			full, _ := _polygon_area(outline.points[:outline.count])
			total += full
			clipped := _clip_below(outline, surface)
			area, middle := _polygon_area(clipped.points[:clipped.count])
			if area <= 0 do continue
			under += area
			b2.Body_ApplyForce(body, weight * area, middle, true)
		}
		if under <= 0 || total <= 0 do continue
		share := min(under / total, 1)
		rate := min(e.linear_drag * share, 1 / fixed_dt)
		b2.Body_ApplyForceToCenter(body, (e.flow - b2.Body_GetLinearVelocity(body)) * b2.Body_GetMass(body) * rate, true)
		spin := min(e.angular_drag * share, 1 / fixed_dt)
		b2.Body_ApplyTorque(body, -b2.Body_GetAngularVelocity(body) * b2.Body_GetRotationalInertia(body) * spin, true)
	}
}

// A collider's outline in the world: a polygon's points, or 16 points for a
// circle or a capsule. A clip at the surface adds at most one.
@(private = "file")
_Outline :: struct {
	points: [_ROUND_POINTS + 1][2]f32,
	count:  int,
}

@(private = "file")
_ROUND_POINTS :: 16

@(private = "file")
_shape_outline :: proc(shape: b2.ShapeId, xf: b2.WorldTransform) -> (o: _Outline) {
	add :: proc(o: ^_Outline, xf: b2.WorldTransform, local: [2]f32) {
		o.points[o.count] = b2.TransformPoint(xf, local)
		o.count += 1
	}
	#partial switch b2.Shape_GetType(shape) {
	case .polygonShape:
		p := b2.Shape_GetPolygon(shape)
		for v in p.vertices[:p.count] do add(&o, xf, v)
	case .circleShape:
		c := b2.Shape_GetCircle(shape)
		for i in 0 ..< _ROUND_POINTS {
			a := f32(i) * 2 * math.PI / _ROUND_POINTS
			add(&o, xf, c.center + c.radius * [2]f32{math.cos(a), math.sin(a)})
		}
	case .capsuleShape:
		c := b2.Shape_GetCapsule(shape)
		axis := linalg.normalize0(c.center2 - c.center1)
		if axis == {} do axis = {1, 0}
		side := [2]f32{-axis.y, axis.x}
		// Half the points on each end, each end a half turn.
		HALF :: _ROUND_POINTS / 2
		for i in 0 ..< HALF {
			a := -math.PI * 0.5 + f32(i) * math.PI / (HALF - 1)
			add(&o, xf, c.center2 + c.radius * (axis * math.cos(a) + side * math.sin(a)))
		}
		for i in 0 ..< HALF {
			a := math.PI * 0.5 + f32(i) * math.PI / (HALF - 1)
			add(&o, xf, c.center1 + c.radius * (axis * math.cos(a) + side * math.sin(a)))
		}
	}
	return
}

// The part of a convex outline below the height `surface`.
@(private = "file")
_clip_below :: proc(o: _Outline, surface: f32) -> (out: _Outline) {
	for i in 0 ..< o.count {
		a, b := o.points[i], o.points[(i + 1) % o.count]
		a_in, b_in := a.y <= surface, b.y <= surface
		if a_in {
			out.points[out.count] = a
			out.count += 1
		}
		if a_in != b_in {
			t := (surface - a.y) / (b.y - a.y)
			out.points[out.count] = {a.x + (b.x - a.x) * t, surface}
			out.count += 1
		}
	}
	return
}

// A convex polygon's area and the middle of it (its centroid).
@(private = "file")
_polygon_area :: proc(points: [][2]f32) -> (area: f32, middle: [2]f32) {
	if len(points) < 3 do return
	origin := points[0]
	sum: [2]f32
	for i in 1 ..< len(points) - 1 {
		a, b := points[i] - origin, points[i + 1] - origin
		triangle := (a.x * b.y - a.y * b.x) * 0.5
		area += triangle
		sum += triangle * (a + b) / 3
	}
	if abs(area) < 1e-9 do return 0, {}
	return abs(area), origin + sum / area
}

// The dynamic bodies the touched objects' colliders belong to, each once,
// in the temporary allocator.
@(private = "file")
_effector_bodies :: proc(touched: []engine.Transform_Handle) -> []b2.BodyId {
	w := engine.ctx_world()
	bodies := make([dynamic]b2.BodyId, 0, len(touched), context.temp_allocator)
	next: for tH in touched {
		body, _, ok := _ancestor_body(w, tH)
		if !ok || b2.Body_GetType(body) != .dynamicBody do continue
		for b in bodies do if b == body do continue next
		append(&bodies, body)
	}
	return bodies[:]
}

// A force against the body's velocity that takes `drag` of it away per
// second, at most all of it in one tick.
@(private = "file")
_drag_force :: proc(body: b2.BodyId, drag, fixed_dt: f32) -> [2]f32 {
	if drag <= 0 do return {}
	assert(fixed_dt > 0, "physics2d: an effector's drag needs a fixed step above 0")
	rate := min(drag, 1 / fixed_dt)
	return -b2.Body_GetLinearVelocity(body) * b2.Body_GetMass(body) * rate
}
