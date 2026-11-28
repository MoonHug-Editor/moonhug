package mhgui_tests

// RectTransform math, the canvas rect walk and the collector's quad placement.

import "core:math"
import "core:math/linalg"
import "core:testing"
import "moonhug:packages/engine"
import pointer "moonhug:packages/engine/pointer"
import "moonhug:libs/gizmos"
import "moonhug:libs/input"
import sdl "vendor:sdl3"
import editor "moonhug:editor"
import "moonhug:editor/handles"
import "moonhug:editor/undo"
import im "moonhug:external/odin-imgui"
import mhgui_editor "moonhug:packages/mhgui/editor"
import mhgui "moonhug:packages/mhgui"
import common "moonhug:tests/common"
import "moonhug:packages/engine/editor/scene_tools"
import "moonhug:editor/viewport"

@(private = "file")
_add :: proc(tH: engine.Transform_Handle, key: engine.TypeKey) -> rawptr {
	_, ptr := engine.transform_add_comp(tH, key)
	if ptr != nil do (cast(^engine.CompData)ptr).enabled = true
	return ptr
}

@(test)
test_rect_resolve_centered_fixed_size :: proc(t: ^testing.T) {
	rt: engine.RectTransform
	engine.type_reset_RectTransform(&rt) // anchors and pivot centered, 100x100
	r := engine.rect_resolve(engine.Rect{{0, 0}, {800, 600}}, &rt)
	testing.expect_value(t, r.pos, [2]f32{350, 250})
	testing.expect_value(t, r.size, [2]f32{100, 100})
}

@(test)
test_rect_resolve_stretch_with_margins :: proc(t: ^testing.T) {
	rt: engine.RectTransform
	rt.anchor_min = {0, 0}
	rt.anchor_max = {1, 1}
	rt.pivot = {0.5, 0.5}
	rt.size_delta = {-20, -20} // 10px margin all around
	r := engine.rect_resolve(engine.Rect{{0, 0}, {800, 600}}, &rt)
	testing.expect_value(t, r.pos, [2]f32{10, 10})
	testing.expect_value(t, r.size, [2]f32{780, 580})
}

@(test)
test_rect_resolve_bottom_left_offset :: proc(t: ^testing.T) {
	rt: engine.RectTransform
	rt.anchor_min = {0, 0}
	rt.anchor_max = {0, 0}
	rt.pivot = {0, 0}
	rt.anchored_position = {16, 8, 0}
	rt.size_delta = {200, 50}
	r := engine.rect_resolve(engine.Rect{{100, 100}, {800, 600}}, &rt)
	testing.expect_value(t, r.pos, [2]f32{116, 108})
	testing.expect_value(t, r.size, [2]f32{200, 50})
}

@(test)
test_canvas_resolve_rects_walks_in_draw_order :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	canvas := engine.transform_new("Canvas")
	_add(canvas, .Canvas)
	group := engine.transform_new("Group", canvas) // no RectTransform: passes the rect through
	child := engine.transform_new("Child", group)
	rt := cast(^engine.RectTransform)_add(child, .RectTransform)
	rt.anchor_min = {0, 0}
	rt.anchor_max = {0, 0}
	rt.pivot = {0, 0}
	rt.anchored_position = {10, 20, 0}
	rt.size_delta = {30, 40}
	hidden := engine.transform_new("Hidden", canvas)
	if ht := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(hidden)); ht != nil do ht.is_active = false
	engine.transform_new("Under hidden", hidden)

	root := engine.Rect{{0, 0}, {100, 100}}
	nodes := make([dynamic]engine.Node_Rect)
	defer delete(nodes)
	engine.canvas_resolve_rects(canvas, root, &nodes)

	testing.expect_value(t, len(nodes), 3)
	if len(nodes) != 3 do return
	testing.expect_value(t, nodes[0].tH, canvas)
	testing.expect_value(t, nodes[0].rect, root)
	testing.expect_value(t, nodes[1].tH, group)
	testing.expect_value(t, nodes[1].rect, root)
	testing.expect_value(t, nodes[2].tH, child)
	testing.expect_value(t, nodes[2].rect, engine.Rect{{10, 20}, {30, 40}})
}

@(test)
test_canvas_quad_corners_land_on_pixels :: proc(t: ^testing.T) {
	// Identity view and projection: world == NDC, so the corners read directly.
	view := engine.render_view_make(linalg.MATRIX4F32_IDENTITY, linalg.MATRIX4F32_IDENTITY, 200, 100, 0xFFFFFFFF)
	flat := engine.rect_corners(engine.Rect{{50, 25}, {100, 50}}, linalg.MATRIX4F32_IDENTITY)
	flat2: [4][2]f32
	for f, i in flat do flat2[i] = f.xy
	c := engine.canvas_view_corners(view, flat2)
	testing.expect_value(t, c[0].xy, [2]f32{-0.5, -0.5}) // bl
	testing.expect_value(t, c[1].xy, [2]f32{0.5, -0.5})  // br
	testing.expect_value(t, c[2].xy, [2]f32{0.5, 0.5})   // tr
	testing.expect_value(t, c[3].xy, [2]f32{-0.5, 0.5})  // tl
	testing.expect(t, c[0].z > 0 && c[0].z < 0.01, "canvas plane sits just inside the near plane")
}

@(test)
test_collect_emits_one_quad_per_renderer_in_game_views :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	canvas := engine.transform_new("Canvas")
	cv := cast(^engine.Canvas)_add(canvas, .Canvas)
	cv.sort_order = 3
	image := engine.transform_new("Image", canvas)
	_add(image, .RectTransform)
	_add(image, .CanvasRenderer)
	img := cast(^mhgui.Image)_add(image, .Image)
	img.color = {1, 0, 0, 1}
	view := engine.render_view_make(linalg.MATRIX4F32_IDENTITY, linalg.MATRIX4F32_IDENTITY, 200, 100, 0xFFFFFFFF)
	out := make([dynamic]engine.Render_Command)
	defer delete(out)
	engine.canvas_frame_build() // a frame: canvases are made at its build point
	engine.canvas_collect_graphics(view, &out)
	testing.expect_value(t, len(out), 1)
	if len(out) != 1 do return
	q, is_quad := out[0].variant.(engine.Draw_Quad)
	testing.expect(t, is_quad, "a drawn Image emits a Draw_Quad")
	testing.expect_value(t, q.color, [4]f32{1, 0, 0, 1})
	testing.expect_value(t, q.texture, mhgui.white_texture_guid())
	// Layer 127 packs to 255 in the top byte: after every sprite layer.
	testing.expect_value(t, out[0].key[0] >> 56, u64(255))

	// The Scene window draws the canvas as a world rect at the origin, one unit
	// per canvas unit, sized like the game viewport (200x100 here): the
	// centered 100x100 image starts at (50, 0).
	engine.canvas_set_game_viewport({200, 100})
	scene_view := engine.render_view_make(linalg.MATRIX4F32_IDENTITY, linalg.MATRIX4F32_IDENTITY, 640, 480, 0xFFFFFFFF, .SceneView)
	clear(&out)
	engine.canvas_frame_build() // a frame: canvases are made at its build point
	engine.canvas_collect_graphics(scene_view, &out)
	testing.expect_value(t, len(out), 1)
	if len(out) != 1 do return
	sq := out[0].variant.(engine.Draw_Quad)
	testing.expect_value(t, sq.corners[0], [3]f32{50, 0, 0})
	testing.expect_value(t, sq.corners[2], [3]f32{150, 100, 0})

	// Previews show neither.
	preview := engine.render_view_make(linalg.MATRIX4F32_IDENTITY, linalg.MATRIX4F32_IDENTITY, 64, 64, 0xFFFFFFFF, .Preview)
	clear(&out)
	engine.canvas_frame_build() // a frame: canvases are made at its build point
	engine.canvas_collect_graphics(preview, &out)
	testing.expect_value(t, len(out), 0)
}

