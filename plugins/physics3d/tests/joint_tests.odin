package physics3d_tests

// Joints (physics3d/joints.odin): a hinge swings about its axis and turns by
// its motor within its limits, a distance joint keeps its anchors apart as a
// rod or a rope, a fixed joint holds two bodies as one and breaks above its
// force, a slider slides along its axis within its limits and by its motor, a
// wheel sags on its spring, spins by its motor and steers, a ball joint swings
// about its pivot within its cone, and a joint on an object with no Rigidbody
// does nothing.

import "core:math"
import "core:math/linalg"
import "core:testing"
import b3 "vendor:box3d"
import "moonhug:packages/engine"
import common "moonhug:tests/common"
import physics3d ".."

// A dynamic 1x1x1 box at `pos`.
@(private = "file")
_box :: proc(name: string, pos: [3]f32) -> engine.Transform_Handle {
	tH := engine.transform_new(name)
	engine.pool_get(&engine.ctx_world().transforms, engine.Handle(tH)).position = pos
	_, rb_raw := engine.transform_add_comp(tH, .Rigidbody)
	rb := cast(^physics3d.Rigidbody)rb_raw
	physics3d.type_reset_Rigidbody(rb)
	rb.enabled = true
	_, box_raw := engine.transform_add_comp(tH, .BoxCollider)
	box := cast(^physics3d.BoxCollider)box_raw
	box.enabled = true
	box.size = {1, 1, 1}
	box.density = 1
	return tH
}

@(private = "file")
_pos :: proc(tH: engine.Transform_Handle) -> [3]f32 {
	return engine.transform_world(tH).position
}

@(private = "file")
_steps :: proc(n: int) {
	for _ in 0 ..< n do physics3d.physics_step(1.0 / 60.0)
}

@(private = "file")
_rb_ref :: proc(tH: engine.Transform_Handle) -> engine.Ref_Local {
	t := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(tH))
	owned, _ := engine.transform_find_comp(t, .Rigidbody)
	return engine.Ref_Local{handle = owned.handle}
}

// The turn of `tH` about `axis` from the identity, in degrees.
@(private = "file")
_turn_about :: proc(tH: engine.Transform_Handle, axis: [3]f32) -> f32 {
	q := engine.quat_to_native(engine.transform_world(tH).rotation)
	angle := 2 * math.acos(clamp(real(q), -1, 1))
	v := [3]f32{imag(q), jmag(q), kmag(q)}
	if linalg.dot(v, axis) < 0 do angle = -angle
	if angle > math.PI do angle -= math.TAU
	if angle < -math.PI do angle += math.TAU
	return math.to_degrees(angle)
}

@(test)
test_hinge_3d_swings_and_stops_at_its_limit :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	// A door hinged at its left edge about Z: it swings down about it.
	door := _box("Door", {0, 0, 0})
	_, raw := engine.transform_add_comp(door, .HingeJoint)
	hinge := cast(^physics3d.HingeJoint)raw
	physics3d.type_reset_HingeJoint(hinge)
	hinge.enabled = true
	hinge.anchor = {-0.5, 0, 0}
	hinge.axis = {0, 0, 1}
	_steps(30)
	p := _pos(door)
	testing.expectf(t, p.y < -0.1, "it swings down, at %v", p)
	testing.expectf(t, abs(linalg.length(p - [3]f32{-0.5, 0, 0}) - 0.5) < 0.02 && abs(p.z) < 0.01, "about its pivot, in its plane, at %v", p)

	// Within limits it stops at 30 degrees down.
	gate := _box("Gate", {10, 0, 0})
	_, raw2 := engine.transform_add_comp(gate, .HingeJoint)
	limited := cast(^physics3d.HingeJoint)raw2
	physics3d.type_reset_HingeJoint(limited)
	limited.enabled = true
	limited.anchor = {-0.5, 0, 0}
	limited.axis = {0, 0, 1}
	limited.use_limits = true
	limited.lower_angle = -30
	limited.upper_angle = 30
	_steps(120)
	testing.expectf(t, abs(_turn_about(gate, {0, 0, 1}) + 30) < 2, "the lower limit holds it at -30 degrees, at %v", _turn_about(gate, {0, 0, 1}))
}

@(test)
test_hinge_3d_motor_turns_its_body :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	// A wheel on a vertical axle through its center: gravity does not turn
	// it, the motor does, counterclockwise seen from above.
	wheel := _box("Wheel", {0, 0, 0})
	_, raw := engine.transform_add_comp(wheel, .HingeJoint)
	hinge := cast(^physics3d.HingeJoint)raw
	physics3d.type_reset_HingeJoint(hinge)
	hinge.enabled = true
	hinge.axis = {0, 1, 0}
	hinge.use_motor = true
	hinge.motor_speed = 90
	_steps(30)
	testing.expectf(t, abs(_turn_about(wheel, {0, 1, 0}) - 45) < 3, "90 degrees a second for half a second, at %v", _turn_about(wheel, {0, 1, 0}))
	testing.expectf(t, linalg.length(_pos(wheel)) < 0.01, "on its axle, at %v", _pos(wheel))
}

