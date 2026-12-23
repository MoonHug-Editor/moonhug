package scene_windows

// In-Context Prefab Mode (Isolated Prefab Stage World):
// Entering a prefab instance via `>` creates a dedicated `World` + `SceneManager`
// + `Undo_Stack` for the prefab editing session, aligned to the entered
// instance's world transform. `uc.game_world` stays pinned to `main_world`, so:
//   - Play Mode (`sim_world`) and Game View ALWAYS run on `main_world`.
//   - Hierarchy, Inspector, Scene picking, Gizmos, and Undo operate on the
//     active `stage_world` with zero per-scene filtering hacks.
//   - Scene View renders in 2 passes (Pass 1: parent context world + optional
//     Unity-style Gray wash; Pass 2: stage world on top with depth occlusion).
//   - Saving (`Cmd+S`, no auto-save) propagates into `main_world` and any outer
//     stages on `_edit_stack` immediately.

import "base:runtime"
import "core:c"
import "core:fmt"
import "core:path/filepath"
import "core:strings"
import im "moonhug:external/odin-imgui"
import "moonhug:editor/icons"
import "moonhug:editor/session"
import "moonhug:editor/widgets"
import engine "moonhug:packages/engine"
import undo "moonhug:packages/engine/editor/undo"

Prefab_Context_Mode :: enum u8 {
	Normal,   // Context world renders normally around the prefab
	Gray,     // Context world + skybox washed in soft white (prefab pops in full color)
	Hidden,   // Context world skipped completely (prefab stays at instance pose)
	Isolated, // Context world skipped completely; prefab edited at authored origin (0, 0, 0)
}

@(private)
_prefab_context_mode: Prefab_Context_Mode = .Normal

@(private = "file")
_prefab_exit_confirm_pending: bool
@(private = "file")
_prefab_exit_target_depth: int

prefab_mode_active :: proc() -> bool {
	return len(_edit_stack) > 0
}

// Tells the Scene window which asset's saved camera to track:
// - In-Context modes (N/G/H): keep tracking the root host scene's GUID so
//   entering, orbiting, and exiting Prefab Mode never jump the camera.
// - Isolated mode (I): track the prefab's own GUID so Isolated mode has its
//   own origin-centered camera and restores the host scene's camera on exit.
prefab_mode_camera_guid :: proc() -> (guid: engine.Asset_GUID, isolated: bool, in_prefab: bool) {
	if len(_edit_stack) == 0 do return {}, false, false
	if _prefab_context_mode == .Isolated {
		top := &_edit_stack[len(_edit_stack) - 1]
		if top.prefab_scene != nil do return top.prefab_scene.asset_guid, true, true
		return {}, true, true
	}
	return _edit_stack[0].guid, false, true
}

