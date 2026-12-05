package physics2d_tests

// Effectors (physics2d/effectors.odin): an area effector pushes the dynamic
// bodies in its box along its force, a point effector pulls them in or
// pushes them out with less force farther out under a linear falloff, and
// neither touches a body on a layer outside its mask, a static body or a
// kinematic one.

import "core:testing"
import b2 "vendor:box2d"
import "moonhug:packages/engine"
import common "moonhug:tests/common"
import physics2d ".."

// A 1x1 box at `pos` on `layers`, with no gravity.
@(private = "file")
_box :: proc(name: string, pos: [2]f32, body_type := physics2d.Body_Type.Dynamic, layers := u32(1)) -> engine.Transform_Handle {
	tH := engine.transform_new(name)
	engine.pool_get(&engine.ctx_world().transforms, engine.Handle(tH)).position = {pos.x, pos.y, 0}
	_, rb_raw := engine.transform_add_comp(tH, .Rigidbody2D)
	rb := cast(^physics2d.Rigidbody2D)rb_raw
	physics2d.type_reset_Rigidbody2D(rb)
	rb.enabled = true
	rb.body_type = body_type
	rb.gravity_scale = 0
	_, box_raw := engine.transform_add_comp(tH, .BoxCollider2D)
	box := cast(^physics2d.BoxCollider2D)box_raw
	physics2d.type_reset_BoxCollider2D(box)
	box.enabled = true
	box.layers = layers
	return tH
}

@(private = "file")
_area :: proc(pos: [2]f32) -> ^physics2d.AreaEffector2D {
	tH := engine.transform_new("Area")
	engine.pool_get(&engine.ctx_world().transforms, engine.Handle(tH)).position = {pos.x, pos.y, 0}
	_, raw := engine.transform_add_comp(tH, .AreaEffector2D)
	e := cast(^physics2d.AreaEffector2D)raw
	physics2d.type_reset_AreaEffector2D(e)
	e.enabled = true
	return e
}

@(private = "file")
_point :: proc(pos: [2]f32) -> ^physics2d.PointEffector2D {
	tH := engine.transform_new("Point")
	engine.pool_get(&engine.ctx_world().transforms, engine.Handle(tH)).position = {pos.x, pos.y, 0}
	_, raw := engine.transform_add_comp(tH, .PointEffector2D)
	e := cast(^physics2d.PointEffector2D)raw
	physics2d.type_reset_PointEffector2D(e)
	e.enabled = true
	return e
}

@(private = "file")
_velocity :: proc(tH: engine.Transform_Handle) -> [2]f32 {
	body, ok := physics2d.body_of(tH)
	assert(ok, "the box has a body")
	return b2.Body_GetLinearVelocity(body)
}

@(private = "file")
_pos :: proc(tH: engine.Transform_Handle) -> [2]f32 {
	return engine.transform_world(tH).position.xy
}

// One fixed tick: the effectors, then the step, as the engine orders them.
// The first step builds the bodies, so the effectors find them from the next.
@(private = "file")
_ticks :: proc(n: int, areas: []^physics2d.AreaEffector2D = nil, points: []^physics2d.PointEffector2D = nil) {
	dt :: f32(1.0 / 60.0)
	for _ in 0 ..< n {
		for e in areas do physics2d.comp_fixed_update_AreaEffector2D(dt, e)
		for e in points do physics2d.comp_fixed_update_PointEffector2D(dt, e)
		physics2d.physics_step(dt)
	}
}

@(test)
test_area_effector_2d_pushes_bodies_inside :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	area := _area({0, 0})
	area.size = {4, 4}
	area.force = {10, 0}
	inside := _box("Inside", {0, 0})
	outside := _box("Outside", {10, 0})
	_ticks(1)
	_ticks(30, areas = {area})
	v := _velocity(inside)
	testing.expectf(t, v.x > 1, "the body inside gains speed along the force, %v", v)
	testing.expectf(t, abs(v.y) < 0.01, "and none across it, %v", v)
	testing.expectf(t, _velocity(outside) == {}, "the body outside stays still, %v", _velocity(outside))
}