@(test)
test_rect_drag_edges_keeps_opposite_edge :: proc(t: ^testing.T) {
	parent := engine.Rect{{0, 0}, {800, 600}}
	rt: engine.RectTransform
	engine.type_reset_RectTransform(&rt) // centered 100x100: x 350..450, y 250..350
	before := engine.rect_resolve(parent, &rt)

	// Drag the right edge 20px right: left edge stays, width grows.
	mhgui.rect_drag_edges(&rt, {1, 0}, {20, 0})
	after := engine.rect_resolve(parent, &rt)
	testing.expect_value(t, after.pos.x, before.pos.x)
	testing.expect_value(t, after.size.x, before.size.x + 20)
	testing.expect_value(t, after.size.y, before.size.y)

	// Drag the bottom-left corner down-left: top and right edges stay.
	mhgui.rect_drag_edges(&rt, {-1, -1}, {-10, -30})
	moved := engine.rect_resolve(parent, &rt)
	testing.expect_value(t, moved.pos.x + moved.size.x, after.pos.x + after.size.x)
	testing.expect_value(t, moved.pos.y + moved.size.y, after.pos.y + after.size.y)
	testing.expect_value(t, moved.size, [2]f32{130, 130})

	// Body drag moves the whole rect.
	mhgui.rect_drag_move(&rt, {5, 7})
	shifted := engine.rect_resolve(parent, &rt)
	testing.expect_value(t, shifted.pos, moved.pos + {5, 7})
	testing.expect_value(t, shifted.size, moved.size)
}

@(test)
test_rect_drag_edges_with_corner_pivot :: proc(t: ^testing.T) {
	// Pivot at the bottom-left: dragging the right edge changes only the size.
	parent := engine.Rect{{0, 0}, {800, 600}}
	rt: engine.RectTransform
	rt.pivot = {0, 0}
	rt.size_delta = {100, 100}
	rt.anchored_position = {40, 40, 0}
	mhgui.rect_drag_edges(&rt, {1, 1}, {25, 15})
	testing.expect_value(t, rt.anchored_position, [3]f32{40, 40, 0})
	testing.expect_value(t, rt.size_delta, [2]f32{125, 115})
	r := engine.rect_resolve(parent, &rt)
	testing.expect_value(t, r.pos, [2]f32{40, 40})
}

@(test)
test_image_fit_preserves_aspect_centered :: proc(t: ^testing.T) {
	rect := engine.Rect{{100, 100}, {400, 200}}
	// Stretch: the rect itself.
	testing.expect_value(t, mhgui.image_fit(rect, {64, 64}, false), rect)
	// Square sprite in a wide rect: 200x200 centered horizontally.
	fit := mhgui.image_fit(rect, {64, 64}, true)
	testing.expect_value(t, fit, engine.Rect{{200, 100}, {200, 200}})
	// Wide sprite in a tall rect: full width, centered vertically.
	tall := mhgui.image_fit(engine.Rect{{0, 0}, {100, 400}}, {200, 100}, true)
	testing.expect_value(t, tall, engine.Rect{{0, 175}, {100, 50}})
}

@(test)
test_image_uvs_flip_v_for_top_left_rects :: proc(t: ^testing.T) {
	// A 64x32 slice at pixel (64, 0) of a 128x64 texture: right half, top half.
	uvs := mhgui.image_uvs({128, 64}, {64, 0, 64, 32})
	testing.expect_value(t, uvs[0], [2]f32{0.5, 0.5}) // bl
	testing.expect_value(t, uvs[1], [2]f32{1, 0.5})   // br
	testing.expect_value(t, uvs[2], [2]f32{1, 0})     // tr
	testing.expect_value(t, uvs[3], [2]f32{0.5, 0})   // tl
	// The whole texture is imgui's full-quad uvs.
	testing.expect_value(t, mhgui.image_uvs({128, 64}, {0, 0, 128, 64}), engine.QUAD_UVS_FULL)
}

@(test)
test_scaler_factor_modes :: proc(t: ^testing.T) {
	cs: mhgui.CanvasScaler
	mhgui.type_reset_CanvasScaler(&cs) // scale with screen size, 1920x1080, match 0.5
	testing.expect_value(t, mhgui.scaler_factor(&cs, {1920, 1080}), 1)
	// Twice the reference in both axes: 2 whatever the match.
	testing.expect_value(t, mhgui.scaler_factor(&cs, {3840, 2160}), 2)
	// Only the width doubled: match 0 follows width (2), match 1 follows
	// height (1), 0.5 is the geometric mean.
	cs.match = 0
	testing.expect_value(t, mhgui.scaler_factor(&cs, {3840, 1080}), 2)
	cs.match = 1
	testing.expect_value(t, mhgui.scaler_factor(&cs, {3840, 1080}), 1)
	cs.match = 0.5
	mid := mhgui.scaler_factor(&cs, {3840, 1080})
	testing.expect(t, abs(mid - 1.4142135) < 1e-4, "match 0.5 is the geometric mean of width and height scale")

	cs.mode = .Constant_Pixel_Size
	cs.scale_factor = 3
	testing.expect_value(t, mhgui.scaler_factor(&cs, {640, 480}), 3)
}

