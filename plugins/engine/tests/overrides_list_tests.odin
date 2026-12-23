package engine_tests

// The Overrides dropdown's model: nested_scene_list_overrides flattens all four
// record kinds into one displayable list, and nested_override_entry_revert
// removes whichever kind a row names.

import engine "moonhug:packages/engine"
import assets "moonhug:libs/assets"
import "core:strings"
import "core:testing"
import undo "moonhug:packages/engine/editor/undo"

@(test)
test_overrides_list_covers_every_record_kind :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_ov_list.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostDup.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	sprite_a := find_transform_named(&tc_mem.world, loaded, "SpriteA", true)
	testing.expect(t, sprite_a != {}, "nested SpriteA should resolve")
	if sprite_a == {} do return
	host_tH := engine.transform_immediate_nested_host(sprite_a)
	testing.expect(t, host_tH != {})
	if host_tH == {} do return

	ht := engine.pool_get(&tc_mem.world.transforms, engine.Handle(host_tH))
	if ht == nil do return
	ns := engine.scene_find_nested_scene_for_host(ht.scene, host_tH)
	testing.expect(t, ns != nil, "host should own a native NS")
	if ns == nil do return

	// HostDup.scene ships with a name override on the host, so the list is not
	// empty to begin with — measure against that baseline, not against zero.
	baseline := len(engine.nested_scene_list_overrides(loaded, ns))

	// 1. A field override.
	at := engine.pool_get(&tc_mem.world.transforms, engine.Handle(sprite_a))
	if at == nil do return
	delete(at.name)
	at.name = strings.clone("Renamed")
	_, rec_ok := engine.nested_scene_record_override_for_host(
		loaded, host_tH, at.local_id, "name", &at.name, typeid_of(string),
	)
	testing.expect(t, rec_ok, "recording a field override should succeed")

	// 2. An added object.
	added := engine.transform_new("ListedChild", sprite_a)
	testing.expect(t, added != {})

	// 3. A removed object.
	victim := find_transform_named(&tc_mem.world, loaded, "SpriteB", true)
	testing.expect(t, victim != {}, "nested SpriteB should resolve")
	if victim == {} do return
	vt := engine.pool_get(&tc_mem.world.transforms, engine.Handle(victim))
	if vt == nil do return
	victim_lid := vt.local_id
	engine.transform_destroy(victim)
	_, rm_ok := engine.nested_scene_record_object_removed(loaded, host_tH, victim_lid)
	testing.expect(t, rm_ok, "deleting prefab content should record a removal")

	// The added object is only captured on save, so round-trip to get all
	// four kinds onto the record set the way the editor would.
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))
	ns = engine.scene_find_nested_scene_for_host(ht.scene, host_tH)
	if ns == nil do return

	entries := engine.nested_scene_list_overrides(loaded, ns)
	testing.expectf(t, len(entries) >= baseline + 3,
		"expected %d baseline + 3 new rows, got %d", baseline, len(entries))

	kinds: map[engine.Override_Entry_Kind]int
	defer delete(kinds)
	for e in entries {
		kinds[e.kind] += 1
		testing.expectf(t, e.object_label != "", "every row needs an object label (kind %v)", e.kind)
		testing.expectf(t, e.detail != "", "every row needs a detail (kind %v)", e.kind)
	}
	testing.expect(t, kinds[.Modified_Property] > 0, "the field override must be listed")
	testing.expect(t, kinds[.Removed_Object] > 0, "the object removal must be listed")
	testing.expect(t, kinds[.Added_Object] > 0, "the object addition must be listed")
}

