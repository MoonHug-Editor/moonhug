package scene_windows

import "moonhug:editor/session"
import "base:runtime"
import "core:slice"
import "core:strings"
import "core:mem"
import "core:c"
import "core:fmt"
import "core:encoding/json"
import "core:encoding/uuid"
import "core:path/filepath"
import im "moonhug:external/odin-imgui"
import engine "moonhug:packages/engine"
import "moonhug:editor/inspector"
import wnd "moonhug:editor/window"
import clip "moonhug:editor/clipboard"
import undo "moonhug:packages/engine/editor/undo"
import "moonhug:editor/icons"
import "moonhug:editor/widgets"
import "moonhug:editor/script_editor"

@(private)
_inspector_name_buf: [256]byte

@(private)
_inspector_transform_open: bool = true

@(private)
_inspector_comp_open: map[engine.TypeKey]bool

// The Inspector windows' per-frame bookkeeping (session.Scene_Windows), run
// every frame whether or not one is visible. Drops a multi-edit pre-image
// left behind by a drag that never committed (Escape, selection change),
// before any field draws, and any pre-drag rotation values such a drag left.
inspector_frame_begin :: proc() {
	editing := im.IsAnyItemActive()
	// Closes a row edit whose gesture ended without the row noticing (panel
	// closed, selection changed mid-drag) — see field_edit.odin.
	inspector.field_edit_frame_begin(editing)
	if !editing do _rotation_peer_start_clear()
}

// The instance being drawn, by its key: "Inspector", or "Inspector/2" from
// Add Tab. Each instance has its own lock, so its own targets.
@(private = "file")
_inspector_window := "Inspector"

// The Inspector window (@(editor_window)): the components of what its
// instance shows, the selection or what its padlock keeps
// (editor/window_lock.odin).
@(editor_window={id="Inspector", title="Inspector", icon="TUNE", width=360, height=600, lock="instance"})
scene_inspector_window_draw :: proc(w: ^wnd.Window) {
	_inspector_window = w.key
	defer _inspector_window = "Inspector"

	// Through the lock: a pinned inspector keeps drawing what it was pinned
	// to while the selection moves on (editor/window_lock.odin).
	if session.window_lock_missing_note(_inspector_window) do return
	// The rows are packed closer than the theme's (inspector/field_row.odin).
	inspector.compact_rows_push()
	defer inspector.compact_rows_pop()
	tH := session.window_object(_inspector_window)
	if tH == _HANDLE_NONE {
		im.TextDisabled("No object selected")
		return
	}

	// Multi-selection edits the whole set. The header states the count and
	// nothing more, as Unity's does: every field is editable across the
	// selection, and the ones that disagree say so themselves with a dash.
	//
	// It used to add "editing all" to distinguish the multiedit case from a
	// fallback to the active object. That fallback covered prefab instances,
	// which now multi-edit like anything else, so the only case left is a
	// destroyed handle — a transient frame that prunes itself. A qualifier that
	// is always true is noise.
	sel := session.window_objects(_inspector_window)
	multi := multi_selection_editable(sel)
	if n := len(sel); n > 1 {
		im.TextDisabledUnformatted(strings.clone_to_cstring(fmt.tprintf("%d selected", n), context.temp_allocator))
		im.Separator()
	}

	w := engine.ctx_world()
	t := engine.pool_get(&w.transforms, engine.Handle(tH))
	if t == nil || (t.scene != nil && !engine.sm_scene_is_valid(t.scene)) {
		im.TextDisabled("Invalid selection")
		return
	}

	// The object's reference fields may pick the sub-assets of its scene.
	// The defer is at this proc's level: one inside the `if` would run at
	// the end of the `if`, before a component is drawn.
	prev_scope := inspector.sub_asset_scope
	defer inspector.sub_asset_scope = prev_scope
	if t.scene != nil do inspector.sub_asset_scope = {set = true, owner = t.scene.asset_guid}

	is_host := engine.scene_find_nested_scene_for_host(t.scene, tH) != nil
	is_nested := t.nested_owned || is_host
	if is_nested {
		// Immediate host (may itself be nested-owned for chains 2+ levels deep)
		// — this is the NS record that holds overrides about THIS transform's
		// prefab-level content. Picking the outermost native host instead would
		// miss overrides distributed onto inner NS records during resolve.
		host_tH := tH if is_host else engine.transform_immediate_nested_host(tH)
		prev_host := engine.inspector_set_nested_host(host_tH)
		defer engine.inspector_set_nested_host(prev_host)
		prev_lid := engine.inspector_set_nested_local_id(t.local_id)
		defer engine.inspector_set_nested_local_id(prev_lid)

		_draw_nested_banner(host_tH)

		undo.push_transform_owner(tH)
		defer undo.pop_owner()

		// Prefab-instance content multi-edits like anything else. Each peer
		// carries its own instance identity (Multi_Peer.nested_host/lid), so an
		// edit records an override against the instance it belongs to rather
		// than the active object's — which is what previously made this path
		// single-object.
		nested_transform_peers: []inspector.Multi_Peer
		nested_common: []Multi_Component
		if multi {
			nested_transform_peers = multi_transform_peers(tH, sel)
			nested_common = multi_common_components(tH, sel)
		}
		_draw_header(t, tH, nested_transform_peers)
		_draw_transform_section(t, tH, nested_transform_peers)
		_draw_components_section_nested(t, tH, host_tH, nested_common, multi)
		return
	}

	undo.push_transform_owner(tH)
	defer undo.pop_owner()

	// Peers for the rest of the selection, in scope for the whole draw below.
	// Empty when this is a single selection, which makes every multi-edit path a
	// no-op without a second code path to maintain.
	transform_peers: []inspector.Multi_Peer
	common_comps: []Multi_Component
	if multi {
		transform_peers = multi_transform_peers(tH, sel)
		common_comps = multi_common_components(tH, sel)
	}

	_draw_header(t, tH, transform_peers)

	_draw_transform_section(t, tH, transform_peers)
	_draw_components_section(t, tH, common_comps, multi)
	_draw_missing_components(t, tH)
	_draw_add_component_button(t, tH)
}

// The prefab-instance header, Unity's layout: the Prefab Asset this instance
// came from, the Base Prefab when that asset is a Prefab Variant, and the
// Overrides dropdown — one row.
//
// Both refs are READ-ONLY: they describe what the instance IS, so there is
// nothing to pick or clear. Clicking still behaves like a Ref field — single
// click pings the asset in the Project window, double click opens it.
@(private)
_draw_nested_banner :: proc(host_tH: engine.Transform_Handle) {
	w := engine.ctx_world()
	ht := engine.pool_get(&w.transforms, engine.Handle(host_tH))
	if ht == nil do return

	source_guid := engine.Asset_GUID{}
	ns := engine.scene_find_nested_scene_for_host(ht.scene, host_tH)
	if ns != nil {
		source_guid = ns.source_prefab
	}

	if ns != nil && engine.nested_scene_is_missing(ns) {
		im.PushStyleColorImVec4(.Text, im.Vec4{0.92, 0.32, 0.30, 1.0})
		im.TextUnformatted(icons.ICON_MD_WARNING + " Missing Prefab")
		im.PopStyleColor(1)
		if can_replace_prefab_handle(host_tH) {
			im.SameLine()
			if im.SmallButton("Replace Prefab...") {
				hierarchy_replace_prefab_menu()
			}
		}
		guid_str := uuid.to_string(uuid.Identifier(source_guid), context.temp_allocator)
		im.TextDisabled("Asset %s is missing. Overrides are preserved until restored or replaced.",
			strings.clone_to_cstring(guid_str, context.temp_allocator))
		im.Separator()
		return
	}

	// The Base Prefab exists only when the source asset is itself a Variant.
	base_guid := engine.Asset_GUID{}
	if info, ok := engine.asset_db_get_root_info(source_guid); ok && info.is_variant {
		base_guid = info.base_prefab
	}

	// One row: the Overrides button, then the instance's own asset and — for a
	// Prefab Variant — a "<" leading to the Base Prefab it inherits from. The
	// refs carry no label: the chevron reads as "derives from".
	if _draw_overrides_button(host_tH) do im.SameLine()
	_draw_readonly_asset_ref("", source_guid, "scene")
	if base_guid != (engine.Asset_GUID{}) {
		im.SameLine()
		_draw_readonly_asset_ref(icons.ICON_MD_CHEVRON_LEFT, base_guid, "base")
	}
	im.Separator()
}

// One read-only asset reference: click pings it in the Project window, double
// click opens it — the same gestures a Ref field uses.
@(private)
_draw_readonly_asset_ref :: proc(label: string, guid: engine.Asset_GUID, id: cstring = "ref") {
	// Own ID scope: the Base ref draws with an empty label, so without this its
	// imgui id would collide with the Scene ref whenever both show the same path.
	im.PushID(id)
	defer im.PopID()

	display := "(none)"
	if guid != (engine.Asset_GUID{}) {
		if path, ok := engine.asset_db_get_path(uuid.Identifier(guid)); ok {
			display = filepath.base(path)
		} else {
			display = fmt.tprintf("%v", guid)
		}
	}

	clicked, double: bool
	inspector.picker_field_row_readonly(
		strings.clone_to_cstring(label, context.temp_allocator), display, &clicked, &double,
		inline_label = true)

	if guid == (engine.Asset_GUID{}) do return
	if double {
		engine.inspector_request_open_asset(guid)
	} else if clicked {
		engine.inspector_request_ping_asset(guid)
	}
}