@(test)
test_layout_horizontal_and_vertical :: proc(t: ^testing.T) {
	g: mhgui.LayoutGroup
	mhgui.type_reset_LayoutGroup(&g) // spacing 8
	g.padding = {left = 10, right = 10, top = 5, bottom = 5}
	area := engine.Rect{{0, 0}, {300, 100}}
	sizes := [][2]f32{{40, 20}, {60, 30}}
	out := make([]engine.Rect, 2)
	defer delete(out)

	// Row, upper-left: starts at the padded left, tops at the padded top.
	g.direction = .Horizontal
	g.child_alignment = .Upper_Left
	mhgui.layout_arrange(&g, area, sizes, out)
	testing.expect_value(t, out[0], engine.Rect{{10, 75}, {40, 20}})
	testing.expect_value(t, out[1], engine.Rect{{58, 65}, {60, 30}})

	// Row, middle-center: the 108-wide run centered in the 280-wide area,
	// each child centered vertically.
	g.child_alignment = .Middle_Center
	mhgui.layout_arrange(&g, area, sizes, out)
	testing.expect_value(t, out[0], engine.Rect{{96, 40}, {40, 20}})
	testing.expect_value(t, out[1], engine.Rect{{144, 35}, {60, 30}})

	// Column, upper-left: hangs from the padded top, left-aligned.
	g.direction = .Vertical
	g.child_alignment = .Upper_Left
	mhgui.layout_arrange(&g, area, sizes, out)
	testing.expect_value(t, out[0], engine.Rect{{10, 75}, {40, 20}})
	testing.expect_value(t, out[1], engine.Rect{{10, 37}, {60, 30}})

	// Column, lower-right: sits on the padded bottom, right-aligned.
	g.child_alignment = .Lower_Right
	mhgui.layout_arrange(&g, area, sizes, out)
	testing.expect_value(t, out[1], engine.Rect{{230, 5}, {60, 30}})
	testing.expect_value(t, out[0], engine.Rect{{250, 43}, {40, 20}})
}

@(test)
test_layout_grid_fills_rows_from_the_top :: proc(t: ^testing.T) {
	g: mhgui.LayoutGroup
	mhgui.type_reset_LayoutGroup(&g)
	g.direction = .Grid
	g.cell_size = {50, 50}
	g.spacing = {10, 10}
	g.child_alignment = .Upper_Left
	sizes := [][2]f32{{0, 0}, {0, 0}, {0, 0}, {0, 0}, {0, 0}} // grid ignores child sizes
	out := make([]engine.Rect, 5)
	defer delete(out)

	// Flexible: 170 wide fits 3 columns (3*50 + 2*10 = 170), so 2 rows.
	area := engine.Rect{{0, 0}, {170, 200}}
	mhgui.layout_arrange(&g, area, sizes, out)
	testing.expect_value(t, out[0], engine.Rect{{0, 150}, {50, 50}})
	testing.expect_value(t, out[2], engine.Rect{{120, 150}, {50, 50}})
	testing.expect_value(t, out[3], engine.Rect{{0, 90}, {50, 50}})

	// Fixed 2 columns: 3 rows.
	g.constraint = .Fixed_Column_Count
	g.constraint_count = 2
	mhgui.layout_arrange(&g, area, sizes, out)
	testing.expect_value(t, out[1], engine.Rect{{60, 150}, {50, 50}})
	testing.expect_value(t, out[4], engine.Rect{{0, 30}, {50, 50}})
}

@(test)
test_canvas_resolve_rects_applies_layout_and_scaler :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	canvas := engine.transform_new("Canvas")
	_add(canvas, .Canvas)
	cs := cast(^mhgui.CanvasScaler)_add(canvas, .CanvasScaler)
	cs.mode = .Constant_Pixel_Size
	cs.scale_factor = 2

	// A row of two 50x20 items under the canvas.
	row := engine.transform_new("Row", canvas)
	rrt := cast(^engine.RectTransform)_add(row, .RectTransform)
	rrt.anchor_min = {0, 0}
	rrt.anchor_max = {0, 0}
	rrt.pivot = {0, 0}
	rrt.anchored_position = {100, 100, 0}
	rrt.size_delta = {300, 40}
	g := cast(^mhgui.LayoutGroup)_add(row, .LayoutGroup)
	g.direction = .Horizontal
	g.spacing = {10, 0}
	g.child_alignment = .Lower_Left
	for i in 0 ..< 2 {
		item := engine.transform_new("Item", row)
		rt := cast(^engine.RectTransform)_add(item, .RectTransform)
		rt.size_delta = {50, 20}
		rt.anchored_position = {999, 999, 0} // ignored under a layout
		_ = i
	}

	// Game window 400x300 at scale 2: the canvas is 200x150 units.
	view := engine.render_view_make(linalg.MATRIX4F32_IDENTITY, linalg.MATRIX4F32_IDENTITY, 400, 300, 0xFFFFFFFF)
	root := engine.canvas_rect(view, canvas)
	testing.expect_value(t, root.size, [2]f32{200, 150})

	nodes := make([dynamic]engine.Node_Rect)
	defer delete(nodes)
	engine.canvas_resolve_rects(canvas, root, &nodes)
	testing.expect_value(t, len(nodes), 4)
	if len(nodes) != 4 do return
	testing.expect_value(t, nodes[1].rect, engine.Rect{{100, 100}, {300, 40}})
	testing.expect_value(t, nodes[2].rect, engine.Rect{{100, 100}, {50, 20}})
	testing.expect_value(t, nodes[3].rect, engine.Rect{{160, 100}, {50, 20}})
}

@(test)
test_position_api_converts_through_anchored_position :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	engine.canvas_set_game_viewport({200, 100})
	canvas := engine.transform_new("Canvas")
	_add(canvas, .Canvas)
	image := engine.transform_new("Image", canvas)
	rt := cast(^engine.RectTransform)_add(image, .RectTransform)
	engine.type_reset_RectTransform(rt) // anchors and pivot centered, 100x100

	// Centered image: local position is relative to the canvas center, which
	// is also its anchor reference point, so local == anchored.
	testing.expect_value(t, engine.transform_local_position(image), [3]f32{0, 0, 0})
	engine.transform_set_local_position(image, {10, 20, 0})
	testing.expect_value(t, rt.anchored_position, [3]f32{10, 20, 0})
	testing.expect_value(t, engine.transform_local_position(image), [3]f32{10, 20, 0})
	// World position is the pivot on the canvas plane.
	testing.expect_value(t, engine.transform_world_position(image), [3]f32{110, 70, 0})
	engine.transform_set_world_position(image, {30, 40, 0})
	testing.expect_value(t, rt.anchored_position, [3]f32{-70, -10, 0})

	// Bottom-left anchored: the anchor reference is the canvas corner, so
	// anchored and local differ by the parent pivot (the canvas center).
	rt.anchor_min = {0, 0}
	rt.anchor_max = {0, 0}
	rt.anchored_position = {0, 0, 0}
	testing.expect_value(t, engine.transform_local_position(image), [3]f32{-100, -50, 0})
	engine.transform_set_local_position(image, {0, 0, 0})
	testing.expect_value(t, rt.anchored_position, [3]f32{100, 50, 0})

	// Depth is the third component, kept through both doors.
	engine.transform_set_local_position(image, {0, 0, 25})
	testing.expect_value(t, rt.anchored_position.z, 25)
	testing.expect_value(t, engine.transform_local_position(image).z, 25)
	testing.expect_value(t, engine.transform_world_position(image).z, 25)
	// Anchors sit at the canvas corner here, so the world point is the offset.
	engine.transform_set_world_position(image, {100, 50, -7})
	testing.expect_value(t, rt.anchored_position, [3]f32{100, 50, -7})

	// The Transform's own position never took part.
	tr := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(image))
	testing.expect_value(t, tr.position, [3]f32{0, 0, 0})
}

