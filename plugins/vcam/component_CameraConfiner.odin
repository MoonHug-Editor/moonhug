package vcam

import engine "moonhug:packages/engine"

Confiner_Mode :: enum u8 {
	Rect_2D, // Clamps XY inside bounds_min/max, shrunk by ortho camera half-extents
	Box_3D,  // Clamps XYZ inside bounds_min/max
}

// Clamps a camera's Transform.position inside a 2D rect (viewport-aware for
// orthographic cameras so level edges never show) or a 3D AABB.
@(component={max=64, menu="Camera/CameraConfiner", icon="VIDEOCAM"})
@(typ_guid={guid = "a6b42d91-8c3e-4f70-9a15-2d7e4c8b1f93"})
CameraConfiner :: struct {
	using base: engine.CompData `inspect:"-"`,
	mode:       Confiner_Mode,
	bounds_min: [3]f32,
	bounds_max: [3]f32,
}

type_reset_CameraConfiner :: proc(c: ^CameraConfiner) {
	c.mode = .Rect_2D
	c.bounds_min = {-20, -12, -50}
	c.bounds_max = {20, 12, 50}
}

type_cleanup_CameraConfiner :: proc(c: ^CameraConfiner) {
	engine.comp_zero(c)
}

@(comp_late_update={component=CameraConfiner, order=130})
comp_late_update_CameraConfiner :: proc(dt: f32, c: ^CameraConfiner) {
	tr := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(c.owner))
	if tr == nil do return

	lo := c.bounds_min
	hi := c.bounds_max
	if lo.x > hi.x do lo.x, hi.x = hi.x, lo.x
	if lo.y > hi.y do lo.y, hi.y = hi.y, lo.y
	if lo.z > hi.z do lo.z, hi.z = hi.z, lo.z

	switch c.mode {
	case .Rect_2D:
		half_x, half_y: f32
		if _, cam := engine.transform_get_comp(engine.Transform_Handle(c.owner), engine.Camera); cam != nil && cam.projection == .Orthographic {
			vp := engine.canvas_game_viewport()
			aspect := vp.x / max(vp.y, 1) if vp.y > 0 else f32(16.0 / 9.0)
			half_y = cam.orthographic_size
			half_x = half_y * aspect
		}
		min_x := lo.x + half_x
		max_x := hi.x - half_x
		min_y := lo.y + half_y
		max_y := hi.y - half_y
		// If the viewport is wider/taller than the confiner, center on the box.
		if min_x > max_x {
			tr.position.x = (lo.x + hi.x) * 0.5
		} else {
			tr.position.x = clamp(tr.position.x, min_x, max_x)
		}
		if min_y > max_y {
			tr.position.y = (lo.y + hi.y) * 0.5
		} else {
			tr.position.y = clamp(tr.position.y, min_y, max_y)
		}

	case .Box_3D:
		tr.position.x = clamp(tr.position.x, lo.x, hi.x)
		tr.position.y = clamp(tr.position.y, lo.y, hi.y)
		tr.position.z = clamp(tr.position.z, lo.z, hi.z)
	}
}