// Unity's Overrides dropdown: every override on this instance in one list,
// multi-selectable, with Revert All / Revert Selected and Apply All / Apply
// Selected — each Apply button opens a menu of target prefabs, closest to
// base. Per-field revert and Apply still live on the property context menu —
// this is the aggregate window for seeing what an instance has diverged on
// without hunting field by field.
//
// Shown on the instance ROOT only (Unity puts it on the root GameObject), and
// only for a NATIVE NS: inner NSs never hold records (plugins/engine/docs/PrefabsSpec.md §3.2),
// so a nested-owned row deeper in the chain has nothing of its own to list.
@(private)
// Returns whether it drew anything, so a caller laying out a row with SameLine
// knows if there is an item to attach to — the early exits below draw nothing.
_draw_overrides_button :: proc(host_tH: engine.Transform_Handle) -> bool {
	w := engine.ctx_world()
	ht := engine.pool_get(&w.transforms, engine.Handle(host_tH))
	if ht == nil do return false
	ns := engine.scene_find_nested_scene_for_host(ht.scene, host_tH)
	if ns == nil || ns.expand_parent != {} do return false

	entries := engine.nested_scene_list_overrides(ht.scene, ns)
	if len(entries) == 0 {
		im.TextDisabled("No overrides")
		return true
	}

	// Selection is keyed by list index, so it is dropped whenever the set of
	// rows changes underneath it (a revert, or another edit while open).
	if _overrides_popup_host != host_tH {
		_overrides_popup_host = host_tH
		clear(&_overrides_selected)
	}

	label := fmt.tprintf("Overrides (%d)", len(entries))
	if im.Button(strings.clone_to_cstring(label, context.temp_allocator)) {
		clear(&_overrides_selected)
		im.OpenPopup("##OverridesList")
	}
	// Anchor right-aligned under the button so the wide side-by-side popup
	// never clips off the right edge of the Inspector.
	btn_max := im.GetItemRectMax()
	im.SetNextWindowPos(im.Vec2{btn_max.x, btn_max.y}, .Appearing, im.Vec2{1, 0})

	if im.BeginPopup("##OverridesList") {
		source_path := "(unknown)"
		if path, ok := engine.asset_db_get_path(uuid.Identifier(ns.source_prefab)); ok {
			source_path = path
		}
		im.Text("Review, Revert or Apply Overrides on \"%s\"", strings.clone_to_cstring(ht.name, context.temp_allocator))
		im.TextDisabled("Prefab: %s", strings.clone_to_cstring(source_path, context.temp_allocator))
		im.Separator()

		nodes_for_revert := engine.nested_scene_override_tree(ht.scene, ns, host_tH, entries)
		POPUP_W :: f32(760)
		POPUP_H :: f32(360)
		left_w := POPUP_W * 0.42
		right_w := POPUP_W - left_w - im.GetStyle().ItemSpacing.x

		ADDED_COLOR :: im.Vec4{0.55, 0.85, 0.45, 1.0}

		// LEFT PANE: collapsible tree grouped by GameObject.
		if im.BeginChild("##OverridesRows", im.Vec2{left_w, POPUP_H}, {.Borders}, {}) {
			for node, ni in nodes_for_revert {
				im.PushIDInt(c.int(ni))
				if node.depth > 0 do im.Indent(f32(node.depth) * 12)

				tree_label := strings.clone_to_cstring(
					fmt.tprintf("%s %s##n%d", _overrides_object_icon(ht.scene, node.tH), node.label, ni),
					context.temp_allocator,
				)
				open := im.TreeNodeEx(tree_label, {.DefaultOpen, .SpanAvailWidth})
				if open {
					if len(node.own_rows) > 0 {
						obj_key := -1 - ni
						tf_label := fmt.tprintf("Transform (%d)##tf", len(node.own_rows)) if len(node.own_rows) > 1 else "Transform##tf"
						if im.Selectable(
							strings.clone_to_cstring(tf_label, context.temp_allocator),
							obj_key in _overrides_selected,
							{.NoAutoClosePopups},
						) {
							_overrides_apply_click(obj_key)
						}
					}

					for g in node.groups {
						if len(g.rows) == 0 do continue
						key := g.rows[0]
						row_text: string
						pushed_col := false
						#partial switch g.kind {
						case .Added_Component, .Added_Object:
							im.PushStyleColorImVec4(.Text, ADDED_COLOR)
							pushed_col = true
							row_text = fmt.tprintf("+ %s##g%d", g.label, key)
						case .Removed_Component, .Removed_Object:
							im.PushStyleColorImVec4(.Text, im.GetStyleColorVec4(.TextDisabled)^)
							pushed_col = true
							row_text = fmt.tprintf("- %s##g%d", g.label, key)
						case:
							if len(g.rows) > 1 {
								row_text = fmt.tprintf("%s (%d)##g%d", g.label, len(g.rows), key)
							} else {
								row_text = fmt.tprintf("%s##g%d", g.label, key)
							}
						}
						if im.Selectable(
							strings.clone_to_cstring(row_text, context.temp_allocator),
							key in _overrides_selected,
							{.NoAutoClosePopups},
						) {
							_overrides_apply_click(key)
						}
						if pushed_col do im.PopStyleColor(1)
					}
					im.TreePop()
				}

				if node.depth > 0 do im.Unindent(f32(node.depth) * 12)
				im.PopID()
			}
		}
		im.EndChild()

		im.SameLine()

		// RIGHT PANE: comparison diff table + per-item Revert / Apply.
		single_mutated := false
		keep_sel := false
		if im.BeginChild("##OverridesComparison", im.Vec2{right_w, POPUP_H}, {.Borders}, {}) {
			if len(_overrides_selected) == 0 {
				im.TextDisabled("Select an override on the left to compare it with the Prefab.")
			} else if len(_overrides_selected) > 1 {
				sel_count := len(_overrides_selected_rows(nodes_for_revert))
				im.TextDisabled("%d overrides selected.", sel_count)
				im.TextDisabled("Use Revert Selected or Apply Selected below.")
			} else {
				for key in _overrides_selected {
					single_mutated, keep_sel = _draw_override_detail(ht.scene, ns, host_tH, nodes_for_revert, entries, key)
				}
			}
		}
		im.EndChild()

		im.Separator()
		sel_rows := _overrides_selected_rows(nodes_for_revert)
		n_sel := len(sel_rows)

		if im.Button("Revert All") {
			_overrides_revert(ht.scene, ns, host_tH, entries, nil)
			im.CloseCurrentPopup()
		}
		widgets.tooltip("Discard every override: the instance returns to its Prefab values")
		im.SameLine()

		sel_label := n_sel > 0 \
			? fmt.tprintf("Revert Selected (%d)", n_sel) \
			: "Revert Selected"
		im.BeginDisabled(n_sel == 0)
		if im.Button(strings.clone_to_cstring(sel_label, context.temp_allocator)) {
			_overrides_revert(ht.scene, ns, host_tH, entries, &sel_rows)
			single_mutated = true
		}
		im.EndDisabled()

		im.SameLine()
		if im.Button("Apply All") do im.OpenPopup("##ApplyAllTargets")
		applied_all := false
		if im.BeginPopup("##ApplyAllTargets") {
			applied_all = _overrides_apply_menu(ht.scene, ns, host_tH, entries, nil, "Apply All to '%s'")
			im.EndPopup()
		}

		im.SameLine()
		apply_label := n_sel > 0 \
			? fmt.tprintf("Apply Selected (%d)", n_sel) \
			: "Apply Selected"
		im.BeginDisabled(n_sel == 0)
		if im.Button(strings.clone_to_cstring(apply_label, context.temp_allocator)) {
			im.OpenPopup("##ApplySelTargets")
		}
		im.EndDisabled()
		if im.BeginPopup("##ApplySelTargets") {
			if _overrides_apply_menu(ht.scene, ns, host_tH, entries, &sel_rows, "Apply Selected to '%s'") {
				single_mutated = true
			}
			im.EndPopup()
		}

		if applied_all {
			clear(&_overrides_selected)
			_overrides_anchor_valid = false
			inspector.mark_inspector_changed()
			im.CloseCurrentPopup()
		} else if single_mutated {
			// Keep popup open so the user can review/process remaining overrides.
			if !keep_sel {
				clear(&_overrides_selected)
				_overrides_anchor_valid = false
			}
			inspector.mark_inspector_changed()
		}

		im.EndPopup()
	}
	return true
}

// The Apply target menu: one item per prefab every chosen override can go to,
// closest first, ending at the file that owns the rows. Returns whether an
// apply ran — the caller closes the dropdown, its rows are stale afterward.
// Apply writes prefab files, recorded as one undo step (undo.apply_to_prefab).
@(private)
_overrides_apply_menu :: proc(
	s: ^engine.Scene,
	ns: ^engine.NestedScene,
	host_tH: engine.Transform_Handle,
	entries: []engine.Override_Entry,
	which: ^map[int]bool,
	label_fmt: string,
) -> bool {
	targets := engine.nested_scene_apply_targets_common(s, ns, entries, which)
	if len(targets) == 0 {
		im.TextDisabled("No common apply target")
		return false
	}
	applied := false
	for tgt in targets {
		name := "scene"
		if p, pok := engine.asset_db_get_path(uuid.Identifier(tgt.guid)); pok {
			name = filepath.base(p)
		}
		label := strings.clone_to_cstring(fmt.tprintf(label_fmt, name), context.temp_allocator)
		if im.MenuItem(label) {
			if undo.apply_to_prefab(s, host_tH, tgt.guid, entries, which) {
				applied = true
			}
		}
	}
	return applied
}

// The same glyph the hierarchy row uses (window_hierarchy.odin): stacks for a
// nested-scene host, the variant glyph when its source asset is a variant,
// stat_0 for a plain object — so an object reads the same in both windows.
@(private)
_overrides_object_icon :: proc(s: ^engine.Scene, tH: engine.Transform_Handle) -> cstring {
	if tH == _HANDLE_NONE do return icons.ICON_MD_STAT_0
	ns := engine.scene_find_nested_scene_for_host(s, tH)
	if ns == nil do return icons.ICON_MD_STAT_0
	if engine.nested_scene_is_root_variant(s, ns) do return icons.ICON_MD_STACKS_VARIANT
	if info, ok := engine.asset_db_get_root_info(ns.source_prefab); ok && info.is_variant {
		return icons.ICON_MD_STACKS_VARIANT
	}
	return icons.ICON_MD_STACKS
}

// Click handling: ctrl/cmd toggles, shift ranges from the anchor, plain click
// replaces. `key` is a row index, or -1 - node_index for an object element.
// A shift range only spans keys of the SAME kind — objects and rows interleave
// in the display but not in the key space, so a mixed range would select
// arbitrary unrelated elements.
@(private)
_overrides_apply_click :: proc(key: int) {
	io := im.GetIO()
	ri := key
	if io.KeyCtrl || io.KeySuper {
		if ri in _overrides_selected {
			delete_key(&_overrides_selected, ri)
		} else {
			_overrides_selected[ri] = true
		}
	} else if io.KeyShift && _overrides_anchor_valid &&
	          (_overrides_anchor < 0) == (ri < 0) {
		clear(&_overrides_selected)
		lo := min(_overrides_anchor, ri)
		hi := max(_overrides_anchor, ri)
		for k in lo ..= hi do _overrides_selected[k] = true
	} else {
		clear(&_overrides_selected)
		_overrides_selected[ri] = true
		_overrides_anchor = ri
		_overrides_anchor_valid = true
	}
}

// Reverts `which` (nil = all). Iterates in REVERSE so each removal cannot
// shift the index of a row not yet processed — the entries are positional
// snapshots of the record arrays.
@(private)
_overrides_revert :: proc(
	s: ^engine.Scene,
	ns: ^engine.NestedScene,
	host_tH: engine.Transform_Handle,
	entries: []engine.Override_Entry,
	which: ^map[int]bool,
	keep_selection := false,
) {
	// One undo step for the whole action, however many rows it touched — the
	// group is opened first so each row's record lands inside it.
	u := undo.get()
	undo.begin_group_command(u)

	reverted := false
	structural_reverted := false
	for i := len(entries) - 1; i >= 0; i -= 1 {
		if which != nil && !(i in which^) do continue
		e := entries[i]

		if e.kind == .Modified_Property {
			// Exactly the property menu's Revert (window_inspector.odin): wrap the
			// live field in a Value_Command so undo AND redo restore the value,
			// then fold the record removal into that same step. Rebuilding this
			// by hand is what left redo broken — the record round-tripped but
			// the value did not.
			fp, ftid, owner, found := engine.nested_scene_find_revert_target(s, ns, e.target, e.property_path)
			snap := undo.override_removal_snapshot(ns, e.target, e.property_path)
			// The Value_Command is keyed by the object that CONTAINS the field,
			// which is the row's target, not the inspected object.
			if found do undo.push_pooled_owner(owner)
			scope := undo.edit_inspector_field_begin(fp, ftid, "Revert Override") if found else undo.Edit_Scope{}
			engine.nested_scene_revert_override(s, ns, e.target, e.property_path, fp)
			if found {
				undo.edit_end(&scope)
				undo.pop_owner()
			}
			undo.record_override_removed(s, host_tH, e.target.local_id, e.property_path, snap)
			reverted = true
			continue
		}

		// Structural kinds have no live field to snapshot — the record IS the
		// edit, and we re-resolve the instance below so the live scene updates
		// immediately (restoring removed components/objects or dropping added ones).
		snap := engine.nested_override_snapshot(ns, e)
		if engine.nested_override_entry_revert(s, ns, e) {
			reverted = true
			structural_reverted = true
			undo.record_dropdown_revert(s, host_tH, e.kind, e.target, e.property_path, nil, snap)
		} else {
			engine.nested_override_snapshot_destroy(&snap)
		}
	}

	if reverted {
		undo.end_group_command(u, "Revert Override")
	} else {
		undo.abort_group_command(u)
	}

	if reverted {
		if !keep_selection {
			clear(&_overrides_selected)
			_overrides_anchor_valid = false
		}
		if structural_reverted {
			_reresolve_nested_preserving_selection(s, host_tH)
		}
		inspector.mark_inspector_changed()
	}
}

// Re-resolves a nested scene host after a structural override revert while
// keeping the editor's current selection (re-mapping child transforms by
// deterministic local_id across the pool reallocation).
@(private)
_reresolve_nested_preserving_selection :: proc(s: ^engine.Scene, host_tH: engine.Transform_Handle) {
	if s == nil || host_tH == {} do return
	w := engine.ctx_world()

	Saved_Sel :: struct {
		scene: ^engine.Scene,
		lid:   engine.Local_ID,
		tH:    engine.Transform_Handle,
	}
	sel := session.selection()
	saved := make([dynamic]Saved_Sel, 0, len(sel), context.temp_allocator)
	for h in sel {
		if t := engine.pool_get(&w.transforms, engine.Handle(h)); t != nil {
			append(&saved, Saved_Sel{scene = t.scene, lid = t.local_id, tH = h})
		}
	}

	engine.nested_scene_resolve(host_tH)

	if len(saved) == 0 do return
	session.select_clear()
	for item in saved {
		// Still valid as-is (e.g. host_tH itself or an object outside the instance).
		if engine.pool_valid(&w.transforms, engine.Handle(item.tH)) {
			session.select_add(item.tH)
			continue
		}
		if item.scene != nil && item.lid != 0 {
			if h, ok := engine.bimap_get(&item.scene.local_ids, item.lid); ok && h.type_key == .Transform {
				session.select_add(engine.Transform_Handle(h))
			}
		}
	}
}

@(private)
_overrides_selected: map[int]bool
@(private)
_overrides_anchor: int
@(private)
_overrides_anchor_valid: bool
@(private)
_overrides_popup_host: engine.Transform_Handle

@(private)
// The object's own rows above its components: the active toggle and the name
// on one line, then the render layers, as the GameObject header has them.
// `peers` are the rest of the selection's transforms, so the layers row edits
// the whole selection.
_draw_header :: proc(t: ^engine.Transform, tH: engine.Transform_Handle, peers: []inspector.Multi_Peer) {
	active := t.is_active
	if im.Checkbox("##active", &active) {
		e := undo.edit_begin(tH, &t.is_active, typeid_of(bool), "Toggle Active")
		t.is_active = active
		undo.edit_end(&e)
	}

	im.SameLine()

	name_bytes := transmute([]u8)t.name
	mem.zero(&_inspector_name_buf, len(_inspector_name_buf))
	copy_len := min(len(name_bytes), len(_inspector_name_buf) - 1)
	mem.copy(&_inspector_name_buf[0], raw_data(name_bytes), copy_len)

	im.SetNextItemWidth(-1)
	buf_cstr := cstring(raw_data(_inspector_name_buf[:]))
	if im.InputText("##name", buf_cstr, c.size_t(len(_inspector_name_buf)), {.EnterReturnsTrue}) {
		new_name := string(buf_cstr)
		if len(new_name) > 0 {
			e := undo.edit_begin(tH, &t.name, typeid_of(string), "Rename")
			delete(t.name)
			t.name = strings.clone(new_name)
			undo.edit_end(&e)
		}
	}

	prev_peers := inspector.multi_set_peers(peers)
	defer inspector.multi_set_peers(prev_peers)
	_draw_transform_layer_row(tH, t)
}

