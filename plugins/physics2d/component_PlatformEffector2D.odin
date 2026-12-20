package physics2d

// PlatformEffector2D (docs/components/PlatformEffector2D.md): makes the
// colliders on its object one-way. Bodies pass through from below and land
// on top.
//
// - Before each step, the shapes of the colliders on an object with an
//   enabled PlatformEffector2D go into `_state.platforms` with the object's
//   up and the arc, and get box2d's pre-solve events.
// - box2d's pre-solve callback sees every contact of those shapes before the
//   solver. A contact holds when its normal, from the platform to the other
//   body, is inside the arc around the platform's up, and the other body is
//   either barely in the platform or moving into it (against the platform's
//   up, measured from the platform's own velocity). Otherwise the callback
//   drops its points.
// - So a body that comes up from below goes on through: past the platform's
//   middle the normal points up, but the body is deep inside and moving up,
//   so the contact stays off until it is out on top. A body that lands fast
//   sinks in for a step and is held, as it moves down. A body that stops
//   inside a platform is pushed out on top.
// - Continuous collision (a Rigidbody2D's `continuous`) has its own
//   callback: the hit counts unless the fast body moves along the platform's
//   up.
// - The callbacks run on box2d's worker threads. They only read the map,
//   which nothing changes during the step, and allocate nothing.
// - A CharacterController2D does not collide: its queries keep the same
//   rule (character_controller_2d.odin). A platform's solid shapes answer
//   PLATFORM_QUERY_BIT instead of MOVER_QUERY_BIT, so the mover's cast
//   passes them, and the controller lands on one by a cast of its own.

import "base:runtime"
import "core:math"
import "core:math/linalg"
import b2 "vendor:box2d"
import "moonhug:packages/engine"

// Makes the colliders on its object one-way: bodies pass through from below
// and land on top.
@(component={menu="Physics2D/PlatformEffector2D", icon="VERTICAL_ALIGN_TOP"})
@(typ_guid={guid = "fdc795de-bca4-4c40-805f-12b53c7a7ff6"})
PlatformEffector2D :: struct {
	using base: engine.CompData `inspect:"-"`,
	// Degrees around the object's up in which contacts hold. 180 is the top half, a smaller arc lets bodies slip in from the sides.
	surface_arc: f32 `decor:range(1, 360)`,
}

type_reset_PlatformEffector2D :: proc(e: ^PlatformEffector2D) {
	engine.comp_zero(e)
	e.surface_arc = 180
}

// One platform shape in `_state.platforms`.
_Platform :: struct {
	// The platform's up in the world, from its object's z rotation.
	up:       [2]f32,
	// The cosine of half the surface arc: a contact holds when its normal's
	// dot with `up` is at least this.
	cos_half: f32,
}

// A platform's up in the world: its object's up, turned by its world z
// rotation.
platform_effector_2d_up :: proc(e: ^PlatformEffector2D) -> [2]f32 {
	angle := _world_z_angle(engine.transform_world(e.owner).rotation)
	return {-math.sin(angle), math.cos(angle)}
}

// Rebuilds `_state.platforms` from the enabled platform effectors, after the
// colliders' shapes exist and before the step.
_sync_platforms :: proc(w: ^engine.World) {
	clear(&_state.platforms)
	owners := make(map[engine.Transform_Handle]_Platform, context.temp_allocator)
	it := engine.pool_iterator(pool_get_PlatformEffector2D(w))
	for e, _ in engine.pool_next(&it) {
		if !e.enabled || !engine.pool_valid(&w.transforms, engine.Handle(e.owner)) do continue
		half := math.to_radians(clamp(e.surface_arc, 1, 360)) * 0.5
		owners[e.owner] = {up = platform_effector_2d_up(e), cos_half = math.cos(half)}
	}
	if len(owners) == 0 do return
	for key, owner in _state.shape_owner {
		p, found := owners[owner]
		if !found do continue
		shape := transmute(b2.ShapeId)key
		// Contacts read the flag when they begin, so it stays on for good.
		b2.Shape_EnablePreSolveEvents(shape, true)
		_state.platforms[key] = p
		// The controllers' mover cast cannot skip a platform from below, so
		// a solid platform shape leaves MOVER_QUERY_BIT for
		// PLATFORM_QUERY_BIT, which their one-way queries ask for.
		if f := b2.Shape_GetFilter(shape); f.maskBits & MOVER_QUERY_BIT != 0 {
			f.maskBits = (f.maskBits & ~MOVER_QUERY_BIT) | PLATFORM_QUERY_BIT
			b2.Shape_SetFilter(shape, f)
		}
	}
}

// How deep, in linear slops, a body may be in a platform and be held by it
// whichever way it moves: a body that rests on top sinks about one slop.
@(private = "file")
_PLATFORM_DEPTH_SLOPS :: 3

// Whether the other shape's body moves along the platform's up, measured
// from the platform's own body.
@(private = "file")
_moves_up :: proc(p: _Platform, platform, other: b2.ShapeId) -> bool {
	v := b2.Body_GetLinearVelocity(b2.Shape_GetBody(other)) - b2.Body_GetLinearVelocity(b2.Shape_GetBody(platform))
	return linalg.dot(v, p.up) > 0
}

// Whether a contact holds, with `normal` from the platform to the other body.
@(private = "file")
_platform_holds :: proc(p: _Platform, platform, other: b2.ShapeId, normal: [2]f32, m: ^b2.Manifold) -> bool {
	if linalg.dot(normal, p.up) < p.cos_half - 1e-4 do return false
	deepest := f32(0)
	for point in m.points[:m.pointCount] do deepest = min(deepest, point.separation)
	if deepest >= -_PLATFORM_DEPTH_SLOPS * b2.LINEAR_SLOP() do return true
	return !_moves_up(p, platform, other)
}

_platform_pre_solve :: proc "c" (a, b: b2.ShapeId, m: ^b2.Manifold, _: rawptr) {
	context = runtime.default_context()
	if p, found := _state.platforms[_shape_key(a)]; found && !_platform_holds(p, a, b, m.normal, m) {
		m.pointCount = 0
		return
	}
	if p, found := _state.platforms[_shape_key(b)]; found && !_platform_holds(p, b, a, -m.normal, m) {
		m.pointCount = 0
	}
}

// A time of impact with a platform counts unless the other, fast body moves
// along the platform's up: it comes from below and passes through.
_platform_pre_continuous :: proc "c" (a, b: b2.ShapeId, _: b2.Pos, _: b2.Vec2, _: rawptr) -> bool {
	context = runtime.default_context()
	if p, found := _state.platforms[_shape_key(a)]; found && _moves_up(p, a, b) do return false
	if p, found := _state.platforms[_shape_key(b)]; found && _moves_up(p, b, a) do return false
	return true
}
