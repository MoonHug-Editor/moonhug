package scene_windows

// In-Context Prefab Mode: entering a prefab instance via `>` keeps the host
// scene loaded as visual context, hides only the entered instance to avoid
// z-fighting, loads the prefab additively aligned to that instance's world
// transform, locks Scene View picking to the prefab, and shows a breadcrumb
// bar with explicit Save (no auto-save), Context (Normal / Hidden), and an
// unsaved-changes confirmation when exiting.

import "core:c"
import "core:fmt"
import "core:path/filepath"
import "core:strings"
import im "moonhug:external/odin-imgui"
import "moonhug:libs/log"
import "moonhug:editor/icons"
import "moonhug:editor/session"
import "moonhug:editor/widgets"
import engine "moonhug:packages/engine"
import "moonhug:packages/engine/editor/scene_tools"
import undo "moonhug:packages/engine/editor/undo"

Prefab_Context_Mode :: enum u8 {
	Normal, // Context scene renders normally around the prefab
	Gray,   // Context scene renders in neutral gray (prefab pops in full color)
	Hidden, // Context scene meshes & gizmos hidden (prefab stays in place)
}

@(private)
_prefab_context_mode: Prefab_Context_Mode = .Normal

@(private = "file")
_prefab_exit_confirm_pending: bool
@(private = "file")
_prefab_exit_target_depth: int
@(private = "file")
_prefab_mode_was_playing: bool

prefab_mode_active :: proc() -> bool {
	return len(_edit_stack) > 0
}

// Resolves the host transform of a frame (falling back to local_id if a
// prefab_propagate re-resolved the parent scene).
@(private = "file")
_frame_host_handle :: proc(f: ^Scene_Edit_Frame) -> engine.Transform_Handle {
	w := engine.ctx_world()
	if f.host_tH != {} && engine.pool_valid(&w.transforms, engine.Handle(f.host_tH)) {
		return f.host_tH
	}
	if f.parent_scene != nil && engine.sm_scene_is_valid(f.parent_scene) && f.host_local_id != 0 {
		if h, ok := engine.bimap_get(&f.parent_scene.local_ids, f.host_local_id); ok && h.type_key == .Transform {
			f.host_tH = engine.Transform_Handle(h)
			return f.host_tH
		}
	}
	return {}
}

// Applies the current `_prefab_context_mode` (Normal / Gray / Hidden).
// The prefab ALWAYS stays aligned at the entered instance's world transform
// across all three modes (Unity behavior — switching modes never jumps the
// object or camera). The entered host instance's `is_active` is NEVER mutated;
// instead, the renderer & gizmo filter hide it visually in the Scene View while
// the Game View and Play Mode run the real scene untouched.
@(private)
_prefab_mode_apply_context :: proc() {
	if len(_edit_stack) == 0 {
		engine.render_set_context_filter(nil, .None, {})
		scene_tools.gizmo_only_scene_set(nil, {})
		return
	}
	w := engine.ctx_world()
	top := &_edit_stack[len(_edit_stack) - 1]
	if top.prefab_scene == nil || !engine.sm_scene_is_valid(top.prefab_scene) do return

	if pr := engine.pool_get(&w.transforms, top.prefab_scene.root.handle); pr != nil {
		if top.has_context_pose && !top.aligned_in_context {
			top.prefab_orig_pos = pr.position
			top.prefab_orig_rot = pr.rotation
			top.prefab_orig_scale = pr.scale
			pr.position = top.context_pos
			pr.rotation = top.context_rot
			pr.scale = top.context_scale
			top.aligned_in_context = true
		}
	}

	// While simulating (Play Mode), deactivate the temporary prefab editing
	// scene so it doesn't interfere with the real scene, and show the real
	// host instance in both Scene View and Game View.
	if engine.application_is_playing() {
		if pr := engine.pool_get(&w.transforms, top.prefab_scene.root.handle); pr != nil {
			pr.is_active = false
		}
		engine.render_set_context_filter(top.prefab_scene, .None, {})
		scene_tools.gizmo_only_scene_set(nil, {})
		return
	}

	hidden_host := _frame_host_handle(top)
	switch _prefab_context_mode {
	case .Normal:
		engine.render_set_context_filter(top.prefab_scene, .None, hidden_host)
		scene_tools.gizmo_only_scene_set(nil, hidden_host)
	case .Gray:
		engine.render_set_context_filter(top.prefab_scene, .Gray, hidden_host)
		scene_tools.gizmo_only_scene_set(top.prefab_scene, hidden_host)
	case .Hidden:
		engine.render_set_context_filter(top.prefab_scene, .Hidden, hidden_host)
		scene_tools.gizmo_only_scene_set(top.prefab_scene, hidden_host)
	}
}

