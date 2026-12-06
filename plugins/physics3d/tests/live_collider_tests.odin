package physics3d_tests

// Live shapes follow their colliders (physics3d.odin, _collider_sig): a field
// edit, a moved child collider and a rescaled object build the shape again on
// the next step, a disabled collider loses its shape, a collider with no body
// above carries its static body along, and an unchanged child of a falling
// body keeps its shape.

import "core:testing"
import b3 "vendor:box3d"
import "moonhug:packages/engine"
import common "moonhug:tests/common"
import physics3d ".."

@(private = "file")
_DT :: f32(1.0 / 60.0)

@(private = "file")
_transform :: proc(tH: engine.Transform_Handle) -> ^engine.Transform {
	return engine.pool_get(&engine.ctx_world().transforms, engine.Handle(tH))
}

@(private = "file")
_box_on :: proc(tH: engine.Transform_Handle, size: [3]f32) -> ^physics3d.BoxCollider {
	_, raw := engine.transform_add_comp(tH, .BoxCollider)
	box := cast(^physics3d.BoxCollider)raw
	physics3d.type_reset_BoxCollider(box)
	box.enabled = true
	box.size = size
	return box
}

@(private = "file")
_body :: proc(name: string, pos: [3]f32, gravity := true) -> engine.Transform_Handle {
	tH := engine.transform_new(name)
	_transform(tH).position = pos
	_, raw := engine.transform_add_comp(tH, .Rigidbody)
	rb := cast(^physics3d.Rigidbody)raw
	physics3d.type_reset_Rigidbody(rb)
	rb.enabled = true
	rb.use_gravity = gravity
	return tH
}

// The shape's box in the world, its center and size. box3d pads it by 0.02 on each side.
@(private = "file")
_aabb :: proc(shape: b3.ShapeId) -> (center, size: [3]f32) {
	box := b3.Shape_GetAABB(shape)
	return (box.lowerBound + box.upperBound) / 2, box.upperBound - box.lowerBound
}

@(private = "file")
_near :: proc(a, b: [3]f32, tol := f32(0.05)) -> bool {
	return abs(a.x - b.x) < tol && abs(a.y - b.y) < tol && abs(a.z - b.z) < tol
}

@(test)
live_collider_3d_size_edit_rebuilds :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	tH := _body("Body", {0, 0, 0}, gravity = false)
	box := _box_on(tH, {1, 1, 1})
	physics3d.physics_step(_DT)
	_, size := _aabb(box.shape)
	testing.expectf(t, _near(size, {1, 1, 1}), "a unit box, size = %v", size)

	box.size = {2, 4, 1}
	box.center = {1, 0, 0}
	physics3d.physics_step(_DT)
	center: [3]f32
	center, size = _aabb(box.shape)
	testing.expectf(t, _near(size, {2, 4, 1}) && _near(center, {1, 0, 0}), "the edited box, center = %v, size = %v", center, size)
}

@(test)
live_collider_3d_child_move_and_scale_rebuild :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	body := _body("Body", {0, 0, 0}, gravity = false)
	child := engine.transform_new("Child", body)
	_transform(child).position = {1, 0, 0}
	box := _box_on(child, {1, 1, 1})
	physics3d.physics_step(_DT)
	center, _ := _aabb(box.shape)
	testing.expectf(t, _near(center, {1, 0, 0}), "the child box at 1, 0, 0, center = %v", center)

	_transform(child).position = {3, 1, 0}
	_transform(child).scale = {2, 1, 1}
	physics3d.physics_step(_DT)
	size: [3]f32
	center, size = _aabb(box.shape)
	testing.expectf(t, _near(center, {3, 1, 0}), "the moved child box, center = %v", center)
	testing.expectf(t, _near(size, {2, 1, 1}), "the scaled child box, size = %v", size)
}

@(test)
live_collider_3d_disabled_has_no_shape :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	tH := engine.transform_new("Wall")
	box := _box_on(tH, {1, 1, 1})
	physics3d.physics_step(_DT)
	testing.expect(t, b3.Shape_IsValid(box.shape), "the enabled collider has a shape")

	box.enabled = false
	physics3d.physics_step(_DT)
	testing.expect(t, !b3.Shape_IsValid(box.shape) && !b3.Body_IsValid(box.static_body), "the disabled collider has no shape and no static body")

	box.enabled = true
	physics3d.physics_step(_DT)
	testing.expect(t, b3.Shape_IsValid(box.shape), "enabled again, it has a shape again")
}

@(test)
live_collider_3d_static_body_follows_its_object :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	tH := engine.transform_new("Wall")
	box := _box_on(tH, {1, 1, 1})
	physics3d.physics_step(_DT)
	shape := box.shape

	_transform(tH).position = {3, -2, 1}
	physics3d.physics_step(_DT)
	pos := b3.Body_GetPosition(box.static_body)
	testing.expectf(t, _near(pos, {3, -2, 1}, 1e-4), "the static body moved with its object, %v", pos)
	testing.expect(t, box.shape == shape, "moving the object kept the shape")
}

@(test)
live_collider_3d_unchanged_child_keeps_its_shape :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	// A falling, turning body: the child's world pose changes every step, its
	// local one does not.
	body := _body("Body", {0, 10, 0})
	child := engine.transform_new("Child", body)
	_transform(child).position = {0.7, 0.3, 0.2}
	box := _box_on(child, {0.5, 0.5, 0.5})
	physics3d.physics_step(_DT)
	b3.Body_SetAngularVelocity(physics3d.body_of(body) or_else {}, {1, 3, 0.5})
	shape := box.shape
	for _ in 0 ..< 60 do physics3d.physics_step(_DT)
	testing.expect(t, box.shape == shape, "the child of a moving body keeps its shape")
}
