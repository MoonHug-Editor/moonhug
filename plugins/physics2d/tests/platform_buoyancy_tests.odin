package physics2d_tests

// One-way platforms (physics2d/platform_effector.odin) and buoyancy
// (physics2d/effectors.odin). A box thrown up through a platform passes it
// and lands on top, a box under a plain collider stays under, and a platform
// turned upside down lets a falling box through. A box lighter than the
// fluid floats with its share of area under the surface, a denser one sinks,
// the flow carries a box along, and a floating plank turns flat.

import "core:math"
import "core:testing"
import b2 "vendor:box2d"
import "moonhug:packages/engine"
import common "moonhug:tests/common"
import physics2d ".."

@(private = "file")
_DT :: f32(1.0 / 60.0)

// A box at `pos`, `size` big, with a body of `body_type` and gravity.
@(private = "file")
_box :: proc(name: string, pos, size: [2]f32, body_type := physics2d.Body_Type.Dynamic, density := f32(1), angle := f32(0), gravity_scale := f32(1), continuous := false) -> engine.Transform_Handle {
	tH := engine.transform_new(name)
	t := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(tH))
	t.position = {pos.x, pos.y, 0}
	t.rotation = engine.quat_from_euler_xyz(0, 0, angle)
	_, rb_raw := engine.transform_add_comp(tH, .Rigidbody2D)
	rb := cast(^physics2d.Rigidbody2D)rb_raw
	physics2d.type_reset_Rigidbody2D(rb)
	rb.enabled = true
	rb.body_type = body_type
	// The colliders' density decides the mass.
	rb.use_auto_mass = true
	rb.gravity_scale = gravity_scale
	rb.continuous = continuous
	_, box_raw := engine.transform_add_comp(tH, .BoxCollider2D)
	box := cast(^physics2d.BoxCollider2D)box_raw
	physics2d.type_reset_BoxCollider2D(box)
	box.enabled = true
	box.size = size
	box.density = density
	return tH
}

// A static 4 x 0.2 slab at `pos`, one-way when `one_way`, turned `angle`
// degrees.
@(private = "file")
_slab :: proc(pos: [2]f32, one_way: bool, angle := f32(0)) -> engine.Transform_Handle {
	tH := _box("Slab", pos, {4, 0.2}, .Static, angle = angle)
	if one_way {
		_, raw := engine.transform_add_comp(tH, .PlatformEffector2D)
		e := cast(^physics2d.PlatformEffector2D)raw
		physics2d.type_reset_PlatformEffector2D(e)
		e.enabled = true
	}
	return tH
}

@(private = "file")
_water :: proc(center, size: [2]f32) -> ^physics2d.BuoyancyEffector2D {
	tH := engine.transform_new("Water")
	engine.pool_get(&engine.ctx_world().transforms, engine.Handle(tH)).position = {center.x, center.y, 0}
	_, raw := engine.transform_add_comp(tH, .BuoyancyEffector2D)
	e := cast(^physics2d.BuoyancyEffector2D)raw
	physics2d.type_reset_BuoyancyEffector2D(e)
	e.enabled = true
	e.size = size
	return e
}

@(private = "file")
_body :: proc(tH: engine.Transform_Handle) -> b2.BodyId {
	body, ok := physics2d.body_of(tH)
	assert(ok, "the box has a body")
	return body
}

@(private = "file")
_ticks :: proc(n: int, waters: []^physics2d.BuoyancyEffector2D = nil) {
	for _ in 0 ..< n {
		for e in waters do physics2d.comp_fixed_update_BuoyancyEffector2D(_DT, e)
		physics2d.physics_step(_DT)
	}
}

// Throws a 0.5 box up at 8 m/s from 2 m under a slab at y 0, and returns
// where it is after three seconds.
@(private = "file")
_throw_up :: proc(one_way: bool) -> (pos, velocity: [2]f32) {
	_slab({0, 0}, one_way)
	box := _box("Box", {0, -2}, {0.5, 0.5})
	_ticks(1)
	b2.Body_SetLinearVelocity(_body(box), {0, 8})
	_ticks(180)
	return engine.transform_world(box).position.xy, b2.Body_GetLinearVelocity(_body(box))
}

@(test)
platform_lets_a_body_up_through_and_holds_it_on_top :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	pos, velocity := _throw_up(one_way = true)
	// Resting on top: the slab's top is at 0.1, the box's half height 0.25.
	testing.expectf(t, abs(pos.y - 0.35) < 0.02, "the box rests on the slab, y = %v", pos.y)
	testing.expectf(t, abs(velocity.y) < 0.05, "the box is still, velocity = %v", velocity)
}

@(test)
plain_slab_stops_a_body_from_below :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	pos, _ := _throw_up(one_way = false)
	testing.expectf(t, pos.y < -0.3, "the box stays under the slab, y = %v", pos.y)
}

@(test)
platform_turned_over_lets_a_falling_body_through :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	_slab({0, 0}, one_way = true, angle = 180)
	box := _box("Box", {0, 1}, {0.5, 0.5})
	_ticks(60)
	y := engine.transform_world(box).position.y
	testing.expectf(t, y < -1, "the box fell through the upside-down platform, y = %v", y)
}

@(test)
platform_holds_a_fast_continuous_body :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	_slab({0, 0}, one_way = true)
	box := _box("Bullet", {0, 3}, {0.2, 0.2}, continuous = true)
	_ticks(1)
	b2.Body_SetLinearVelocity(_body(box), {0, -80})
	_ticks(60)
	y := engine.transform_world(box).position.y
	testing.expectf(t, abs(y - 0.2) < 0.05, "the fast box landed on the platform, y = %v", y)
}

@(test)
buoyancy_floats_a_lighter_box_with_its_share_under :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	// The surface at y 0, the fluid twice as dense as the box: half under.
	water := _water({0, -2}, {10, 4})
	water.linear_drag = 4
	box := _box("Box", {0, 1}, {1, 1})
	_ticks(300, {water})
	pos := engine.transform_world(box).position.xy
	velocity := b2.Body_GetLinearVelocity(_body(box))
	testing.expectf(t, abs(pos.y) < 0.03, "the box floats half under, y = %v", pos.y)
	testing.expectf(t, abs(velocity.y) < 0.05, "the box is still, velocity = %v", velocity)
}

@(test)
buoyancy_sinks_a_denser_box :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	water := _water({0, -2}, {10, 4})
	box := _box("Stone", {0, 1}, {1, 1}, density = 4)
	_ticks(180, {water})
	y := engine.transform_world(box).position.y
	testing.expectf(t, y < -3, "the stone sank to the bottom of the fluid, y = %v", y)
}

@(test)
buoyancy_flow_carries_a_body_along :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	water := _water({0, 0}, {40, 4})
	water.flow = {2, 0}
	water.linear_drag = 2
	box := _box("Box", {0, 0}, {1, 1}, gravity_scale = 0)
	_ticks(180, {water})
	velocity := b2.Body_GetLinearVelocity(_body(box))
	testing.expectf(t, abs(velocity.x - 2) < 0.05 && abs(velocity.y) < 0.01, "the box moves with the flow, velocity = %v", velocity)
}

@(test)
buoyancy_turns_a_floating_plank_flat :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	water := _water({0, -2}, {20, 4})
	water.linear_drag = 4
	water.angular_drag = 4
	plank := _box("Plank", {0, 0}, {3, 0.4}, angle = 35)
	_ticks(600, {water})
	angle := math.to_degrees(b2.Rot_GetAngle(b2.Body_GetRotation(_body(plank))))
	testing.expectf(t, abs(angle) < 1, "the plank floats flat, angle = %v", angle)
}