@(test)
test_overrides_revert_removes_only_the_named_record :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_ov_revert.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostDup.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	sprite_a := find_transform_named(&tc_mem.world, loaded, "SpriteA", true)
	if sprite_a == {} do return
	host_tH := engine.transform_immediate_nested_host(sprite_a)
	if host_tH == {} do return
	ht := engine.pool_get(&tc_mem.world.transforms, engine.Handle(host_tH))
	if ht == nil do return
	at := engine.pool_get(&tc_mem.world.transforms, engine.Handle(sprite_a))
	if at == nil do return

	// Two field overrides on the same object, so reverting one must leave the
	// other — the dropdown reverts per row, not per object.
	delete(at.name)
	at.name = strings.clone("Renamed")
	engine.nested_scene_record_override_for_host(
		loaded, host_tH, at.local_id, "name", &at.name, typeid_of(string),
	)
	at.is_active = false
	engine.nested_scene_record_override_for_host(
		loaded, host_tH, at.local_id, "is_active", &at.is_active, typeid_of(bool),
	)

	ns := engine.scene_find_nested_scene_for_host(ht.scene, host_tH)
	if ns == nil do return

	// The host carries its own name override from the fixture, so rows must be
	// matched on the TARGET too — SpriteA's source lid, not just the path.
	at_src_lid := at.local_id
	if src, has := ns.source_of_inst[at.local_id]; has do at_src_lid = src

	entries := engine.nested_scene_list_overrides(loaded, ns)
	before := len(entries)
	testing.expectf(t, before >= 2, "expected at least the 2 new rows, got %d", before)
	if before < 2 do return

	// Revert the "name" row specifically.
	victim_idx := -1
	for e, i in entries {
		if strings.compare(e.property_path, "name") == 0 && e.target.local_id == at_src_lid {
			victim_idx = i
		}
	}
	testing.expect(t, victim_idx >= 0, "SpriteA's name override should be listed")
	if victim_idx < 0 do return
	testing.expect(t, engine.nested_override_entry_revert(loaded, ns, entries[victim_idx]),
		"reverting a listed row should report success")

	after := engine.nested_scene_list_overrides(loaded, ns)
	testing.expectf(t, len(after) == before - 1,
		"exactly one row should go, %d -> %d", before, len(after))
	survived := false
	for e in after {
		if strings.compare(e.property_path, "is_active") == 0 do survived = true
	}
	testing.expect(t, survived, "the row that was NOT selected must survive")

	// Reverting the same row twice is a no-op, not a double free — the list the
	// UI holds can outlive the record when another revert lands first.
	testing.expect(t, !engine.nested_override_entry_revert(loaded, ns, entries[victim_idx]),
		"reverting an already-gone record should report false")
}