@(private)
_inspector_euler_cache: [3]f32

// WHICH object the euler cache describes. Without it the cache is keyed only by
// "the quaternion changed", so it survives a selection change: after editing one
// object the next selected object shows the previous one's angles until their
// quaternions happen to differ. Two objects at the same orientation show each
// other's numbers indefinitely.
@(private)
_inspector_euler_owner: engine.Transform_Handle

@(private)
_inspector_euler_quat_src: [4]f32

// A component's header is a bar across the whole row, as Transform's is. On
// it, packed close: a small fold arrow, the component's glyph, its enable
// checkbox, its name. The bar is drawn here and not by CollapsingHeader,
// whose arrow is a full text line wide with padding on both sides. So the
// procs below go in this order: the position (before the bar), the bar, the
// glyph at the position, the checkbox, then the name.

// The gap between the bar's glyph and its checkbox.
@(private = "file")
_HEADER_GAP :: f32(4)
// The gap between the bar's arrow and its glyph.
@(private = "file")
_HEADER_ARROW_GAP :: f32(8)
// From the bar's left edge to the arrow: where the rows under the bar start
// (inspector.GUTTER_INDENT), so their labels line up under the arrow.
@(private = "file")
_HEADER_EDGE_GAP :: inspector.GUTTER_INDENT
// From the checkbox to the name.
@(private = "file")
_HEADER_NAME_GAP :: f32(8)
// How strong the fold arrow is drawn: it is there to be found, not noticed.
@(private = "file")
_HEADER_ARROW_ALPHA :: f32(0.5)

// Half the fold arrow's width.
@(private = "file")
_header_arrow_half :: proc() -> f32 {
	return im.GetFontSize() * 0.28
}

// Where the glyph goes on the header bar about to be drawn: after the bar's
// arrow.
@(private = "file")
_comp_header_box_pos :: proc() -> im.Vec2 {
	pos := im.GetCursorScreenPos()
	return {pos.x + _HEADER_EDGE_GAP + _header_arrow_half() * 2 + _HEADER_ARROW_GAP, pos.y}
}

// The bar: a row-wide button in the header colors with a small fold arrow at
// its left. A click folds or unfolds it. Items drawn after it sit on it.
// Returns whether it is open now.
@(private = "file")
_header_bar :: proc(id: cstring, open: bool) -> bool {
	open := open
	pos := im.GetCursorScreenPos()
	size := im.Vec2{max(im.GetContentRegionAvail().x, 1), im.GetFrameHeight()}
	im.SetNextItemAllowOverlap()
	if im.InvisibleButton(id, size) do open = !open
	col := im.Col.Header
	if im.IsItemActive() {
		col = .HeaderActive
	} else if im.IsItemHovered() {
		col = .HeaderHovered
	}
	dl := im.GetWindowDrawList()
	im.DrawList_AddRectFilled(dl, pos, pos + size, im.GetColorU32(col), im.GetStyle().FrameRounding)
	h := _header_arrow_half()
	c := im.Vec2{pos.x + _HEADER_EDGE_GAP + h, pos.y + size.y * 0.5}
	ink := im.GetColorU32(.Text, _HEADER_ARROW_ALPHA)
	if open {
		im.DrawList_AddTriangleFilled(dl, {c.x - h, c.y - h * 0.6}, {c.x + h, c.y - h * 0.6}, {c.x, c.y + h * 0.8}, ink)
	} else {
		im.DrawList_AddTriangleFilled(dl, {c.x - h * 0.6, c.y - h}, {c.x + h * 0.8, c.y}, {c.x - h * 0.6, c.y + h}, ink)
	}
	return open
}

// The bar's label: no text, the type's name as its id.
@(private = "file")
_comp_header_id :: proc(type_name: string) -> cstring {
	return fmt.ctprintf("##%s", type_name)
}

// The size a header's glyph is drawn at. A Material glyph fills less of its
// box than a letter does, so at the text's size it reads as smaller than the
// name beside it.
@(private = "file")
_HEADER_ICON_SIZE :: f32(18)

// The glyph on the bar at `pos`, the place _comp_header_box_pos gave, centered
// in a square of _HEADER_ICON_SIZE. The next item goes after it on the bar.
@(private = "file")
_header_icon :: proc(pos: im.Vec2, icon: cstring) {
	// Drawn, not laid out as text: a text item at this size is taller than
	// the bar and would push the rows under it down.
	size := im.Font_CalcTextSizeA(widgets.icon_font_lg, _HEADER_ICON_SIZE, max(f32), 0, icon)
	at := im.Vec2{pos.x + (_HEADER_ICON_SIZE - size.x) * 0.5, pos.y + (im.GetFrameHeight() - size.y) * 0.5}
	im.DrawList_AddTextImFontPtr(im.GetWindowDrawList(), widgets.icon_font_lg, _HEADER_ICON_SIZE, at, im.GetColorU32(.Text), icon)
	im.SetCursorScreenPos(pos)
	im.Dummy({_HEADER_ICON_SIZE, im.GetFrameHeight()})
	im.SameLine(0, _HEADER_GAP)
}

// The name on the bar whose top is `bar_y`, after the item drawn last on it.
@(private = "file")
_header_name :: proc(name: cstring, bar_y: f32) {
	im.SameLine(0, _HEADER_NAME_GAP)
	// The checkbox before it sits lower than the bar's top: back to the top.
	im.SetCursorScreenPos({im.GetCursorScreenPos().x, bar_y})
	im.AlignTextToFramePadding()
	// The editor's medium weight, against the rows' light one.
	im.PushFontFloat(widgets.font_headers, 0)
	im.TextUnformatted(name)
	im.PopFont()
}

// The padding of a header's enable checkbox. A checkbox is as tall as a
// frame, which fills the bar's whole height: this one is smaller, a little
// taller than the text, and centered on the bar.
@(private = "file")
_HEADER_CHECK_PAD :: im.Vec2{1, 1}

@(private = "file")
_header_check_size :: proc() -> f32 {
	return im.GetFontSize() + _HEADER_CHECK_PAD.y * 2
}

// The enable checkbox on a header bar, after the glyph.
@(private = "file")
_header_checkbox :: proc(id: cstring, v: ^bool) -> bool {
	im.SetCursorPosY(im.GetCursorPosY() + (im.GetFrameHeight() - _header_check_size()) * 0.5)
	im.PushStyleVarImVec2(.FramePadding, _HEADER_CHECK_PAD)
	defer im.PopStyleVar()
	return im.Checkbox(id, v)
}

@(private)
_draw_transform_section :: proc(t: ^engine.Transform, tH: engine.Transform_Handle, peers: []inspector.Multi_Peer) {
	// UI nodes show one transform block: the RectTransform inspector draws
	// position, rotation and scale (rect_transform_drawer.odin).
	if rect_transform_covers_selection(tH, session.window_objects(_inspector_window) if len(peers) > 0 else nil) do return
	// The same bar a component has. A transform has no enable checkbox: its
	// place after the glyph stays empty, so the name starts where a
	// component's does.
	box_pos := _comp_header_box_pos()
	transform_open := _header_bar(_comp_header_id("Transform"), _inspector_transform_open)
	_header_icon(box_pos, icons.ICON_MD_DRAG_PAN)
	im.Dummy({_header_check_size(), im.GetFrameHeight()})
	_header_name("Transform", box_pos.y)
	if transform_open {
		_inspector_transform_open = true
		// The rows' marks (override, driven, key) go in the gutter.
		gutter := inspector.gutter_begin()
		defer inspector.gutter_end(gutter)
		drawer := inspector.resolve_property_drawer(typeid_of(^[3]f32))

		// The peers are other TRANSFORMS, so field offsets are measured from the
		// transform base for the whole section.
		prev_peers := inspector.multi_set_peers(peers)
		defer inspector.multi_set_peers(prev_peers)

		if _, rt := engine.transform_get_comp(tH, engine.RectTransform); rt != nil && engine.canvas_of(tH) != tH && engine.canvas_of(tH) != {} {
			_draw_ui_position_row(tH)
		} else {
			_wrap_transform_field_override(tH, t, &t.position, "position", typeid_of([3]f32), drawer, typeid_of(^[3]f32), "Position")
		}
		_wrap_transform_rotation_override(tH, t, drawer)
		_draw_scale_link_toggle()
		_scale_link_inner = drawer
		_wrap_transform_field_override(tH, t, &t.scale, "scale", typeid_of([3]f32), _scale_link_drawer, typeid_of(^[3]f32), "Scale")
	} else {
		_inspector_transform_open = false
	}
}

// --- Scale link ------------------------------------------------------------------------

Transform_Inspector_Prefs :: struct {
	// The Scale row's link: a change to one axis scales the other two by the
	// same ratio, so the object keeps its proportions.
	scale_linked: bool,
}

@(user_settings={name="Transform Inspector"})
transform_inspector_prefs: Transform_Inspector_Prefs

// The [3]f32 drawer the Scale row wraps.
@(private = "file") _scale_link_inner: proc(ptr: rawptr, tid: typeid, label: cstring)

// What a linked scale is after one axis changed from `before` to its value
// in `after`: the other two axes times the same ratio. An axis that was 0
// has no ratio, so the others take the new value. Two or three axes changed
// at once (a paste, a reset) is left as it is.
scale_linked :: proc(before, after: [3]f32) -> [3]f32 {
	changed := -1
	for i in 0 ..< 3 {
		if after[i] == before[i] do continue
		if changed >= 0 do return after
		changed = i
	}
	if changed < 0 do return after
	out := after
	for i in 0 ..< 3 {
		if i == changed do continue
		out[i] = before[i] * (after[changed] / before[changed]) if before[changed] != 0 else after[changed]
	}
	return out
}

// The Scale row's drawer: the plain one, then the link. The row's undo
// session and the prefab override see one change of the whole field.
@(private = "file")
_scale_link_drawer :: proc(ptr: rawptr, tid: typeid, label: cstring) {
	scale := cast(^[3]f32)ptr
	before := scale^
	_scale_link_inner(ptr, tid, label)
	if transform_inspector_prefs.scale_linked do scale^ = scale_linked(before, scale^)
}

// The link button, at the right end of the Scale row's label. Drawn before
// the row, so it takes its own click.
@(private = "file")
_draw_scale_link_toggle :: proc() {
	size := im.GetFrameHeight()
	row := im.GetCursorPos()
	// The label column is measured from the panel's edge, whatever the row's indent.
	// Its right edge at the label column's end, so the gap to the value boxes
	// is the one every row has between its label column and its value.
	im.SetCursorPosX(im.GetCursorStartPos().x + inspector.field_label_width() - size)
	on := transform_inspector_prefs.scale_linked // the click below flips the flag: the pop must match the push
	// No button face while it is off. The glyph is centered by the shared
	// icon button: as a button's label it sits off-center.
	if !on do im.PushStyleColorImVec4(.Button, {0, 0, 0, 0})
	if widgets.icon_button(icons.ICON_MD_LINK, "##scale_link", "Linked: changing one axis scales the other two by the same ratio", active = on, size = size) {
		transform_inspector_prefs.scale_linked = !on
	}
	if !on do im.PopStyleColor()
	im.SetCursorPos(row)
}

@(private)
_nested_scene_for_host :: proc(host_tH: engine.Transform_Handle) -> ^engine.NestedScene {
	w := engine.ctx_world()
	ht := engine.pool_get(&w.transforms, engine.Handle(host_tH))
	if ht == nil do return nil
	return engine.scene_find_nested_scene_for_host(ht.scene, host_tH)
}

@(private)
_override_color := inspector.OVERRIDE_TEXT_COLOR

// An overridden row's tint, and its bar in the inspector gutter
// (inspector.override_style_push).
@(private)
_push_override_style :: proc(is_overridden: bool) -> bool {
	if is_overridden do inspector.override_style_push()
	return is_overridden
}

@(private)
_pop_override_style :: proc(pushed: bool) {
	inspector.override_style_pop(pushed)
}

@(private)
_resolve_override_target_id :: proc(tH: engine.Transform_Handle, t: ^engine.Transform, host_tH: engine.Transform_Handle) -> engine.Local_ID {
	// When the inspected transform IS the NS host, the override targets the
	// prefab's source root id (in the inner prefab's namespace). For descendants,
	// the live local_id IS the inner-prefab local_id and matches override targets
	// directly. Discriminating by tH==host_tH (rather than t.nested_owned) is
	// what lets this work for chains 2+ levels deep where the host transform is
	// itself nested-owned (it lives inside an outer prefab's expansion).
	if tH == host_tH {
		ns := _nested_scene_for_host(host_tH)
		if ns != nil && ns.source_root_id != 0 do return ns.source_root_id
	}
	return t.local_id
}

// A UI node's Position row: the value derives from the RectTransform
// (engine.transform_local_position) and an edit converts back into
// anchored_position, so the row moves the rect like Unity's. One drag or
// typed value is one undo step on that field. Multi-edit peers are not
// propagated here.
@(private = "file") _ui_pos_edit: undo.Edit_Session

