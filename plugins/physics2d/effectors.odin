package physics2d

// Effectors: components that push the dynamic bodies in an area each fixed
// tick, before the physics step.
//
// - AreaEffector2D pushes every body in a box with one force: wind, a
//   current, a conveyor area.
// - PointEffector2D pushes every body in a circle away from the object's
//   position, or pulls it in: a magnet, a gravity well, a repulsor.
// - An effector finds the bodies with the plugin's overlap queries
//   (queries.odin), so it needs no collider of its own. A body is found when
//   one of its colliders touches the area and is on one of the effector's
//   `layers`. Triggers are left out, as for every query.
// - Only dynamic bodies move. Static and kinematic bodies are left alone.
// - The effector's own object and the objects under it are left out.
// - The area is in world axes from the object's position: the object's
//   rotation and scale do not turn or size it.
// - A body is pushed once per tick, however many of its colliders touch.
// - `drag` slows each body inside, as the body's own linear damping does: a
//   force against its velocity of drag times its mass. A drag at or above
//   the tick rate stops the body in one tick, never turns it back.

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

// The box of an area effector in the world: its center and half size.
area_effector_2d_box :: proc(e: ^AreaEffector2D) -> (center, half_extents: [2]f32) {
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