@(test)
test_distance_3d_rod_and_rope :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	bob := _box("Bob", {1, 0, 0})
	_, raw := engine.transform_add_comp(bob, .DistanceJoint)
	rod := cast(^physics3d.DistanceJoint)raw
	physics3d.type_reset_DistanceJoint(rod)
	rod.enabled = true
	rod.connected_anchor = {1, 2, 0}
	_steps(60)
	testing.expectf(t, abs(linalg.length(_pos(bob) - [3]f32{1, 2, 0}) - 2) < 0.02, "the rod keeps 2, at %v", _pos(bob))

	load := _box("Load", {5, 0, 0})
	_, raw2 := engine.transform_add_comp(load, .DistanceJoint)
	rope := cast(^physics3d.DistanceJoint)raw2
	physics3d.type_reset_DistanceJoint(rope)
	rope.enabled = true
	rope.connected_anchor = {5, 1, 0}
	rope.auto_distance = false
	rope.distance = 3
	rope.max_distance_only = true
	_steps(120)
	testing.expectf(t, abs(_pos(load).y - (-2)) < 0.05, "the rope stops it 3 below the point, at %v", _pos(load))
}

@(test)
test_fixed_3d_holds_and_breaks :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	a := _box("A", {0, 0, 0})
	b := _box("B", {1, 0.5, 0})
	_, raw := engine.transform_add_comp(b, .FixedJoint)
	weld := cast(^physics3d.FixedJoint)raw
	weld.enabled = true
	weld.connected = _rb_ref(a)
	_steps(60)
	testing.expectf(t, _pos(a).y < -1, "they fall, at %v", _pos(a))
	testing.expectf(t, linalg.length(_pos(b) - _pos(a) - [3]f32{1, 0.5, 0}) < 0.02, "and keep their offset, %v", _pos(b) - _pos(a))

	c := _box("C", {10, 0, 0})
	_, raw2 := engine.transform_add_comp(c, .FixedJoint)
	weak := cast(^physics3d.FixedJoint)raw2
	weak.enabled = true
	weak.break_force = 1 // newtons, the box weighs about 10
	_steps(1)
	testing.expect(t, !weak.enabled, "the joint broke and its component is disabled")
	_steps(30)
	testing.expectf(t, _pos(c).y < -0.5, "the box falls free, at %v", _pos(c))
}

@(test)
test_joint_3d_needs_a_rigidbody :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	lone := engine.transform_new("Lone")
	_, raw := engine.transform_add_comp(lone, .HingeJoint)
	hinge := cast(^physics3d.HingeJoint)raw
	hinge.enabled = true
	_steps(2)
	testing.expect(t, hinge.joint == {}, "no joint without a body")
	testing.expect(t, hinge.warned, "the console says why, once")
}

// The world direction of `tH`'s own `v`.
@(private = "file")
_dir :: proc(tH: engine.Transform_Handle, v: [3]f32) -> [3]f32 {
	return linalg.quaternion_mul_vector3(engine.quat_to_native(engine.transform_world(tH).rotation), v)
}

@(test)
test_slider_3d_slides_along_its_axis_within_its_limits :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	// A slider up a 45 degree rail held to the world: gravity slides the box
	// down the rail to the lower limit, and it does not turn.
	box := _box("Box", {0, 0, 0})
	_, raw := engine.transform_add_comp(box, .SliderJoint)
	slider := cast(^physics3d.SliderJoint)raw
	physics3d.type_reset_SliderJoint(slider)
	slider.enabled = true
	slider.axis = {1, 1, 0}
	slider.use_limits = true
	slider.lower_translation = -0.5
	slider.upper_translation = 1
	_steps(90)
	d := f32(0.5 / 1.41421356)
	p := _pos(box)
	testing.expectf(t, linalg.length(p - [3]f32{-d, -d, 0}) < 0.02, "it rests at the lower limit down the rail, at %v", p)
	testing.expectf(t, linalg.dot(_dir(box, {1, 0, 0}), {1, 0, 0}) > 0.9999, "and does not turn, x at %v", _dir(box, {1, 0, 0}))

	// The motor drives it up the rail to the upper limit. A force far above
	// the box's weight would push it through the limit, which is soft.
	slider.use_motor = true
	slider.motor_speed = 2
	slider.max_motor_force = 50
	_steps(90)
	p = _pos(box)
	testing.expectf(t, linalg.length(p - [3]f32{2 * d, 2 * d, 0}) < 0.02, "the motor takes it to the upper limit, at %v", p)
}