prefab_mode_set_context :: proc(mode: Prefab_Context_Mode) {
	if _prefab_context_mode == mode do return
	_prefab_context_mode = mode
	_prefab_mode_apply_context()
}

// Saves `scene` safely: if it is the active prefab aligned in context,
// temporarily restores the prefab root's true local transform before writing
// to disk, then re-applies the in-context alignment (and re-hides the entered
// instance if prefab_propagate re-resolved it).
prefab_mode_save_scene :: proc(scene: ^engine.Scene) -> bool {
	if scene == nil || len(scene.path) == 0 do return false

	if len(_edit_stack) > 0 {
		top := &_edit_stack[len(_edit_stack) - 1]
		if top.prefab_scene == scene && top.aligned_in_context {
			w := engine.ctx_world()
			pr := engine.pool_get(&w.transforms, scene.root.handle)
			saved_pos, saved_scale: [3]f32
			saved_rot: [4]f32
			if pr != nil {
				delta := pr.position - top.context_pos
				top.prefab_orig_pos += delta
				top.context_pos = pr.position
				saved_pos = pr.position
				saved_rot = pr.rotation
				saved_scale = pr.scale
				pr.position = top.prefab_orig_pos
				pr.rotation = top.prefab_orig_rot
				pr.scale = top.prefab_orig_scale
			}
			ok := engine.scene_save(scene, scene.path)
			if pr = engine.pool_get(&w.transforms, scene.root.handle); pr != nil {
				pr.position = saved_pos
				pr.rotation = saved_rot
				pr.scale = saved_scale
			}
			// Refresh visual context filter (host handle may have been re-resolved by prefab_propagate).
			_prefab_mode_apply_context()
			return ok
		}
	}

	return engine.scene_save(scene, scene.path)
}

// Requests exiting Prefab Mode back to `target_depth` (0 = root host scene).
// If any prefab being exited has unsaved changes, prompts Save / Discard / Cancel.
prefab_mode_request_exit :: proc(target_depth: int) {
	if len(_edit_stack) == 0 do return
	if engine.application_is_playing() {
		log.warning("[Prefab] Stop simulation before exiting Prefab Mode")
		return
	}
	clamped := clamp(target_depth, 0, len(_edit_stack) - 1)
	any_dirty := false
	for i := clamped; i < len(_edit_stack); i += 1 {
		ps := _edit_stack[i].prefab_scene
		if ps != nil && engine.sm_scene_is_valid(ps) && ps.dirty {
			any_dirty = true
			break
		}
	}
	if any_dirty {
		_prefab_exit_target_depth = clamped
		_prefab_exit_confirm_pending = true
		return
	}
	_prefab_mode_pop_to(clamped, save_first = false)
}

@(private = "file")
_prefab_mode_pop_to :: proc(target_depth: int, save_first: bool) {
	for len(_edit_stack) > target_depth {
		if save_first {
			top := &_edit_stack[len(_edit_stack) - 1]
			if top.prefab_scene != nil && engine.sm_scene_is_valid(top.prefab_scene) && top.prefab_scene.dirty {
				prefab_mode_save_scene(top.prefab_scene)
			}
		}
		_prefab_mode_pop_one()
	}
}

@(private = "file")
_prefab_mode_pop_one :: proc() {
	if len(_edit_stack) == 0 do return
	frame := pop(&_edit_stack)
	defer delete(frame.path)

	if frame.prefab_scene != nil && engine.sm_scene_is_valid(frame.prefab_scene) {
		undo.purge_scene(undo.get(), frame.prefab_scene)
		engine.sm_scene_unload(frame.prefab_scene)
	}

	// Return to parent scene and re-select the entered instance.
	if frame.parent_scene != nil && engine.sm_scene_is_valid(frame.parent_scene) {
		host := _frame_host_handle(&frame)
		engine.sm_scene_set_active(frame.parent_scene)
		scene_tools.pick_only_scene_set(frame.parent_scene if len(_edit_stack) > 0 else nil)
		_prefab_mode_apply_context()
		session.select_clear()
		if host != {} {
			session.select_only(host)
		}
		return
	}

	// Fallback if parent scene was somehow unloaded externally: reload from path.
	scene_tools.pick_only_scene_set(nil)
	scene_tools.gizmo_only_scene_set(nil, {})
	engine.render_set_context_filter(nil, .None, {})
	undo.purge_scenes(undo.get())
	session.select_clear()
	if len(frame.path) > 0 {
		scene := engine.scene_load(frame.path)
		engine.sm_scene_set_active(scene)
	}
}

