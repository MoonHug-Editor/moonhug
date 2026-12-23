package scene_windows

// Replace Prefab: swaps one or more prefab instance roots with another prefab
// asset while preserving parent, sibling order, name, position, rotation,
// scale, and active state — all in one undo step (Ctrl+Z restores the old
// instance and all its overrides). Exposed via:
//   - GameObject / Hierarchy context menu -> "Replace Prefab..." (searchable picker)
//   - Alt-dropping a .scene asset onto a prefab instance root in the Hierarchy.

import "core:c"
import "core:fmt"
import "core:mem"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import im "moonhug:external/odin-imgui"
import "moonhug:libs/assets"
import "moonhug:libs/log"
import "moonhug:editor/icons"
import "moonhug:editor/inspector"
import "moonhug:editor/keymap"
import "moonhug:editor/session"
import "moonhug:editor/widgets"
import engine "moonhug:packages/engine"
import undo "moonhug:packages/engine/editor/undo"

@(private = "file")
_replace_prefab_pending: bool
@(private = "file")
_replace_prefab_filter: [128]byte
@(private = "file")
_replace_prefab_focus: bool

// Whether `tH` is a native (outermost) prefab instance root that can be
// replaced with another prefab asset.
@(private)
can_replace_prefab_handle :: proc(tH: engine.Transform_Handle) -> bool {
	if !_hierarchy_handle_valid(tH) do return false
	if _hierarchy_handle_is_root(tH) do return false
	w := engine.ctx_world()
	t := engine.pool_get(&w.transforms, engine.Handle(tH))
	if t == nil || t.scene == nil || t.nested_owned do return false
	ns := engine.scene_find_nested_scene_for_host(t.scene, tH)
	if ns == nil || ns.expand_parent != {} do return false
	if engine.nested_scene_is_root_variant(t.scene, ns) do return false
	return true
}

_can_replace_prefab :: proc() -> bool {
	found := false
	for h in session.top_level() {
		if !_hierarchy_handle_valid(h) do continue
		found = true
		if can_replace_prefab_handle(h) do return true
	}
	if !found do return keymap.disabled("Nothing is selected")
	return keymap.disabled("Select a prefab instance root to replace")
}

@(menu_item={path="GameObject/Replace Prefab...", order=-96, enabled=_can_replace_prefab, help="Replaces selected prefab instance(s) with another prefab asset, keeping transform and name"})
hierarchy_replace_prefab_menu :: proc() {
	if !_can_replace_prefab() do return
	_replace_prefab_pending = true
	_replace_prefab_focus = true
	mem.zero(&_replace_prefab_filter, len(_replace_prefab_filter))
}