// Resolves the host transform of `f` inside `f.parent_world` (re-binding
// `f.parent_scene` via `parent_session_id` if Play->Stop reloaded it, and
// falling back to `host_local_id` if prefab_propagate re-resolved the instance).
@(private = "file")
_frame_host_handle :: proc(f: ^Scene_Edit_Frame) -> engine.Transform_Handle {
	uc := engine.ctx_get()
	if uc == nil || f.parent_world == nil do return {}

	prev_w := uc.world
	prev_sm := uc.active_sm
	uc.world = f.parent_world
	uc.active_sm = f.parent_sm
	defer {
		uc.world = prev_w
		uc.active_sm = prev_sm
	}

	if (f.parent_scene == nil || !engine.sm_scene_is_valid(f.parent_scene)) && f.parent_session_id != 0 {
		if sc := engine.sm_scene_find_by_session_id(f.parent_session_id); sc != nil {
			f.parent_scene = sc
		}
	}
	if f.host_tH != {} && engine.pool_valid(&f.parent_world.transforms, engine.Handle(f.host_tH)) {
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

// Applies the current `_prefab_context_mode` (Normal / Gray / Hidden / Isolated)
// to the renderer's Prefab Stage state and aligns (or restores) the prefab root.
@(private)
_prefab_mode_apply_context :: proc() {
	if len(_edit_stack) == 0 {
		engine.render_set_prefab_stage(false, .None, nil, nil, {})
		return
	}
	top := &_edit_stack[len(_edit_stack) - 1]
	if top.prefab_scene == nil || top.stage_world == nil do return

	if pr := engine.pool_get(&top.stage_world.transforms, top.prefab_scene.root.handle); pr != nil {
		if _prefab_context_mode == .Isolated {
			if top.aligned_in_context {
				delta := pr.position - top.context_pos
				top.prefab_orig_pos += delta
				top.context_pos = pr.position
				pr.position = top.prefab_orig_pos
				pr.rotation = top.prefab_orig_rot
				pr.scale = top.prefab_orig_scale
				top.aligned_in_context = false
			}
		} else if top.has_context_pose && !top.aligned_in_context {
			top.prefab_orig_pos = pr.position
			top.prefab_orig_rot = pr.rotation
			top.prefab_orig_scale = pr.scale
			pr.position = top.context_pos
			pr.rotation = top.context_rot
			pr.scale = top.context_scale
			top.aligned_in_context = true
		}
	}

	if _prefab_context_mode == .Isolated {
		engine.render_set_prefab_stage(true, .Hidden, nil, nil, {})
		return
	}

	hidden_host := _frame_host_handle(top)
	filter: engine.Render_Context_Filter
	switch _prefab_context_mode {
	case .Normal:   filter = .None
	case .Gray:     filter = .Gray
	case .Hidden:   filter = .Hidden
	case .Isolated: filter = .Hidden
	}
	engine.render_set_prefab_stage(true, filter, top.parent_world, top.parent_sm, hidden_host)
}

prefab_mode_set_context :: proc(mode: Prefab_Context_Mode) {
	if _prefab_context_mode == mode do return
	_prefab_context_mode = mode
	_prefab_mode_apply_context()
}

// Propagates a freshly-saved prefab GUID into every outer world on `_edit_stack`
// (including `main_world` at index 0).
@(private = "file")
_prefab_propagate_to_parent_worlds :: proc(guid: engine.Asset_GUID) {
	uc := engine.ctx_get()
	if uc == nil || guid == {} || len(_edit_stack) == 0 do return

	prev_w := uc.world
	prev_sm := uc.active_sm
	defer {
		uc.world = prev_w
		uc.active_sm = prev_sm
	}

	for i := len(_edit_stack) - 1; i >= 0; i -= 1 {
		f := &_edit_stack[i]
		if f.parent_world == nil do continue
		// During Play Mode, don't destroy/recreate live simulating instances
		// in main_world (which would wipe runtime component state); Stop's
		// restore re-resolves from the freshly updated scene_lib bytes.
		if engine.application_is_playing() && f.parent_world == uc.game_world do continue
		uc.world = f.parent_world
		uc.active_sm = f.parent_sm
		engine.prefab_propagate(guid)
	}
}

// Saves `scene` safely: if it is the active prefab aligned in context,
// temporarily restores the prefab root's true local transform before writing
// to disk, then re-applies the in-context alignment and propagates the saved
// prefab into `main_world` (and any outer stages).
prefab_mode_save_scene :: proc(scene: ^engine.Scene) -> bool {
	if scene == nil || len(scene.path) == 0 do return false

	if len(_edit_stack) > 0 {
		top := &_edit_stack[len(_edit_stack) - 1]
		if top.prefab_scene == scene {
			ok: bool
			if top.aligned_in_context {
				w := top.stage_world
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
				ok = engine.scene_save(scene, scene.path)
				if pr = engine.pool_get(&w.transforms, scene.root.handle); pr != nil {
					pr.position = saved_pos
					pr.rotation = saved_rot
					pr.scale = saved_scale
				}
			} else {
				ok = engine.scene_save(scene, scene.path)
			}
			if ok {
				_prefab_propagate_to_parent_worlds(scene.asset_guid)
			}
			// Refresh hidden_host (propagation may have re-resolved it in parent_world).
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
	clamped := clamp(target_depth, 0, len(_edit_stack) - 1)
	any_dirty := false
	for i := clamped; i < len(_edit_stack); i += 1 {
		ps := _edit_stack[i].prefab_scene
		if ps != nil && ps.dirty {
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
			if top.prefab_scene != nil && top.prefab_scene.dirty {
				prefab_mode_save_scene(top.prefab_scene)
			}
		}
		_prefab_mode_pop_one(reselect_host = len(_edit_stack) - 1 == target_depth)
	}
}

// Tear down any open Prefab Stage BEFORE editor_shutdown (order=0) shuts down
// asset_db, scene windows, and selection — matching preview_world_shutdown.
@(phase={key=engine.Phase.EditorShutdown, order=-1, mode=Editor})
_prefab_mode_editor_shutdown :: proc() {
	hierarchy_edit_stack_clear()
}

@(private)
_prefab_mode_pop_one :: proc(reselect_host := true) {
	if len(_edit_stack) == 0 do return
	frame := pop(&_edit_stack)
	defer delete(frame.path)

	uc := engine.ctx_get()
	session.select_clear()

	// Tear down the isolated stage while ctx points at it, nulling uc.undo
	// before freeing stage_undo so nothing during unload can touch freed memory.
	if uc != nil && frame.stage_world != nil {
		uc.world = frame.stage_world
		uc.active_sm = frame.stage_sm
		uc.undo = nil
	}
	if frame.prefab_scene != nil && engine.sm_scene_is_valid(frame.prefab_scene) {
		engine.sm_scene_unload(frame.prefab_scene)
	}
	if frame.stage_world != nil {
		engine.world_destroy_all(frame.stage_world)
		free(frame.stage_world, runtime.default_allocator())
	}
	if frame.stage_sm != nil {
		free(frame.stage_sm, runtime.default_allocator())
	}
	if frame.stage_undo != nil {
		undo.destroy(frame.stage_undo)
		free(frame.stage_undo, runtime.default_allocator())
	}

	// Restore parent world, SceneManager, and Undo_Stack.
	if uc != nil {
		uc.world = frame.parent_world
		uc.active_sm = frame.parent_sm
		uc.undo = frame.parent_undo
		if len(_edit_stack) == 0 {
			uc.main_undo = nil
		}
	}

	_prefab_mode_apply_context()

	if reselect_host {
		if host := _frame_host_handle(&frame); host != {} {
			session.select_only(host)
		}
	}
}

// Draws the single-row In-Context Prefab Mode breadcrumb bar at the top of the
// Scene window (above overlays, matching the overlay bar's chrome and button
// sizing): Back button + clickable breadcrumb trail on the left, Context
// [N][G][H] toggle group on the right.
prefab_mode_draw_scene_bar :: proc(width: f32) {
	if len(_edit_stack) == 0 {
		_prefab_mode_draw_exit_modal()
		return
	}

	top := &_edit_stack[len(_edit_stack) - 1]
	active_scene := top.prefab_scene
	if active_scene == nil || !engine.sm_scene_is_valid(active_scene) {
		hierarchy_edit_stack_clear()
		return
	}

	// Keep hidden_host fresh (Play->Stop or propagation in parent_world may
	// have re-resolved the host handle).
	_prefab_mode_apply_context()

	// Match the docked overlay bar's exact chrome & dimensions (dock.odin).
	PAD :: f32(4)
	BTN_H :: f32(24)
	BAR_H :: BTN_H + PAD * 2

	bg := im.GetStyleColorVec4(.WindowBg)^
	bright := (bg.x + bg.y + bg.z) / 3.0 < 0.5
	accent := im.Vec4{0.49, 0.71, 1.0, 1.0} if bright else im.Vec4{0.10, 0.33, 0.78, 1.0}
	text_pad_y := (BTN_H - im.GetFontSize()) * 0.5

	im.PushStyleColorImVec4(.ChildBg, bg)
	im.PushStyleVarImVec2(.WindowPadding, im.Vec2{PAD, PAD})
	im.PushStyleVarImVec2(.ItemSpacing, im.Vec2{0, 0})
	if im.BeginChild("##PrefabModeBar", im.Vec2{width, BAR_H}, {.AlwaysUseWindowPadding}, {.NoScrollbar, .NoScrollWithMouse}) {
		rmin := im.GetWindowPos()
		rmax := rmin + im.GetWindowSize()
		dl := im.GetWindowDrawList()
		// 2px prefab-blue left accent + 1px bottom seam matching _overlay_draw_bars.
		im.DrawList_AddRectFilled(dl, rmin, im.Vec2{rmin.x + 2, rmax.y}, im.GetColorU32ImVec4(accent))
		im.DrawList_AddLine(dl, im.Vec2{rmin.x, rmax.y - 1}, im.Vec2{rmax.x, rmax.y - 1}, im.GetColorU32(.Border))

		im.PushStyleVarImVec2(.ItemSpacing, im.Vec2{4, 0})
		im.PushStyleVarImVec2(.FramePadding, im.Vec2{6, text_pad_y})

		// Left: Back 1 level button (same 24x24 style as overlay buttons).
		im.SetCursorPosX(im.GetCursorPosX() + 2)
		if im.Button(icons.ICON_MD_CHEVRON_LEFT + "##pm_back", im.Vec2{BTN_H, BTN_H}) {
			prefab_mode_request_exit(len(_edit_stack) - 1)
		}
		widgets.tooltip("Exit Prefab Mode (back one level)")

		// Clickable breadcrumb trail.
		for f, idx in _edit_stack {
			im.SameLine(0, 4)
			seg := filepath.stem(f.path) if len(f.path) > 0 else "Scene"
			im.PushIDInt(c.int(idx))
			_push_transparent_button_bg()
			if im.Button(strings.clone_to_cstring(seg, context.temp_allocator), im.Vec2{0, BTN_H}) {
				prefab_mode_request_exit(idx)
			}
			im.PopStyleColor(3)
			widgets.tooltip(strings.clone_to_cstring(fmt.tprintf("Return to %s", seg), context.temp_allocator))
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

		// Right: Context: [N][G][H][I] toggle group (matching overlay toggle buttons).
		label_cstr: cstring = "Context:"
		label_w := im.CalcTextSize(label_cstr).x
		group_w := label_w + 6 + BTN_H * 4 + 3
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
		ctx_btn("G##ctx_g", .Gray, "Gray: wash surrounding scene in soft white")
		im.SameLine(0, 1)
		ctx_btn("H##ctx_h", .Hidden, "Hidden: hide surrounding scene (keep instance transform)")
		im.SameLine(0, 1)
		ctx_btn("I##ctx_i", .Isolated, "Isolated: edit prefab at authored origin without context")
		im.PopStyleVar(3)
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