// Reverting from the dropdown must be undoable. It has no paired live-world
// command to lean on (unlike the property menu's Revert, which rides its
// Value_Command), so the record is rebuilt from a snapshot taken before the
// revert — including the heap payload of the structural kinds.
@(test)
test_overrides_dropdown_revert_is_undoable :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_ov_undo.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	u := new(undo.Undo_Stack)
	undo.init(u)
	undo.install(u)
	defer { undo.destroy(u); free(u) }

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostDup.scene")
	if loaded == nil do return
	tc_mem.scene = loaded

	sprite_a := find_transform_named(&tc_mem.world, loaded, "SpriteA", true)
	if sprite_a == {} do return
	host_tH := engine.transform_immediate_nested_host(sprite_a)
	if host_tH == {} do return
	ht := engine.pool_get(&tc_mem.world.transforms, engine.Handle(host_tH))
	if ht == nil do return
	at := engine.pool_get(&tc_mem.world.transforms, engine.Handle(sprite_a))
	if at == nil do return

	// A field override AND a structural one, so the group mixes kinds the way
	// "Revert Selected" over several rows does.
	delete(at.name)
	at.name = strings.clone("Renamed")
	engine.nested_scene_record_override_for_host(
		loaded, host_tH, at.local_id, "name", &at.name, typeid_of(string),
	)

	// A removed object: a structural record whose restore needs the snapshot.
	victim := find_transform_named(&tc_mem.world, loaded, "SpriteB", true)
	if victim == {} do return
	vt := engine.pool_get(&tc_mem.world.transforms, engine.Handle(victim))
	if vt == nil do return
	victim_lid := vt.local_id
	engine.transform_destroy(victim)
	engine.nested_scene_record_object_removed(loaded, host_tH, victim_lid)

	ns := engine.scene_find_nested_scene_for_host(ht.scene, host_tH)
	if ns == nil do return
	before := len(engine.nested_scene_list_overrides(loaded, ns))
	testing.expect(t, before > 0, "the removal should be listed")

	// Revert every row the way "Revert All" does. Field rows go through the
	// SAME path the property menu's Revert uses (a Value_Command wrapping the
	// live field), which is what makes redo restore the value too.
	entries := engine.nested_scene_list_overrides(loaded, ns)
	undo.begin_group_command(u)
	for i := len(entries) - 1; i >= 0; i -= 1 {
		e := entries[i]
		if e.kind == .Modified_Property {
			fp, ftid, owner, found := engine.nested_scene_find_revert_target(loaded, ns, e.target, e.property_path)
			snap := undo.override_removal_snapshot(ns, e.target, e.property_path)
			// The Value_Command is keyed by the object that CONTAINS the field,
			// which is the row's target, not the inspected object.
			if found do undo.push_pooled_owner(owner)
			scope := undo.edit_inspector_field_begin(fp, ftid, "Revert Override") if found else undo.Edit_Scope{}
			engine.nested_scene_revert_override(loaded, ns, e.target, e.property_path, fp)
			if found {
				undo.edit_end(&scope)
				undo.pop_owner()
			}
			undo.record_override_removed(loaded, host_tH, e.target.local_id, e.property_path, snap)
			continue
		}
		snap := engine.nested_override_snapshot(ns, e)
		if engine.nested_override_entry_revert(loaded, ns, e) {
			undo.record_dropdown_revert(loaded, host_tH, e.kind, e.target, e.property_path, nil, snap)
		} else {
			engine.nested_override_snapshot_destroy(&snap)
		}
	}
	undo.end_group_command(u, "Revert Override")

	ns = engine.scene_find_nested_scene_for_host(ht.scene, host_tH)
	if ns == nil do return
	testing.expect(t, len(engine.nested_scene_list_overrides(loaded, ns)) == 0,
		"Revert All should clear every row")

	testing.expect(t, undo.can_undo(u), "the revert must produce an undo step")
	undo.apply_undo(u)

	ns = engine.scene_find_nested_scene_for_host(ht.scene, host_tH)
	if ns == nil do return
	after := len(engine.nested_scene_list_overrides(loaded, ns))
	testing.expectf(t, after == before,
		"undo must restore every reverted record: %d -> 0 -> %d", before, after)

	// The VALUE must come back with the record, not just the bookkeeping —
	// otherwise the field reads as overridden while holding its baseline.
	at2 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(sprite_a))
	if at2 != nil {
		testing.expectf(t, strings.compare(at2.name, "Renamed") == 0,
			"undo must restore the overridden VALUE, got %q", at2.name)
	}

	// REDO must drop them again.
	testing.expect(t, undo.can_redo(u), "the revert must be redoable")
	undo.apply_redo(u)
	ns = engine.scene_find_nested_scene_for_host(ht.scene, host_tH)
	if ns == nil do return
	redone := len(engine.nested_scene_list_overrides(loaded, ns))
	testing.expectf(t, redone == 0,
		"redo must re-apply the revert: %d rows still present", redone)
	at3 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(sprite_a))
	if at3 != nil {
		testing.expectf(t, strings.compare(at3.name, "SpriteA") == 0,
			"redo must re-apply the reverted VALUE, got %q", at3.name)
	}
}