// Replaces every eligible prefab instance root in `targets` with `new_guid` in
// a single undo step, preserving parent, sibling index, name, position,
// rotation, scale, and active state. Returns the newly created instance roots.
@(private)
replace_prefab_instances :: proc(targets: []engine.Transform_Handle, new_guid: engine.Asset_GUID) -> []engine.Transform_Handle {
	if len(targets) == 0 || new_guid == (engine.Asset_GUID{}) do return nil
	w := engine.ctx_world()

	g := undo.group_begin(len(targets) == 1 ? "Replace Prefab" : "Replace Prefabs")
	defer undo.group_end(&g)
	undo.record_selection_snapshot()

	results := make([dynamic]engine.Transform_Handle, context.temp_allocator)
	for src in targets {
		if !can_replace_prefab_handle(src) do continue
		t := engine.pool_get(&w.transforms, engine.Handle(src))
		if t == nil || t.scene == nil do continue
		scene := t.scene
		if scene.asset_guid != {} && scene.asset_guid == new_guid {
			log.warning("[Prefab] cannot replace with the open scene itself")
			continue
		}

		parent := engine.Transform_Handle(t.parent.handle)
		index := engine.transform_get_sibling_index(src)
		old_name := strings.clone(t.name, context.temp_allocator)
		old_pos := t.position
		old_rot := t.rotation
		old_scale := t.scale
		old_active := t.is_active

		inst := engine.scene_instantiate_guid_nested(new_guid, parent)
		if inst == {} {
			log.errorf("[Prefab] failed to instantiate replacement prefab %v", new_guid)
			continue
		}

		// Collect every scene reference pointing into `src` (the root, its
		// components of matching type, and matching named children) so we can
		// rebind them to `inst` inside the same undo step.
		inside := make(map[engine.Local_ID]bool, context.temp_allocator)
		inside_handles := make(map[engine.Handle]bool, context.temp_allocator)
		_subtree_ids(w, src, &inside, &inside_handles)
		moved := make(map[engine.Local_ID]engine.Local_ID, context.temp_allocator)
		_pair_replacement_trees(w, src, inst, &moved)
		others := make([dynamic]_Ref_Write, context.temp_allocator)
		_collect_writes_into_subtree(w, scene, &inside, &inside_handles, &moved, &others)

		undo.record_delete(src)

		// Place at the old sibling slot and copy the root transform + name.
		if it := engine.pool_get(&w.transforms, engine.Handle(inst)); it != nil {
			base_scale := it.scale
			base_active := it.is_active

			delete(it.name)
			it.name = strings.clone(old_name)
			it.position = old_pos
			it.rotation = old_rot
			it.scale = old_scale
			it.is_active = old_active

			// Record placement/name so they survive save/reload (hidden as
			// default root overrides), plus scale/is_active if they differ from
			// the new prefab's baseline.
			engine.nested_scene_record_override_for_host(scene, inst, it.local_id, "name", &it.name, typeid_of(string))
			engine.nested_scene_record_override_for_host(scene, inst, it.local_id, "position", &it.position, typeid_of([3]f32))
			engine.nested_scene_record_override_for_host(scene, inst, it.local_id, "rotation", &it.rotation, typeid_of([4]f32))
			if old_scale != base_scale {
				engine.nested_scene_record_override_for_host(scene, inst, it.local_id, "scale", &it.scale, typeid_of([3]f32))
			}
			if old_active != base_active {
				engine.nested_scene_record_override_for_host(scene, inst, it.local_id, "is_active", &it.is_active, typeid_of(bool))
			}
		}

		if pt := engine.pool_get(&w.transforms, engine.Handle(parent)); pt != nil && index >= 0 {
			at := -1
			for child, i in pt.children do if child.handle == engine.Handle(inst) do at = i
			if at >= 0 && at != index {
				entry := pt.children[at]
				ordered_remove(&pt.children, at)
				inject_at(&pt.children, min(index, len(pt.children)), entry)
			}
		}

		undo.record_create(inst, parent)

		// Rebind scene references that pointed to `src` onto `inst`.
		for wr in others {
			p, ok := inspector.inspect_comp(wr.comp)
			if !ok do continue
			fp, err := inspector.property(p, wr.path)
			if err != .None do continue
			if done, why := inspector.property_set_json(fp, wr.json, "Replace Prefab"); !done {
				log.warningf("[Prefab] a reference at %s was not moved to the replacement instance: %s", wr.path, why)
			}
		}

		append(&results, inst)
	}

	if len(results) == 0 do return nil
	undo.group_commit(&g)
	session.select_clear()
	for r in results do session.select_add(r)
	return results[:]
}

// Pairs `old` and `new` subtrees for reference remapping when replacing a
// prefab: roots always pair, components pair by matching TypeKey in order, and
// children pair by matching name in order.
@(private = "file")
_pair_replacement_trees :: proc(w: ^engine.World, old, new: engine.Transform_Handle, moved: ^map[engine.Local_ID]engine.Local_ID) {
	ot := engine.pool_get(&w.transforms, engine.Handle(old))
	nt := engine.pool_get(&w.transforms, engine.Handle(new))
	if ot == nil || nt == nil do return
	moved[ot.local_id] = nt.local_id

	used_comp := make([]bool, len(nt.components), context.temp_allocator)
	for oc in ot.components {
		for nc, j in nt.components {
			if used_comp[j] || nc.handle.type_key != oc.handle.type_key do continue
			used_comp[j] = true
			moved[oc.local_id] = nc.local_id
			break
		}
	}

	used_child := make([]bool, len(nt.children), context.temp_allocator)
	for och in ot.children {
		oct := engine.pool_get(&w.transforms, och.handle)
		if oct == nil do continue
		for nch, j in nt.children {
			if used_child[j] do continue
			nct := engine.pool_get(&w.transforms, nch.handle)
			if nct == nil || nct.name != oct.name do continue
			used_child[j] = true
			_pair_replacement_trees(w, engine.Transform_Handle(och.handle), engine.Transform_Handle(nch.handle), moved)
			break
		}
	}
}