@(test)
test_rotation_and_scale_apply_around_pivot :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	engine.canvas_set_game_viewport({200, 100})
	canvas := engine.transform_new("Canvas")
	_add(canvas, .Canvas)
	panel := engine.transform_new("Panel", canvas)
	prt := cast(^engine.RectTransform)_add(panel, .RectTransform)
	engine.type_reset_RectTransform(prt) // 100x100 centered: 50..150 x 0..100, pivot (100, 50)
	pt := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(panel))
	pt.rotation = engine.quat_from_euler_xyz(0, 0, 90)

	nodes := make([dynamic]engine.Node_Rect)
	defer delete(nodes)
	engine.canvas_resolve_rects(canvas, engine.canvas_world_rect(canvas), &nodes)
	testing.expect_value(t, len(nodes), 2)
	if len(nodes) != 2 do return
	// The rect itself stays axis-aligned in the parent's space...
	testing.expect_value(t, nodes[1].rect, engine.Rect{{50, 0}, {100, 100}})
	// ...the corners rotate 90 degrees counter-clockwise around the pivot:
	// bottom-left (50, 0) lands at (150, 0).
	c := engine.rect_corners(nodes[1].rect, nodes[1].xform)
	testing.expect(t, linalg.length(c[0] - [3]f32{150, 0, 0}) < 1e-3, "rotated bl corner")
	testing.expect(t, linalg.length(c[2] - [3]f32{50, 100, 0}) < 1e-3, "rotated tr corner")

	// Scale 2 around the pivot: bl at (0, -50). Rotation off first.
	pt.rotation = engine.QUAT_IDENTITY
	pt.scale = {2, 2, 1}
	clear(&nodes)
	engine.canvas_resolve_rects(canvas, engine.canvas_world_rect(canvas), &nodes)
	c = engine.rect_corners(nodes[1].rect, nodes[1].xform)
	testing.expect(t, linalg.length(c[0] - [3]f32{0, -50, 0}) < 1e-3, "scaled bl corner")

	// A tilt around Y by 90 degrees folds the rect edge-on: every corner
	// lands on the pivot's x, its depth carrying the width.
	pt.scale = {1, 1, 1}
	pt.rotation = engine.quat_from_euler_xyz(0, 90, 0)
	clear(&nodes)
	engine.canvas_resolve_rects(canvas, engine.canvas_world_rect(canvas), &nodes)
	c = engine.rect_corners(nodes[1].rect, nodes[1].xform)
	for k in 0 ..< 4 do testing.expect(t, abs(c[k].x - 100) < 1e-3, "Y tilt keeps every corner on the pivot's x")
	testing.expect(t, abs(abs(c[0].z) - 50) < 1e-3, "Y tilt turns width into depth")
	pt.rotation = engine.QUAT_IDENTITY
	pt.scale = {2, 2, 1}

	// A child inherits the chain: a 10x10 child at the panel's bottom-left
	// anchor, pivot (0, 0), sits at the panel's scaled bottom-left corner.
	child := engine.transform_new("Child", panel)
	crt := cast(^engine.RectTransform)_add(child, .RectTransform)
	crt.anchor_min = {0, 0}
	crt.anchor_max = {0, 0}
	crt.pivot = {0, 0}
	crt.size_delta = {10, 10}
	clear(&nodes)
	engine.canvas_resolve_rects(canvas, engine.canvas_world_rect(canvas), &nodes)
	testing.expect_value(t, len(nodes), 3)
	if len(nodes) != 3 do return
	cc := engine.rect_corners(nodes[2].rect, nodes[2].xform)
	testing.expect(t, linalg.length(cc[0] - [3]f32{0, -50, 0}) < 1e-3, "child bl follows the scaled parent")
	testing.expect(t, linalg.length(cc[2] - [3]f32{20, -30, 0}) < 1e-3, "child size scales with the parent")
	// And its world position through the Transform API is that corner.
	testing.expect(t, linalg.length(engine.transform_world_position(child) - [3]f32{0, -50, 0}) < 1e-3, "world position through the chain")
}

// The pointer pass: the topmost raycast-target graphic under a viewport point,
// only on canvases with a GraphicRaycaster, viewport y down.
@(test)
test_canvas_raycast_hits_topmost_raycast_target :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	canvas := engine.transform_new("Canvas")
	_add(canvas, .Canvas)
	viewport := [2]f32{200, 100}

	// A 100x100 image centered in the 200x100 canvas: x 50..150, y 0..100.
	node := engine.transform_new("Image", canvas)
	rt := cast(^engine.RectTransform)_add(node, .RectTransform)
	engine.type_reset_RectTransform(rt)
	_add(node, .CanvasRenderer)
	img := cast(^mhgui.Image)_add(node, .Image)
	mhgui.type_reset_Image(img)

	// No raycaster on the canvas: nothing is hit.
	testing.expect_value(t, mhgui.canvas_raycast({100, 50}, viewport), engine.Transform_Handle{})
	rc := cast(^mhgui.GraphicRaycaster)_add(canvas, .GraphicRaycaster)
	mhgui.type_reset_GraphicRaycaster(rc)
	testing.expect_value(t, mhgui.canvas_raycast({100, 50}, viewport), node)
	testing.expect_value(t, mhgui.canvas_raycast({20, 50}, viewport), engine.Transform_Handle{}) // left of the image
	testing.expect_value(t, mhgui.canvas_raycast({100, 99}, viewport), node) // viewport y down, the image spans the full height

	// A later node over the same spot wins; without raycast_target it takes no part.
	top := engine.transform_new("Top", canvas)
	trt := cast(^engine.RectTransform)_add(top, .RectTransform)
	engine.type_reset_RectTransform(trt)
	_add(top, .CanvasRenderer)
	timg := cast(^mhgui.Image)_add(top, .Image)
	mhgui.type_reset_Image(timg)
	testing.expect_value(t, mhgui.canvas_raycast({100, 50}, viewport), top)
	timg.raycast_target = false
	testing.expect_value(t, mhgui.canvas_raycast({100, 50}, viewport), node)
}