// Draws the single-row In-Context Prefab Mode breadcrumb bar at the top of the
// Scene window (above overlays, matching the overlay bar's chrome and button
// sizing): Back button + clickable breadcrumb trail on the left, Context
// [N][G][H] toggle group on the right.
prefab_mode_draw_scene_bar :: proc() {
	if len(_edit_stack) == 0 {
		_prefab_mode_draw_exit_modal()
		return
	}

	// Re-bind scene pointers after Play -> Stop in-place scene reloads (which
	// replace ^engine.Scene pointers while keeping session_id intact).
	rebound := false
	for &f in _edit_stack {
		if (f.parent_scene == nil || !engine.sm_scene_is_valid(f.parent_scene)) && f.parent_session_id != 0 {
			if sc := engine.sm_scene_find_by_session_id(f.parent_session_id); sc != nil {
				f.parent_scene = sc
				rebound = true
			}
		}
		if (f.prefab_scene == nil || !engine.sm_scene_is_valid(f.prefab_scene)) && f.prefab_session_id != 0 {
			if sc := engine.sm_scene_find_by_session_id(f.prefab_session_id); sc != nil {
				f.prefab_scene = sc
				rebound = true
			}
		}
	}

	top := &_edit_stack[len(_edit_stack) - 1]
	active_scene := top.prefab_scene
	if active_scene == nil || !engine.sm_scene_is_valid(active_scene) {
		hierarchy_edit_stack_clear()
		return
	}
	if rebound || engine.application_is_playing() != _prefab_mode_was_playing {
		_prefab_mode_was_playing = engine.application_is_playing()
		scene_tools.pick_only_scene_set(active_scene if !_prefab_mode_was_playing else nil)
		_prefab_mode_apply_context()
	}

	// Match the docked overlay bar's exact chrome & dimensions (dock.odin).
	PAD :: f32(4)
	BTN_H :: f32(24)
	BAR_H :: BTN_H + PAD * 2

	style := im.GetStyle()
	bg := im.GetStyleColorVec4(.WindowBg)^
	bright := (bg.x + bg.y + bg.z) / 3.0 < 0.5
	accent := im.Vec4{0.49, 0.71, 1.0, 1.0} if bright else im.Vec4{0.10, 0.33, 0.78, 1.0}
	text_pad_y := (BTN_H - im.GetFontSize()) * 0.5

	im.PushStyleColorImVec4(.ChildBg, bg)
	im.PushStyleVarImVec2(.WindowPadding, im.Vec2{PAD, PAD})
	im.PushStyleVarImVec2(.ItemSpacing, im.Vec2{0, 0})
	if im.BeginChild("##PrefabModeBar", im.Vec2{0, BAR_H}, {.AlwaysUseWindowPadding}, {.NoScrollbar, .NoScrollWithMouse}) {
		rmin := im.GetWindowPos()
		rmax := rmin + im.GetWindowSize()
		dl := im.GetWindowDrawList()
		// 2px prefab-blue left accent + 1px bottom seam matching _overlay_draw_bars.
		im.DrawList_AddRectFilled(dl, rmin, im.Vec2{rmin.x + 2, rmax.y}, im.GetColorU32ImVec4(accent))
		im.DrawList_AddLine(dl, im.Vec2{rmin.x, rmax.y - 1}, im.Vec2{rmax.x, rmax.y - 1}, im.GetColorU32(.Border))

		im.PushStyleVarImVec2(.ItemSpacing, im.Vec2{4, 0})
		im.PushStyleVarImVec2(.FramePadding, im.Vec2{6, text_pad_y})

		// Left: Back 1 level button (same 24x24 style as overlay buttons).
		playing := engine.application_is_playing()
		im.SetCursorPosX(im.GetCursorPosX() + 2)
		im.BeginDisabled(playing)
		if im.Button(icons.ICON_MD_CHEVRON_LEFT + "##pm_back", im.Vec2{BTN_H, BTN_H}) {
			prefab_mode_request_exit(len(_edit_stack) - 1)
		}
		im.EndDisabled()
		widgets.tooltip("Stop simulation before exiting Prefab Mode" if playing else "Exit Prefab Mode (back one level)", im.HoveredFlags_AllowWhenDisabled)

		// Clickable breadcrumb trail.
		for f, idx in _edit_stack {
			im.SameLine(0, 4)
			seg := filepath.stem(f.path) if len(f.path) > 0 else "Scene"
			im.PushIDInt(c.int(idx))
			im.BeginDisabled(playing)
			_push_transparent_button_bg()
			if im.Button(strings.clone_to_cstring(seg, context.temp_allocator), im.Vec2{0, BTN_H}) {
				prefab_mode_request_exit(idx)
			}
			im.PopStyleColor(3)
			im.EndDisabled()
			tip := "Stop simulation before exiting Prefab Mode" if playing else fmt.tprintf("Return to %s", seg)
			widgets.tooltip(strings.clone_to_cstring(tip, context.temp_allocator), im.HoveredFlags_AllowWhenDisabled)
			im.PopID()
		}

		// Current prefab segment: click to ping asset, double-click to select root.
		im.SameLine(0, 4)
		cur_name := filepath.stem(active_scene.path) if len(active_scene.path) > 0 else "Prefab"
		if active_scene.dirty do cur_name = fmt.tprintf("%s *", cur_name)
		_push_transparent_button_bg()
		im.PushStyleColorImVec4(.Text, accent)
		if im.Button(strings.clone_to_cstring(fmt.tprintf("%s##pm_cur", cur_name), context.temp_allocator), im.Vec2{0, BTN_H}) {
			if active_scene.asset_guid != (engine.Asset_GUID{}) {
				engine.inspector_request_ping_asset(active_scene.asset_guid)
			}
		}
		if im.IsItemHovered() && im.IsMouseDoubleClicked(.Left) {
			session.select_only(engine.Transform_Handle(active_scene.root.handle))
		}
		im.PopStyleColor(4)
		widgets.tooltip("Click to ping prefab asset; double-click to select prefab root")

		// Right: Context: [N][G][H] toggle group (matching overlay toggle buttons).
		label_cstr: cstring = "Context:"
		label_w := im.CalcTextSize(label_cstr).x
		group_w := label_w + 6 + BTN_H * 3 + 2
		im.SameLine()
		right_x := im.GetCursorPosX() + im.GetContentRegionAvail().x - group_w
		if right_x > im.GetCursorPosX() do im.SetCursorPosX(right_x)

		im.AlignTextToFramePadding()
		im.TextDisabled("%s", label_cstr)

		im.PushStyleVarImVec2(.FramePadding, im.Vec2{0, 0})
		ctx_btn :: proc(lbl: cstring, mode: Prefab_Context_Mode, tip: cstring) {
			active := _prefab_context_mode == mode
			if active do im.PushStyleColorImVec4(.Button, im.GetStyleColorVec4(.ButtonActive)^)
			if im.Button(lbl, im.Vec2{BTN_H, BTN_H}) {
				prefab_mode_set_context(mode)
			}
			if active do im.PopStyleColor(1)
			widgets.tooltip(tip)
		}
		im.SameLine(0, 6)
		ctx_btn("N##ctx_n", .Normal, "Normal: render surrounding scene normally")
		im.SameLine(0, 1)
		ctx_btn("G##ctx_g", .Gray, "Gray: dim surrounding scene to neutral gray")
		im.SameLine(0, 1)
		ctx_btn("H##ctx_h", .Hidden, "Hidden: hide surrounding scene and its gizmos")
		im.PopStyleVar(3)
		_ = style
	}
	im.EndChild()
	im.PopStyleVar(2)
	im.PopStyleColor(1)

	_prefab_mode_draw_exit_modal()
}