@(private)
_draw_ui_position_row :: proc(tH: engine.Transform_Handle) {
	pos := engine.transform_local_position(tH)
	if inspector.drag_float3(inspector.field_row("Position"), &pos, 0.1) {
		if !_ui_pos_edit.active {
			if owned, rt := engine.transform_get_comp(tH, engine.RectTransform); rt != nil {
				targets := [?]undo.Edit_Target{undo.edit_target_pooled(owned.handle, &rt.anchored_position, typeid_of([3]f32))}
				_ui_pos_edit = undo.edit_session_begin(targets[:], "Position")
			}
		}
		engine.transform_set_local_position(tH, pos)
		inspector.mark_inspector_changed()
	}
	if _ui_pos_edit.active && !im.IsAnyItemActive() {
		undo.edit_session_end(&_ui_pos_edit)
	}
}

@(private)
_wrap_transform_field_override :: proc(tH: engine.Transform_Handle, t: ^engine.Transform, field_ptr: rawptr, prop_path: string, field_tid: typeid, drawer: proc(ptr: rawptr, tid: typeid, label: cstring), drawer_tid: typeid, label: cstring) {
	host_tH := engine.inspector_get_nested_host()
	is_in_nested_ctx := host_tH != {} && (t.nested_owned || engine.scene_find_nested_scene_for_host(t.scene, tH) != nil)

	target_id: engine.Local_ID
	is_overridden := false
	if is_in_nested_ctx {
		target_id = _resolve_override_target_id(tH, t, host_tH)
		if !engine.nested_scene_is_host_default_field(t.scene, host_tH, tH, prop_path) {
			is_overridden = engine.nested_scene_has_root_override(t.scene, host_tH, target_id, prop_path)
		}
	}

	// Multi-edit, for the same reason override recording lives here: transform
	// fields bypass the generic field loop, so the probe/propagate pair the loop
	// does has to be repeated on this path.
	multi_offset := uintptr(field_ptr) - uintptr(t)
	inspector.multi_probe_field(field_ptr, field_tid, multi_offset)

	// A driven field (inspector/driven.odin), the same cases field_edit_row
	// handles: the widget draws on a buffer, never on the live field, and no
	// session or override record runs. Read-only drops an edit, editable hands
	// it to inspector.driven_commit when the gesture ends. The context menu
	// offers "Add Key" alone, which keys the driven value.
	dv := inspector.driven_query(engine.Handle(tH), multi_offset, field_tid)
	if dv.state != .None {
		inspector.multi_clear_mixed()
		prev_changed := inspector.consume_inspector_changed()
		defer if prev_changed do inspector.mark_inspector_changed()
		buf := rawptr(&dv.value)
		if dv.state == .Editable do buf = inspector.driven_edit_buffer(field_ptr, &dv.value)
		// An overridden field stays marked while it is driven: the gutter bar,
		// and the override color in the lanes the clip leaves to the object.
		pushed := _push_override_style(is_overridden)
		inspector.driven_draw_begin(dv.state, dv.own)
		drawer(buf, drawer_tid, label)
		inspector.driven_draw_end(dv.state, dv.keyed)
		_pop_override_style(pushed)
		inspector.driven_context_menu(field_ptr, &dv)
		inspector.consume_inspector_changed()
		if dv.state == .Editable {
			inspector.driven_edit_finish(field_ptr, buf, &dv)
			return
		}
		// A lane the clip does not drive is the object's own value: its edit is
		// an ordinary one, and in a prefab instance it records an override.
		active, finished := inspector.driven_gesture_state()
		ended := inspector.driven_own_lanes_edit(field_ptr, buf, &dv, multi_offset, prop_path, active, finished)
		if is_in_nested_ctx && ended {
			prev_nested_lid := engine.inspector_get_nested_local_id()
			engine.inspector_set_nested_local_id(target_id)
			inspector.record_nested_override(field_ptr, field_tid, prop_path, true)
			engine.inspector_set_nested_local_id(prev_nested_lid)
		}
		return
	}

	// The row's top-left corner, for the mark of a field with a row in the
	// shown clip (inspector/driven.odin).
	row_min := im.GetCursorScreenPos()
	pushed := _push_override_style(is_overridden)
	committed := _wrap_transform_field(tH, field_ptr, 0, field_tid, drawer, drawer_tid, label)
	_pop_override_style(pushed)
	inspector.driven_mark(engine.Handle(tH), multi_offset, field_tid, row_min)

	inspector.multi_clear_mixed()

	// The gesture, stated rather than inferred (docs/core/Undo.md). The
	// session covers the active object and every peer, so one drag is one undo
	// step and peers track the drag live without any preview/rewind dance.
	if inspector.field_edit_row_started() {
		inspector.field_edit_begin(field_ptr, field_tid, multi_offset, prop_path)
	}
	editing := inspector.field_edit_in_flight(field_ptr)
	if editing {
		inspector.field_edit_apply_to_peers(field_ptr, field_tid, multi_offset)
	}
	// A released drag, or a typed value landing on blur (`committed`). Both end
	// the gesture, and both are the moment an override is recorded. The row
	// flags are latched and CONSUMED, so the answer is read exactly once here.
	committed |= inspector.field_edit_row_finished()
	if editing && committed {
		inspector.field_edit_apply_to_peers(field_ptr, field_tid, multi_offset)
		inspector.field_edit_end()
	}

	prev_nested_lid := engine.inspector_get_nested_local_id()
	if is_in_nested_ctx {
		engine.inspector_set_nested_local_id(target_id)
		// Transform fields go through _wrap_transform_field, not the generic
		// field loop, so they pass that wrapper's own commit signal.
		inspector.record_nested_override(field_ptr, field_tid, prop_path, committed)
	}
	inspector.draw_field_context_menu(field_ptr, field_tid, prop_path)
	if is_in_nested_ctx {
		engine.inspector_set_nested_local_id(prev_nested_lid)
	}
}

// The object's render layers, drawn with the render domain's layer picker. The
// row runs through field_edit_row, so a change is one undo step across the
// selection, and in a prefab instance it records an override.
@(private)
_draw_transform_layer_row :: proc(tH: engine.Transform_Handle, t: ^engine.Transform) {
	host_tH := engine.inspector_get_nested_host()
	is_in_nested_ctx := host_tH != {} && (t.nested_owned || engine.scene_find_nested_scene_for_host(t.scene, tH) != nil)
	target_id: engine.Local_ID
	is_overridden := false
	if is_in_nested_ctx {
		target_id = _resolve_override_target_id(tH, t, host_tH)
		is_overridden = engine.nested_scene_has_root_override(t.scene, host_tH, target_id, "render_layer")
	}

	field_ptr := rawptr(&t.render_layer)
	multi_offset := uintptr(field_ptr) - uintptr(t)
	inspector.multi_probe_field(field_ptr, typeid_of(u32), multi_offset)

	pushed := _push_override_style(is_overridden)
	prev_path := inspector.field_edit_set_path("render_layer")
	finished := inspector.field_edit_row(field_ptr, typeid_of(u32), multi_offset, "render_layer", _render_layer_drawer, "Render Layers")
	inspector.field_edit_set_path(prev_path)
	_pop_override_style(pushed)

	prev_nested_lid := engine.inspector_get_nested_local_id()
	if is_in_nested_ctx {
		engine.inspector_set_nested_local_id(target_id)
		inspector.record_nested_override(field_ptr, typeid_of(u32), "render_layer", finished)
	}
	inspector.draw_field_context_menu(field_ptr, typeid_of(u32), "render_layer")
	if is_in_nested_ctx {
		engine.inspector_set_nested_local_id(prev_nested_lid)
	}
	// The row changed the layers: once its list closes, the children may take
	// them too (layer_children.odin). The list stays open over several
	// changes, so the question comes once, after the last.
	if _layer_row_changed {
		_layer_row_changed = false
		_layer_ask_for = tH
	}
	if _layer_ask_for != {} && _layer_ask_for != tH do _layer_ask_for = {}
	if _layer_ask_for == tH && !im.IsPopupOpen("", im.PopupFlags_AnyPopup) {
		_layer_ask_for = {}
		sel := session.window_objects(_inspector_window)
		render_layers_ask_children(sel if len(sel) > 1 else {tH})
	}
}

// The Render Layers row changed its value this frame, and the object whose
// children the question is about once the row's list closes.
@(private = "file")
_layer_row_changed: bool
@(private = "file")
_layer_ask_for: engine.Transform_Handle

@(private)
_render_layer_drawer :: proc(ptr: rawptr, tid: typeid, label: cstring) {
	if inspector.layer_mask_field(label, cast(^u32)ptr, "render") do _layer_row_changed = true
}

@(private)
_wrap_transform_rotation_override :: proc(tH: engine.Transform_Handle, t: ^engine.Transform, drawer: proc(ptr: rawptr, tid: typeid, label: cstring)) {
	host_tH := engine.inspector_get_nested_host()
	is_in_nested_ctx := host_tH != {} && (t.nested_owned || engine.scene_find_nested_scene_for_host(t.scene, tH) != nil)

	target_id: engine.Local_ID
	is_overridden := false
	if is_in_nested_ctx {
		target_id = _resolve_override_target_id(tH, t, host_tH)
		if !engine.nested_scene_is_host_default_field(t.scene, host_tH, tH, "rotation") {
			is_overridden = engine.nested_scene_has_root_override(t.scene, host_tH, target_id, "rotation")
		}
	}

	multi_offset := uintptr(uintptr(rawptr(&t.rotation)) - uintptr(t))

	// A driven rotation (inspector/driven.odin) shows and edits euler angles:
	// the provider reads the rotation field as [3]f32 euler degrees, so an
	// Euler row's angles reach the row as typed, without a quaternion between.
	dv := inspector.driven_query(engine.Handle(tH), multi_offset, typeid_of([3]f32))
	if dv.state != .None {
		// An overridden rotation stays marked while it is driven, as the other
		// transform rows do.
		pushed := _push_override_style(is_overridden)
		ended := _wrap_transform_rotation_driven(&t.rotation, drawer, &dv, multi_offset)
		_pop_override_style(pushed)
		if is_in_nested_ctx && ended {
			prev_nested_lid := engine.inspector_get_nested_local_id()
			engine.inspector_set_nested_local_id(target_id)
			inspector.record_nested_override(&t.rotation, typeid_of([4]f32), "rotation", true)
			engine.inspector_set_nested_local_id(prev_nested_lid)
		}
		return
	}

	// Mixed state is computed in EULER space, not from the stored quaternion.
	//
	// The row is three euler boxes but the field is a quaternion, and the two do
	// not correspond: peers that agree on the axis being edited still hold
	// different quaternions, because they keep their own values on the other
	// axes. Probing the quaternion marks all three boxes mixed the moment any
	// axis is edited — the whole row shows dashes even for the axis just set.
	_rotation_probe_mixed(t)

	// Euler angles as they stand before this frame's edit. Which AXIS the user
	// moved is only visible here: the quaternion is rebuilt from all three every
	// frame, so by the time it exists the per-axis information is gone and any
	// diff of it reports "everything changed".
	//
	// Through the SHARED sync, not a second copy of its rules. An open-coded
	// re-derive here ignored the spelling preservation and handed the diff
	// (0, -100, 0) as (180, -80, 180) — so X and Z counted as moved and the
	// peers were rotated on axes the user never touched.
	euler_before := _rotation_cache_sync(tH, t)

	mgroup := inspector.multi_edit_group_begin("rotation")

	pushed := _push_override_style(is_overridden)
	committed := _wrap_transform_rotation(tH, t, drawer)
	_pop_override_style(pushed)
	// The row is the last item (a group): the mark of a field with a row in
	// the shown clip (inspector/driven.odin).
	inspector.driven_mark(engine.Handle(tH), multi_offset, typeid_of([4]f32), im.GetItemRectMin())

	inspector.multi_clear_mixed()
	euler_after := _inspector_euler_cache

	// Which axes moved, accumulated over the WHOLE drag rather than this frame.
	//
	// Per-frame is wrong at exactly the moment it matters: the commit fires on
	// the release frame, when the pointer is no longer moving, so this frame's
	// before and after are equal and nothing looks moved. The commit then writes
	// only its rewind and the peers snap back to their pre-drag orientation —
	// which is the "reverts after drag" symptom.
	any_moved := false
	for i in 0 ..< 3 {
		if euler_before[i] != euler_after[i] {
			_rotation_moved_axes[i] = true
			any_moved = true
		}
	}
	if committed || any_moved {
		_rotation_apply_to_peers(t, multi_offset, euler_before, euler_after, _rotation_moved_axes, committed)
	}
	if committed do _rotation_moved_axes = {}
	inspector.multi_edit_group_end(&mgroup)

	prev_nested_lid := engine.inspector_get_nested_local_id()
	if is_in_nested_ctx {
		engine.inspector_set_nested_local_id(target_id)
		// The euler widget writes t.rotation, so the override records the
		// quaternion — the same field the diff and revert use.
		inspector.record_nested_override(&t.rotation, typeid_of([4]f32), "rotation", committed)
	}
	inspector.draw_field_context_menu(&t.rotation, typeid_of([4]f32), "rotation")
	if is_in_nested_ctx {
		engine.inspector_set_nested_local_id(prev_nested_lid)
	}
}