// Canvas placement per render mode: the root rect in canvas units and the
// canvas-to-world matrix.
@(test)
test_canvas_placement_modes :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	viewport := [2]f32{200, 100}

	near :: proc(t: ^testing.T, got, want: [3]f32, what: string, loc := #caller_location) {
		testing.expectf(t, linalg.length(got - want) < 1e-3, "%s: got %v, want %v", what, got, want, loc = loc)
	}

	// Overlay: the viewport at the origin, identity.
	overlay := engine.transform_new("Overlay")
	_add(overlay, .Canvas)
	root, xform, in_world := engine.canvas_placement(overlay, viewport)
	testing.expect(t, !in_world)
	testing.expect_value(t, root.size, viewport)
	near(t, engine.rect_corners(root, xform)[0], {0, 0, 0}, "overlay bottom-left")

	// World space: the node's RectTransform around its pivot, through its transform.
	world := engine.transform_new("World")
	cv := cast(^engine.Canvas)_add(world, .Canvas)
	engine.type_reset_Canvas(cv)
	cv.render_mode = .WorldSpace
	rt := cast(^engine.RectTransform)_add(world, .RectTransform)
	engine.type_reset_RectTransform(rt)
	rt.size_delta = {200, 100}
	if tr := engine.pool_get(&tc.world.transforms, engine.Handle(world)); tr != nil do tr.position = {10, 5, 0}
	root, xform, in_world = engine.canvas_placement(world, viewport)
	testing.expect(t, in_world)
	testing.expect_value(t, root.size, [2]f32{200, 100})
	near(t, engine.rect_corners(root, xform)[0], {-90, -45, 0}, "world bottom-left")

	// Screen space camera: the viewport rect on a plane in front of the
	// camera, scaled to span its view there. Camera at the origin looking down
	// -Z with a 90 degree fov: at distance 10 the view is 20 high.
	cam_node := engine.transform_new("Camera")
	cam := cast(^engine.Camera)_add(cam_node, .Camera)
	engine.type_reset_Camera(cam)
	cam.fov = 90
	camc := engine.transform_new("CamCanvas")
	ccv := cast(^engine.Canvas)_add(camc, .Canvas)
	engine.type_reset_Canvas(ccv)
	ccv.render_mode = .ScreenSpaceCamera
	ccv.plane_distance = 10
	ccv.render_camera.handle = engine.Handle(cam_node)
	root, xform, in_world = engine.canvas_placement(camc, viewport)
	testing.expect(t, in_world)
	testing.expect_value(t, root.size, viewport)
	near(t, engine.rect_corners(root, xform)[0], {-20, -10, -10}, "camera-space bottom-left")
	near(t, engine.rect_corners(root, xform)[2], {20, 10, -10}, "camera-space top-right")

	// An orthographic camera sees 2 * orthographic_size at every distance.
	cam.projection = .Orthographic
	cam.orthographic_size = 3
	root, xform, in_world = engine.canvas_placement(camc, viewport)
	near(t, engine.rect_corners(root, xform)[0], {-6, -3, -10}, "orthographic bottom-left")
	near(t, engine.rect_corners(root, xform)[2], {6, 3, -10}, "orthographic top-right")

	// Without a camera the mode falls back to overlay.
	ccv.render_camera.handle = {}
	_, _, in_world = engine.canvas_placement(camc, viewport)
	testing.expect(t, !in_world)
}

// Sliced: the 3x3 cells with the borders at pixel size; Tiled: the center
// tiled with the last tile cut, uvs cut the same way.
@(test)
test_image_sliced_and_tiled_cells :: proc(t: ^testing.T) {
	tex: engine.Asset_GUID
	tex[0] = 1
	tex_size := [2]f32{64, 64}
	px := [4]f32{0, 0, 32, 32}      // a 32x32 sprite at the texture's top-left
	border := [4]f32{8, 8, 8, 8}    // 8 px each side
	rect := engine.Rect{{0, 0}, {100, 60}}
	out := make([dynamic]engine.Graphic_Quad)
	defer delete(out)

	mhgui.image_sliced(&out, tex, tex_size, px, border, rect, true, 1, tiled = false)
	testing.expect_value(t, len(out), 9)
	// Bottom-left corner: 8x8 at the rect's corner, source = the sprite's bottom-left 8x8.
	testing.expect_value(t, out[0].pos, [2]f32{0, 0})
	testing.expect_value(t, out[0].size, [2]f32{8, 8})
	testing.expect_value(t, out[0].uvs, mhgui.image_uvs(tex_size, {0, 24, 8, 8}))
	// Center: what is left between the borders.
	testing.expect_value(t, out[4].pos, [2]f32{8, 8})
	testing.expect_value(t, out[4].size, [2]f32{84, 44})
	testing.expect_value(t, out[4].uvs, mhgui.image_uvs(tex_size, {8, 8, 16, 16}))
	// Top-right corner.
	testing.expect_value(t, out[8].pos, [2]f32{92, 52})
	testing.expect_value(t, out[8].size, [2]f32{8, 8})

	// Without the center: 8 cells. With a multiplier of 2 the borders halve.
	clear(&out)
	mhgui.image_sliced(&out, tex, tex_size, px, border, rect, false, 2, tiled = false)
	testing.expect_value(t, len(out), 8)
	testing.expect_value(t, out[0].size, [2]f32{4, 4})

	// Tiled without borders: 32x32 tiles over 100x60 = 4 x 2 tiles, the last
	// column 4 wide and the top row 28 high, with matching uv cuts.
	clear(&out)
	mhgui.image_sliced(&out, tex, tex_size, px, {}, rect, true, 1, tiled = true)
	testing.expect_value(t, len(out), 8)
	testing.expect_value(t, out[3].pos, [2]f32{96, 0})
	testing.expect_value(t, out[3].size, [2]f32{4, 32})
	testing.expect_value(t, out[3].uvs, mhgui.image_uvs(tex_size, {0, 0, 4, 32}))
	testing.expect_value(t, out[4].pos, [2]f32{0, 32})
	testing.expect_value(t, out[4].size, [2]f32{32, 28})
	testing.expect_value(t, out[4].uvs, mhgui.image_uvs(tex_size, {0, 4, 32, 28})) // the sprite's bottom 28 rows
}

// Keeping the rect while anchors change, and the driven flag a LayoutGroup
// puts on its children's rects.
@(test)
test_keep_rect_and_driven_flag :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	parent := engine.Rect{{0, 0}, {800, 600}}
	rt: engine.RectTransform
	engine.type_reset_RectTransform(&rt) // centered 100x100
	before := engine.rect_resolve(parent, &rt)
	rt.anchor_min = {0, 0}
	rt.anchor_max = {1, 1}
	engine.rect_transform_keep_rect(&rt, parent, before)
	after := engine.rect_resolve(parent, &rt)
	testing.expect_value(t, after, before)
	testing.expect_value(t, rt.size_delta, [2]f32{-700, -500})

	canvas := engine.transform_new("Canvas")
	_add(canvas, .Canvas)
	group := engine.transform_new("Group", canvas)
	grt := cast(^engine.RectTransform)_add(group, .RectTransform)
	engine.type_reset_RectTransform(grt)
	lg := cast(^mhgui.LayoutGroup)_add(group, .LayoutGroup)
	mhgui.type_reset_LayoutGroup(lg)
	child := engine.transform_new("Child", group)
	crt := cast(^engine.RectTransform)_add(child, .RectTransform)
	engine.type_reset_RectTransform(crt)
	free_node := engine.transform_new("Free", canvas)
	frt := cast(^engine.RectTransform)_add(free_node, .RectTransform)
	engine.type_reset_RectTransform(frt)

	testing.expect(t, engine.rect_transform_driven(child), "a LayoutGroup child is driven")
	testing.expect(t, !engine.rect_transform_driven(free_node), "a plain node is not")
	testing.expect(t, !engine.rect_transform_driven(group), "the group itself is not")
}