// The comparison view's left pane: the object's values as the PREFAB defines
// them. Must materialize a real typed instance for BOTH a transform and a
// component, and must report the PREFAB's value even when the live instance has
// been overridden — that difference is the whole point of the two panes.
@(test)
test_override_baseline_materializes_prefab_values :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_ov_baseline.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostDup.scene")
	if loaded == nil do return
	tc_mem.scene = loaded

	sprite_a := find_transform_named(&tc_mem.world, loaded, "SpriteA", true)
	if sprite_a == {} do return
	host_tH := engine.transform_immediate_nested_host(sprite_a)
	if host_tH == {} do return
	ht := engine.pool_get(&tc_mem.world.transforms, engine.Handle(host_tH))
	if ht == nil do return
	at := engine.pool_get(&tc_mem.world.transforms, engine.Handle(sprite_a))
	if at == nil do return
	ns := engine.scene_find_nested_scene_for_host(ht.scene, host_tH)
	if ns == nil do return

	src_lid := at.local_id
	if s2, has := ns.source_of_inst[at.local_id]; has do src_lid = s2
	target := engine.PPtr{guid = ns.source_prefab, local_id = src_lid}

	// TRANSFORM baseline: overriding the live name must NOT move the baseline.
	delete(at.name)
	at.name = strings.clone("Renamed")
	engine.nested_scene_record_override_for_host(
		loaded, host_tH, at.local_id, "name", &at.name, typeid_of(string),
	)

	base := engine.nested_override_baseline(loaded, ns, target)
	testing.expect(t, base.ok, "the transform baseline should materialize")
	if base.ok {
		bt := cast(^engine.Transform)base.ptr
		testing.expectf(t, strings.compare(bt.name, "SpriteA") == 0,
			"baseline must hold the PREFAB name, got %q", bt.name)
		testing.expect(t, base.tid == typeid_of(engine.Transform), "baseline names its type")
	}

	// COMPONENT baseline: SpriteA carries a Light in SpriteDup.scene.
	comp_key := engine.TypeKey.Light
	comp_h := engine.Handle{}
	for c in at.components {
		if c.handle.type_key == comp_key do comp_h = c.handle
	}
	testing.expect(t, comp_h != {}, "SpriteA should carry a Light")
	if comp_h == {} do return

	raw := engine.world_pool_get(&tc_mem.world, comp_h)
	testing.expect(t, raw != nil)
	if raw == nil do return
	comp_lid := (cast(^engine.CompData)raw).local_id
	comp_src := comp_lid
	if s2, has := ns.source_of_inst[comp_lid]; has do comp_src = s2

	cbase := engine.nested_override_baseline(
		loaded, ns, engine.PPtr{guid = ns.source_prefab, local_id = comp_src}, comp_key,
	)
	testing.expect(t, cbase.ok, "the component baseline should materialize")
	if cbase.ok {
		testing.expect(t, cbase.ptr != nil, "a component baseline needs backing memory")
		testing.expectf(t, cbase.tid == engine.get_typeid_by_type_key(comp_key),
			"the baseline must be typed as its component, got %v", cbase.tid)
	}

	// The live handle both panes key off must name the component, not its owner.
	live := engine.nested_override_live_handle(
		loaded, ns, engine.PPtr{guid = ns.source_prefab, local_id = comp_src},
	)
	testing.expectf(t, live.type_key == comp_key,
		"a component target must resolve to the component, got %v", live.type_key)
}

// The list shows one element per COMPONENT (or the transform), never per field:
// several changed transform fields read as a single "Transform" element, the way
// Unity groups overrides by component.
@(test)
test_override_tree_groups_rows_by_component :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_ov_group.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostDup.scene")
	if loaded == nil do return
	tc_mem.scene = loaded

	sprite_a := find_transform_named(&tc_mem.world, loaded, "SpriteA", true)
	if sprite_a == {} do return
	host_tH := engine.transform_immediate_nested_host(sprite_a)
	if host_tH == {} do return
	ht := engine.pool_get(&tc_mem.world.transforms, engine.Handle(host_tH))
	if ht == nil do return
	at := engine.pool_get(&tc_mem.world.transforms, engine.Handle(sprite_a))
	if at == nil do return

	// THREE separate transform-field overrides on one object.
	delete(at.name)
	at.name = strings.clone("Renamed")
	engine.nested_scene_record_override_for_host(
		loaded, host_tH, at.local_id, "name", &at.name, typeid_of(string),
	)
	at.position = {1, 2, 3}
	engine.nested_scene_record_override_for_host(
		loaded, host_tH, at.local_id, "position", &at.position, typeid_of([3]f32),
	)
	at.scale = {2, 2, 2}
	engine.nested_scene_record_override_for_host(
		loaded, host_tH, at.local_id, "scale", &at.scale, typeid_of([3]f32),
	)

	ns := engine.scene_find_nested_scene_for_host(ht.scene, host_tH)
	if ns == nil do return
	entries := engine.nested_scene_list_overrides(loaded, ns)
	nodes := engine.nested_scene_override_tree(loaded, ns, host_tH, entries)

	// Transform fields belong to the OBJECT element, not a "Transform" child —
	// the object row already represents the transform.
	found := false
	for node in nodes {
		if node.tH != sprite_a do continue
		found = true
		testing.expectf(t, len(node.own_rows) == 3,
			"all 3 transform fields attach to the object element, got %d", len(node.own_rows))
		for g in node.groups {
			testing.expectf(t, strings.compare(g.label, "Transform") != 0,
				"there must be no duplicate \"Transform\" child element")
			testing.expectf(t, g.kind != .Modified_Property || g.type_key != engine.INVALID_TYPE_KEY,
				"a field group must name a real component, got %v", g.type_key)
		}
	}
	testing.expect(t, found, "SpriteA should appear in the tree")
}