@(private)
_prefab_mode_draw_exit_modal :: proc() {
	if _prefab_exit_confirm_pending {
		im.OpenPopup("Unsaved Prefab Changes###PrefabExitConfirm")
		_prefab_exit_confirm_pending = false
	}
	center := im.GetMainViewport().WorkPos
	center.x += im.GetMainViewport().WorkSize.x * 0.5
	center.y += im.GetMainViewport().WorkSize.y * 0.5
	im.SetNextWindowPos(center, .Appearing, im.Vec2{0.5, 0.5})
	if !im.BeginPopupModal("Unsaved Prefab Changes###PrefabExitConfirm", nil, {.AlwaysAutoResize}) do return
	defer im.EndPopup()

	im.TextUnformatted("This prefab has unsaved changes.")
	im.TextDisabled("Save them to the prefab asset before exiting, or discard them?")
	im.Spacing()

	if im.Button("Save", im.Vec2{90, 0}) {
		_prefab_mode_pop_to(_prefab_exit_target_depth, save_first = true)
		im.CloseCurrentPopup()
	}
	im.SameLine()
	if im.Button("Discard", im.Vec2{90, 0}) {
		_prefab_mode_pop_to(_prefab_exit_target_depth, save_first = false)
		im.CloseCurrentPopup()
	}
	im.SameLine()
	if im.Button("Cancel", im.Vec2{90, 0}) || im.IsKeyPressed(.Escape) {
		im.CloseCurrentPopup()
	}
}