// A UI Image in the Scene window takes a click and a box select through the
// Scene window's own UI picking (any registered graphic), with no picking code
// in the package.
@(test)
test_scene_window_picks_ui :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	canvas := engine.transform_new("Canvas")
	_add(canvas, .Canvas)
	image := engine.transform_new("Image", canvas)
	_add(image, .RectTransform)
	_add(image, .CanvasRenderer)
	_add(image, .Image)
	// The Scene window places the centered 100x100 image at (50, 0)..(150, 100).
	engine.canvas_set_game_viewport({200, 100})

	eye := [3]f32{100, 50, 300}
	view := engine.render_view_make(linalg.matrix4_look_at_f32(eye, {100, 50, 0}, {0, 1, 0}), linalg.matrix4_perspective_f32(1, 800.0 / 600.0, 0.1, 1000), 800, 600, ~u32(0), .SceneView)
	at, _ := gizmos.helper_project_in(view, {100, 50, 0})
	picked, ok := scene_tools.scene_window_pick(view, at.x, at.y)
	testing.expect(t, ok && picked == image, "a click on the image picks it")
	_, ok = scene_tools.scene_window_pick(view, at.x + 300, at.y)
	testing.expect(t, !ok, "beside it, nothing")
	band := scene_tools.scene_window_band_query(view, at - 5, at + 5)
	testing.expect(t, len(band) >= 1 && band[0] == image, "box select takes it")
}

// --- Rect tool and transform tool on UI --------------------------------------------------

// A canvas with one Image: anchors at the parent point (50, 50), the pivot 30
// to the right at (80, 50), the rect (30..130, 0..100) in the Scene window.
@(private = "file")
_UI_Case :: struct {
	rt:    ^engine.RectTransform,
	image: engine.Transform_Handle,
	view:  engine.Render_View,
}

@(private = "file")
_ui_case :: proc() -> _UI_Case {
	canvas := engine.transform_new("Canvas")
	_add(canvas, .Canvas)
	image := engine.transform_new("Image", canvas)
	rt := cast(^engine.RectTransform)_add(image, .RectTransform)
	_add(image, .CanvasRenderer)
	_add(image, .Image)
	engine.canvas_set_game_viewport({200, 100})
	rt.anchor_min, rt.anchor_max = {0.25, 0.5}, {0.25, 0.5}
	rt.anchored_position = {30, 0, 0}
	eye := [3]f32{100, 50, 300}
	view := engine.render_view_make(linalg.matrix4_look_at_f32(eye, {100, 50, 0}, {0, 1, 0}), linalg.matrix4_perspective_f32(1, 800.0 / 600.0, 0.1, 1000), 800, 600, ~u32(0), .SceneView)
	return {rt = rt, image = image, view = view}
}

@(private = "file")
_rect_tool :: proc(user: rawptr) {
	c := cast(^_UI_Case)user
	mhgui_editor.comp_on_scene_handles_RectTransform(c.rt, handles.Gizmo_Context{state = {.Selected, .Active, .In_Selection}, tool = .Handles})
}

// With snapping on (a 10 unit step), the rect tool's body moves by whole
// steps, while the anchors and the pivot, fractions of a rect, follow the
// pointer exactly.
@(test)
test_rect_tool_snaps_moves_not_fractions :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	ictx := im.CreateContext()
	defer im.DestroyContext(ictx)
	s := new(undo.Undo_Stack)
	undo.init(s)
	undo.install(s)
	defer free(s)
	defer undo.destroy(s)

	c := _ui_case()
	keys := common.Handles_Keys{snap = 10}
	base := c.rt^

	// The body: 13 units right snaps to 10.
	common.handles_drag(c.view, {110, 80, 0}, {123, 80, 0}, _rect_tool, &c, keys)
	testing.expectf(t, abs(c.rt.anchored_position.x - 40) < 1e-3, "the move snaps, got %v", c.rt.anchored_position)

	// The pivot: 13 units right is 0.13 of the 100 wide rect, unsnapped.
	c.rt^ = base
	common.handles_drag(c.view, {80, 50, 0}, {93, 50, 0}, _rect_tool, &c, keys)
	testing.expectf(t, abs(c.rt.pivot.x - 0.63) < 0.005, "the pivot follows the pointer, got %v", c.rt.pivot)

	// The bottom-left anchor, grabbed inside its triangle a few pixels from
	// its tip: 13 units right is 0.065 of the 200 wide canvas, unsnapped.
	c.rt^ = base
	grab := [3]f32{47.8, 47.8, 0}
	common.handles_drag(c.view, grab, grab + {13, 0, 0}, _rect_tool, &c, keys)
	testing.expectf(t, abs(c.rt.anchor_min.x - 0.315) < 0.003, "the anchor follows the pointer, got %v", c.rt.anchor_min)
}

// W on a UI element moves its RectTransform, and one undo step puts it back.
@(test)
test_move_tool_on_ui_undoes :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	s := new(undo.Undo_Stack)
	undo.init(s)
	undo.install(s)
	defer free(s)
	defer undo.destroy(s)
	defer editor.sel_scene_clear()
	prev_mode := viewport.gizmo_mode
	defer viewport.gizmo_mode = prev_mode

	c := _ui_case()
	editor.sel_scene_only(c.image)
	viewport.gizmo_mode = .Translate
	origin := engine.transform_world_position(c.image)
	view := engine.render_view_make(linalg.matrix4_look_at_f32(origin + {0, 0, 10}, origin, {0, 1, 0}), linalg.matrix4_perspective_f32(1, 800.0 / 600.0, 0.1, 1000), 800, 600, ~u32(0), .SceneView)
	before := c.rt.anchored_position
	steps := s.top

	body :: proc(user: rawptr) { scene_tools.gizmo_tool_frame() }
	common.handles_drag(view, origin + {0.75, 0, 0}, origin + {1.75, 0, 0}, body, nil)
	testing.expectf(t, c.rt.anchored_position.x > before.x + 0.5, "the element moved right, got %v from %v", c.rt.anchored_position, before)
	testing.expect_value(t, s.top, steps + 1)
	undo.apply_undo(s)
	testing.expect_value(t, c.rt.anchored_position, before)
}

// A nudge moves a UI element by one canvas unit a step, whatever the world
// step is, and one undo step puts it back.
@(test)
test_nudge_on_ui_moves_canvas_units :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	s := new(undo.Undo_Stack)
	undo.init(s)
	undo.install(s)
	defer free(s)
	defer undo.destroy(s)
	defer editor.sel_scene_clear()

	c := _ui_case()
	editor.sel_scene_only(c.image)
	before := c.rt.anchored_position
	steps := s.top
	scene_tools.nudge({3, 0, 0}, 0.25)
	scene_tools.gizmo_tool_frame()
	scene_tools.gizmo_tool_frame()
	moved := c.rt.anchored_position - before
	testing.expectf(t, abs(moved.x - 3) < 0.01 && abs(moved.y) < 0.01, "three steps are three canvas units, got %v", moved)
	testing.expect_value(t, s.top, steps + 1)
	undo.apply_undo(s)
	testing.expect_value(t, c.rt.anchored_position, before)
}