@(test)
test_area_effector_2d_drag_slows_bodies :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	area := _area({0, 0})
	area.size = {100, 4}
	area.force = {}
	area.drag = 2
	box := _box("Box", {0, 0})
	_ticks(1)
	body, _ := physics2d.body_of(box)
	b2.Body_SetLinearVelocity(body, {5, 0})
	_ticks(30, areas = {area})
	v := _velocity(box)
	testing.expectf(t, v.x > 0.5 && v.x < 3, "half a second of drag 2 takes most of the speed, %v", v)
}

@(test)
test_point_effector_2d_pulls_toward_its_center :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	well := _point({0, 0})
	well.radius = 5
	well.force = -20
	box := _box("Box", {3, 0})
	_ticks(1)
	_ticks(20, points = {well})
	testing.expectf(t, _velocity(box).x < -1, "it moves toward the center, %v", _velocity(box))
	testing.expectf(t, _pos(box).x < 3, "and comes closer, at %v", _pos(box))

	// A positive force pushes it away.
	well.force = 20
	before := _velocity(box).x
	_ticks(20, points = {well})
	testing.expectf(t, _velocity(box).x > before, "a push slows it and turns it back, %v then %v", before, _velocity(box).x)
}

@(test)
test_point_effector_2d_linear_falloff :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	// Two wells far apart, a box at 1 from one and at 3 from the other.
	near_well := _point({0, 0})
	far_well := _point({100, 0})
	for e in ([]^physics2d.PointEffector2D{near_well, far_well}) {
		e.radius = 5
		e.force = 20
		e.falloff = .Linear
	}
	near := _box("Near", {1, 0})
	far := _box("Far", {103, 0})
	_ticks(1)
	_ticks(5, points = {near_well, far_well})
	vn, vf := _velocity(near).x, _velocity(far).x
	testing.expectf(t, vn > 0 && vf > 0, "both are pushed away, %v and %v", vn, vf)
	testing.expectf(t, vf < vn * 0.75, "the farther one less, %v and %v", vn, vf)

	// Constant falloff pushes both the same.
	near_well.falloff = .Constant
	far_well.falloff = .Constant
	b0, _ := physics2d.body_of(near)
	b1, _ := physics2d.body_of(far)
	b2.Body_SetLinearVelocity(b0, {})
	b2.Body_SetLinearVelocity(b1, {})
	_ticks(1, points = {near_well, far_well})
	vn, vf = _velocity(near).x, _velocity(far).x
	testing.expectf(t, abs(vn - vf) < 0.01 && vn > 0, "constant falloff pushes both the same, %v and %v", vn, vf)
}

@(test)
test_effectors_2d_leave_other_layers_static_and_kinematic_alone :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	area := _area({0, 0})
	area.size = {20, 4}
	area.force = {10, 0}
	area.layers = 1
	well := _point({0, 10})
	well.radius = 20
	well.force = -20
	well.layers = 1

	other_layer := _box("OtherLayer", {-5, 0}, layers = 2)
	static_box := _box("Static", {0, 0}, body_type = .Static)
	kinematic := _box("Kinematic", {5, 0}, body_type = .Kinematic)
	pushed := _box("Pushed", {8, 0})
	_ticks(1)
	_ticks(30, areas = {area})
	testing.expectf(t, _velocity(other_layer) == {}, "a body on a layer outside the mask stays still, %v", _velocity(other_layer))
	testing.expectf(t, _pos(static_box) == {0, 0}, "a static body stays, at %v", _pos(static_box))
	testing.expectf(t, _pos(kinematic) == {5, 0}, "a kinematic body stays, at %v", _pos(kinematic))
	testing.expectf(t, _velocity(kinematic) == {}, "with no speed, %v", _velocity(kinematic))
	testing.expectf(t, _velocity(pushed).x > 1, "a dynamic body on the mask's layer moves, %v", _velocity(pushed))

	// The point effector's mask leaves the other layer out too.
	_ticks(30, points = {well})
	testing.expectf(t, _velocity(other_layer) == {}, "the point effector leaves it alone, %v", _velocity(other_layer))
	testing.expectf(t, _pos(kinematic) == {5, 0}, "and the kinematic body, at %v", _pos(kinematic))
}