// A driven Rotation row: three euler fields, the driven euler angles.
// Read-only drops an edit of a driven angle. Editable keeps the euler buffer
// across the frames of one gesture (a drag continues from where it is), and
// when the gesture ends hands inspector.driven_commit the angles. Multi-edit
// peers are not written: the row edits the value the active object is driven
// to, which the peers do not share. The context menu offers "Add Key" alone,
// which keys the driven angles.
//
// An angle the clip does not drive (dv.own, an Euler row with disabled
// lanes) is the object's own: on a read-only row its edit replaces that angle
// of the object's rotation, as one undoable edit of the rotation field.
// Returns whether such an edit ended this frame.
@(private)
_wrap_transform_rotation_driven :: proc(rot: ^[4]f32, drawer: proc(ptr: rawptr, tid: typeid, label: cstring), dv: ^inspector.Driven_Value, offset: uintptr) -> (ended: bool) {
	inspector.multi_clear_mixed()
	prev_changed := inspector.consume_inspector_changed()
	defer if prev_changed do inspector.mark_inspector_changed()

	seed := (cast(^[3]f32)&dv.value)^
	start := seed
	buf := &seed
	if dv.state == .Editable do buf = cast(^[3]f32)inspector.driven_edit_buffer(rot, &seed)
	inspector.driven_draw_begin(dv.state, dv.own)
	drawer(buf, typeid_of(^[3]f32), "Rotation")
	inspector.driven_draw_end(dv.state, dv.keyed)
	inspector.driven_context_menu(rot, dv)
	inspector.consume_inspector_changed()

	active, finished := inspector.driven_gesture_state()
	if dv.state != .Editable do return _rotation_own_angles_edit(rot, buf^, start, dv.own, offset, active, finished)
	if !inspector.driven_edit_end(rot, buf, &seed, &start, size_of([3]f32), active, finished) do return false
	inspector.driven_commit(dv.owner, dv.offset, dv.tid, &seed)
	return false
}

// Mixed state for the rotation row, per euler axis.
//
// Compared in the terms the row DISPLAYS: two objects showing the same X are
// not mixed on X, however different their quaternions are elsewhere. The
// tolerance absorbs the round trip through quaternion and back, which does not
// return bit-identical angles.
@(private)
_rotation_probe_mixed :: proc(t: ^engine.Transform) {
	differs: [3]bool
	peers := inspector.multi_peers()
	if len(peers) == 0 {
		inspector.multi_set_mixed_components(differs)
		return
	}

	mine := engine.quat_to_euler_xyz(t.rotation)
	EPS :: f32(0.001)
	for peer in peers {
		if peer.base == nil do continue
		pt := cast(^engine.Transform)peer.base
		pe := engine.quat_to_euler_xyz(pt.rotation)
		for i in 0 ..< 3 {
			if abs(pe[i] - mine[i]) > EPS do differs[i] = true
		}
	}
	inspector.multi_set_mixed_components(differs)
}

// Applies a rotation edit to the rest of the selection, per EULER AXIS.
//
// Rotation cannot ride the generic fieldwise path. The widget edits euler
// angles, but the stored value is a quaternion rebuilt from all three angles
// every frame — so a diff of the quaternion always reports every component
// changed, and copying it wholesale snaps every selected object to the active
// object's orientation. Turning Y would flatten their X and Z, which is exactly
// the reported bug.
//
// So the delta is applied where it is still meaningful: each peer is converted
// to euler, given the active object's value on the axes the user actually
// moved, and converted back. Its other axes keep its own values.
//
// `commit` distinguishes the two callers. During a drag this only writes values
// (a live preview, no undo entry — one per frame would bury the stack). On the
// commit frame it records, wrapped in the caller's group so the whole selection
// is one undo step.
// Each peer's rotation as it was BEFORE the drag started, so the commit can
// record a real old→new pair.
//
// The live preview writes straight into pt.rotation every frame. Without this,
// the commit's edit_begin captures the ALREADY-PREVIEWED value as "old", and
// undo restores the selection to where the drag left it — reverting the active
// object but apparently not the peers.
@(private)
_rotation_peer_start: map[engine.Transform_Handle][4]f32

// Axes touched at any point during the current drag. Accumulated because the
// commit frame itself shows no movement — see _wrap_transform_rotation_override.
@(private)
_rotation_moved_axes: [3]bool

@(private)
_rotation_peer_start_clear :: proc() {
	if _rotation_peer_start != nil do clear(&_rotation_peer_start)
	_rotation_moved_axes = {}
}

@(private)
_rotation_apply_to_peers :: proc(
	t: ^engine.Transform,
	multi_offset: uintptr,
	euler_before: [3]f32,
	euler_after: [3]f32,
	moved: [3]bool,
	commit: bool,
) {
	peers := inspector.multi_peers()
	if len(peers) == 0 do return
	if _rotation_peer_start == nil {
		_rotation_peer_start = make(map[engine.Transform_Handle][4]f32, runtime.default_allocator())
	}

	for peer in peers {
		if peer.base == nil do continue
		pt := cast(^engine.Transform)peer.base
		ph := engine.Transform_Handle(peer.handle)

		// Remember where this peer started, the first time the drag touches it.
		if ph not_in _rotation_peer_start {
			_rotation_peer_start[ph] = pt.rotation
		}

		// The peer's own orientation, in the same terms the user is editing —
		// taken from its PRE-DRAG value so a running preview does not compound
		// (each frame would otherwise re-read the angle the last frame wrote).
		pe := engine.quat_to_euler_xyz(_rotation_peer_start[ph])
		for i in 0 ..< 3 {
			if moved[i] do pe[i] = euler_after[i]
		}
		new_rot := engine.quat_from_euler_xyz(pe.x, pe.y, pe.z)

		// The "already there" early-out applies to the LIVE preview only.
		//
		// On the commit frame the preview has already written new_rot during the
		// drag, so new_rot == pt.rotation is true for every peer — and skipping
		// here meant the peer's undo entry was never created. The drag looked
		// right and undo reverted the active object alone, with the History
		// entry holding a single sub-command.
		//
		// What matters at commit is whether the peer moved SINCE THE DRAG BEGAN,
		// which is the pre-drag value, not this frame's.
		if !commit && new_rot == pt.rotation do continue
		if commit && new_rot == _rotation_peer_start[ph] do continue

		if commit {
			// Rewind to the pre-drag value so edit_begin captures the real "old",
			// then apply — otherwise undo restores where the preview left it.
			start := _rotation_peer_start[ph]
			pt.rotation = start
			e := undo.edit_begin(peer.handle, &pt.rotation, typeid_of([4]f32), "Rotation")
			pt.rotation = new_rot
			undo.edit_end(&e)
		} else {
			pt.rotation = new_rot
		}
	}
	// The commit ends the drag, so the next one starts from fresh values.
	if commit do _rotation_peer_start_clear()
	inspector.mark_inspector_changed()
}

// Drives the Rotation ROW the way the inspector does, for tests.
//
// Testing `field_edit_row` directly proves nothing about rotation: the row is
// not what rotation uses. Its wrapper owns the euler cache, the per-axis peer
// apply and the drag's undo entry, and a rewrite that broke single-object
// editing still passed a row-level test. Anything asserting rotation behaviour
// has to come through here.
//
// `write_euler` stands in for the drag widget: it receives the euler cache the
// wrapper hands the drawer, exactly as draw_vec3_row would.
rotation_row_drive_for_test :: proc(
	tH: engine.Transform_Handle,
	write_euler: proc(euler: ^[3]f32),
	commit := false,
) {
	w := engine.ctx_world()
	if w == nil do return
	t := engine.pool_get(&w.transforms, engine.Handle(tH))
	if t == nil do return

	// The wrapper's imgui drawing (override styling, the context menu, the
	// commit predicate) needs a live frame, so a test drives the LOGIC around
	// it: cache refresh, the edit, the write-through, and the peer apply — which
	// is where every rotation bug has been.
	euler_before := _rotation_cache_sync(tH, t)
	write_euler(&_inspector_euler_cache)

	if _inspector_euler_cache != euler_before {
		t.rotation = engine.quat_from_euler_xyz(
			_inspector_euler_cache.x, _inspector_euler_cache.y, _inspector_euler_cache.z)
		_inspector_euler_quat_src = t.rotation
	}

	moved := false
	for i in 0 ..< 3 {
		if euler_before[i] != _inspector_euler_cache[i] {
			_rotation_moved_axes[i] = true
			moved = true
		}
	}
	if commit || moved {
		multi_offset := uintptr(uintptr(rawptr(&t.rotation)) - uintptr(t))
		_rotation_apply_to_peers(t, multi_offset, euler_before,
			_inspector_euler_cache, _rotation_moved_axes, commit)
	}
	if commit do _rotation_moved_axes = {}
}

// The own-angle edit of a read-only driven Rotation row: `shown` the angles
// the row drew after the user's edit, `start` the angles it was seeded with,
// `own` the angles the clip leaves to the object. A changed own angle
// replaces that angle of the object's rotation (its own angles are its
// rotation's, as the provider shows them), inside the row's undo session,
// opened on the first changed frame and ended with the gesture. Returns
// whether the edit ended this frame.
@(private)
_rotation_own_angles_edit :: proc(rot: ^[4]f32, shown, start: [3]f32, own: inspector.Driven_Lanes, offset: uintptr, active, finished: bool) -> (ended: bool) {
	if own == {} do return false
	moved := false
	for l in own do if l < 3 && shown[l] != start[l] do moved = true
	if moved {
		if !inspector.field_edit_in_flight(rot) do inspector.field_edit_begin(rot, typeid_of([4]f32), offset, "rotation")
		e := engine.quat_to_euler_xyz(rot^)
		for l in own do if l < 3 do e[l] = shown[l]
		rot^ = engine.quat_from_euler_xyz(e.x, e.y, e.z)
		inspector.mark_inspector_changed()
	}
	if inspector.field_edit_in_flight(rot) && (finished || !active) {
		inspector.field_edit_end()
		return true
	}
	return false
}

// Test-only: one frame of a read-only driven Rotation row's own-angle edit on
// `tH`, as the drawn row runs it after its widgets drew `shown` over `start`.
rotation_own_angles_drive_for_test :: proc(tH: engine.Transform_Handle, shown, start: [3]f32, own: inspector.Driven_Lanes, active, finished: bool) -> bool {
	w := engine.ctx_world()
	t := engine.pool_get(&w.transforms, engine.Handle(tH))
	if t == nil do return false
	offset := uintptr(rawptr(&t.rotation)) - uintptr(t)
	return _rotation_own_angles_edit(&t.rotation, shown, start, own, offset, active, finished)
}

// Refreshes the euler cache for `tH` and returns the pre-edit angles. Shared by
// the drawn row and the test driver so both see the same cache rules.
@(private)
_rotation_cache_sync :: proc(tH: engine.Transform_Handle, t: ^engine.Transform) -> [3]f32 {
	// The cache holds ONE euler spelling for as long as it describes the live
	// quaternion, because a quaternion has many: euler->quat->euler of
	// (0, 100, 0) comes back as (-180, 80, -180). Re-deriving while the user is
	// dragging Y past 90 makes X and Z jump from 0 to -180 — same orientation,
	// unrecognisable numbers.
	//
	// Rebuilt only when the cache genuinely no longer describes the object: a
	// different object, or a quaternion that does not match what the cache would
	// produce. Comparing REBUILT-VS-STORED rather than raw quaternion equality
	// is what makes this survive a write that produced an equivalent rotation
	// through a different route (the multi-edit peer apply, normalization),
	// which raw equality treats as "changed" and re-spells.
	if _inspector_euler_owner != tH {
		_inspector_euler_cache = engine.quat_to_euler_xyz(t.rotation)
		_inspector_euler_quat_src = t.rotation
		_inspector_euler_owner = tH
		return _inspector_euler_cache
	}
	if _inspector_euler_quat_src != t.rotation {
		// Does the cache still describe this rotation? If so, keep its spelling.
		round := engine.quat_from_euler_xyz(
			_inspector_euler_cache.x, _inspector_euler_cache.y, _inspector_euler_cache.z)
		if _quat_approx_equal(round, t.rotation) {
			_inspector_euler_quat_src = t.rotation
		} else {
			_inspector_euler_cache = engine.quat_to_euler_xyz(t.rotation)
			_inspector_euler_quat_src = t.rotation
		}
	}
	return _inspector_euler_cache
}


// The euler cache's current spelling, so a test can assert the boxes stay
// continuous rather than flipping to a gimbal-equivalent representation.
rotation_euler_cache_for_test :: proc() -> [3]f32 {
	return _inspector_euler_cache
}

// Two quaternions naming the same orientation, within float tolerance. q and -q
// are the same rotation, so the sign is normalized before comparing.
@(private)
_quat_approx_equal :: proc(a, b: [4]f32) -> bool {
	dot := a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w
	return abs(abs(dot) - 1) < 1e-5
}

@(private)
_inspector_rot_drag: undo.Edit_Scope