@(private)
_draw_replace_prefab_popup :: proc() {
	if _replace_prefab_pending {
		im.OpenPopup("Replace Prefab###ReplacePrefabPicker")
		_replace_prefab_pending = false
	}

	center := im.GetMainViewport().WorkPos
	center.x += im.GetMainViewport().WorkSize.x * 0.5
	center.y += im.GetMainViewport().WorkSize.y * 0.5
	im.SetNextWindowPos(center, .Appearing, im.Vec2{0.5, 0.5})
	im.SetNextWindowSize(im.Vec2{440, 360}, .Appearing)

	open := true
	if !im.BeginPopupModal("Replace Prefab###ReplacePrefabPicker", &open, {}) do return
	defer im.EndPopup()

	// Collect current eligible targets.
	targets := make([dynamic]engine.Transform_Handle, context.temp_allocator)
	excluded_scene: engine.Asset_GUID
	w := engine.ctx_world()
	for h in session.top_level() {
		if !can_replace_prefab_handle(h) do continue
		append(&targets, h)
		if t := engine.pool_get(&w.transforms, engine.Handle(h)); t != nil && t.scene != nil {
			excluded_scene = t.scene.asset_guid
		}
	}

	if len(targets) == 0 {
		im.TextDisabled("No prefab instance selected.")
		if im.Button("Close") do im.CloseCurrentPopup()
		return
	}

	if len(targets) == 1 {
		tname := ""
		if t := engine.pool_get(&w.transforms, engine.Handle(targets[0])); t != nil do tname = t.name
		im.TextDisabled("Replace %s with:", strings.clone_to_cstring(tname, context.temp_allocator))
	} else {
		im.TextDisabled("Replace %d prefab instances with:", len(targets))
	}

	if _replace_prefab_focus {
		im.SetKeyboardFocusHere(0)
		_replace_prefab_focus = false
	}
	im.SetNextItemWidth(-1)
	im.InputTextWithHint("##replace_filter", "Search prefabs...", cstring(raw_data(_replace_prefab_filter[:])), c.size_t(len(_replace_prefab_filter)), {})
	query := strings.to_lower(strings.trim_space(string(cstring(raw_data(_replace_prefab_filter[:])))), context.temp_allocator)

	_Entry :: struct {
		path:       string,
		name:       string,
		guid:       engine.Asset_GUID,
		is_variant: bool,
	}
	items := make([dynamic]_Entry, context.temp_allocator)
	for path, raw_guid in assets.asset_db.path_to_guid {
		if !strings.has_suffix(path, ".scene") do continue
		g := engine.Asset_GUID(raw_guid)
		if excluded_scene != {} && g == excluded_scene do continue
		base := filepath.base(path)
		if query != "" {
			lo_path := strings.to_lower(path, context.temp_allocator)
			if !strings.contains(lo_path, query) do continue
		}
		is_var := false
		if info, ok := engine.asset_db_get_root_info(g); ok && info.is_variant {
			is_var = true
		}
		append(&items, _Entry{path = path, name = base, guid = g, is_variant = is_var})
	}
	slice.sort_by(items[:], proc(a, b: _Entry) -> bool {
		if a.name != b.name do return a.name < b.name
		return a.path < b.path
	})

	im.Separator()
	list_h := max(im.GetContentRegionAvail().y - im.GetFrameHeightWithSpacing() - 4, f32(80))
	if im.BeginChild("##replace_list", im.Vec2{0, list_h}, {}) {
		if len(items) == 0 {
			im.TextDisabled("No matching prefabs")
		}
		for item, i in items {
			im.PushIDInt(c.int(i))
			glyph := icons.ICON_MD_STACKS_VARIANT if item.is_variant else icons.ICON_MD_STACKS
			label := strings.clone_to_cstring(fmt.tprintf("%s  %s", glyph, item.name), context.temp_allocator)
			if im.Selectable(label, false) {
				replace_prefab_instances(targets[:], item.guid)
				im.CloseCurrentPopup()
			}
			if im.IsItemHovered() {
				widgets.tooltip(strings.clone_to_cstring(item.path, context.temp_allocator))
			}
			im.PopID()
		}
	}
	im.EndChild()

	if im.Button("Cancel", im.Vec2{100, 0}) || im.IsKeyPressed(.Escape) {
		im.CloseCurrentPopup()
	}
}
