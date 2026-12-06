package physics3d_tests

// Buoyancy (physics3d/effectors.odin): a box half as heavy as the fluid it
// would push aside floats half under, a heavier box sinks, a sphere floats
// as deep as its spherical cap says, a tilted plank turns flat, and the flow
// carries a body along.

import "core:math"
import "core:testing"
import b3 "vendor:box3d"
import "moonhug:packages/engine"
import common "moonhug:tests/common"
import physics3d ".."

@(private = "file")
_DT :: f32(1.0 / 60.0)

@(private = "file")
_body_at :: proc(name: string, pos: [3]f32, mass: f32, angle_z := f32(0), gravity := true) -> engine.Transform_Handle {
	tH := engine.transform_new(name)
	t := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(tH))
	t.position = pos
	t.rotation = engine.quat_from_euler_xyz(0, 0, angle_z)
	_, rb_raw := engine.transform_add_comp(tH, .Rigidbody)
	rb := cast(^physics3d.Rigidbody)rb_raw
	physics3d.type_reset_Rigidbody(rb)
	rb.enabled = true
	rb.mass = mass
	rb.use_gravity = gravity
	return tH
}

@(private = "file")
_box :: proc(name: string, pos, size: [3]f32, mass: f32, angle_z := f32(0), gravity := true) -> engine.Transform_Handle {
	tH := _body_at(name, pos, mass, angle_z, gravity)
	_, raw := engine.transform_add_comp(tH, .BoxCollider)
	box := cast(^physics3d.BoxCollider)raw
	physics3d.type_reset_BoxCollider(box)
	box.enabled = true
	box.size = size
	return tH
}

@(private = "file")
_water :: proc(center, size: [3]f32) -> ^physics3d.BuoyancyEffector {
	tH := engine.transform_new("Water")
	engine.pool_get(&engine.ctx_world().transforms, engine.Handle(tH)).position = center
	_, raw := engine.transform_add_comp(tH, .BuoyancyEffector)
	e := cast(^physics3d.BuoyancyEffector)raw
	physics3d.type_reset_BuoyancyEffector(e)
	e.enabled = true
	e.size = size
	e.linear_drag = 4
	e.angular_drag = 4
	return e
}

@(private = "file")
_ticks :: proc(n: int, water: ^physics3d.BuoyancyEffector) {
	for _ in 0 ..< n {
		physics3d.comp_fixed_update_BuoyancyEffector(_DT, water)
		physics3d.physics_step(_DT)
	}
}

@(private = "file")
_velocity :: proc(tH: engine.Transform_Handle) -> [3]f32 {
	body, ok := physics3d.body_of(tH)
	assert(ok, "the object has a body")
	return b3.Body_GetLinearVelocity(body)
}

@(test)
buoyancy_floats_a_box_half_under :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	// The surface at y 0. A 1 m cube of 1 kg in a fluid of 2 kg per cubic metre.
	water := _water({0, -2, 0}, {10, 4, 10})
	box := _box("Box", {0, 1, 0}, {1, 1, 1}, mass = 1)
	_ticks(300, water)
	y := engine.transform_world(box).position.y
	testing.expectf(t, abs(y) < 0.03, "the box floats half under, y = %v", y)
	testing.expectf(t, abs(_velocity(box).y) < 0.05, "the box is still, velocity = %v", _velocity(box))
}

@(test)
buoyancy_sinks_a_heavier_box :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	water := _water({0, -2, 0}, {10, 4, 10})
	box := _box("Stone", {0, 1, 0}, {1, 1, 1}, mass = 4)
	_ticks(180, water)
	y := engine.transform_world(box).position.y
	testing.expectf(t, y < -3, "the stone sank to the bottom of the fluid, y = %v", y)
}

@(test)
buoyancy_floats_a_sphere_at_its_cap_depth :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	water := _water({0, -2, 0}, {10, 4, 10})
	// A quarter of the sphere's volume under: a cap 0.3264 m high on a 0.5 m
	// radius, so the center floats 0.1736 m over the surface.
	r := f32(0.5)
	volume := 4.0 / 3.0 * math.PI * r * r * r
	ball := _body_at("Ball", {0, 1, 0}, mass = 2 * volume / 4)
	_, raw := engine.transform_add_comp(ball, .SphereCollider)
	sphere := cast(^physics3d.SphereCollider)raw
	physics3d.type_reset_SphereCollider(sphere)
	sphere.enabled = true
	sphere.radius = r
	_ticks(1800, water)
	y := engine.transform_world(ball).position.y
	testing.expectf(t, abs(y - 0.1736) < 0.01, "the ball floats with a quarter under, y = %v", y)
}

@(test)
buoyancy_turns_a_floating_plank_flat :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	water := _water({0, -2, 0}, {20, 4, 20})
	plank := _box("Plank", {0, 0, 0}, {3, 0.4, 1}, mass = 0.6, angle_z = 35)
	_ticks(1800, water)
	euler := engine.quat_to_euler_xyz(engine.transform_world(plank).rotation)
	testing.expectf(t, abs(euler.x) < 1 && abs(euler.z) < 1, "the plank floats flat, euler = %v", euler)
}

@(test)
buoyancy_flow_carries_a_body_along :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	water := _water({0, 0, 0}, {40, 4, 40})
	water.flow = {0, 0, 2}
	water.linear_drag = 2
	box := _box("Box", {0, 0, 0}, {1, 1, 1}, mass = 1, gravity = false)
	_ticks(180, water)
	v := _velocity(box)
	testing.expectf(t, abs(v.z - 2) < 0.05 && abs(v.x) < 0.01 && abs(v.y) < 0.01, "the box moves with the flow, velocity = %v", v)
}