// `committed`: see _wrap_transform_field. The euler widget writes through to
// t.rotation, so the commit point is the drag release.
@(private)
_wrap_transform_rotation :: proc(tH: engine.Transform_Handle, t: ^engine.Transform, drawer: proc(ptr: rawptr, tid: typeid, label: cstring)) -> (committed: bool) {
	prev_euler := _rotation_cache_sync(tH, t)
	prev_changed := inspector.consume_inspector_changed()

	// The three components are one gesture: imgui's EndGroup forwards the
	// active component, its release and its edited flag to the group, so the
	// two reads below see a drag begun or released on X or Y, not only Z.
	im.BeginGroup()
	drawer(&_inspector_euler_cache, typeid_of(^[3]f32), "Rotation")
	im.EndGroup()
	row_activated := im.IsItemActivated()
	row_released := im.IsItemDeactivatedAfterEdit()

	if row_activated && !_inspector_rot_drag.active {
		_inspector_rot_drag = undo.edit_begin(tH, &t.rotation, typeid_of([4]f32), "Rotation")
	}

	if _inspector_euler_cache != prev_euler {
		t.rotation = engine.quat_from_euler_xyz(_inspector_euler_cache.x, _inspector_euler_cache.y, _inspector_euler_cache.z)
		_inspector_euler_quat_src = t.rotation
		inspector.mark_inspector_changed()
	}

	// This widget edits a CACHE (euler) that writes through to t.rotation, so
	// its change signal is the cache delta, not the package changed flag, and
	// a release only ends the undo entry when a drag actually opened one.
	// Commit either way — inspector.Field_Commit's two events, with the drag
	// close attached to the first.
	euler_changed := _inspector_euler_cache != prev_euler
	if row_released && _inspector_rot_drag.active {
		undo.edit_end(&_inspector_rot_drag)
		committed = true
	} else if inspector.field_commit_state_of(euler_changed) != .None {
		committed = true
	}

	if prev_changed do inspector.mark_inspector_changed()
	return
}

// Draws the widget and reports whether a value landed WITHOUT a gesture the row
// can see — a typed-in number that is applied on Enter, where nothing activates
// or deactivates. The value is compared around the drawer: this row draws the
// vector off the inspector's rows, so no row edit marks the change for it.
//
// Drag gestures are NOT reported here. They are bracketed by the caller's
// session (field_edit_row_started/finished), and reporting them twice would
// record the override twice.
@(private)
_wrap_transform_field :: proc(tH: engine.Transform_Handle, field_ptr: rawptr, offset: uintptr, field_tid: typeid, drawer: proc(ptr: rawptr, tid: typeid, label: cstring), drawer_tid: typeid, label: cstring) -> (committed: bool) {
	before := undo.capture_json(field_ptr, field_tid)
	defer delete(before)

	drawer(field_ptr, drawer_tid, label)

	after := undo.capture_json(field_ptr, field_tid)
	defer delete(after)
	committed = !slice.equal(before, after) && !im.IsItemActive()
	return
}

@(private)
_comp_pending_remove: engine.Handle

@(private)
_comp_pending_move_from: int = -1

@(private)
_comp_pending_move_to: int = -1

// `nested`: the component belongs to a nested prefab instance. Remove and Add
// are recorded as removed_components / added_components on the instance's
// NestedScene, so they survive save and the next resolve. Reorder has no
// representation (component order is prefab content) and stays disabled.
@(private)
_draw_component_overflow_menu :: proc(
	t: ^engine.Transform,
	tH: engine.Transform_Handle,
	comp: ^engine.Owned,
	comp_ptr: rawptr,
	comp_tid: typeid,
	comp_idx: int,
	comp_count: int,
	nested := false,
) {
	popup_id := strings.clone_to_cstring(fmt.tprintf("##CompCtx_%v_%v", comp.handle.type_key, comp.handle.index), context.temp_allocator)
	// At the bar's right end, its own width and a small margin in from the
	// edge: the bar ends where the rows' value boxes end.
	button_w := im.CalcTextSize(icons.ICON_MD_MENU).x + im.GetStyle().FramePadding.x * 2
	im.SameLine(im.GetCursorPosX() + im.GetContentRegionAvail().x - button_w - _HEADER_GAP)
	btn_label := strings.clone_to_cstring(fmt.tprintf("%s##btn_%v_%v", icons.ICON_MD_MENU, comp.handle.type_key, comp.handle.index), context.temp_allocator)
	if im.SmallButton(btn_label) {
		im.OpenPopup(popup_id)
	}
	if im.BeginPopup(popup_id) {
		if engine.type_has_reset(comp.handle.type_key) {
			if im.MenuItem("Reset") {
				e := undo.edit_begin(comp.handle, comp_tid, "Reset Component")
				engine.type_reset(comp.handle.type_key, comp_ptr)
				undo.edit_end(&e)
			}
			im.Separator()
		}

		if im.MenuItem("Copy Component") {
			clip.copy(any{comp_ptr, comp_tid})
		}

		clip_tid := clip.target_typeid()
		clip_key, clip_key_ok := engine.get_type_key_by_typeid(clip_tid)
		can_paste_as_new := clip.has() && clip_key_ok
		if im.MenuItem("Paste Component as New", nil, false, can_paste_as_new) {
			new_owned, new_ptr := engine.transform_add_comp(tH, clip_key)
			if new_ptr != nil {
				saved_base := (cast(^engine.CompData)new_ptr)^
				if clip.paste(any{new_ptr, clip_tid}) {
					base := cast(^engine.CompData)new_ptr
					base.owner = saved_base.owner
					base.local_id = saved_base.local_id
					base.enabled = saved_base.enabled
				}
				list_idx := len(t.components) - 1
				undo.record_add_component(tH, new_owned.handle, list_idx)
			}
		}

		can_paste_values := clip.can_paste(comp_tid)
		if im.MenuItem("Paste Component Values", nil, false, can_paste_values) {
			e := undo.edit_begin(comp.handle, comp_tid, "Paste Component Values")
			saved_base := (cast(^engine.CompData)comp_ptr)^
			if clip.paste(any{comp_ptr, comp_tid}) {
				base := cast(^engine.CompData)comp_ptr
				base.owner = saved_base.owner
				base.local_id = saved_base.local_id
				base.enabled = saved_base.enabled
			}
			undo.edit_end(&e)
		}

		im.Separator()

		shift_held := im.IsKeyDown(im.Key.LeftShift) || im.IsKeyDown(im.Key.RightShift)

		if comp_idx > 0 {
			move_up_label := shift_held ? "Move to Top" : "Move Up"
			if im.MenuItem(strings.clone_to_cstring(move_up_label, context.temp_allocator), nil, false, !nested) {
				_comp_pending_move_from = comp_idx
				_comp_pending_move_to = shift_held ? 0 : comp_idx - 1
			}
		}
		if comp_idx < comp_count - 1 {
			move_down_label := shift_held ? "Move to Bottom" : "Move Down"
			if im.MenuItem(strings.clone_to_cstring(move_down_label, context.temp_allocator), nil, false, !nested) {
				_comp_pending_move_from = comp_idx
				_comp_pending_move_to = shift_held ? comp_count - 1 : comp_idx + 1
			}
		}

		im.Separator()

		if im.MenuItem("Remove Component") {
			_comp_pending_remove = comp.handle
		}
		// The file that declares the component, in the developer's code editor.
		if im.MenuItem("Edit Script", nil, false, script_editor.has_type_source(comp_tid)) {
			script_editor.open_type_source(comp_tid)
		}
		ctx_entries := inspector.context_menu_entries(comp_tid)
		if len(ctx_entries) > 0 {
			im.Separator()
		}
		for entry in ctx_entries {
			c_label := strings.clone_to_cstring(entry.label, context.temp_allocator)
			// A menu item has no tooltip of its own, so the empty text below
			// draws nothing outside debug tooltips.
			prev := widgets.ui_origin_push(entry.origin)
			if im.MenuItem(c_label) {
				entry.action(comp_ptr)
			}
			widgets.tooltip("")
			widgets.ui_origin_pop(prev)
		}
		im.EndPopup()
	}
}

// `common`: for a multi-selection, the components the whole selection shares
// and where their peer instances live. `multi` says a multi-selection is being
// edited at all — with it set, components NOT in `common` are hidden, which is
// how a multi-selection shows only what it can edit as a set.
@(private)
_draw_components_section :: proc(
	t: ^engine.Transform,
	tH: engine.Transform_Handle,
	common: []Multi_Component,
	multi: bool,
) {
	w := engine.ctx_world()
	if len(t.components) == 0 do return

	_comp_pending_remove = {type_key = engine.INVALID_TYPE_KEY} // a zero handle is TypeKey 0, a real type
	_comp_pending_move_from = -1
	_comp_pending_move_to = -1

	comp_count := len(t.components)

	for &comp, comp_idx in t.components {
		if comp.handle.type_key == engine.INVALID_TYPE_KEY do continue

		comp_ptr := engine.world_pool_get(w, comp.handle)
		if comp_ptr == nil do continue

		// In a multi-selection, only components every selected object has are
		// shown — the rest have no meaning for the set.
		comp_peers: []inspector.Multi_Peer
		if multi {
			found := false
			for mc in common {
				if mc.comp_index == comp_idx {
					comp_peers = mc.peers
					found = true
					break
				}
			}
			if !found do continue
		}

		comp_tid := engine.get_typeid_by_type_key(comp.handle.type_key)
		type_name := fmt.tprintf("%v", comp_tid)
		c_type_name := strings.clone_to_cstring(type_name, context.temp_allocator)

		checkbox_pos := _comp_header_box_pos()

		is_open := _inspector_comp_open[comp.handle.type_key] or_else true

		header_open := _header_bar(_comp_header_id(type_name), is_open)
		_inspector_comp_open[comp.handle.type_key] = header_open

		_header_icon(checkbox_pos, component_icon(comp.handle.type_key))
		comp_base := cast(^engine.CompData)comp_ptr
		enabled := comp_base.enabled
		enabled_id := strings.clone_to_cstring(fmt.tprintf("##enabled_%v_%v", comp.handle.type_key, comp.handle.index), context.temp_allocator)
		enabled_offset := uintptr(rawptr(&comp_base.enabled)) - uintptr(comp_ptr)
		// The enable toggle sits outside the drawer path, so it does its own
		// mixed probe and propagation. One click enables or disables the
		// component across the whole selection, as one undo step.
		enabled_prev_peers := inspector.multi_set_peers(comp_peers)
		inspector.multi_probe_field(&comp_base.enabled, typeid_of(bool), enabled_offset)
		enabled_mixed := inspector.current_field_mixed
		if enabled_mixed do enabled = false
		if _header_checkbox(enabled_id, &enabled) {
			// A click is a complete gesture: open, write, close. The owner is
			// pushed explicitly — this row draws ABOVE the component's own owner
			// scope, so current_owner() would otherwise name the transform and
			// the edit would be recorded against the wrong object.
			undo.push_component_owner(comp.handle)
			inspector.field_edit_begin(&comp_base.enabled, typeid_of(bool), enabled_offset, "Enabled")
			comp_base.enabled = true if enabled_mixed else enabled
			inspector.field_edit_apply_to_peers(&comp_base.enabled, typeid_of(bool), enabled_offset)
			inspector.field_edit_end()
			undo.pop_owner()
		} else if enabled_mixed {
			inspector.draw_mixed_check_mark()
		}
		inspector.multi_clear_mixed()
		// Restored HERE rather than by defer: these peers are scoped to the
		// checkbox, and the rest of this block draws with the outer list.
		inspector.multi_set_peers(enabled_prev_peers)

		_header_name(c_type_name, checkbox_pos.y)
		_draw_component_overflow_menu(t, tH, &comp, comp_ptr, comp_tid, comp_idx, comp_count)

		if header_open {
			// The rows' marks (override, driven, key) go in the gutter.
			gutter := inspector.gutter_begin()
			defer inspector.gutter_end(gutter)
			inspector.consume_inspector_changed()
			defer if inspector.consume_inspector_changed() {
				engine.type_on_validate(comp.handle.type_key, comp_ptr)
			}
			undo.push_component_owner(comp.handle)
			defer undo.pop_owner()
			// Peers for THIS component: field offsets below are measured from the
			// component base, so the peer list has to change with it.
			prev_peers := inspector.multi_set_peers(comp_peers)
			defer inspector.multi_set_peers(prev_peers)
			// Scope widget IDs per component: different component types can
			// share field names (SpriteRenderer.sorting_layer vs
			// SpriteSortingGroup.sorting_layer) and would collide otherwise.
			im.PushID(c_type_name)
			defer im.PopID()
			drawer := inspector.resolve_property_drawer(comp_tid)
			drawer(comp_ptr, comp_tid, c_type_name)
		}
	}

	if _comp_pending_remove.type_key != engine.INVALID_TYPE_KEY {
		undo.record_remove_component(tH, _comp_pending_remove)
	}

	if _comp_pending_move_from >= 0 && _comp_pending_move_to >= 0 && _comp_pending_move_from != _comp_pending_move_to {
		entry := t.components[_comp_pending_move_from]
		ordered_remove(&t.components, _comp_pending_move_from)
		inject_at(&t.components, _comp_pending_move_to, entry)
		undo.record_reorder_components(tH, _comp_pending_move_from, _comp_pending_move_to)
	}
}