// An outermost prefab instance root owns its placement (position, rotation)
// and name — those are default root overrides and must not show as dirty in
// the Overrides list, Hierarchy bar, or Inspector, while scale and child
// overrides still show up.
@(test)
test_root_default_overrides_hidden_on_instance_root :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_root_default_ov.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostDup.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	sprite_a := find_transform_named(&tc_mem.world, loaded, "SpriteA", true)
	if sprite_a == {} do return
	host_tH := engine.transform_immediate_nested_host(sprite_a)
	if host_tH == {} do return
	ht := engine.pool_get(&tc_mem.world.transforms, engine.Handle(host_tH))
	if ht == nil do return
	ns := engine.scene_find_nested_scene_for_host(ht.scene, host_tH)
	if ns == nil do return

	// HostDup.scene ships with a root name override on the instance root; it
	// must NOT count as a visible override.
	testing.expect(t, len(ns.overrides) > 0, "fixture has a raw root name override")
	testing.expect(t, !engine.nested_scene_has_visible_overrides(loaded, ns),
		"root name override must be hidden as a default root override")
	testing.expect_value(t, len(engine.nested_scene_list_overrides(loaded, ns)), 0)

	// Recording position and rotation on the instance root also stays hidden.
	ht.position = {10, 20, 30}
	engine.nested_scene_record_override_for_host(
		loaded, host_tH, ht.local_id, "position", &ht.position, typeid_of([3]f32),
	)
	ht.rotation = {0, 0.7071, 0, 0.7071}
	engine.nested_scene_record_override_for_host(
		loaded, host_tH, ht.local_id, "rotation", &ht.rotation, typeid_of([4]f32),
	)
	testing.expect(t, !engine.nested_scene_has_visible_overrides(loaded, ns),
		"root position and rotation must also be hidden")
	testing.expect(t, engine.nested_scene_is_host_default_field(loaded, host_tH, host_tH, "position"))
	testing.expect(t, engine.nested_scene_is_host_default_field(loaded, host_tH, host_tH, "rotation"))
	testing.expect(t, engine.nested_scene_is_host_default_field(loaded, host_tH, host_tH, "name"))
	testing.expect(t, !engine.nested_scene_is_host_default_field(loaded, host_tH, host_tH, "scale"))

	// Root scale IS a real override.
	ht.scale = {2, 2, 2}
	engine.nested_scene_record_override_for_host(
		loaded, host_tH, ht.local_id, "scale", &ht.scale, typeid_of([3]f32),
	)
	testing.expect(t, engine.nested_scene_has_visible_overrides(loaded, ns),
		"root scale must be visible as an override")
	entries := engine.nested_scene_list_overrides(loaded, ns)
	testing.expect_value(t, len(entries), 1)
	if len(entries) == 1 {
		testing.expect(t, entries[0].property_path == "scale")
	}

	// Child position IS a real override.
	testing.expect(t, !engine.nested_scene_is_host_default_field(loaded, host_tH, sprite_a, "position"))
	at := engine.pool_get(&tc_mem.world.transforms, engine.Handle(sprite_a))
	if at == nil do return
	at.position = {1, 2, 3}
	engine.nested_scene_record_override_for_host(
		loaded, host_tH, at.local_id, "position", &at.position, typeid_of([3]f32),
	)
	entries = engine.nested_scene_list_overrides(loaded, ns)
	testing.expect_value(t, len(entries), 2)
}

