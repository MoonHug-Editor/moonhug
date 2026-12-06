package physics2d_tests

// Live shapes follow their colliders (physics2d.odin, _collider_sig): a field
// edit, a moved child collider and a rescaled object build the shape again on
// the next step, a disabled collider loses its shape, a collider with no body
// above carries its static body along, and an unchanged child of a falling
// body keeps its shape.

import "core:testing"
import b2 "vendor:box2d"
import "moonhug:packages/engine"
import common "moonhug:tests/common"
import physics2d ".."

@(private = "file")
_DT :: f32(1.0 / 60.0)

@(private = "file")
_transform :: proc(tH: engine.Transform_Handle) -> ^engine.Transform {
	return engine.pool_get(&engine.ctx_world().transforms, engine.Handle(tH))
}

@(private = "file")
_box_on :: proc(tH: engine.Transform_Handle, size: [2]f32) -> ^physics2d.BoxCollider2D {
	_, raw := engine.transform_add_comp(tH, .BoxCollider2D)
	box := cast(^physics2d.BoxCollider2D)raw
	physics2d.type_reset_BoxCollider2D(box)
	box.enabled = true
	box.size = size
	return box
}

@(private = "file")
_body :: proc(name: string, pos: [2]f32, gravity := true) -> engine.Transform_Handle {
	tH := engine.transform_new(name)
	_transform(tH).position = {pos.x, pos.y, 0}
	_, raw := engine.transform_add_comp(tH, .Rigidbody2D)
	rb := cast(^physics2d.Rigidbody2D)raw
	physics2d.type_reset_Rigidbody2D(rb)
	rb.enabled = true
	if !gravity do rb.gravity_scale = 0
	return tH
}

// The box shape's corners in its body's space: the smallest and largest.
@(private = "file")
_extent :: proc(box: ^physics2d.BoxCollider2D) -> (lo, hi: [2]f32) {
	poly := b2.Shape_GetPolygon(box.shape)
	lo, hi = poly.vertices[0], poly.vertices[0]
	for v in poly.vertices[:poly.count] {
		lo = {min(lo.x, v.x), min(lo.y, v.y)}
		hi = {max(hi.x, v.x), max(hi.y, v.y)}
	}
	return
}

@(private = "file")
_near :: proc(a, b: [2]f32) -> bool {
	return abs(a.x - b.x) < 1e-4 && abs(a.y - b.y) < 1e-4
}

@(test)
live_collider_size_edit_rebuilds :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	tH := _body("Body", {0, 0}, gravity = false)
	box := _box_on(tH, {1, 1})
	physics2d.physics_step(_DT)
	_, hi := _extent(box)
	testing.expectf(t, _near(hi, {0.5, 0.5}), "a 1 by 1 box, hi = %v", hi)

	box.size = {2, 4}
	box.offset = {1, 0}
	physics2d.physics_step(_DT)
	lo: [2]f32
	lo, hi = _extent(box)
	testing.expectf(t, _near(lo, {0, -2}) && _near(hi, {2, 2}), "the edited box, lo = %v, hi = %v", lo, hi)
}

@(test)
live_collider_child_move_and_scale_rebuild :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	body := _body("Body", {0, 0}, gravity = false)
	child := engine.transform_new("Child", body)
	_transform(child).position = {1, 0, 0}
	box := _box_on(child, {1, 1})
	physics2d.physics_step(_DT)
	lo, hi := _extent(box)
	testing.expectf(t, _near((lo + hi) / 2, {1, 0}), "the child box at 1, 0, center = %v", (lo + hi) / 2)

	_transform(child).position = {3, 1, 0}
	_transform(child).scale = {2, 1, 1}
	physics2d.physics_step(_DT)
	lo, hi = _extent(box)
	testing.expectf(t, _near((lo + hi) / 2, {3, 1}), "the moved child box, center = %v", (lo + hi) / 2)
	testing.expectf(t, _near(hi - lo, {2, 1}), "the scaled child box, size = %v", hi - lo)
}

@(test)
live_collider_disabled_has_no_shape :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	tH := engine.transform_new("Wall")
	box := _box_on(tH, {1, 1})
	physics2d.physics_step(_DT)
	testing.expect(t, b2.Shape_IsValid(box.shape), "the enabled collider has a shape")

	box.enabled = false
	physics2d.physics_step(_DT)
	testing.expect(t, !b2.Shape_IsValid(box.shape) && !b2.Body_IsValid(box.static_body), "the disabled collider has no shape and no static body")

	box.enabled = true
	physics2d.physics_step(_DT)
	testing.expect(t, b2.Shape_IsValid(box.shape), "enabled again, it has a shape again")
}

@(test)
live_collider_static_body_follows_its_object :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	tH := engine.transform_new("Wall")
	box := _box_on(tH, {1, 1})
	physics2d.physics_step(_DT)
	shape := box.shape

	_transform(tH).position = {3, -2, 0}
	physics2d.physics_step(_DT)
	pos := b2.Body_GetPosition(box.static_body)
	testing.expectf(t, _near(pos, {3, -2}), "the static body moved with its object, %v", pos)
	testing.expect(t, box.shape == shape, "moving the object kept the shape")
}

@(test)
live_collider_unchanged_child_keeps_its_shape :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	// A falling, turning body: the child's world pose changes every step, its
	// local one does not.
	body := _body("Body", {0, 10})
	child := engine.transform_new("Child", body)
	_transform(child).position = {0.7, 0.3, 0}
	box := _box_on(child, {0.5, 0.5})
	physics2d.physics_step(_DT)
	b2.Body_SetAngularVelocity(physics2d.body_of(body) or_else {}, 3)
	shape := box.shape
	for _ in 0 ..< 60 do physics2d.physics_step(_DT)
	testing.expect(t, box.shape == shape, "the child of a moving body keeps its shape")
}