// Preserved unknown-component records owned by this transform (the component's
// package isn't compiled into this binary — Unity's missing-script row). The
// data has no live pool instance or typeid: header-only, not editable, and it
// re-emits verbatim on save. The overflow menu sits where the live components'
// menu sits, but only offers Remove — reset/copy/paste/reorder all need a
// typed instance. Own-file transforms only: nested content's unknowns live in
// the PREFAB's file (stash skips them at load), so nested rows never match.
@(private)
_draw_missing_components :: proc(t: ^engine.Transform, tH: engine.Transform_Handle) {
	s := t.scene
	if s == nil do return

	pending_remove := engine.Local_ID(0)
	for &uc in s.unknown_components {
		if uc.owner_lid != t.local_id do continue

		guid_str := "?"
		if obj, is_obj := uc.value.(json.Object); is_obj {
			if gs, gok := obj[engine.EXT_TYPE_KEY].(json.String); gok do guid_str = string(gs)
		}

		// The type and its plugin when a plugin on disk declares the guid
		// (editor/inspector/plugin_types.odin), the guid otherwise.
		title := fmt.tprintf("%s Missing Component (%s)", icons.ICON_MD_WARNING, guid_str)
		if pt, known := inspector.plugin_type_of_guid(guid_str); known {
			title = fmt.tprintf("%s Missing Component: %s (%s, not installed)", icons.ICON_MD_WARNING, pt.name, pt.plugin)
		}
		header := strings.clone_to_cstring(fmt.tprintf("%s##missing_%d", title, uc.local_id), context.temp_allocator)
		header_open := im.CollapsingHeader(header, {.AllowOverlap})
		widgets.tooltip(strings.clone_to_cstring(guid_str, context.temp_allocator))

		// Overflow menu in the same spot as live components'.
		popup_id := strings.clone_to_cstring(fmt.tprintf("##MissCtx_%d", uc.local_id), context.temp_allocator)
		im.SameLine(im.GetCursorPosX() + im.GetContentRegionAvail().x - 20)
		btn_label := strings.clone_to_cstring(fmt.tprintf("%s##mbtn_%d", icons.ICON_MD_MENU, uc.local_id), context.temp_allocator)
		if im.SmallButton(btn_label) {
			im.OpenPopup(popup_id)
		}
		if im.BeginPopup(popup_id) {
			if im.MenuItem("Remove Component") {
				pending_remove = uc.local_id
			}
			im.EndPopup()
		}

		if header_open {
			// The preserved record as read-only (selectable) JSON.
			opts := json.Marshal_Options{spec = .JSON, pretty = true, use_spaces = true, spaces = 2, sort_maps_by_key = true}
			if data, merr := json.marshal(uc.value, opts, context.temp_allocator); merr == nil {
				text := string(data)
				lines := strings.count(text, "\n") + 1
				height := f32(min(lines, 16)) * im.GetTextLineHeight() + im.GetStyle().FramePadding.y * 2
				buf := strings.clone_to_cstring(text, context.temp_allocator)
				field_id := strings.clone_to_cstring(fmt.tprintf("##missing_json_%d", uc.local_id), context.temp_allocator)
				im.InputTextMultiline(field_id, buf, uint(len(text) + 1), im.Vec2{-1, height}, {.ReadOnly})
			}
		}
	}

	if pending_remove != 0 {
		undo.record_remove_unknown_component(tH, pending_remove)
	}
}

@(private)
_draw_components_section_nested :: proc(
	t: ^engine.Transform,
	tH: engine.Transform_Handle,
	host_tH: engine.Transform_Handle,
	common: []Multi_Component = nil,
	multi := false,
) {
	w := engine.ctx_world()

	// A component-less object still gets the Add Component button at the bottom
	// — it is how components get onto it in the first place. The button is the
	// LAST statement here, so an early return on an empty list would leave the
	// inspector ending abruptly after the Transform (glTF-expanded prefab nodes
	// are the common case: node_0/node_1 carry no components of their own).
	if len(t.components) > 0 {
		_draw_components_section_nested_rows(t, tH, host_tH, w, common, multi)
	}

	if !multi {
		_draw_removed_components_nested(t, tH, host_tH)
	}

	_draw_add_component_button(t, tH, nested = true)
}

// Draws any components removed from this prefab instance inline where components
// appear: greyed, struck-through "(Removed)" bar with the blue override gutter
// bar and a click menu to Revert or Apply (matching Unity / Jasper).
@(private)
_draw_removed_components_nested :: proc(
	t: ^engine.Transform,
	tH: engine.Transform_Handle,
	host_tH: engine.Transform_Handle,
) {
	if t == nil || t.scene == nil || host_tH == {} do return
	// Walk up to the outermost native host owning the override records.
	root_host := host_tH
	for {
		ns := engine.scene_find_nested_scene_for_host(t.scene, root_host)
		if ns == nil || ns.expand_parent == {} do break
		root_host = ns.expand_parent
	}
	root_ns := engine.scene_find_nested_scene_for_host(t.scene, root_host)
	if root_ns == nil || len(root_ns.removed_components) == 0 do return

	entries := engine.nested_scene_list_overrides(t.scene, root_ns)
	style := im.GetStyle()
	dl := im.GetWindowDrawList()
	grey := im.GetColorU32(.TextDisabled)
	bg_col := im.GetColorU32(.FrameBg, 0.45)
	border_col := im.GetColorU32(.Border)

	for e, ri in entries {
		if e.kind != .Removed_Component || e.object_tH != tH do continue
		im.PushIDInt(c.int(ri))

		bar_h := im.GetFrameHeight() + 2
		rmin := im.GetCursorScreenPos()
		avail_w := max(im.GetContentRegionAvail().x, f32(60))
		rmax := im.Vec2{rmin.x + avail_w, rmin.y + bar_h}

		im.InvisibleButton("##removed_comp_bar", im.Vec2{avail_w, bar_h})
		clicked := im.IsItemClicked(.Left) || im.IsItemClicked(.Right)

		im.DrawList_AddRectFilled(dl, rmin, rmax, bg_col)
		im.DrawList_AddLine(dl, rmin, im.Vec2{rmax.x, rmin.y}, border_col, 1)
		inspector.override_gutter_bar(rmin)

		font_sz := im.GetFontSize()
		text_y := rmin.y + (bar_h - font_sz) * 0.5
		x := rmin.x + _HEADER_EDGE_GAP + font_sz + _HEADER_ARROW_GAP

		if e.type_key != engine.INVALID_TYPE_KEY {
			icon := component_icon(e.type_key)
			im.DrawList_AddText(dl, im.Vec2{x, text_y}, grey, icon)
			x += font_sz * 1.2 + _HEADER_GAP
		}

		comp_name := fmt.tprintf("%v", e.type_key) if e.type_key != engine.INVALID_TYPE_KEY else e.detail
		c_name := strings.clone_to_cstring(comp_name, context.temp_allocator)
		name_sz := im.CalcTextSize(c_name)
		im.DrawList_AddText(dl, im.Vec2{x, text_y}, grey, c_name)
		// Strike-through line across the component name.
		strike_y := text_y + font_sz * 0.52
		im.DrawList_AddLine(dl, im.Vec2{x, strike_y}, im.Vec2{x + name_sz.x, strike_y}, grey, 1)
		im.DrawList_AddText(dl, im.Vec2{x + name_sz.x + style.ItemInnerSpacing.x, text_y}, grey, "(Removed)")

		if im.IsItemHovered() && !im.IsPopupOpen("##removed_comp_menu") {
			widgets.tooltip("Removed Component: this Prefab instance removed it. Click to Revert or Apply.")
		}
		if clicked do im.OpenPopup("##removed_comp_menu")

		mutated := false
		if im.BeginPopup("##removed_comp_menu") {
			im.TextDisabled("%s (Removed)", c_name)
			im.Separator()
			single_set := make(map[int]bool, 1, context.temp_allocator)
			single_set[ri] = true
			if im.MenuItem("Revert") {
				_overrides_revert(t.scene, root_ns, root_host, entries, &single_set)
				mutated = true
			}
			if !mutated && _overrides_apply_menu(t.scene, root_ns, root_host, entries, &single_set, "Apply to '%s'") {
				mutated = true
			}
			im.EndPopup()
		}

		im.PopID()
		if mutated do break
	}
}

@(private)
_draw_components_section_nested_rows :: proc(
	t: ^engine.Transform,
	tH: engine.Transform_Handle,
	host_tH: engine.Transform_Handle,
	w: ^engine.World,
	common: []Multi_Component,
	multi: bool,
) {
	_comp_pending_remove = {type_key = engine.INVALID_TYPE_KEY} // a zero handle is TypeKey 0, a real type
	_comp_pending_move_from = -1
	_comp_pending_move_to = -1
	comp_count := len(t.components)

	for &comp, comp_idx in t.components {
		if comp.handle.type_key == engine.INVALID_TYPE_KEY do continue

		comp_ptr := engine.world_pool_get(w, comp.handle)
		if comp_ptr == nil do continue

		// Multi-selection: show only components the whole set has. Editing here
		// is still single-object (prefab override context is per-object), but a
		// row the other objects lack should not be presented as part of the set.
		if multi {
			found := false
			for mc in common {
				if mc.comp_index == comp_idx {
					found = true
					break
				}
			}
			if !found do continue
		}

		comp_base := cast(^engine.CompData)comp_ptr
		comp_tid := engine.get_typeid_by_type_key(comp.handle.type_key)
		type_name := fmt.tprintf("%v", comp_tid)
		c_type_name := strings.clone_to_cstring(type_name, context.temp_allocator)

		// Per plugins/engine/docs/PrefabsSpec.md §3.2, only root scene's overrides should color
		// the component header. Walk up to the root NS and check if it has
		// any override targeting this component (directly via lid for native
		// hosts, or via a breadcrumb for deep ones).
		comp_has_any_override := engine.nested_scene_has_any_root_override_for_target(t.scene, host_tH, comp_base.local_id)

		checkbox_pos := _comp_header_box_pos()

		is_open := _inspector_comp_open[comp.handle.type_key] or_else true

		header_open := _header_bar(_comp_header_id(type_name), is_open)
		_inspector_comp_open[comp.handle.type_key] = header_open

		_header_icon(checkbox_pos, component_icon(comp.handle.type_key))
		enabled := comp_base.enabled
		enabled_id := strings.clone_to_cstring(fmt.tprintf("##enabled_%v_%v", comp.handle.type_key, comp.handle.index), context.temp_allocator)

		// "enabled" lives on CompData.enabled which is at base.enabled. Mark
		// it overridden if root scene has the matching override; the field
		// context menu uses this for revert.
		enabled_overridden := engine.nested_scene_has_root_override(t.scene, host_tH, comp_base.local_id, "base.enabled")
		enabled_pushed := _push_override_style(enabled_overridden)
		if _header_checkbox(enabled_id, &enabled) {
			e := undo.edit_begin(comp.handle, comp_tid, "Enabled")
			comp_base.enabled = enabled
			undo.edit_end(&e)
		}
		_pop_override_style(enabled_pushed)

		prev_enabled_lid := engine.inspector_set_nested_local_id(comp_base.local_id)
		inspector.draw_field_context_menu(&comp_base.enabled, typeid_of(bool), "base.enabled")
		engine.inspector_set_nested_local_id(prev_enabled_lid)

		if comp_has_any_override do im.PushStyleColorImVec4(im.Col.Text, _override_color)
		_header_name(c_type_name, checkbox_pos.y)
		if comp_has_any_override do im.PopStyleColor(1)
		_draw_component_overflow_menu(t, tH, &comp, comp_ptr, comp_tid, comp_idx, comp_count, nested = true)

		if header_open {
			// The rows' marks (override, driven, key) go in the gutter.
			gutter := inspector.gutter_begin()
			defer inspector.gutter_end(gutter)
			inspector.consume_inspector_changed()
			defer if inspector.consume_inspector_changed() {
				engine.type_on_validate(comp.handle.type_key, comp_ptr)
			}
			undo.push_component_owner(comp.handle)
			defer undo.pop_owner()

			prev_lid := engine.inspector_set_nested_local_id(comp_base.local_id)
			defer engine.inspector_set_nested_local_id(prev_lid)

			// Peers for THIS component, so its rows multi-edit. Each peer knows
			// its own instance, so overrides land where they belong.
			nested_comp_peers: []inspector.Multi_Peer
			if multi {
				for mc in common {
					if mc.comp_index == comp_idx {
						nested_comp_peers = mc.peers
						break
					}
				}
			}
			prev_peers := inspector.multi_set_peers(nested_comp_peers)
			defer inspector.multi_set_peers(prev_peers)

			// Per-component ID scope — same reason as _draw_components_section.
			im.PushID(c_type_name)
			defer im.PopID()
			drawer := inspector.resolve_property_drawer(comp_tid)
			drawer(comp_ptr, comp_tid, c_type_name)
		}
	}

	if _comp_pending_remove.type_key != engine.INVALID_TYPE_KEY {
		// Removing PREFAB content is a structural override: the component is
		// destroyed AND recorded as removed, so the next resolve doesn't bring
		// it back. Both steps ride one undo entry.
		comp_lid: engine.Local_ID
		if raw := engine.world_pool_get(w, _comp_pending_remove); raw != nil {
			comp_lid = (cast(^engine.CompData)raw).local_id
		}
		undo.record_remove_component(tH, _comp_pending_remove)
		if comp_lid != 0 {
			if _, ok := engine.nested_scene_record_component_removed(t.scene, host_tH, comp_lid); ok {
				undo.record_component_removed_on_instance(t.scene, host_tH, comp_lid)
			}
		}
	}

	if _comp_pending_move_from >= 0 && _comp_pending_move_to >= 0 && _comp_pending_move_from != _comp_pending_move_to {
		entry := t.components[_comp_pending_move_from]
		ordered_remove(&t.components, _comp_pending_move_from)
		inject_at(&t.components, _comp_pending_move_to, entry)
		undo.record_reorder_components(tH, _comp_pending_move_from, _comp_pending_move_to)
	}
}