// A UI node with an Image: 100 by 100 at `pos` from the canvas center.
@(private = "file")
_ui_image :: proc(name: string, parent: engine.Transform_Handle, pos: [2]f32 = {}) -> engine.Transform_Handle {
	node := engine.transform_new(name, parent)
	rt := cast(^engine.RectTransform)_add(node, .RectTransform)
	engine.type_reset_RectTransform(rt)
	rt.anchored_position = {pos.x, pos.y, 0}
	_add(node, .CanvasRenderer)
	img := cast(^mhgui.Image)_add(node, .Image)
	mhgui.type_reset_Image(img)
	return node
}

@(private = "file")
_ui_button :: proc(name: string, parent: engine.Transform_Handle, pos: [2]f32) -> (engine.Transform_Handle, ^mhgui.Button) {
	node := _ui_image(name, parent, pos)
	b := cast(^mhgui.Button)_add(node, .Button)
	mhgui.type_reset_Button(b)
	return node, b
}

// z_index raises a node over later ones, for drawing and for the pointer,
// and takes the node's children along.
@(test)
test_z_index_orders_draw_and_hits :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	canvas := engine.transform_new("Canvas")
	_add(canvas, .Canvas)
	rc := cast(^mhgui.GraphicRaycaster)_add(canvas, .GraphicRaycaster)
	mhgui.type_reset_GraphicRaycaster(rc)
	viewport := [2]f32{200, 100}
	a := _ui_image("A", canvas)
	a_child := _ui_image("A child", a)
	b := _ui_image("B", canvas)

	order :: proc(canvas: engine.Transform_Handle) -> [dynamic]engine.Transform_Handle {
		nodes := make([dynamic]engine.Node_Rect, context.temp_allocator)
		engine.canvas_resolve_rects(canvas, engine.Rect{{0, 0}, {200, 100}}, &nodes)
		out := make([dynamic]engine.Transform_Handle, context.temp_allocator)
		for n in nodes do append(&out, n.tH)
		return out
	}
	o := order(canvas)
	testing.expectf(t, o[1] == a && o[2] == a_child && o[3] == b, "hierarchy order with no z_index: %v", o)
	testing.expect_value(t, mhgui.canvas_raycast({100, 50}, viewport), b)

	_, art := engine.transform_get_comp(a, engine.RectTransform)
	art.z_index = 1
	o = order(canvas)
	testing.expectf(t, o[0] == canvas && o[1] == b && o[2] == a && o[3] == a_child, "A and its child draw after B: %v", o)
	testing.expect_value(t, mhgui.canvas_raycast({100, 50}, viewport), a_child)

	// A child lowered by as much as its parent is raised is level with B again,
	// and B comes later in the hierarchy.
	_, crt := engine.transform_get_comp(a_child, engine.RectTransform)
	crt.z_index = -1
	testing.expect_value(t, mhgui.canvas_raycast({100, 50}, viewport), a)
	art.z_index = 0
	testing.expect_value(t, mhgui.canvas_raycast({100, 50}, viewport), b)
	o = order(canvas)
	testing.expectf(t, o[0] == a_child, "below zero draws under the canvas's own graphic: %v", o)
}

@(private = "file")
_ui_key :: proc(k: input.Key, down: bool) {
	e: sdl.Event
	e.type = down ? .KEY_DOWN : .KEY_UP
	e.key.scancode = k
	input.apply_event(&e)
}

// One frame with `k` pressed, then the key let go.
@(private = "file")
_ui_tap :: proc(k: input.Key) {
	input.frame_reset()
	_ui_key(k, true)
	mhgui.ui_frame_begin(0)
	pointer.pointer_update(0)
	mhgui.ui_tick(0)
	_ui_key(k, false)
	input.frame_reset()
}

// The arrow keys move the selection to the nearest usable Button that way,
// Enter clicks it.
@(test)
test_button_keyboard_navigation :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	input.set_app_focused(true)
	defer input.set_app_focused(false)
	input.set_viewport({0, 0}, {800, 600})
	defer mhgui.ui_set_selected({})

	// Play  Options
	// Quit  (off)    Far
	canvas := engine.transform_new("Canvas")
	_add(canvas, .Canvas)
	play, play_b := _ui_button("Play", canvas, {-100, 100})
	options, options_b := _ui_button("Options", canvas, {100, 100})
	quit, _ := _ui_button("Quit", canvas, {-100, -100})
	_, off_b := _ui_button("Off", canvas, {100, -100})
	off_b.interactable = false
	far, _ := _ui_button("Far", canvas, {300, -100})

	// Nothing selected: the keys do nothing.
	_ui_tap(.RIGHT)
	testing.expect_value(t, mhgui.ui_selected(), engine.Transform_Handle{})
	_ui_tap(.RETURN)
	testing.expect(t, !play_b.clicked && !options_b.clicked, "Enter clicks nothing with nothing selected")

	mhgui.ui_set_selected(play)
	_ui_tap(.RIGHT)
	testing.expect_value(t, mhgui.ui_selected(), options)
	_ui_tap(.UP)
	testing.expect_value(t, mhgui.ui_selected(), options) // nothing above
	_ui_tap(.RIGHT)
	testing.expect_value(t, mhgui.ui_selected(), far) // the only button further right, a row down
	_ui_tap(.LEFT)
	testing.expect_value(t, mhgui.ui_selected(), quit) // past the button that is not interactable
	_ui_tap(.UP)
	testing.expect_value(t, mhgui.ui_selected(), play)
	_ui_tap(.DOWN)
	testing.expect_value(t, mhgui.ui_selected(), quit)
	_ui_tap(.RIGHT)
	testing.expect_value(t, mhgui.ui_selected(), far)
	_ui_tap(.UP)
	testing.expect_value(t, mhgui.ui_selected(), options)

	// Enter clicks the selected button, for that frame.
	input.frame_reset()
	_ui_key(.RETURN, true)
	mhgui.ui_frame_begin(0)
	pointer.pointer_update(0)
	mhgui.ui_tick(0)
	testing.expect(t, options_b.clicked && !play_b.clicked, "Enter clicks the selected button")
	testing.expect_value(t, options_b.state, mhgui.Selectable_State.Pressed)
	input.frame_reset()
	mhgui.ui_frame_begin(0)
	pointer.pointer_update(0)
	mhgui.ui_tick(0)
	testing.expect(t, !options_b.clicked, "a held key clicks once")
	_ui_key(.RETURN, false)
	input.frame_reset()
	mhgui.ui_frame_begin(0)
	pointer.pointer_update(0)
	mhgui.ui_tick(0)
	testing.expect_value(t, options_b.state, mhgui.Selectable_State.Selected)

	// Turned off, the keys reach the game only.
	mhgui.ui_set_navigation(false)
	defer mhgui.ui_set_navigation(true)
	_ui_tap(.LEFT)
	testing.expect_value(t, mhgui.ui_selected(), options)
	input.frame_reset()
	_ui_key(.SPACE, true)
	mhgui.ui_frame_begin(0)
	pointer.pointer_update(0)
	mhgui.ui_tick(0)
	testing.expect(t, !options_b.clicked, "no click while navigation is off")
	_ui_key(.SPACE, false)
	input.frame_reset()
}