// Removing a prefab component resolves back to its live owner Transform and
// original TypeKey so both the Inspector inline `(Removed)` bar and the
// Overrides diff table can display it.
@(test)
test_removed_component_resolves_owner_and_type :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_rm_comp_info.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostDup.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	sprite_a := find_transform_named(&tc_mem.world, loaded, "SpriteA", true)
	if sprite_a == {} do return
	host_tH := engine.transform_immediate_nested_host(sprite_a)
	if host_tH == {} do return
	ht := engine.pool_get(&tc_mem.world.transforms, engine.Handle(host_tH))
	at := engine.pool_get(&tc_mem.world.transforms, engine.Handle(sprite_a))
	if ht == nil || at == nil do return

	comp_h := engine.Handle{}
	for c in at.components {
		if c.handle.type_key == .Light do comp_h = c.handle
	}
	testing.expect(t, comp_h != {}, "SpriteA should carry a Light")
	if comp_h == {} do return

	raw := engine.world_pool_get(&tc_mem.world, comp_h)
	if raw == nil do return
	comp_lid := (cast(^engine.CompData)raw).local_id
	engine.transform_remove_comp(sprite_a, comp_h)
	_, rm_ok := engine.nested_scene_record_component_removed(loaded, host_tH, comp_lid)
	testing.expect(t, rm_ok, "recording component removal should succeed")

	ns := engine.scene_find_nested_scene_for_host(ht.scene, host_tH)
	if ns == nil do return
	entries := engine.nested_scene_list_overrides(loaded, ns)
	testing.expect_value(t, len(entries), 1)
	if len(entries) != 1 do return

	e := entries[0]
	testing.expect(t, e.kind == .Removed_Component)
	testing.expect(t, e.type_key == .Light)
	testing.expectf(t, e.object_label == "SpriteA", "expected owner SpriteA, got %q", e.object_label)

	owner_tH, owner_name, comp_name, tk, ok := engine.nested_override_removed_component_info(loaded, ns, e.target)
	testing.expect(t, ok, "removed component info should resolve")
	testing.expect(t, owner_tH == sprite_a, "owner_tH should point to SpriteA")
	testing.expectf(t, owner_name == "SpriteA", "expected owner_name SpriteA, got %q", owner_name)
	testing.expectf(t, comp_name == "Light", "expected comp_name Light, got %q", comp_name)
	testing.expect(t, tk == .Light)
}