// The Add Component button with the searchable popup. The add itself is the
// shared path (component_add_to_selected), which on prefab-instance content
// records the addition on the instance's NestedScene. `nested` only changes
// the tooltip.
@(private)
_draw_add_component_button :: proc(t: ^engine.Transform, tH: engine.Transform_Handle, nested := false) {
	im.Spacing()
	im.Separator()
	im.Spacing()

	avail := im.GetContentRegionAvail().x
	btn_w: f32 = 220
	im.SetCursorPosX((avail - btn_w) * 0.5 + im.GetCursorPosX())
	if im.Button("Add Component", im.Vec2{btn_w, 0}) {
		im.OpenPopup("##AddComponentPopup")
	}
	if nested do widgets.tooltip("Adds a component to this prefab instance only (recorded as an override)")

	if im.BeginPopup("##AddComponentPopup") {
		add_component_popup_draw()
		im.EndPopup()
	}
}

// The selected elements expanded to actual row indices: a selected row is
// itself, a selected object contributes its OWN rows. Object elements carry no
// record of their own, so they cannot be reverted directly.
@(private)
_overrides_selected_rows :: proc(nodes: []engine.Override_Node) -> map[int]bool {
	out := make(map[int]bool, 0, context.temp_allocator)
	for key in _overrides_selected {
		if key < 0 {
			// An object element covers the TRANSFORM's own rows only. Its
			// components are separate elements — selecting the object is not a
			// shorthand for selecting them (Unity treats each separately).
			ni := -1 - key
			if ni < 0 || ni >= len(nodes) do continue
			for ri in nodes[ni].own_rows do out[ri] = true
			continue
		}
		// A group element, keyed by its first row — reverting it reverts every
		// field on that component, not just the one the key names.
		found := false
		for node in nodes {
			for g in node.groups {
				if len(g.rows) == 0 || g.rows[0] != key do continue
				for ri in g.rows do out[ri] = true
				found = true
				break
			}
			if found do break
		}
		if !found do out[key] = true
	}
	return out
}

// The single-selection detail window (Unity): the object's values as the PREFAB
// defines them on the left, read-only, and the live instance on the right where
// they are editable. Both panes are real inspectors — the same property drawers
// the main inspector uses — so a comparison shows the fields, not a text
// summary of them.
//
// Prefab Source names the asset above the panes. An object with no overrides of
// its own says so rather than drawing two identical panes.
@(private)
_draw_override_detail :: proc(
	s: ^engine.Scene,
	ns: ^engine.NestedScene,
	host_tH: engine.Transform_Handle,
	nodes: []engine.Override_Node,
	entries: []engine.Override_Entry,
	key: int,
) -> (mutated: bool, keep_selection: bool) {
	// Resolve the selected element into its owning object, rows, kind, and display title.
	obj_tH := engine.Transform_Handle{}
	target := engine.PPtr{}
	item_rows: []int
	item_kind := engine.Override_Entry_Kind.Modified_Property
	title := ""

	if key >= 0 {
		if key >= len(entries) do return false, false
		e := entries[key]
		obj_tH = e.object_tH
		target = e.target
		item_kind = e.kind
		// Find the full Override_Group owning `key` so all modified properties on the component show together.
		found_group := false
		for node in nodes {
			for g in node.groups {
				if len(g.rows) > 0 && g.rows[0] == key {
					item_rows = g.rows
					title = fmt.tprintf("%s > %s", node.label, g.label)
					found_group = true
					break
				}
			}
			if found_group do break
		}
		if !found_group {
			tmp := make([]int, 1, context.temp_allocator)
			tmp[0] = key
			item_rows = tmp
			title = fmt.tprintf("%s > %s", e.object_label, e.detail)
		}
	} else {
		ni := -1 - key
		if ni < 0 || ni >= len(nodes) do return false, false
		if len(nodes[ni].own_rows) == 0 {
			im.TextDisabled("No overrides")
			return false, false
		}
		obj_tH = nodes[ni].tH
		item_rows = nodes[ni].own_rows
		target = entries[item_rows[0]].target
		title = fmt.tprintf("%s > Transform", nodes[ni].label)
	}

	// Build single-item selection set for Revert / Apply actions.
	item_set := make(map[int]bool, len(item_rows), context.temp_allocator)
	for ri in item_rows do item_set[ri] = true

	// Header row: title on left, Revert + Apply buttons on right.
	im.AlignTextToFramePadding()
	im.TextUnformatted(strings.clone_to_cstring(title, context.temp_allocator))

	targets := engine.nested_scene_apply_targets_common(s, ns, entries, &item_set)
	style := im.GetStyle()
	apply_lbl: cstring = "Apply " + icons.ICON_MD_EXPAND_MORE if len(targets) > 1 else "Apply"
	btns_w := im.CalcTextSize("Revert").x + im.CalcTextSize(apply_lbl).x + style.FramePadding.x * 4 + style.ItemInnerSpacing.x
	im.SameLine()
	right_x := im.GetCursorPosX() + im.GetContentRegionAvail().x - btns_w
	if right_x > im.GetCursorPosX() do im.SetCursorPosX(right_x)

	if im.Button("Revert##item_rev") {
		_overrides_revert(s, ns, host_tH, entries, &item_set)
		return true, false
	}
	widgets.tooltip("Discard this override: the Prefab's value comes back")

	im.SameLine(0, style.ItemInnerSpacing.x)
	im.BeginDisabled(len(targets) == 0)
	if im.Button(apply_lbl) {
		if len(targets) == 1 {
			if undo.apply_to_prefab(s, host_tH, targets[0].guid, entries, &item_set) {
				im.EndDisabled()
				return true, false
			}
		} else if len(targets) > 1 {
			im.OpenPopup("##SingleApplyTargets")
		}
	}
	im.EndDisabled()
	if len(targets) == 1 {
		tname := "Prefab"
		if p, pok := engine.asset_db_get_path(uuid.Identifier(targets[0].guid)); pok do tname = filepath.base(p)
		widgets.tooltip(strings.clone_to_cstring(fmt.tprintf("Apply to '%s'", tname), context.temp_allocator))
	} else if len(targets) > 1 {
		widgets.tooltip("Choose which Prefab in the chain to apply to")
	}

	if im.BeginPopup("##SingleApplyTargets") {
		if _overrides_apply_menu(s, ns, host_tH, entries, &item_set, "Apply to '%s'") {
			im.EndPopup()
			return true, false
		}
		im.EndPopup()
	}

	im.Separator()

	if item_kind == .Removed_Component {
		has_ov := false
		for &ov in ns.overrides {
			if engine.pptr_equals(ov.target, target) {
				has_ov = true
				break
			}
		}
		if !has_ov {
			im.TextDisabled("No field overrides.")
			return false, false
		}
	}

	// Comparison diff table: Property | Prefab Source | Override (+ per-field revert column for modified properties).
	show_row_actions := item_kind == .Modified_Property
	col_count: c.int = 4 if show_row_actions else 3
	diff_row :: proc(prop, src_val, ov_val: string, highlight_ov := true) {
		im.TableNextRow()
		im.TableSetColumnIndex(0)
		im.TextUnformatted(strings.clone_to_cstring(prop, context.temp_allocator))
		im.TableSetColumnIndex(1)
		im.TextWrapped("%s", strings.clone_to_cstring(src_val, context.temp_allocator))
		im.TableSetColumnIndex(2)
		if highlight_ov do im.PushStyleColorImVec4(.Text, inspector.OVERRIDE_TEXT_COLOR)
		im.TextWrapped("%s", strings.clone_to_cstring(ov_val, context.temp_allocator))
		if highlight_ov do im.PopStyleColor(1)
	}

	tbl_flags := im.TableFlags_BordersInnerV | im.TableFlags_RowBg | im.TableFlags_SizingStretchProp | im.TableFlags_ScrollY
	if !im.BeginTable("##OverrideCompare", col_count, tbl_flags) do return false, false
	defer im.EndTable()

	im.TableSetupColumn("Property", {.WidthStretch}, 0.85)
	im.TableSetupColumn("Prefab Source", {.WidthStretch}, 1.0)
	im.TableSetupColumn("Override", {.WidthStretch}, 1.0)
	if show_row_actions {
		im.TableSetupColumn("##act", {.WidthFixed, .NoHeaderLabel}, 26)
	}
	im.TableSetupScrollFreeze(0, 1)
	im.TableHeadersRow()

	w := engine.ctx_world()
	switch item_kind {
	case .Modified_Property:
		live := engine.nested_override_live_handle(s, ns, target)
		is_comp := live != {} && live.type_key != .Transform
		base_key := live.type_key if is_comp else engine.INVALID_TYPE_KEY
		base := engine.nested_override_baseline(s, ns, target, base_key)

		live_ptr: rawptr
		live_tid: typeid
		if is_comp {
			live_ptr = engine.world_pool_get(w, live)
			live_tid = engine.get_typeid_by_type_key(live.type_key)
		} else if lt := engine.pool_get(&w.transforms, engine.Handle(obj_tH)); lt != nil {
			live_ptr = lt
			live_tid = typeid_of(engine.Transform)
		}

		for ri in item_rows {
			if ri < 0 || ri >= len(entries) do continue
			pp := entries[ri].property_path
			src_txt := engine.nested_override_field_value_text(base.ptr, base.tid, pp) if base.ok else "-"
			ov_txt := engine.nested_override_field_value_text(live_ptr, live_tid, pp) if live_ptr != nil else "-"
			im.PushIDInt(c.int(ri))
			diff_row(pp, src_txt, ov_txt)

			// Helper to keep the component/Transform selected when reverting 1 of N fields.
			keep_after_row_revert := len(item_rows) > 1
			rekey_selection :: proc(old_key, removed_ri: int, rows: []int) {
				if old_key < 0 do return // Transform node index stays valid while own_rows > 0
				next_key := old_key
				if removed_ri == old_key && len(rows) > 1 {
					next_key = rows[1] - 1
				} else if removed_ri < old_key {
					next_key = old_key - 1
				}
				if next_key != old_key {
					delete_key(&_overrides_selected, old_key)
					_overrides_selected[next_key] = true
				}
			}

			// Right-click on the property row: per-field Revert / Apply menu.
			if im.BeginPopupContextItem("##field_ctx") {
				single_set := make(map[int]bool, 1, context.temp_allocator)
				single_set[ri] = true
				im.TextDisabled("%s", strings.clone_to_cstring(pp, context.temp_allocator))
				im.Separator()
				if im.MenuItem("Revert") {
					_overrides_revert(s, ns, host_tH, entries, &single_set, keep_selection = keep_after_row_revert)
					if keep_after_row_revert do rekey_selection(key, ri, item_rows)
					im.EndPopup()
					im.PopID()
					return true, keep_after_row_revert
				}
				if _overrides_apply_menu(s, ns, host_tH, entries, &single_set, "Apply to '%s'") {
					if keep_after_row_revert do rekey_selection(key, ri, item_rows)
					im.EndPopup()
					im.PopID()
					return true, keep_after_row_revert
				}
				im.EndPopup()
			}

			// Compact inline Revert button in the trailing column.
			im.TableSetColumnIndex(3)
			if im.SmallButton(icons.ICON_MD_HISTORY + "##rev_row") {
				single_set := make(map[int]bool, 1, context.temp_allocator)
				single_set[ri] = true
				_overrides_revert(s, ns, host_tH, entries, &single_set, keep_selection = keep_after_row_revert)
				if keep_after_row_revert do rekey_selection(key, ri, item_rows)
				im.PopID()
				return true, keep_after_row_revert
			}
			widgets.tooltip(strings.clone_to_cstring(fmt.tprintf("Revert '%s' (right-click row to Apply)", pp), context.temp_allocator))
			im.PopID()
		}

	case .Added_Component:
		e := entries[item_rows[0]]
		comp_ptr: rawptr
		comp_tid: typeid
		if lt := engine.pool_get(&w.transforms, engine.Handle(obj_tH)); lt != nil {
			for c in lt.components {
				if raw := engine.world_pool_get(w, c.handle); raw != nil {
					if (cast(^engine.CompData)raw).local_id == e.local_id {
						comp_ptr = raw
						comp_tid = engine.get_typeid_by_type_key(c.handle.type_key)
						break
					}
				}
			}
		}
		fields := engine.nested_override_struct_fields(comp_ptr, comp_tid)
		if len(fields) == 0 {
			diff_row("Component", "(not in Prefab)", e.detail)
		} else {
			for f in fields {
				diff_row(f.name, "(not in Prefab)", f.value)
			}
		}

	case .Removed_Component:
		e := entries[item_rows[0]]
		base := engine.nested_override_baseline(s, ns, target, e.type_key)
		for &ov in ns.overrides {
			if !engine.pptr_equals(ov.target, target) do continue
			src_txt := engine.nested_override_field_value_text(base.ptr, base.tid, ov.property_path) if base.ok else "-"
			ov_txt := engine.nested_override_json_value_text(base.ptr, base.tid, ov.property_path, ov.value)
			diff_row(ov.property_path, src_txt, ov_txt, highlight_ov = false)
		}

	case .Added_Object:
		obj_name := entries[item_rows[0]].object_label
		diff_row("GameObject", "(not in Prefab)", obj_name)
		if lt := engine.pool_get(&w.transforms, engine.Handle(obj_tH)); lt != nil {
			for c in lt.components {
				if c.handle.type_key == engine.INVALID_TYPE_KEY do continue
				diff_row("Component", "", fmt.tprintf("%v", c.handle.type_key))
			}
		}

	case .Removed_Object:
		diff_row("GameObject", entries[item_rows[0]].object_label, "(Removed)")
	}
	return false, false
}