// --- UiShape ----------------------------------------------------------------------------

@(private = "file")
_shape_prop :: proc(q: engine.Graphic_Quad, name: string) -> ([4]f32, bool) {
	for p in q.properties do if p.name == name do return p.value, true
	return {}, false
}

@(test)
test_shape_is_one_quad_with_its_values :: proc(t: ^testing.T) {
	s: mhgui.UiShape
	mhgui.type_reset_UiShape(&s)
	s.corner_radius = {40, 30, 20, 10}
	s.border_width = 6
	s.gradient = true
	s.gradient_angle = 90
	rect := engine.Rect{pos = {10, 20}, size = {320, 180}}
	quads := make([dynamic]engine.Graphic_Quad, context.temp_allocator)
	mhgui.canvas_populate_UiShape(&s, rect, &quads)
	testing.expect_value(t, len(quads), 1)
	if len(quads) != 1 do return
	q := quads[0]
	// No shadow drawn (its color has no alpha): the quad is the rect.
	testing.expect_value(t, q.pos, [2]f32{10, 20})
	testing.expect_value(t, q.size, [2]f32{320, 180})
	testing.expect_value(t, q.material, mhgui.ui_shape_material_guid())
	testing.expect(t, !engine.asset_guid_is_empty(q.material), "a shape names its own material")
	testing.expect_value(t, q.texture, mhgui.white_texture_guid())
	size, _ := _shape_prop(q, "shape_size")
	testing.expect_value(t, size, [4]f32{320, 180, 320, 180})
	radii, _ := _shape_prop(q, "shape_radii")
	testing.expect_value(t, radii, [4]f32{40, 30, 20, 10})
	params, has := _shape_prop(q, "shape_params")
	testing.expect(t, has && params.x == 6 && params.z == 1 && abs(params.y - math.PI / 2) < 1e-5, "border width, gradient on, angle in radians")

	// A rect with no area draws nothing.
	clear(&quads)
	mhgui.canvas_populate_UiShape(&s, {pos = {0, 0}, size = {0, 50}}, &quads)
	testing.expect_value(t, len(quads), 0)
}

@(test)
test_shape_quad_grows_for_its_shadow :: proc(t: ^testing.T) {
	s: mhgui.UiShape
	mhgui.type_reset_UiShape(&s)
	testing.expect_value(t, mhgui.ui_shape_margin(&s), 0)
	s.shadow = {color = {0, 0, 0, 0.5}, offset = {3, -10}, blur = 8, spread = 2}
	// The longer offset, the blur, the spread and a pixel for the edge.
	testing.expect_value(t, mhgui.ui_shape_margin(&s), 21)
	quads := make([dynamic]engine.Graphic_Quad, context.temp_allocator)
	mhgui.canvas_populate_UiShape(&s, {pos = {0, 0}, size = {100, 50}}, &quads)
	if !testing.expect_value(t, len(quads), 1) do return
	q := quads[0]
	testing.expect_value(t, q.pos, [2]f32{-21, -21})
	testing.expect_value(t, q.size, [2]f32{142, 92})
	size, _ := _shape_prop(q, "shape_size")
	testing.expect_value(t, size, [4]f32{100, 50, 142, 92})
	// The inner shadow stays inside: no margin of its own.
	s.shadow.color.a = 0
	s.inner_shadow.color.a = 1
	testing.expect_value(t, mhgui.ui_shape_margin(&s), 0)
}

// A node's graphic material wins, and a quad's own is used when the graphic
// names none, with the quad's values on the draw.
@(test)
test_shape_draws_with_its_material_and_values :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	canvas := engine.transform_new("Canvas")
	_add(canvas, .Canvas)
	node := engine.transform_new("Shape", canvas)
	_add(node, .RectTransform)
	_add(node, .CanvasRenderer)
	shape := cast(^mhgui.UiShape)_add(node, .UiShape)
	mhgui.type_reset_UiShape(shape)
	view := engine.render_view_make(linalg.MATRIX4F32_IDENTITY, linalg.MATRIX4F32_IDENTITY, 200, 100, 0xFFFFFFFF)
	out := make([dynamic]engine.Render_Command)
	defer delete(out)
	engine.canvas_frame_build() // a frame: canvases are made at its build point
	engine.canvas_collect_graphics(view, &out)
	if !testing.expect_value(t, len(out), 1) do return
	q, is_quad := out[0].variant.(engine.Draw_Quad)
	testing.expect(t, is_quad, "a UiShape emits a Draw_Quad")
	testing.expect_value(t, q.material, mhgui.ui_shape_material_guid())
	testing.expect_value(t, len(q.properties), 10)
}

// Explicit navigation goes to the named neighbour, None keeps the selection
// and takes no automatic move.
@(test)
test_explicit_navigation :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	input.set_app_focused(true)
	defer input.set_app_focused(false)
	input.set_viewport({0, 0}, {800, 600})
	defer mhgui.ui_set_selected({})

	// A  B  C  D
	canvas := engine.transform_new("Canvas")
	_add(canvas, .Canvas)
	a, a_b := _ui_button("A", canvas, {-300, 0})
	b, b_b := _ui_button("B", canvas, {-100, 0})
	c, c_b := _ui_button("C", canvas, {100, 0})
	d, _ := _ui_button("D", canvas, {300, 0})

	// A names D on its right and nothing on its left. Down wraps to C.
	a_b.navigation.mode = .Explicit
	a_b.navigation.right = {handle = engine.Handle(d)}
	a_b.navigation.down = {handle = engine.Handle(c)}
	mhgui.ui_set_selected(a)
	_ui_tap(.RIGHT)
	testing.expect_value(t, mhgui.ui_selected(), d) // past B and C
	mhgui.ui_set_selected(a)
	_ui_tap(.DOWN)
	testing.expect_value(t, mhgui.ui_selected(), c) // not the direction C lies in
	mhgui.ui_set_selected(a)
	_ui_tap(.UP)
	testing.expect_value(t, mhgui.ui_selected(), a) // no neighbour named

	// A neighbour that cannot be used keeps the selection.
	c_b.interactable = false
	_ui_tap(.DOWN)
	testing.expect_value(t, mhgui.ui_selected(), a)
	c_b.interactable = true

	// None: automatic moves skip B, and the keys do not leave it.
	b_b.navigation.mode = .None
	mhgui.ui_set_selected(c)
	_ui_tap(.LEFT)
	testing.expect_value(t, mhgui.ui_selected(), a)
	mhgui.ui_set_selected(b)
	_ui_tap(.RIGHT)
	testing.expect_value(t, mhgui.ui_selected(), b)
}