// Reproduces: remove prefab component -> revert -> undo -> undo -> redo -> redo.
// Re-resolving while the component is removed drops its live lid from
// source_of_inst, so Record_Override_Command(.Comp_Removed) must carry the
// canonical source-prefab PPtr rather than re-deriving from source_of_inst,
// and Remove_Component_Command must preserve nested_owned on restore.
@(test)
test_removed_component_revert_undo_redo_cycle :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_rm_comp_cycle.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	u := new(undo.Undo_Stack)
	undo.init(u)
	undo.install(u)
	defer { undo.destroy(u); free(u) }

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostDup.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	count_lights :: proc(w: ^engine.World, s: ^engine.Scene) -> (count: int, nested_owned: bool) {
		sp := find_transform_named(w, s, "SpriteA", true)
		if sp == {} do return 0, false
		st := engine.pool_get(&w.transforms, engine.Handle(sp))
		if st == nil do return 0, false
		for c in st.components {
			if c.handle.type_key != .Light do continue
			count += 1
			if raw := engine.world_pool_get(w, c.handle); raw != nil {
				nested_owned = (cast(^engine.CompData)raw).nested_owned
			}
		}
		return
	}

	sprite_a := find_transform_named(&tc_mem.world, loaded, "SpriteA", true)
	if sprite_a == {} do return
	host_tH := engine.transform_immediate_nested_host(sprite_a)
	if host_tH == {} do return
	at := engine.pool_get(&tc_mem.world.transforms, engine.Handle(sprite_a))
	if at == nil do return

	comp_h := engine.Handle{}
	for c in at.components {
		if c.handle.type_key == .Light do comp_h = c.handle
	}
	if comp_h == {} do return
	comp_lid := (cast(^engine.CompData)engine.world_pool_get(&tc_mem.world, comp_h)).local_id

	// 1. Remove Light (matches window_inspector.odin).
	undo.record_remove_component(sprite_a, comp_h)
	_, rm_ok := engine.nested_scene_record_component_removed(loaded, host_tH, comp_lid)
	testing.expect(t, rm_ok)
	undo.record_component_removed_on_instance(loaded, host_tH, comp_lid)

	ns := engine.scene_find_nested_scene_for_host(loaded, host_tH)
	if ns == nil do return
	testing.expect_value(t, len(ns.removed_components), 1)
	testing.expect_value(t, len(engine.nested_scene_list_overrides(loaded, ns)), 1)
	c0, _ := count_lights(&tc_mem.world, loaded)
	testing.expect_value(t, c0, 0)

	// 2. Revert removed component (matches _overrides_revert).
	entries := engine.nested_scene_list_overrides(loaded, ns)
	testing.expect_value(t, len(entries), 1)
	if len(entries) != 1 do return
	undo.begin_group_command(u)
	snap := engine.nested_override_snapshot(ns, entries[0])
	testing.expect(t, engine.nested_override_entry_revert(loaded, ns, entries[0]))
	undo.record_dropdown_revert(loaded, host_tH, entries[0].kind, entries[0].target, entries[0].property_path, nil, snap)
	undo.end_group_command(u, "Revert Override")
	engine.nested_scene_resolve(host_tH)

	ns = engine.scene_find_nested_scene_for_host(loaded, host_tH)
	testing.expect_value(t, len(ns.removed_components), 0)
	testing.expect_value(t, len(engine.nested_scene_list_overrides(loaded, ns)), 0)
	c1, _ := count_lights(&tc_mem.world, loaded)
	testing.expect_value(t, c1, 1)

	// 3. Undo #1 (undo revert -> component removed again).
	testing.expect(t, undo.apply_undo(u))
	ns = engine.scene_find_nested_scene_for_host(loaded, host_tH)
	testing.expect_value(t, len(ns.removed_components), 1)
	testing.expect_value(t, len(engine.nested_scene_list_overrides(loaded, ns)), 1)
	c2, _ := count_lights(&tc_mem.world, loaded)
	testing.expect_value(t, c2, 0)

	// 4. Undo #2 (undo remove -> component restored, nested_owned preserved, 0 overrides).
	testing.expect(t, undo.apply_undo(u))
	ns = engine.scene_find_nested_scene_for_host(loaded, host_tH)
	testing.expect_value(t, len(ns.removed_components), 0)
	testing.expect_value(t, len(engine.nested_scene_list_overrides(loaded, ns)), 0)
	c3, no3 := count_lights(&tc_mem.world, loaded)
	testing.expect_value(t, c3, 1)
	testing.expect(t, no3, "restored prefab component must preserve nested_owned")

	// 5. Redo #1 (redo remove -> exactly 1 removal record, no bogus duplicate).
	testing.expect(t, undo.apply_redo(u))
	ns = engine.scene_find_nested_scene_for_host(loaded, host_tH)
	testing.expect_value(t, len(ns.removed_components), 1)
	testing.expect_value(t, len(engine.nested_scene_list_overrides(loaded, ns)), 1)
	c4, _ := count_lights(&tc_mem.world, loaded)
	testing.expect_value(t, c4, 0)

	// 6. Redo #2 (redo revert -> 0 overrides, 1 live Light).
	testing.expect(t, undo.apply_redo(u))
	ns = engine.scene_find_nested_scene_for_host(loaded, host_tH)
	testing.expect_value(t, len(ns.removed_components), 0)
	testing.expect_value(t, len(engine.nested_scene_list_overrides(loaded, ns)), 0)
	c5, _ := count_lights(&tc_mem.world, loaded)
	testing.expect_value(t, c5, 1)
}