@(test)
test_wheel_3d_spins_sags_and_steers :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	// A wheel held to the world on an upright spring, its axle along X:
	// gravity sags it a little along the spring, never sideways.
	wheel := _box("Wheel", {0, 0, 0})
	_, raw := engine.transform_add_comp(wheel, .WheelJoint)
	joint := cast(^physics3d.WheelJoint)raw
	physics3d.type_reset_WheelJoint(joint)
	joint.enabled = true
	joint.damping_ratio = 1
	_steps(120)
	p := _pos(wheel)
	testing.expectf(t, p.y < -0.005 && p.y > -0.1 && abs(p.x) < 0.001 && abs(p.z) < 0.001, "it sags on its spring, at %v", p)

	// The motor spins it about its axle, counterclockwise seen from +X.
	joint.use_motor = true
	joint.motor_speed = 180
	_steps(30)
	body, _ := physics3d.body_of(wheel)
	spin := b3.Body_GetAngularVelocity(body)
	testing.expectf(t, abs(math.to_degrees(spin.x) - 180) < 5 && abs(spin.y) < 0.05 && abs(spin.z) < 0.05, "it spins at 180 degrees a second about X, at %v", spin)

	// Steering turns the axle about the suspension axis.
	joint.use_steering = true
	joint.steer_angle = 30
	_steps(60)
	axle := _dir(wheel, {1, 0, 0})
	turned := math.to_degrees(math.atan2(-axle.z, axle.x))
	testing.expectf(t, abs(turned - 30) < 2 && abs(axle.y) < 0.02, "it steers 30 degrees about Y, axle at %v, %v degrees", axle, turned)
}

@(test)
test_ball_3d_swings_about_its_pivot_within_its_cone :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	// A pendulum held out sideways on a ball joint at the world origin: it
	// swings down, always 1 from the pivot.
	free_bob := _box("Free", {1, 0, 0})
	_, raw := engine.transform_add_comp(free_bob, .BallJoint)
	ball := cast(^physics3d.BallJoint)raw
	physics3d.type_reset_BallJoint(ball)
	ball.enabled = true
	ball.anchor = {-1, 0, 0}
	ball.axis = {1, 0, 0}
	lowest := f32(0)
	for _ in 0 ..< 60 {
		_steps(1)
		lowest = min(lowest, _pos(free_bob).y)
		testing.expectf(t, abs(linalg.length(_pos(free_bob)) - 1) < 0.02, "it stays 1 from its pivot, at %v", _pos(free_bob))
	}
	testing.expectf(t, lowest < -0.9, "it swings down under its pivot, lowest %v", lowest)

	// With a 30 degree cone, the axis stays within 30 degrees of +X.
	limited := _box("Limited", {1, 0, 5})
	_, raw = engine.transform_add_comp(limited, .BallJoint)
	cone := cast(^physics3d.BallJoint)raw
	physics3d.type_reset_BallJoint(cone)
	cone.enabled = true
	cone.anchor = {-1, 0, 0}
	cone.axis = {1, 0, 0}
	cone.use_cone_limit = true
	cone.cone_angle = 30
	widest := f32(0)
	for _ in 0 ..< 120 {
		_steps(1)
		arm := linalg.normalize(_pos(limited) - [3]f32{0, 0, 5})
		widest = max(widest, math.to_degrees(math.acos(clamp(arm.x, -1, 1))))
	}
	testing.expectf(t, widest > 25 && widest < 32, "the cone holds it at 30 degrees, widest %v", widest)
}

@(private = "file")
_breaks: [dynamic]engine.Handle

// A joint break runs the hook of its object's components once, with the
// joint's handle, and only while the game runs.
@(test)
test_joint_3d_break_runs_the_hook :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	defer delete(_breaks)
	defer clear(&_breaks)

	// The hook on the joint type itself, on this object only: the other
	// tests of the package do not run the game, so they never reach it.
	engine.component_on_joint_break_procs[.FixedJoint] = proc(c: rawptr, joint: engine.Handle) { append(&_breaks, joint) }
	defer engine.component_on_joint_break_procs[.FixedJoint] = nil
	tc.uc.is_playing = true
	tc.uc.game_world = tc.uc.world
	defer tc.uc.is_playing = false

	c := _box("C", {10, 0, 0})
	_, raw := engine.transform_add_comp(c, .FixedJoint)
	weak := cast(^physics3d.FixedJoint)raw
	weak.enabled = true
	weak.break_force = 1 // newtons, the box weighs about 10
	engine.pool_get(&engine.ctx_world().transforms, engine.Handle(c)).physics_hooked = true
	_steps(1)
	testing.expect(t, !weak.enabled, "the joint broke")
	if !testing.expectf(t, len(_breaks) == 1, "the hook ran once, %d times", len(_breaks)) do return
	testing.expect(t, _breaks[0].type_key == .FixedJoint, "with the joint's type key")
	testing.expect(t, engine.world_pool_get(engine.ctx_world(), _breaks[0]) == raw, "and its handle")
	_steps(10)
	testing.expectf(t, len(_breaks) == 1, "a broken joint breaks once, %d", len(_breaks))
}
