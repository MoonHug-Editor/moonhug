package vcam_editor

// Editor gizmos for `plugins/vcam`: draws `CameraConfiner` bounds and
// `CameraFollow` deadzone boxes when selected. Frustum gizmos and prefab
// previews already come natively from `engine.Camera`.

import "moonhug:editor/handles"
import "moonhug:libs/gizmos"
import "moonhug:packages/engine"
import vcam "moonhug:packages/vcam"

CONFINER_GIZMO_COLOR :: [4]f32{0.35, 0.88, 0.65, 0.75}
DEADZONE_GIZMO_COLOR :: [4]f32{0.95, 0.75, 0.25, 0.70}

@(comp_on_draw_gizmos={component=CameraConfiner})
comp_on_draw_gizmos_CameraConfiner :: proc(c: ^vcam.CameraConfiner, ctx: handles.Gizmo_Context) {
	if .In_Selection not_in ctx.state do return
	lo := c.bounds_min
	hi := c.bounds_max
	if lo.x > hi.x do lo.x, hi.x = hi.x, lo.x
	if lo.y > hi.y do lo.y, hi.y = hi.y, lo.y
	if lo.z > hi.z do lo.z, hi.z = hi.z, lo.z

	gizmos.in_world_space()
	gizmos.with_color(CONFINER_GIZMO_COLOR)
	switch c.mode {
	case .Rect_2D:
		center := [3]f32{(lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, engine.transform_world(engine.Transform_Handle(c.owner)).position.z}
		gizmos.wire_rect(center, {hi.x - lo.x, hi.y - lo.y})
	case .Box_3D:
		gizmos.wire_box((lo + hi) * 0.5, hi - lo)
	}
}

@(comp_on_draw_gizmos={component=CameraFollow})
comp_on_draw_gizmos_CameraFollow :: proc(f: ^vcam.CameraFollow, ctx: handles.Gizmo_Context) {
	if .In_Selection not_in ctx.state do return
	if f.deadzone_size.x <= 0 && f.deadzone_size.y <= 0 do return

	pos := engine.transform_world(engine.Transform_Handle(f.owner)).position
	z := pos.z
	if target_tH, ok := vcam.ref_to_transform(f.target); ok {
		z = engine.transform_world(target_tH).position.z
	}
	gizmos.in_world_space()
	gizmos.with_color(DEADZONE_GIZMO_COLOR)
	gizmos.wire_rect({pos.x, pos.y, z}, f.deadzone_size * 2)
}