// Removing a component that already had field overrides must NOT surface those
// field overrides as orphaned "lid N" rows alongside the "(Removed)" entry.
@(test)
test_removed_component_hides_its_orphaned_field_overrides :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_rm_comp_orphans.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostDup.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	sprite_a := find_transform_named(&tc_mem.world, loaded, "SpriteA", true)
	if sprite_a == {} do return
	host_tH := engine.transform_immediate_nested_host(sprite_a)
	if host_tH == {} do return
	at := engine.pool_get(&tc_mem.world.transforms, engine.Handle(sprite_a))
	if at == nil do return

	comp_h := engine.Handle{}
	for c in at.components {
		if c.handle.type_key == .Light do comp_h = c.handle
	}
	if comp_h == {} do return
	raw := engine.world_pool_get(&tc_mem.world, comp_h)
	if raw == nil do return
	light := cast(^engine.Light)raw
	comp_lid := light.local_id

	// 1. Create a field override on Light before removing it.
	light.enabled = false
	_, ov_ok := engine.nested_scene_record_override_for_host(
		loaded, host_tH, comp_lid, "base.enabled", &light.enabled, typeid_of(bool),
	)
	testing.expect(t, ov_ok)

	// 2. Remove Light.
	engine.transform_remove_comp(sprite_a, comp_h)
	_, rm_ok := engine.nested_scene_record_component_removed(loaded, host_tH, comp_lid)
	testing.expect(t, rm_ok)

	// 3. Only the Removed_Component entry should be listed (no orphaned "lid N" row).
	ns := engine.scene_find_nested_scene_for_host(loaded, host_tH)
	if ns == nil do return
	entries := engine.nested_scene_list_overrides(loaded, ns)
	testing.expect_value(t, len(entries), 1)
	if len(entries) == 1 {
		testing.expect(t, entries[0].kind == .Removed_Component)
		testing.expect(t, entries[0].type_key == .Light)
	}
}

// A prefab whose asset is missing from AssetDB at load time stays unresolved
// with its overrides preserved across save, and auto-relinks as soon as the
// asset reappears and is indexed.
@(test)
test_missing_prefab_preserved_on_save_and_auto_relinks :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	prefab_path := "moonhug/tests/fixtures/nested_scenes/SpriteDup.scene"
	prefab_guid_raw, gok := engine.asset_db_get_guid(prefab_path)
	testing.expect(t, gok)
	if !gok do return

	// Simulate the prefab being missing from AssetDB before the host scene loads.
	saved_path, had_path := assets.asset_db.guid_to_path[prefab_guid_raw]
	delete_key(&assets.asset_db.guid_to_path, prefab_guid_raw)
	delete_key(&assets.asset_db.path_to_guid, saved_path)

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_missing_prefab.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostDup.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	// The host scene loaded without SpriteDup: NS is marked missing and unresolved,
	// with its original overrides preserved.
	testing.expect(t, len(loaded.nested_scenes) > 0)
	if len(loaded.nested_scenes) == 0 do return
	ns := &loaded.nested_scenes[0]
	testing.expect(t, engine.nested_scene_is_missing(ns), "missing prefab should be flagged")
	testing.expect_value(t, ns.source_root_id, engine.Local_ID(0))
	ov_count := len(ns.overrides)
	testing.expect(t, ov_count > 0, "original overrides must be preserved while missing")
	testing.expect(t, find_transform_named(&tc_mem.world, loaded, "SpriteA", true) == {},
		"missing prefab children must not exist yet")

	// Saving while missing must preserve the NS record and its overrides.
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))
	testing.expect_value(t, len(loaded.nested_scenes[0].overrides), ov_count)

	// Restore the prefab into AssetDB and run the indexer — loaded scene must
	// auto-relink immediately without reloading.
	if had_path {
		assets.asset_db.guid_to_path[prefab_guid_raw] = saved_path
		assets.asset_db.path_to_guid[saved_path] = prefab_guid_raw
	}
	engine.asset_db_reindex(prefab_path)

	ns = &loaded.nested_scenes[0]
	testing.expect(t, !engine.nested_scene_is_missing(ns), "restored prefab should no longer be missing")
	testing.expect(t, ns.source_root_id != 0, "auto-relink should resolve source_root_id")
	testing.expect(t, find_transform_named(&tc_mem.world, loaded, "SpriteA", true) != {},
		"auto-relink should materialize prefab children immediately")
}
