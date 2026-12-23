package engine_tests

import "moonhug:packages/engine"
import asset_pipeline "moonhug:editor/assets"

import "core:fmt"
import "core:testing"
import "core:os"
import "core:strings"
import "core:encoding/json"
import "core:encoding/uuid"

// TestCtx/setup/teardown live in tests/common (importable by per-package
// test suites too) and are re-exported by bootstrap.odin.

// Authored lids are minted randomly (Unity's fileID model): nonzero, below
// 2^52, bit 52 clear (that bit tags composed instance lids), unique within
// the scene.
@(test)
test_new_lids_unique_and_in_authored_range :: proc(t: ^testing.T) {
	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	seen := make(map[engine.Local_ID]bool, context.temp_allocator)
	for _ in 0 ..< 1000 {
		lid := engine.scene_new_lid(tc_mem.scene)
		testing.expect(t, lid != 0, "lid must be nonzero")
		testing.expect(t, lid & engine.INSTANCE_LID_BIT == 0, "authored lid must not carry the instance bit")
		testing.expect(t, lid == (lid & engine.AUTHORED_LID_MASK), "authored lid must fit in 52 bits")
		testing.expect(t, !seen[lid], "minted lids must not repeat")
		seen[lid] = true
	}
}

// Sanity: a regular transform with no NestedScene records pointing at it must
// not be reported as a nested-scene host after save+reload. This is the user-
// visible symptom of the c.scene bug where Environment was mislabelled as a
// nested scene.
@(test)
test_save_reload_regular_transforms_not_marked_nested :: proc(t: ^testing.T) {
	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_no_nested_marking.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	rootH := engine.Transform_Handle(tc_mem.scene.root.handle)
	envH := engine.transform_new("Environment", rootH)
	otherH := engine.transform_new("Player", rootH)
	testing.expect(t, envH != {} && otherH != {})

	ok := engine.scene_save(tc_mem.scene, tc_mem.path)
	testing.expect(t, ok)
	if !ok do return

	loaded := engine.scene_load(tc_mem.path)
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	// No NestedScene records were ever added, so neither transform should
	// resolve as a nested host nor display the [nested scene] suffix.
	env_loaded := find_transform_named(&tc_mem.world, loaded, "Environment", false)
	other_loaded := find_transform_named(&tc_mem.world, loaded, "Player", false)
	testing.expect(t, env_loaded != {} && other_loaded != {})

	testing.expect(t, engine.scene_find_nested_scene_for_host(loaded, env_loaded) == nil,
		"Environment must not be reported as a nested-scene host")
	testing.expect(t, engine.scene_find_nested_scene_for_host(loaded, other_loaded) == nil,
		"Player must not be reported as a nested-scene host")
	testing.expect(t, !hierarchy_shows_nested_scene_suffix(&tc_mem.world, env_loaded),
		"hierarchy must not show nested-scene suffix on Environment")
	testing.expect(t, !hierarchy_shows_nested_scene_suffix(&tc_mem.world, other_loaded),
		"hierarchy must not show nested-scene suffix on Player")
}

@(test)
test_save_load_empty_scene :: proc(t: ^testing.T) {
	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_empty.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	ok := engine.scene_save(tc_mem.scene, tc_mem.path)
	testing.expect(t, ok, "scene_save should succeed")

	want_root_lid := engine.Local_ID(0)
	if rt := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_mem.scene.root.handle)); rt != nil {
		want_root_lid = rt.local_id
	}

	loaded := engine.scene_load(tc_mem.path)
	testing.expect(t, loaded != nil, "scene_load should return non-nil")
	if loaded == nil do return

	testing.expect_value(t, loaded.root.pptr.local_id, want_root_lid)

	tc_mem.scene = loaded
}

@(test)
test_save_load_scene_with_transform :: proc(t: ^testing.T) {
	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_transform.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	tH := engine.transform_new("Player")
	engine.scene_set_root(tc_mem.scene, tH)

	transform := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tH))
	transform.position = {1, 2, 3}
	transform.scale = {4, 5, 6}

	ok := engine.scene_save(tc_mem.scene, tc_mem.path)
	testing.expect(t, ok, "scene_save should succeed")

	loaded := engine.scene_load(tc_mem.path)
	testing.expect(t, loaded != nil, "scene_load should return non-nil")
	if loaded == nil do return
	tc_mem.scene = loaded

	testing.expect(t, loaded.root.pptr.local_id != 0, "root should be set")

	loaded_t := engine.pool_get(&tc_mem.world.transforms, loaded.root.handle)
	testing.expect(t, loaded_t != nil, "loaded Transform should exist in pool")
	if loaded_t == nil do return
	testing.expect_value(t, loaded_t.name, "Player")
	testing.expect_value(t, loaded_t.position, [3]f32{1, 2, 3})
	testing.expect_value(t, loaded_t.scale, [3]f32{4, 5, 6})
}

@(test)
test_save_load_scene_with_component :: proc(t: ^testing.T) {
	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_scene_component.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	tH := engine.transform_new("Player")
	engine.scene_set_root(tc_mem.scene, tH)

	_, lt := engine.transform_get_or_add_comp(tH, engine.Light)
	testing.expect(t, lt != nil, "Light should be added")
	if lt == nil do return
	lt.color = {1, 0, 0.5, 1}
	lt.enabled = true

	ok := engine.scene_save(tc_mem.scene, tc_mem.path)
	testing.expect(t, ok, "scene_save should succeed")

	loaded := engine.scene_load(tc_mem.path)
	testing.expect(t, loaded != nil, "scene_load should return non-nil")
	if loaded == nil do return
	tc_mem.scene = loaded

	testing.expect(t, loaded.root.pptr.local_id != 0, "root should be set")

	loaded_t := engine.pool_get(&tc_mem.world.transforms, loaded.root.handle)
	testing.expect(t, loaded_t != nil, "loaded Transform should exist in pool")
	if loaded_t == nil do return
	testing.expect_value(t, loaded_t.name, "Player")
	testing.expect_value(t, len(loaded_t.components), 1)

	_, loaded_lt := engine.transform_get_comp(engine.Transform_Handle(loaded.root.handle), engine.Light)
	testing.expect(t, loaded_lt != nil, "loaded Light should exist")
	if loaded_lt == nil do return
	testing.expect_value(t, loaded_lt.color, [4]f32{1, 0, 0.5, 1})
	testing.expect_value(t, loaded_lt.enabled, true)
	testing.expect(t, loaded_lt.owner == engine.Transform_Handle(loaded.root.handle), "Light owner should point to loaded transform")
}

@(test)
test_instantiate_twice_no_local_id_collision :: proc(t: ^testing.T) {
	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem)
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	parentH := engine.transform_new("Parent")
	childH := engine.transform_new("Child", parentH)
	_, lt := engine.transform_get_or_add_comp(childH, engine.Light)
	if lt == nil do return
	lt.color = {1, 0, 0, 1}
	lt.enabled = true

	data := engine.scene_copy_subtree(parentH)
	defer delete(data)
	testing.expect(t, len(data) > 0, "scene_copy_subtree should produce data")
	if len(data) == 0 do return

	rootH := engine.Transform_Handle(tc_mem.scene.root.handle)

	inst1 := engine.scene_paste_subtree(data, rootH)
	testing.expect(t, inst1 != {}, "first instantiate should succeed")

	inst2 := engine.scene_paste_subtree(data, rootH)
	testing.expect(t, inst2 != {}, "second instantiate should succeed")

	if inst1 == {} || inst2 == {} do return

	ids: map[engine.Local_ID]bool
	defer delete(ids)
	collision := false

	_collect_local_ids :: proc(w: ^engine.World, tH: engine.Transform_Handle, ids: ^map[engine.Local_ID]bool, collision: ^bool) {
		tr := engine.pool_get(&w.transforms, engine.Handle(tH))
		if tr == nil do return
		if tr.local_id in ids^ {
			collision^ = true
		}
		ids^[tr.local_id] = true
		for &c in tr.components {
			if c.local_id in ids^ {
				collision^ = true
			}
			ids^[c.local_id] = true
		}
		for child in tr.children {
			_collect_local_ids(w, engine.Transform_Handle(child.handle), ids, collision)
		}
	}

	_collect_local_ids(&tc_mem.world, inst1, &ids, &collision)
	_collect_local_ids(&tc_mem.world, inst2, &ids, &collision)

	testing.expect(t, !collision, "instantiating same subtree twice should not produce local_id collisions")
}

@(test)
test_instantiate_preserves_internal_cross_refs :: proc(t: ^testing.T) {
	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem)
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	parentH := engine.transform_new("Parent")
	c1H := engine.transform_new("Child1", parentH)
	_ = engine.transform_new("Child2", parentH)
	_, lt := engine.transform_get_or_add_comp(c1H, engine.Light)
	if lt == nil do return
	lt.enabled = true

	data := engine.scene_copy_subtree(parentH)
	defer delete(data)
	testing.expect(t, len(data) > 0, "copy should succeed")
	if len(data) == 0 do return

	rootH := engine.Transform_Handle(tc_mem.scene.root.handle)
	inst := engine.scene_paste_subtree(data, rootH)
	testing.expect(t, inst != {}, "paste should succeed")
	if inst == {} do return

	inst_t := engine.pool_get(&tc_mem.world.transforms, engine.Handle(inst))
	testing.expect(t, inst_t != nil, "instantiated root should exist")
	if inst_t == nil do return
	testing.expect_value(t, inst_t.name, "Parent")
	testing.expect_value(t, len(inst_t.children), 2)

	if len(inst_t.children) < 2 do return

	child1_h := inst_t.children[0].handle
	child2_h := inst_t.children[1].handle
	child1 := engine.pool_get(&tc_mem.world.transforms, child1_h)
	child2 := engine.pool_get(&tc_mem.world.transforms, child2_h)
	testing.expect(t, child1 != nil, "child1 should exist")
	testing.expect(t, child2 != nil, "child2 should exist")
	if child1 == nil || child2 == nil do return

	testing.expect_value(t, child1.name, "Child1")
	testing.expect_value(t, child2.name, "Child2")
	testing.expect_value(t, child1.parent.handle, engine.Handle(inst))
	testing.expect_value(t, child2.parent.handle, engine.Handle(inst))

	_, inst_lt := engine.transform_get_comp(engine.Transform_Handle(child1_h), engine.Light)
	testing.expect(t, inst_lt != nil, "instantiated Light should exist")
	if inst_lt == nil do return
	testing.expect_value(t, inst_lt.enabled, true)
	testing.expect(t, inst_lt.owner == engine.Transform_Handle(child1_h), "Light owner should point to instantiated child")
}

@(test)
test_scene_file_remap_produces_unique_ids :: proc(t: ^testing.T) {
	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem)
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	parentH := engine.transform_new("A")
	childH := engine.transform_new("B", parentH)
	_, lt := engine.transform_get_or_add_comp(childH, engine.Light)
	if lt == nil do return

	data := engine.scene_copy_subtree(parentH)
	defer delete(data)
	if len(data) == 0 do return

	sf: engine.SceneFile
	if err := json.unmarshal(data, &sf); err != nil do return
	defer engine.scene_file_destroy(&sf)

	original_root := sf.root
	original_ids: [dynamic]engine.Local_ID
	defer delete(original_ids)
	for &tr in sf.transforms {
		append(&original_ids, tr.local_id)
	}

	engine._scene_file_remap_local_ids(&sf, tc_mem.scene)

	testing.expect(t, sf.root != original_root, "root local_id should be remapped")

	for tr, i in sf.transforms {
		testing.expect(t, tr.local_id != original_ids[i], "transform local_id should change after remap")
	}

	seen: map[engine.Local_ID]bool
	defer delete(seen)
	unique := true
	for tr in sf.transforms {
		if tr.local_id in seen { unique = false }
		seen[tr.local_id] = true
	}
	// Component records are guid-tagged json values;
	// their lids ride each transform's components list.
	for tr in sf.transforms {
		for c in tr.components {
			if c.local_id in seen { unique = false }
			seen[c.local_id] = true
		}
	}
	testing.expect(t, unique, "all remapped ids should be unique")
}

// nested_scene_revert_override is the user-facing "revert" UX: drop a specific
// override and restore the field to the baked base value. End-to-end coverage:
// modify a nested-owned transform, save (captures the override), reload (so the
// override lives in NestedScene.overrides), call revert, then assert the
// override is gone AND the live field has snapped back to the prefab's base.
@(test)
test_revert_override_restores_base_value :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_revert_override.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	// Use TestB directly (not TestA) so there is exactly one TransformC in the
	// world. nested_scene_revert_override walks the transform pool by local_id,
	// and TestA produces two TransformC instances which makes the test
	// ambiguous in a way unrelated to the revert path itself.
	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestB.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_c := find_transform_named(&tc_mem.world, loaded, "TestC", false)
	transform_c_h := find_nested_named_under_host(&tc_mem.world, loaded, host_c, "TransformC")
	testing.expect(t, host_c != {} && transform_c_h != {})
	if host_c == {} || transform_c_h == {} do return

	// Mutate the nested transform's position so a "position" override is
	// produced on save.
	t_c := engine.pool_get(&tc_mem.world.transforms, engine.Handle(transform_c_h))
	testing.expect(t, t_c != nil)
	if t_c == nil do return
	t_c.position = {99, 99, 99}

	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	// Sanity-check: the on-disk file must carry the new override.
	{
		sf, fok := engine.scene_file_load(tc_mem.path)
		testing.expect(t, fok)
		on_disk_has_pos := false
		if fok {
			for ns2 in sf.nested_scenes {
				for ov in ns2.overrides {
					if ov.target.local_id == 2 && strings.compare(ov.property_path, "position") == 0 {
						on_disk_has_pos = true
						break
					}
				}
				if on_disk_has_pos do break
			}
			engine.scene_file_destroy(&sf)
		}
		testing.expect(t, on_disk_has_pos, "saved file should contain the position override on local_id=2")
	}

	// Reload from disk so the override comes through the same path the editor
	// uses when re-entering a saved scene. _scene_load_single unloads `loaded`.
	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	host_c2 := find_transform_named(&tc_mem.world, reloaded, "TestC", false)
	transform_c_h2 := find_nested_named_under_host(&tc_mem.world, reloaded, host_c2, "TransformC")
	testing.expect(t, host_c2 != {} && transform_c_h2 != {})
	if host_c2 == {} || transform_c_h2 == {} do return

	t_c2 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(transform_c_h2))
	testing.expect(t, t_c2 != nil)
	if t_c2 == nil do return
	testing.expect_value(t, t_c2.position, [3]f32{99, 99, 99})

	// The position override lives on whichever NestedScene record diffed
	// against TestC's prefab — that's the inner record (TestB-instance hosts
	// TestC, so the diff vs TestC.scene yields the override). Find it.
	owning_ns: ^engine.NestedScene
	owning_target: engine.PPtr
	for &ns_iter in reloaded.nested_scenes {
		for ov in ns_iter.overrides {
			if ov.target.local_id == 2 && strings.compare(ov.property_path, "position") == 0 {
				owning_ns = &ns_iter
				owning_target = ov.target
				break
			}
		}
		if owning_ns != nil do break
	}
	testing.expect(t, owning_ns != nil, "expected some NestedScene to own the position override after reload")
	if owning_ns == nil do return

	engine.nested_scene_revert_override(reloaded, owning_ns, owning_target, "position")

	for ov in owning_ns.overrides {
		testing.expect(t, !(ov.target.local_id == 2 && strings.compare(ov.property_path, "position") == 0),
			"override should be removed after revert")
	}

	// TransformC's base position in TestC.scene is {7, 8, 9}.
	testing.expect_value(t, t_c2.position, [3]f32{7, 8, 9})
}

// Regression: with multiple instances of the same nested prefab in a scene
// (TestA hosts TestB twice), reverting an override on one instance must not
// touch the same-local_id transform owned by the other instance. The previous
// implementation walked the whole transform pool by local_id and would clobber
// whichever match it found first.
@(test)
test_revert_override_scoped_to_owning_instance :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_revert_scope.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_b1 := find_transform_named(&tc_mem.world, loaded, "TestB", false)
	host_b2 := find_transform_named(&tc_mem.world, loaded, "TestB2", false)
	testing.expect(t, host_b1 != {} && host_b2 != {})
	if host_b1 == {} || host_b2 == {} do return

	tc1 := find_nested_named_under_host(&tc_mem.world, loaded, host_b1, "TransformC")
	tc2 := find_nested_named_under_host(&tc_mem.world, loaded, host_b2, "TransformC")
	testing.expect(t, tc1 != {} && tc2 != {} && tc1 != tc2)
	if tc1 == {} || tc2 == {} do return

	t_c1 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc1))
	t_c2 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc2))
	if t_c1 == nil || t_c2 == nil do return

	// Mutate both, save, and reload so deep overrides are written and re-read.
	t_c1.position = {11, 11, 11}
	t_c2.position = {22, 22, 22}
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	host_b1r := find_transform_named(&tc_mem.world, reloaded, "TestB", false)
	host_b2r := find_transform_named(&tc_mem.world, reloaded, "TestB2", false)
	testing.expect(t, host_b1r != {} && host_b2r != {})
	if host_b1r == {} || host_b2r == {} do return

	tc1r := find_nested_named_under_host(&tc_mem.world, reloaded, host_b1r, "TransformC")
	tc2r := find_nested_named_under_host(&tc_mem.world, reloaded, host_b2r, "TransformC")
	testing.expect(t, tc1r != {} && tc2r != {} && tc1r != tc2r)
	if tc1r == {} || tc2r == {} do return

	t_c1r := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc1r))
	t_c2r := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc2r))
	if t_c1r == nil || t_c2r == nil do return
	testing.expect_value(t, t_c1r.position, [3]f32{11, 11, 11})
	testing.expect_value(t, t_c2r.position, [3]f32{22, 22, 22})

	// Per plugins/engine/docs/PrefabsSpec.md §3.2: overrides live at the root scene level only.
	// The TestA-1 → TestB-1 deep override on TransformC.position is stored on
	// the native (root-scene) NS for TestB-1 with target.guid == TestC's guid.
	// After XOR projection target.local_id is no longer the literal TransformC
	// lid (2); match by guid only and let the round-trip below verify the
	// resolution.
	guid_c, _ := uuid.read("ee7d67e6-2c06-41a5-a1f2-3b021b642202")
	guid_c_a := engine.Asset_GUID(guid_c)
	owning_ns: ^engine.NestedScene
	owning_target: engine.PPtr
	for &ns_iter in reloaded.nested_scenes {
		if ns_iter.expand_parent != {} do continue
		if engine.nested_scene_resolve_host_handle(reloaded, &ns_iter) != host_b1r do continue
		for ov in ns_iter.overrides {
			if strings.compare(ov.property_path, "position") != 0 do continue
			if ov.target.guid != guid_c_a do continue
			owning_ns = &ns_iter
			owning_target = ov.target
			break
		}
		if owning_ns != nil do break
	}
	testing.expect(t, owning_ns != nil)
	if owning_ns == nil do return

	engine.nested_scene_revert_override(reloaded, owning_ns, owning_target, "position", &t_c1r.position)

	// TestB-1's TransformC should snap back to TestB's baked base ([50,50,50],
	// the value TestB.scene's own NS-for-C override applies to TransformC);
	// TestB-2's TransformC must remain at the unrelated {22,22,22} since the
	// revert was scoped to TestB-1's instance.
	testing.expect_value(t, t_c1r.position, [3]f32{50, 50, 50})
	testing.expect_value(t, t_c2r.position, [3]f32{22, 22, 22})
}

@(test)
test_revert_nested_light_respects_transform_scope_for_duplicate_comp_local_ids :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_dup_light_revert_scope.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostDup.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	guid_sprite, ge := uuid.read("a1000000-0000-4000-8000-000000000001")
	testing.expect(t, ge == nil)
	if ge != nil do return
	g_asset := engine.Asset_GUID(guid_sprite)

	slot_h := find_transform_named(&tc_mem.world, loaded, "Slot", false)
	a_h := find_nested_named_under_host(&tc_mem.world, loaded, slot_h, "SpriteA")
	b_h := find_nested_named_under_host(&tc_mem.world, loaded, slot_h, "SpriteB")
	testing.expect(t, slot_h != {} && a_h != {} && b_h != {})
	if slot_h == {} || a_h == {} || b_h == {} do return

	_, lt_a := engine.transform_get_comp(a_h, engine.Light)
	_, lt_b := engine.transform_get_comp(b_h, engine.Light)
	testing.expect(t, lt_a != nil && lt_b != nil)
	if lt_a == nil || lt_b == nil do return

	owning_ns: ^engine.NestedScene
	for &ns in loaded.nested_scenes {
		if ns.source_prefab != g_asset do continue
		if engine.nested_scene_resolve_host_handle(loaded, &ns) != slot_h do continue
		owning_ns = &ns
		break
	}
	testing.expect(t, owning_ns != nil)
	if owning_ns == nil do return

	// Override targets are SOURCE-namespace lids; live entities carry composed
	// instance lids. Forge a live-lid duplicate anyway — the composed-id bimap
	// must still bind the revert to exactly the targeted component.
	dup_lid, dup_ok := owning_ns.source_of_inst[lt_a.local_id]
	testing.expect(t, dup_ok, "live light lid should be in the instance correspondence map")
	if !dup_ok do return
	lt_b.local_id = lt_a.local_id
	lt_a.color = {0.9, 0.4, 0.1, 1}

	ov_val: json.Value
	json_err := json.unmarshal_string("[0.9,0.4,0.1,1]", &ov_val)
	testing.expect(t, json_err == nil)
	if json_err != nil do return
	defer json.destroy_value(ov_val)
	dup_target := engine.PPtr{guid = g_asset, local_id = dup_lid}
	append(
		&owning_ns.overrides,
		engine.Override{target = dup_target, property_path = strings.clone("color"), value = json.clone_value(ov_val)},
	)

	engine.nested_scene_revert_override(loaded, owning_ns, dup_target, "color", rawptr(&lt_a.color))

	testing.expect_value(t, lt_a.color, [4]f32{1, 0, 0, 1})
	testing.expect_value(t, lt_b.color, [4]f32{0, 1, 0, 1})
}

// Per plugins/engine/docs/PrefabsSpec.md §3.2, an outer prefab's overrides on its inner prefab
// are "baked" into the inner content as the parent scene sees it — they're
// opaque from the root scene's perspective. So when the root scene records
// its own override on top and the user later reverts it, the live value must
// snap back to the BAKED state (outer prefab's overrides applied), not to
// the inner prefab's raw on-disk content.
//
// TestB.scene overrides TransformC's position to [50,50,50] on its TestC NS,
// so opening TestA shows TransformC at [50,50,50] (TestB-baked) — even though
// TestC.scene's base says [7,8,9]. This test layers a TestA-level deep override
// on top, reverts it, and asserts the value snaps to TestB-baked, not TestC-base.
@(test)
test_revert_uses_outer_prefab_baked_base :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_revert_baked.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_b1 := find_transform_named(&tc_mem.world, loaded, "TestB", false)
	testing.expect(t, host_b1 != {})
	if host_b1 == {} do return

	tc := find_nested_named_under_host(&tc_mem.world, loaded, host_b1, "TransformC")
	testing.expect(t, tc != {})
	if tc == {} do return

	t_tc := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc))
	testing.expect(t, t_tc != nil)
	if t_tc == nil do return
	// Sanity: TestB's NS-for-C override (position=[50,50,50] on lid=2) must
	// already be applied to the live TransformC inside TestB's expansion.
	testing.expect_value(t, t_tc.position, [3]f32{50, 50, 50})

	// Layer a TestA-level deep override on top.
	t_tc.position = {99, 99, 99}
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	host_b1r := find_transform_named(&tc_mem.world, reloaded, "TestB", false)
	if host_b1r == {} do return
	tcr := find_nested_named_under_host(&tc_mem.world, reloaded, host_b1r, "TransformC")
	testing.expect(t, tcr != {})
	if tcr == {} do return

	t_tcr := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tcr))
	testing.expect(t, t_tcr != nil)
	if t_tcr == nil do return
	testing.expect_value(t, t_tcr.position, [3]f32{99, 99, 99})

	// Locate the native NS for TestB-1 and the deep override. After XOR
	// projection target.local_id is no longer the literal TransformC lid;
	// match by guid.
	guid_c, _ := uuid.read("ee7d67e6-2c06-41a5-a1f2-3b021b642202")
	guid_c_a := engine.Asset_GUID(guid_c)
	owning_ns: ^engine.NestedScene
	owning_target: engine.PPtr
	for &ns_iter in reloaded.nested_scenes {
		if ns_iter.expand_parent != {} do continue
		if engine.nested_scene_resolve_host_handle(reloaded, &ns_iter) != host_b1r do continue
		for ov in ns_iter.overrides {
			if strings.compare(ov.property_path, "position") != 0 do continue
			if ov.target.guid != guid_c_a do continue
			owning_ns = &ns_iter
			owning_target = ov.target
			break
		}
		if owning_ns != nil do break
	}
	testing.expect(t, owning_ns != nil)
	if owning_ns == nil do return

	engine.nested_scene_revert_override(reloaded, owning_ns, owning_target, "position", &t_tcr.position)

	// Revert must snap to the OUTER-prefab baked state. TestB's NS-for-C sets
	// position=[50,50,50], so the baked value the root scene sees is [50,50,50],
	// not TestC.scene's raw base [7,8,9].
	testing.expect_value(t, t_tcr.position, [3]f32{50, 50, 50})
}

// Inspector-marking regression: when the user opens a root scene that nests a
// chain of prefabs, fields modified inside the deeper prefab levels must be
// flagged as overridden in the inspector. Picking the OUTER native host's NS
// (as `transform_nested_enclosing_host` would) misses overrides that live on
// the inner NS records distributed during resolve. The inspector now uses
// `transform_immediate_nested_host`, which returns the nested-owned host that
// directly encloses the inspected element — that NS is the one that owns the
// matching override.
@(test)
test_inspector_marks_inner_nested_override :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem)
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_b1 := find_transform_named(&tc_mem.world, loaded, "TestB", false)
	testing.expect(t, host_b1 != {})
	if host_b1 == {} do return

	// TransformC is uniquely named and lives one nesting level deeper than
	// TestB's host (it's owned by the inner TestC NS).
	tc := find_nested_named_under_host(&tc_mem.world, loaded, host_b1, "TransformC")
	testing.expect(t, tc != {})
	if tc == {} do return

	// transform_find_nested_host walks past the inner host and returns the
	// outermost native host (TestB). transform_immediate_nested_host stops at
	// the FIRST host ancestor — the inner TestC host whose NS holds C-level
	// overrides.
	outer := engine.transform_find_nested_host(tc)
	immediate := engine.transform_immediate_nested_host(tc)
	testing.expect(t, outer == host_b1, "outer host should be TestB")
	testing.expect(t, immediate != {} && immediate != host_b1,
		"immediate host must differ from outer (must be the inner TestC host)")
	if immediate == {} || immediate == host_b1 do return

	im_t := engine.pool_get(&tc_mem.world.transforms, engine.Handle(immediate))
	testing.expect(t, im_t != nil && im_t.nested_owned,
		"the immediate host is itself nested-owned (it lives inside TestB's expansion)")

	outer_ns := engine.scene_find_nested_scene_for_host(loaded, outer)
	inner_ns := engine.scene_find_nested_scene_for_host(loaded, immediate)
	testing.expect(t, outer_ns != nil && inner_ns != nil && outer_ns != inner_ns,
		"outer and inner host transforms must resolve to distinct NS records")
	if outer_ns == nil || inner_ns == nil do return

	// TestB.scene pre-applies a "name" override (target lid=1) on its TestC NS.
	// That override is distributed onto the inner NS during resolve and must
	// be reachable from the inspector via the inner host — not the outer one.
	tgt_c := engine.PPtr{guid = inner_ns.source_prefab, local_id = 1}
	testing.expect(t, !engine.nested_scene_has_override(outer_ns, tgt_c, "name"),
		"outer NS should NOT carry the C-level override (target lid is in C's namespace)")
	testing.expect(t, engine.nested_scene_has_override(inner_ns, tgt_c, "name"),
		"inner NS must report the C-level override under target=1")
}

// Verifies the 4-level chain (TestA → TestB → TestC → TestD): an override on
// TransformD inside TestB→TestC→TestD must be lifted all the way up to TestA's
// outer NS as a chain-encoded breadcrumb, and round-tripped back on reload.
// Before scene_path was added the propagation gave up past one inner level so
// these overrides were silently dropped.
@(test)
test_deep_override_4_level_chain :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_deep4.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_b1 := find_transform_named(&tc_mem.world, loaded, "TestB", false)
	testing.expect(t, host_b1 != {})
	if host_b1 == {} do return

	tc_under_b1 := find_nested_named_under_host(&tc_mem.world, loaded, host_b1, "TestC")
	testing.expect(t, tc_under_b1 != {})
	if tc_under_b1 == {} do return

	// TransformD lives one level below TestC's host, inside TestD's expansion.
	// find_nested_named_under_host scopes by `transform_find_nested_host` which
	// returns the nearest non-nested-owned host above — that's still host_b1.
	td := find_nested_named_under_host(&tc_mem.world, loaded, host_b1, "TransformD")
	testing.expect(t, td != {})
	if td == {} do return

	t_d := engine.pool_get(&tc_mem.world.transforms, engine.Handle(td))
	testing.expect(t, t_d != nil)
	if t_d == nil do return

	want_pos := [3]f32{77, 88, 99}
	t_d.position = want_pos
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	// Inspect the saved file: an override on the outer NS must directly carry
	// target.guid = TestD's guid (Unity-style — no breadcrumb indirection).
	{
		guid_d, _ := uuid.read("9d8c54a0-6f5b-4d0e-9b8a-1a2c3d4e5f60")
		guid_d_a := engine.Asset_GUID(guid_d)

		sf, fok := engine.scene_file_load(tc_mem.path)
		testing.expect(t, fok)
		if !fok do return
		defer engine.scene_file_destroy(&sf)

		found := false
		outer: for &ns in sf.nested_scenes {
			for ov in ns.overrides {
				if ov.target.guid == guid_d_a {
					found = true
					break outer
				}
			}
		}
		testing.expect(t, found,
			"saved file must contain an override targeting TestD's prefab guid")
	}

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	host_b1r := find_transform_named(&tc_mem.world, reloaded, "TestB", false)
	tdr := find_nested_named_under_host(&tc_mem.world, reloaded, host_b1r, "TransformD")
	testing.expect(t, host_b1r != {} && tdr != {})
	if host_b1r == {} || tdr == {} do return

	t_dr := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tdr))
	testing.expect(t, t_dr != nil)
	if t_dr == nil do return
	testing.expect_value(t, t_dr.position, want_pos)
}

@(test)
test_save_nested_b_to_c_writes_overrides_for_modified_c :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_nested_bc_override.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene")
	testing.expect(t, loaded != nil, "TestA load failed")
	if loaded == nil do return
	tc_mem.scene = loaded

	guid_c, guid_err := uuid.read("ee7d67e6-2c06-41a5-a1f2-3b021b642202")
	testing.expect(t, guid_err == nil)
	if guid_err != nil do return
	guid_asset := engine.Asset_GUID(guid_c)

	host_b := find_transform_named(&tc_mem.world, loaded, "TestB", false)
	transform_c_h := find_nested_named_under_host(&tc_mem.world, loaded, host_b, "TransformC")
	testing.expect(t, host_b != {} && transform_c_h != {}, "expected TestB host and nested TransformC")
	if host_b == {} || transform_c_h == {} do return

	t_c := engine.pool_get(&tc_mem.world.transforms, engine.Handle(transform_c_h))
	testing.expect(t, t_c != nil)
	if t_c == nil do return
	want_pos := [3]f32{10.25, 20.5, 30.75}
	t_c.position = want_pos

	ok := engine.scene_save(loaded, tc_mem.path)
	testing.expect(t, ok, "scene_save failed")
	if !ok do return

	// On disk: the deep override should be persisted on the outer TestB NS
	// directly carrying (target.guid = TestC GUID, target.local_id = projected
	// lid). Unity-style: the breadcrumb indirection is gone — the override
	// target is the PPtr itself.
	sf, file_ok := engine.scene_file_load(tc_mem.path)
	testing.expect(t, file_ok)
	if !file_ok do return
	defer engine.scene_file_destroy(&sf)

	deep_ok := false
	for ns in sf.nested_scenes {
		for ov in ns.overrides {
			if ov.target.guid != guid_asset do continue
			if strings.compare(ov.property_path, "position") != 0 do continue
			if override_vec3_matches(ov.value, want_pos) {
				deep_ok = true
				break
			}
		}
		if deep_ok do break
	}
	testing.expect(t, deep_ok,
		"saved file should contain a deep override on the outer NS keyed by (TestC guid, projected lid)")

	// Round-trip: reload the saved file and verify TransformC's position is
	// the edited value, not TestC.scene's base value.
	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil, "reload after save failed")
	if reloaded == nil do return
	tc_mem.scene = reloaded

	host_b2 := find_transform_named(&tc_mem.world, reloaded, "TestB", false)
	tc_h2 := find_nested_named_under_host(&tc_mem.world, reloaded, host_b2, "TransformC")
	testing.expect(t, host_b2 != {} && tc_h2 != {}, "expected TestB+TransformC after reload")
	if host_b2 == {} || tc_h2 == {} do return

	t_c2 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_h2))
	testing.expect(t, t_c2 != nil)
	if t_c2 == nil do return
	testing.expect_value(t, t_c2.position, want_pos)
}

// Pins design intent: when the same inner prefab is instantiated twice at
// depth >= 2 (TestA → {TestB-1, TestB-2}, both wrapping TestB → TestC), deep
// overrides on TransformC must project to distinct breadcrumbs per outer
// instance. The XOR projection key is each NS's local_id_in_parent, which
// differs across the two TestB instances; so the two TransformC targets in
// TestA's namespace resolve to different transforms, and edits to one do not
// bleed into the other across save/reload.
@(test)
test_deep_override_disambiguates_duplicate_inner_prefab :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_dup_disambig.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_b1 := find_transform_named(&tc_mem.world, loaded, "TestB", false)
	host_b2 := find_transform_named(&tc_mem.world, loaded, "TestB2", false)
	testing.expect(t, host_b1 != {} && host_b2 != {})
	if host_b1 == {} || host_b2 == {} do return

	tc1 := find_nested_named_under_host(&tc_mem.world, loaded, host_b1, "TransformC")
	tc2 := find_nested_named_under_host(&tc_mem.world, loaded, host_b2, "TransformC")
	testing.expect(t, tc1 != {} && tc2 != {} && tc1 != tc2,
		"two TestB instances must yield distinct TransformC handles")
	if tc1 == {} || tc2 == {} do return

	t_c1 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc1))
	t_c2 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc2))
	if t_c1 == nil || t_c2 == nil do return

	want1 := [3]f32{101, 102, 103}
	want2 := [3]f32{201, 202, 203}
	t_c1.position = want1
	t_c2.position = want2
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	// Inspect the saved file: each TestB instance owns its own NS record,
	// and each carries its own deep override on TransformC.position. The
	// disambiguation comes from the OWNING NS (scene_instance in Unity terms),
	// not from the target PPtr alone — two instances of the same prefab will
	// produce identical `target` values, just stored on different NS records.
	{
		guid_c, _ := uuid.read("ee7d67e6-2c06-41a5-a1f2-3b021b642202")
		guid_c_a := engine.Asset_GUID(guid_c)

		sf, fok := engine.scene_file_load(tc_mem.path)
		testing.expect(t, fok)
		if !fok do return
		defer engine.scene_file_destroy(&sf)

		owning_ns_count := 0
		for &ns in sf.nested_scenes {
			if ns.expand_parent != {} do continue
			for ov in ns.overrides {
				if strings.compare(ov.property_path, "position") != 0 do continue
				if ov.target.guid != guid_c_a do continue
				owning_ns_count += 1
				break
			}
		}
		testing.expect_value(t, owning_ns_count, 2)
	}

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	host_b1r := find_transform_named(&tc_mem.world, reloaded, "TestB", false)
	host_b2r := find_transform_named(&tc_mem.world, reloaded, "TestB2", false)
	tc1r := find_nested_named_under_host(&tc_mem.world, reloaded, host_b1r, "TransformC")
	tc2r := find_nested_named_under_host(&tc_mem.world, reloaded, host_b2r, "TransformC")
	testing.expect(t, tc1r != {} && tc2r != {} && tc1r != tc2r)
	if tc1r == {} || tc2r == {} do return

	t_c1r := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc1r))
	t_c2r := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc2r))
	if t_c1r == nil || t_c2r == nil do return
	testing.expect_value(t, t_c1r.position, want1)
	testing.expect_value(t, t_c2r.position, want2)
}

// Brittleness check for prefab restructure: a deep override stored on the root
// scene must still resolve to the right inner transform after the inner prefab
// file is mutated in ways that don't change Local_IDs (rename, sibling reorder).
// The override is keyed by (guid, projected lid), not by name or array index,
// so these mutations should be invisible to resolution.
@(test)
test_deep_override_survives_inner_prefab_restructure :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_restructure.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	// Snapshot TestC.scene so we can mutate it on disk and restore at the end.
	testc_path := "moonhug/tests/fixtures/nested_scenes/TestC.scene"
	original_testc, read_err := os.read_entire_file_from_path(testc_path, context.allocator)
	testing.expect(t, read_err == nil, "snapshot TestC.scene")
	if read_err != nil do return
	defer {
		_ = os.write_entire_file(testc_path, original_testc)
		delete(original_testc)
	}

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_b1 := find_transform_named(&tc_mem.world, loaded, "TestB", false)
	tc1 := find_nested_named_under_host(&tc_mem.world, loaded, host_b1, "TransformC")
	testing.expect(t, host_b1 != {} && tc1 != {})
	if host_b1 == {} || tc1 == {} do return

	t_c1 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc1))
	if t_c1 == nil do return
	want := [3]f32{321, 654, 987}
	t_c1.position = want
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	// Mutate TestC.scene on disk: rename TransformC and reorder children. Both
	// edits leave Local_IDs untouched, so projection-key invariants hold.
	{
		buf, err := os.read_entire_file_from_path(testc_path, context.allocator)
		testing.expect(t, err == nil)
		if err != nil do return
		defer delete(buf)
		s := string(buf)
		mutated, _ := strings.replace_all(s, "\"TransformC\"", "\"TransformC_renamed\"")
		defer delete(mutated)
		write_err := os.write_entire_file(testc_path, transmute([]u8)mutated)
		testing.expect(t, write_err == nil)
		if write_err != nil do return
		// Drop cached prefab bytes and re-scan AssetDB so subsequent loads
		// see the mutated TestC content.
		engine.scene_lib_shutdown()
		engine.asset_db_shutdown()
		engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	}

	// Tear down active scene before reload so handles don't leak across.
	engine.sm_scene_destroy_or_unload(loaded)
	engine.sm_scene_set_active(nil)

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	host_b1r := find_transform_named(&tc_mem.world, reloaded, "TestB", false)
	// Inner transform now goes by its renamed identity.
	tc1r := find_nested_named_under_host(&tc_mem.world, reloaded, host_b1r, "TransformC_renamed")
	testing.expect(t, host_b1r != {} && tc1r != {},
		"override must still resolve to the inner transform after rename")
	if host_b1r == {} || tc1r == {} do return

	t_c1r := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc1r))
	if t_c1r == nil do return
	testing.expect_value(t, t_c1r.position, want)
}

// Apply override (mirror of revert): instead of dropping the override, bake its
// value UP into the immediate-parent prefab file, then remove the override from
// the root NS. Shallow case — the root scene directly hosts prefab P (here
// TestC), so the field is patched directly on P's own transform row in P's file.
//
// Fixtures are mutated on disk (TestC.scene is rewritten), so the original bytes
// are snapshotted and restored in defer to keep the repo clean.
@(test)
test_apply_override_shallow_writes_prefab_field :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	// Snapshot + restore the prefab file we're about to mutate.
	testc_path := "moonhug/tests/fixtures/nested_scenes/TestC.scene"
	orig, read_err := os.read_entire_file(testc_path, context.allocator)
	testing.expect(t, read_err == nil, "should read TestC.scene fixture")
	if read_err != nil do return
	defer {
		_ = os.write_entire_file(testc_path, orig)
		delete(orig)
	}

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_apply_shallow.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	// TestB hosts exactly one TestC, so there's a single TransformC.
	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestB.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_c := find_transform_named(&tc_mem.world, loaded, "TestC", false)
	transform_c_h := find_nested_named_under_host(&tc_mem.world, loaded, host_c, "TransformC")
	testing.expect(t, host_c != {} && transform_c_h != {})
	if host_c == {} || transform_c_h == {} do return

	// Override TransformC's position, save+reload so the override comes through
	// the same path the editor uses re-entering a saved scene.
	t_c := engine.pool_get(&tc_mem.world.transforms, engine.Handle(transform_c_h))
	if t_c == nil do return
	t_c.position = {99, 99, 99}
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	host_c2 := find_transform_named(&tc_mem.world, reloaded, "TestC", false)
	tc_h2 := find_nested_named_under_host(&tc_mem.world, reloaded, host_c2, "TransformC")
	testing.expect(t, host_c2 != {} && tc_h2 != {})
	if host_c2 == {} || tc_h2 == {} do return

	// Locate the root NS + projected target that owns the position override.
	owning_ns: ^engine.NestedScene
	owning_target: engine.PPtr
	for &ns_iter in reloaded.nested_scenes {
		for ov in ns_iter.overrides {
			if ov.target.local_id == 2 && strings.compare(ov.property_path, "position") == 0 {
				owning_ns = &ns_iter
				owning_target = ov.target
				break
			}
		}
		if owning_ns != nil do break
	}
	testing.expect(t, owning_ns != nil, "expected a NestedScene to own the position override")
	if owning_ns == nil do return

	ok := engine.nested_scene_apply_override(reloaded, owning_ns, owning_target, "position")
	testing.expect(t, ok, "apply_override should succeed")

	// (a) The override is gone from the root NS.
	for ov in owning_ns.overrides {
		testing.expect(t, !(ov.target.local_id == 2 && strings.compare(ov.property_path, "position") == 0),
			"override should be removed after apply")
	}

	// (b) TestC.scene on disk now carries position {99,99,99} on TransformC (lid 2).
	sf, fok := engine.scene_file_load(testc_path)
	testing.expect(t, fok, "should reload TestC.scene after apply")
	if fok {
		found := false
		for tr in sf.transforms {
			if tr.local_id == 2 {
				testing.expect_value(t, tr.position, [3]f32{99, 99, 99})
				found = true
				break
			}
		}
		testing.expect(t, found, "TransformC (lid 2) should exist in TestC.scene")
		engine.scene_file_destroy(&sf)
	}

	// (c) The live field is unchanged (re-resolve rebuilds it; value is identical).
	t_c2 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_h2))
	if t_c2 == nil do return
	testing.expect_value(t, t_c2.position, [3]f32{99, 99, 99})
}

// Deep Apply: TestA hosts TestB hosts TestC. Editing a TransformC produces a
// deep override on TestA's root NS (target.guid == TestC). Applying it writes
// into the IMMEDIATE PARENT prefab TestB — specifically TestB's NS-for-TestC
// override list — at the leaf lid un-projected exactly ONE level. TestB.scene
// is mutated on disk, so it's snapshotted+restored.
@(test)
test_apply_override_deep_writes_parent_record :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	testb_path := "moonhug/tests/fixtures/nested_scenes/TestB.scene"
	orig, read_err := os.read_entire_file(testb_path, context.allocator)
	testing.expect(t, read_err == nil, "should read TestB.scene fixture")
	if read_err != nil do return
	defer {
		_ = os.write_entire_file(testb_path, orig)
		delete(orig)
	}

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_apply_deep.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_b1 := find_transform_named(&tc_mem.world, loaded, "TestB", false)
	tc_under_b1 := find_nested_named_under_host(&tc_mem.world, loaded, host_b1, "TransformC")
	testing.expect(t, host_b1 != {} && tc_under_b1 != {})
	if host_b1 == {} || tc_under_b1 == {} do return

	t_c := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_under_b1))
	if t_c == nil do return
	want_pos := [3]f32{12, 34, 56}
	t_c.position = want_pos
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	guid_c, _ := uuid.read("ee7d67e6-2c06-41a5-a1f2-3b021b642202")
	guid_c_a := engine.Asset_GUID(guid_c)

	// Locate the deep override (target.guid == TestC) on the root NS.
	owning_ns: ^engine.NestedScene
	owning_target: engine.PPtr
	outer: for &ns_iter in reloaded.nested_scenes {
		if ns_iter.expand_parent != {} do continue
		for ov in ns_iter.overrides {
			if ov.target.guid == guid_c_a && strings.compare(ov.property_path, "position") == 0 {
				owning_ns = &ns_iter
				owning_target = ov.target
				break outer
			}
		}
	}
	testing.expect(t, owning_ns != nil, "expected a deep position override targeting TestC")
	if owning_ns == nil do return

	// Level 1 = bake into the TestC owner; level 2 = override in TestB. This test
	// targets TestB (the ancestor), so apply at level 2.
	ok := engine.nested_scene_apply_override(reloaded, owning_ns, owning_target, "position", 2)
	testing.expect(t, ok, "deep apply (level 2 → TestB) should succeed")

	// Root override removed.
	for ov in owning_ns.overrides {
		testing.expect(t, !(ov.target.guid == guid_c_a && strings.compare(ov.property_path, "position") == 0),
			"deep override should be removed after apply")
	}

	// TestB.scene's NS-for-TestC now carries the override at the un-projected
	// leaf lid. Verify the entry exists with matching value AND the XOR
	// round-trip identity: project(local_id_in_parent, written_lid) == root_lid.
	sf, fok := engine.scene_file_load(testb_path)
	testing.expect(t, fok)
	if fok {
		found := false
		for ns in sf.nested_scenes {
			if ns.source_prefab != guid_c_a do continue
			for ov in ns.overrides {
				if ov.target.guid != guid_c_a do continue
				if strings.compare(ov.property_path, "position") != 0 do continue
				if !override_vec3_matches(ov.value, want_pos) do continue
				// The written lid is fully un-projected into TestC's own
				// namespace — it must equal TransformC's lid in TestC.scene (2).
				testing.expect_value(t, ov.target.local_id, engine.Local_ID(2))
				found = true
				break
			}
			if found do break
		}
		testing.expect(t, found, "TestB.scene NS-for-TestC should gain the position override")
		engine.scene_file_destroy(&sf)
	}
}

// Regression for the reported menu bug: a field one level deep (chain
// TestB→TestC, field in TestC) must expose TWO apply targets, not one —
// level 1 = bake into the owner (TestC), level 2 = override in the host (TestB).
// Mirrors the user's s>bullet>c case (field in c → "Apply to Scene c" +
// "Apply as Override in bullet").
@(test)
test_apply_levels_owner_plus_ancestor :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_apply_levels.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	// Load TestA so the chain is 2 deep: native NS = TestB, TestB nests TestC,
	// field in TestC. This makes the TestC override DEEP (mirrors s>bullet>c).
	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_b := find_transform_named(&tc_mem.world, loaded, "TestB", false)
	transform_c_h := find_nested_named_under_host(&tc_mem.world, loaded, host_b, "TransformC")
	testing.expect(t, host_b != {} && transform_c_h != {})
	if host_b == {} || transform_c_h == {} do return

	t_c := engine.pool_get(&tc_mem.world.transforms, engine.Handle(transform_c_h))
	if t_c == nil do return
	t_c.position = {3, 6, 9}
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	guid_c, _ := uuid.read("ee7d67e6-2c06-41a5-a1f2-3b021b642202")
	guid_c_a := engine.Asset_GUID(guid_c)
	guid_b, _ := uuid.read("2453d7fb-a433-4b0d-8a29-11fc0b491fe4")
	guid_b_a := engine.Asset_GUID(guid_b)

	owning_ns: ^engine.NestedScene
	owning_target: engine.PPtr
	lvl_outer: for &ns_iter in reloaded.nested_scenes {
		if ns_iter.expand_parent != {} do continue
		for ov in ns_iter.overrides {
			if ov.target.guid == guid_c_a && strings.compare(ov.property_path, "position") == 0 {
				owning_ns = &ns_iter; owning_target = ov.target; break lvl_outer
			}
		}
	}
	testing.expect(t, owning_ns != nil)
	if owning_ns == nil do return

	// Two targets, closest first: TestB records an override, TestC (the owner)
	// bakes the value in.
	targets := engine.nested_scene_apply_targets(reloaded, owning_ns, owning_target)
	testing.expect_value(t, len(targets), 2)
	if len(targets) != 2 do return
	testing.expect(t, !targets[0].is_owner && targets[0].guid == guid_b_a,
		"closest target should be the ancestor prefab TestB, as a record")
	testing.expect(t, targets[1].is_owner && targets[1].guid == guid_c_a,
		"deepest target should be the owner prefab TestC, baked")
}

// Apply on one instance must update PEER instances' baselines via propagation.
// TestA hosts TestB twice. The peer TestB instance has no explicit override on
// the applied field, so after Apply its live field must reflect the new baked
// baseline (proving _propagate_prefab_save re-resolved it).
//
// This is also the canonical regression guard for the _nested_scene_unresolve
// `ep == host_tH` fix: without it, re-resolving the two TestB instances back to
// back corrupts each other and this test fails (matches != 2).
@(test)
test_apply_override_propagates_to_peers :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	// Deep override on TransformC under TestB → apply at level 2 (override into
	// TestB.scene, the ancestor), so snapshot+restore that file.
	testb_path := "moonhug/tests/fixtures/nested_scenes/TestB.scene"
	orig, read_err := os.read_entire_file(testb_path, context.allocator)
	testing.expect(t, read_err == nil)
	if read_err != nil do return
	defer {
		_ = os.write_entire_file(testb_path, orig)
		delete(orig)
	}

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_apply_peers.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	// Both TestB instances host a TestC. Find the two TransformC handles.
	tc_handles := make([dynamic]engine.Transform_Handle, 0, 2, context.temp_allocator)
	it_tc := engine.pool_iterator(&tc_mem.world.transforms)
	for tr, h in engine.pool_next(&it_tc) {
		if tr.scene != loaded || !tr.nested_owned do continue
		if strings.compare(tr.name, "TransformC") != 0 do continue
		th := h
		th.type_key = .Transform
		append(&tc_handles, engine.Transform_Handle(th))
	}
	testing.expect(t, len(tc_handles) == 2, "TestA should yield two TransformC instances")
	if len(tc_handles) != 2 do return

	// Override the FIRST instance's position, save+reload.
	t_c0 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_handles[0]))
	if t_c0 == nil do return
	want_pos := [3]f32{42, 42, 42}
	t_c0.position = want_pos
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	guid_c, _ := uuid.read("ee7d67e6-2c06-41a5-a1f2-3b021b642202")
	guid_c_a := engine.Asset_GUID(guid_c)

	owning_ns: ^engine.NestedScene
	owning_target: engine.PPtr
	outer2: for &ns_iter in reloaded.nested_scenes {
		if ns_iter.expand_parent != {} do continue
		for ov in ns_iter.overrides {
			if ov.target.guid == guid_c_a && override_vec3_matches(ov.value, want_pos) &&
			   strings.compare(ov.property_path, "position") == 0 {
				owning_ns = &ns_iter
				owning_target = ov.target
				break outer2
			}
		}
	}
	testing.expect(t, owning_ns != nil)
	if owning_ns == nil do return

	testing.expect(t, engine.nested_scene_apply_override(reloaded, owning_ns, owning_target, "position", 2))

	// After apply+propagation, BOTH TransformC instances must show the applied
	// value: the edited instance (override removed → new baseline) and the peer
	// (no explicit override → picks up the new shared baseline).
	matches := 0
	it_m := engine.pool_iterator(&tc_mem.world.transforms)
	for tr, _ in engine.pool_next(&it_m) {
		if tr.scene != reloaded || !tr.nested_owned do continue
		if strings.compare(tr.name, "TransformC") != 0 do continue
		if tr.position == want_pos do matches += 1
	}
	testing.expect_value(t, matches, 2)
}

// Round-trip: after Apply, re-baking the parent prefab fresh from disk must
// yield the applied value (proves the disk write + scene_lib refresh agree).
@(test)
test_apply_override_file_round_trip :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	testc_path := "moonhug/tests/fixtures/nested_scenes/TestC.scene"
	orig, read_err := os.read_entire_file(testc_path, context.allocator)
	testing.expect(t, read_err == nil)
	if read_err != nil do return
	defer {
		_ = os.write_entire_file(testc_path, orig)
		delete(orig)
	}

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_apply_rt.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestB.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_c := find_transform_named(&tc_mem.world, loaded, "TestC", false)
	transform_c_h := find_nested_named_under_host(&tc_mem.world, loaded, host_c, "TransformC")
	testing.expect(t, host_c != {} && transform_c_h != {})
	if host_c == {} || transform_c_h == {} do return

	t_c := engine.pool_get(&tc_mem.world.transforms, engine.Handle(transform_c_h))
	if t_c == nil do return
	t_c.position = {5, 6, 7}
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	owning_ns: ^engine.NestedScene
	owning_target: engine.PPtr
	for &ns_iter in reloaded.nested_scenes {
		for ov in ns_iter.overrides {
			if ov.target.local_id == 2 && strings.compare(ov.property_path, "position") == 0 {
				owning_ns = &ns_iter
				owning_target = ov.target
				break
			}
		}
		if owning_ns != nil do break
	}
	testing.expect(t, owning_ns != nil)
	if owning_ns == nil do return

	testing.expect(t, engine.nested_scene_apply_override(reloaded, owning_ns, owning_target, "position"))

	// Fully reload TestC.scene from disk and confirm the baked field.
	engine.scene_lib_shutdown()
	sf, fok := engine.scene_file_load(testc_path)
	testing.expect(t, fok)
	if fok {
		found := false
		for tr in sf.transforms {
			if tr.local_id == 2 {
				testing.expect_value(t, tr.position, [3]f32{5, 6, 7})
				found = true
				break
			}
		}
		testing.expect(t, found)
		engine.scene_file_destroy(&sf)
	}
}

// Multi-level Apply: chain TestA -> TestB -> TestC -> TestD. Editing TransformD
// (in TestD) yields a deep override on TestA's root NS targeting TestD. Applying
// at levels_up=2 bakes it into the GRANDPARENT prefab TestB (not the immediate
// parent TestC): TestB.scene's NS-for-TestC gains a *deep* override targeting
// TestD, at the lid un-projected through only the top hop. Both TestB and TestC
// files may be touched (clear-above-target), so snapshot+restore both.
@(test)
test_apply_override_multilevel_grandparent :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	testb_path := "moonhug/tests/fixtures/nested_scenes/TestB.scene"
	testc_path := "moonhug/tests/fixtures/nested_scenes/TestC.scene"
	orig_b, eb := os.read_entire_file(testb_path, context.allocator)
	orig_c, ec := os.read_entire_file(testc_path, context.allocator)
	testing.expect(t, eb == nil && ec == nil)
	if eb != nil || ec != nil do return
	defer {
		_ = os.write_entire_file(testb_path, orig_b); delete(orig_b)
		_ = os.write_entire_file(testc_path, orig_c); delete(orig_c)
	}

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_apply_ml.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_b1 := find_transform_named(&tc_mem.world, loaded, "TestB", false)
	td := find_nested_named_under_host(&tc_mem.world, loaded, host_b1, "TransformD")
	testing.expect(t, host_b1 != {} && td != {})
	if host_b1 == {} || td == {} do return

	t_d := engine.pool_get(&tc_mem.world.transforms, engine.Handle(td))
	if t_d == nil do return
	want_pos := [3]f32{321, 654, 987}
	t_d.position = want_pos
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	guid_d, _ := uuid.read("9d8c54a0-6f5b-4d0e-9b8a-1a2c3d4e5f60")
	guid_d_a := engine.Asset_GUID(guid_d)

	owning_ns: ^engine.NestedScene
	owning_target: engine.PPtr
	// Match the value we set, so we pick OUR edit's override and not one of the
	// other TestD-position overrides the fixture chain already carries.
	outer_ml: for &ns_iter in reloaded.nested_scenes {
		if ns_iter.expand_parent != {} do continue
		for ov in ns_iter.overrides {
			if ov.target.guid == guid_d_a && strings.compare(ov.property_path, "position") == 0 &&
			   override_vec3_matches(ov.value, want_pos) {
				owning_ns = &ns_iter
				owning_target = ov.target
				break outer_ml
			}
		}
	}
	testing.expect(t, owning_ns != nil, "expected deep override targeting TestD on root NS")
	if owning_ns == nil do return

	// Three levels: lvl1 = bake into TestD (owner), lvl2 = override in TestC,
	// lvl3 = override in TestB. We apply at lvl3 (the shallowest: TestB).
	testing.expect_value(t, len(engine.nested_scene_apply_targets(reloaded, owning_ns, owning_target)), 3)

	ok := engine.nested_scene_apply_override(reloaded, owning_ns, owning_target, "position", 3)
	testing.expect(t, ok, "levels_up=3 apply should succeed")

	// Root override removed. Re-scan fresh: apply's propagation re-resolves and
	// reallocates reloaded.nested_scenes, so the old owning_ns pointer is stale.
	still_present := false
	for &ns_iter in reloaded.nested_scenes {
		if ns_iter.expand_parent != {} do continue
		for ov in ns_iter.overrides {
			if ov.target.guid == guid_d_a && strings.compare(ov.property_path, "position") == 0 &&
			   override_vec3_matches(ov.value, want_pos) {
				still_present = true
			}
		}
	}
	testing.expect(t, !still_present, "root override should be removed after multi-level apply")

	// TestB.scene's NS-for-TestC gained a DEEP override targeting TestD.
	guid_c, _ := uuid.read("ee7d67e6-2c06-41a5-a1f2-3b021b642202")
	guid_c_a := engine.Asset_GUID(guid_c)
	sf, fok := engine.scene_file_load(testb_path)
	testing.expect(t, fok)
	if fok {
		found := false
		for ns in sf.nested_scenes {
			if ns.source_prefab != guid_c_a do continue // TestB's NS-for-TestC
			for ov in ns.overrides {
				if ov.target.guid != guid_d_a do continue // deep: targets TestD
				if strings.compare(ov.property_path, "position") != 0 do continue
				if !override_vec3_matches(ov.value, want_pos) do continue
				// XOR round-trip: re-project the written lid through TestC's
				// own NS local_id_in_parent must recover the root override lid.
				reprojected := engine.local_id_project(ns.local_id_in_parent, ov.target.local_id)
				testing.expect_value(t, reprojected, owning_target.local_id)
				found = true
				break
			}
			if found do break
		}
		testing.expect(t, found, "TestB.scene NS-for-TestC should gain a deep TestD override")
		engine.scene_file_destroy(&sf)
	}
}

// Clear-above-target: when an intermediate prefab already holds the same-field
// override, applying at a SHALLOWER (grandparent) level must clear it, else
// shallower-wins precedence would shadow the freshly-baked value. We first
// Apply at level 1 (seeding a TestD-position override into TestC.scene), then
// re-edit and Apply at level 2 (TestB); the TestC override must be gone and the
// live TransformD must show the level-2 value.
@(test)
test_apply_override_clears_shadowing_intermediate :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	testb_path := "moonhug/tests/fixtures/nested_scenes/TestB.scene"
	testc_path := "moonhug/tests/fixtures/nested_scenes/TestC.scene"
	testd_path := "moonhug/tests/fixtures/nested_scenes/TestD.scene"
	orig_b, eb := os.read_entire_file(testb_path, context.allocator)
	orig_c, ec := os.read_entire_file(testc_path, context.allocator)
	orig_d, ed := os.read_entire_file(testd_path, context.allocator)
	testing.expect(t, eb == nil && ec == nil && ed == nil)
	if eb != nil || ec != nil || ed != nil do return
	defer {
		_ = os.write_entire_file(testb_path, orig_b); delete(orig_b)
		_ = os.write_entire_file(testc_path, orig_c); delete(orig_c)
		_ = os.write_entire_file(testd_path, orig_d); delete(orig_d)
	}

	guid_d, _ := uuid.read("9d8c54a0-6f5b-4d0e-9b8a-1a2c3d4e5f60")
	guid_d_a := engine.Asset_GUID(guid_d)

	// Helper: load TestA, set TransformD.position, save+reload, locate the
	// matching root override, Apply at `lvl`.
	edit_and_apply :: proc(t: ^testing.T, path: string, guid_d_a: engine.Asset_GUID, world: ^engine.World, want: [3]f32, lvl: int) -> ^engine.Scene {
		loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene")
		if loaded == nil { testing.expect(t, false, "load TestA"); return nil }
		host_b1 := find_transform_named(world, loaded, "TestB", false)
		td := find_nested_named_under_host(world, loaded, host_b1, "TransformD")
		if td == {} { testing.expect(t, false, "find TransformD"); return loaded }
		t_d := engine.pool_get(&world.transforms, engine.Handle(td))
		if t_d == nil { return loaded }
		t_d.position = want
		testing.expect(t, engine.scene_save(loaded, path))

		reloaded := engine.scene_load(path)
		if reloaded == nil { testing.expect(t, false, "reload"); return nil }

		ons: ^engine.NestedScene
		otgt: engine.PPtr
		oloop: for &ns_iter in reloaded.nested_scenes {
			if ns_iter.expand_parent != {} do continue
			for ov in ns_iter.overrides {
				if ov.target.guid == guid_d_a && strings.compare(ov.property_path, "position") == 0 &&
				   override_vec3_matches(ov.value, want) {
					ons = &ns_iter; otgt = ov.target; break oloop
				}
			}
		}
		testing.expect(t, ons != nil, "locate root override")
		if ons != nil {
			testing.expect(t, engine.nested_scene_apply_override(reloaded, ons, otgt, "position", lvl))
		}
		return reloaded
	}

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_apply_shadow.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	// Step 1: Apply at level 2 → records an override in TestC.scene's NS-for-TestD
	// (level 2 = the first ancestor above the TestD owner). This is the SHALLOWER
	// override that will later shadow a deeper (owner) apply.
	s1 := edit_and_apply(t, tc_mem.path, guid_d_a, &tc_mem.world, {11, 22, 33}, 2)
	tc_mem.scene = s1
	{
		sf, fok := engine.scene_file_load(testc_path)
		testing.expect(t, fok)
		if fok {
			seeded := false
			for ns in sf.nested_scenes {
				if ns.source_prefab != guid_d_a do continue
				for ov in ns.overrides {
					if strings.compare(ov.property_path, "position") == 0 && override_vec3_matches(ov.value, {11, 22, 33}) do seeded = true
				}
			}
			testing.expect(t, seeded, "level-2 apply should seed TestC.scene's TestD override")
			engine.scene_file_destroy(&sf)
		}
	}

	// Step 2: re-edit and Apply at level 1 (bake into the TestD OWNER, deepest).
	// The TestC override from step 1 is SHALLOWER than the owner, so it would
	// shadow the bake — clear-above-target must remove it.
	if s1 != nil { engine.sm_scene_destroy_or_unload(s1); engine.sm_scene_set_active(nil) }
	s2 := edit_and_apply(t, tc_mem.path, guid_d_a, &tc_mem.world, {77, 88, 99}, 1)
	tc_mem.scene = s2

	// TestC.scene's TestD-position override must be GONE (cleared as shadowing).
	{
		sf, fok := engine.scene_file_load(testc_path)
		testing.expect(t, fok)
		if fok {
			shadow := false
			for ns in sf.nested_scenes {
				if ns.source_prefab != guid_d_a do continue
				for ov in ns.overrides {
					if strings.compare(ov.property_path, "position") == 0 do shadow = true
				}
			}
			testing.expect(t, !shadow, "owner apply must clear the shadowing TestC override")
			engine.scene_file_destroy(&sf)
		}
	}

	// TestD.scene's own TransformD row must now carry the baked value.
	{
		sf, fok := engine.scene_file_load("moonhug/tests/fixtures/nested_scenes/TestD.scene")
		testing.expect(t, fok)
		if fok {
			for tr in sf.transforms {
				if tr.local_id == 2 do testing.expect_value(t, tr.position, [3]f32{77, 88, 99})
			}
			engine.scene_file_destroy(&sf)
		}
	}

	// And the live TransformD must show the baked value (not shadowed).
	if s2 != nil {
		host_b := find_transform_named(&tc_mem.world, s2, "TestB", false)
		tdr := find_nested_named_under_host(&tc_mem.world, s2, host_b, "TransformD")
		testing.expect(t, tdr != {})
		if tdr != {} {
			t_dr := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tdr))
			if t_dr != nil do testing.expect_value(t, t_dr.position, [3]f32{77, 88, 99})
		}
	}
}

// Hardening: distinct per-instance content must survive repeated propagation
// re-resolves. TestA hosts TestB twice (each TestB -> TestC -> TestD); we save
// distinct TransformD positions per instance, then run prefab_propagate(TestB)
// twice and require the multiset of positions to stay identical and the
// instances to stay distinct. (The primary guard for the _nested_scene_unresolve
// `ep == host_tH` fix is test_apply_override_propagates_to_peers, which fails
// without it; this test adds general multi-instance-independence coverage.)
@(test)
test_reresolve_duplicate_instances_stable :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	// Snapshot+restore TestA (we save distinct per-instance overrides into it).
	testa_path := "moonhug/tests/fixtures/nested_scenes/TestA.scene"
	orig_a, ea := os.read_entire_file(testa_path, context.allocator)
	testing.expect(t, ea == nil)
	if ea != nil do return
	defer { _ = os.write_entire_file(testa_path, orig_a); delete(orig_a) }

	loaded := engine.scene_load(testa_path)
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	// Give each instance's TransformD a DISTINCT position, then save+reload so
	// each carries its own per-instance override. Now cross-corruption during
	// re-resolve would be visible as a value collision or count change.
	{
		seen := 0
		vals := [][3]f32{{1, 2, 3}, {4, 5, 6}, {7, 8, 9}}
		it := engine.pool_iterator(&tc_mem.world.transforms)
		for tr, _ in engine.pool_next(&it) {
			if tr.scene != loaded || !tr.nested_owned do continue
			if strings.compare(tr.name, "TransformD") != 0 do continue
			tr.position = vals[seen % len(vals)]
			seen += 1
		}
		testing.expect(t, engine.scene_save(loaded, testa_path))
		engine.sm_scene_destroy_or_unload(loaded)
		engine.sm_scene_set_active(nil)
		loaded = engine.scene_load(testa_path)
		testing.expect(t, loaded != nil)
		if loaded == nil do return
		tc_mem.scene = loaded
	}

	// Collect all TransformD positions into a multiset (sorted) for comparison.
	collect_sorted :: proc(world: ^engine.World, s: ^engine.Scene) -> [dynamic][3]f32 {
		out := make([dynamic][3]f32, 0, 4)
		it := engine.pool_iterator(&world.transforms)
		for tr, _ in engine.pool_next(&it) {
			if tr.scene != s || !tr.nested_owned do continue
			if strings.compare(tr.name, "TransformD") != 0 do continue
			append(&out, tr.position)
		}
		// insertion sort by x then y then z (small N)
		for a in 1 ..< len(out) {
			v := out[a]; b := a
			for b > 0 && _vec3_less(v, out[b-1]) { out[b] = out[b-1]; b -= 1 }
			out[b] = v
		}
		return out
	}

	baseline := collect_sorted(&tc_mem.world, loaded)
	defer delete(baseline)
	testing.expect(t, len(baseline) >= 2, "TestA should expand to >= 2 TransformD instances")
	if len(baseline) < 2 do return
	// Distinct per-instance values (set above) — required for the test to
	// actually detect cross-corruption rather than pass vacuously.
	testing.expect(t, baseline[0] != baseline[len(baseline)-1],
		"instances must hold distinct TransformD positions after save+reload")

	// Drive the PROPAGATION re-resolve path (the one the fix addresses):
	// prefab_propagate(TestB) re-resolves every native TestB instance back to
	// back. Pre-fix, the second instance's re-resolve clobbered the first's
	// subtree. Run it twice; each instance must keep its own distinct value.
	guid_b, _ := uuid.read("2453d7fb-a433-4b0d-8a29-11fc0b491fe4")
	for pass in 0 ..< 2 {
		engine.prefab_propagate(engine.Asset_GUID(guid_b))
		got := collect_sorted(&tc_mem.world, loaded)
		defer delete(got)
		testing.expect_value(t, len(got), len(baseline))
		if len(got) == len(baseline) {
			for k in 0 ..< len(baseline) {
				testing.expect(t, got[k] == baseline[k],
					fmt.tprintf("pass %d: TransformD set drifted at %d: got %v want %v", pass, k, got[k], baseline[k]))
			}
		}
	}
}

@(private)
_vec3_less :: proc(a, b: [3]f32) -> bool {
	if a[0] != b[0] do return a[0] < b[0]
	if a[1] != b[1] do return a[1] < b[1]
	return a[2] < b[2]
}

// ---------------------------------------------------------------------------
// Prefab variants — a scene whose own root IS a NestedScene over a base prefab
// (transform_parent == 0). The scene is "base + my overrides + my added
// content". VariantC.scene is a variant of TestC with name/position overrides
// on TransformC and one added child (VariantExtra) grafted under the base root.
// ---------------------------------------------------------------------------

// Regression: resolving a scene with multiple nested scenes + deep overrides
// appends to s.nested_scenes mid-resolve, which can reallocate the dynamic
// array and dangle the `ns` pointer captured at the top of nested_scene_resolve.
// The deep-override pass (nested_scene.odin:_nested_scene_apply_deep_overrides_live)
// iterated ns.overrides through that dangling pointer → EXC_BAD_ACCESS. Loading
// several such scenes additively (as the editor does) must not crash and must
// resolve the deep overrides. TestA nests TestB twice with deep TestC/TestD
// overrides — exactly that shape.
@(test)
test_additive_load_deep_overrides_no_dangling :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	// Load several deep-override scenes additively (they coexist, sharing the
	// transform/NS pools) — the editor's open path.
	a := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene", additive = true)
	testing.expect(t, a != nil, "TestA loaded")
	b := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostVariant.scene", additive = true)
	testing.expect(t, b != nil, "HostVariant loaded")
	c := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene", additive = true)
	testing.expect(t, c != nil, "second TestA loaded")
	tc_mem.scene = c

	// Deep overrides resolved (TestA sets TestC position {50,50,50}); reading the
	// nested content proves the deep-override pass ran against a valid `ns`.
	hb := find_transform_named(&tc_mem.world, a, "TestB", false)
	tc := find_nested_named_under_host(&tc_mem.world, a, hb, "TransformC")
	testing.expect(t, tc != {}, "TransformC resolves under TestA's TestB")
	if tc != {} {
		tt := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc))
		testing.expect(t, tt != nil)
		if tt != nil do testing.expect_value(t, tt.position, [3]f32{50, 50, 50})
	}

	// Unload the extra additive scenes (teardown only frees tc_mem.scene).
	engine.sm_scene_destroy_or_unload(a)
	engine.sm_scene_destroy_or_unload(b)
}

@(test)
test_variant_loads_base_plus_overrides :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/VariantC.scene")
	testing.expect(t, loaded != nil, "VariantC.scene should load")
	if loaded == nil do return
	tc_mem.scene = loaded

	// The base prefab (TestC) is materialized as the scene root: a native host
	// transform that adopts the base root's name ("RootC") and transform, with
	// the base content (TransformC, TestD) nested-owned beneath it, and the
	// variant's added child grafted under it.
	root_c := find_transform_named(&tc_mem.world, loaded, "RootC", false)
	testing.expect(t, root_c != {}, "RootC (base root) should be the resolved scene root")

	// Overridden name: TransformC -> TransformC_Variant.
	tc_variant := find_transform_named(&tc_mem.world, loaded, "TransformC_Variant", true)
	testing.expect(t, tc_variant != {}, "TransformC should carry the variant's name override")
	if tc_variant != {} {
		tt := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_variant))
		testing.expect(t, tt != nil)
		if tt != nil {
			testing.expect_value(t, tt.position, [3]f32{71, 81, 91})
		}
	}

	// The variant's added child is present (it is NOT part of TestC).
	extra := find_transform_named(&tc_mem.world, loaded, "VariantExtra", false)
	if extra == {} {
		extra = find_transform_named(&tc_mem.world, loaded, "VariantExtra", true)
	}
	testing.expect(t, extra != {}, "VariantExtra (added child) should be present in the resolved tree")
}

// The inspector decides override badge + Apply/Revert via these engine procs:
// the scene root must be recognized as the variant root NS's host, and the
// variant's own override on a base transform must be locatable from there.
@(test)
test_variant_inspector_host_and_override_lookup :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/VariantC.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	root_c := find_transform_named(&tc_mem.world, loaded, "RootC", false)
	testing.expect(t, root_c != {})
	if root_c == {} do return

	// (a) The scene root is recognized as a nested-scene host (drives the
	// hierarchy badge + inspector nested banner).
	testing.expect(t, engine.scene_find_nested_scene_for_host(loaded, root_c) != nil,
		"scene root should host the variant root NS")
	testing.expect(t, engine.scene_hierarchy_transform_is_nested_scene_host(loaded, root_c),
		"hierarchy should show the variant root as a nested-scene host")

	// (b) A base transform's immediate nested host resolves to the scene root
	// (drives inspector_set_nested_host on selection).
	tc_variant := find_transform_named(&tc_mem.world, loaded, "TransformC_Variant", true)
	testing.expect(t, tc_variant != {})
	if tc_variant == {} do return
	imm_host := engine.transform_immediate_nested_host(tc_variant)
	testing.expect(t, imm_host == root_c, "TransformC's immediate nested host should be the variant root")

	// (c) The variant's own overrides on TransformC (lid 2) are locatable from
	// the root host — this is what makes the override badge + Apply/Revert show.
	tt := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_variant))
	if tt == nil do return
	testing.expect(t, engine.nested_scene_has_root_override(loaded, imm_host, tt.local_id, "name"),
		"variant's own 'name' override should be locatable for the inspector")
	testing.expect(t, engine.nested_scene_has_root_override(loaded, imm_host, tt.local_id, "position"),
		"variant's own 'position' override should be locatable for the inspector")
	// A non-overridden field must NOT report as overridden.
	testing.expect(t, !engine.nested_scene_has_root_override(loaded, imm_host, tt.local_id, "scale"),
		"non-overridden field should not report as overridden")
}

@(test)
test_variant_save_round_trip :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_variant_round_trip.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/VariantC.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	testing.expect(t, engine.scene_save(loaded, tc_mem.path), "variant should save")

	// The saved file must keep a transform_parent:0 root NS pointing at TestC,
	// and must NOT duplicate the base's transforms — only the added child.
	sf, fok := engine.scene_file_load(tc_mem.path)
	testing.expect(t, fok, "saved variant should reload as a SceneFile")
	if fok {
		guid_c, _ := uuid.read("ee7d67e6-2c06-41a5-a1f2-3b021b642202")
		guid_c_a := engine.Asset_GUID(guid_c)

		root_ns_found := false
		for ns in sf.nested_scenes {
			if ns.transform_parent == 0 && ns.source_prefab == guid_c_a {
				root_ns_found = true
			}
		}
		testing.expect(t, root_ns_found, "saved file should have a transform_parent:0 NS over TestC")

		// No base transforms (RootC/TransformC/TestD) — only VariantExtra.
		for tr in sf.transforms {
			testing.expect(t, strings.compare(tr.name, "RootC") != 0, "base RootC must not be written to the variant file")
			testing.expect(t, strings.compare(tr.name, "TransformC") != 0, "base TransformC must not be written")
			testing.expect(t, strings.compare(tr.name, "TransformC_Variant") != 0, "overridden base name must not be written as a transform")
		}
		extra_found := false
		for tr in sf.transforms {
			if strings.compare(tr.name, "VariantExtra") == 0 do extra_found = true
		}
		testing.expect(t, extra_found, "the variant's added child should be written to the file")
		engine.scene_file_destroy(&sf)
	}

	// Reload the saved variant and confirm the resolved tree is intact.
	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	tc_variant := find_transform_named(&tc_mem.world, reloaded, "TransformC_Variant", true)
	testing.expect(t, tc_variant != {}, "override should survive round-trip")
	if tc_variant != {} {
		tt := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_variant))
		if tt != nil do testing.expect_value(t, tt.position, [3]f32{71, 81, 91})
	}
	extra := find_transform_named(&tc_mem.world, reloaded, "VariantExtra", false)
	testing.expect(t, extra != {}, "added child should survive round-trip")
	if extra != {} {
		et := engine.pool_get(&tc_mem.world.transforms, engine.Handle(extra))
		if et != nil do testing.expect_value(t, et.position, [3]f32{11, 22, 33})
	}
}

@(test)
test_variant_edit_captures_override :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_variant_edit.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/VariantC.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	// Mutate a base child field that is NOT already overridden (TransformC's
	// scale; only name/position are pre-overridden). This should be captured as
	// a NEW override on the root NS, not as a native transform.
	tc_v := find_transform_named(&tc_mem.world, loaded, "TransformC_Variant", true)
	testing.expect(t, tc_v != {})
	if tc_v == {} do return
	ct := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_v))
	if ct == nil do return
	tc_lid := ct.local_id
	ct.scale = {2, 2, 2}

	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	sf, fok := engine.scene_file_load(tc_mem.path)
	testing.expect(t, fok)
	if fok {
		found_scale_ov := false
		for ns in sf.nested_scenes {
			if ns.transform_parent != 0 do continue
			for ov in ns.overrides {
				if ov.target.local_id == tc_lid && strings.compare(ov.property_path, "scale") == 0 {
					if override_vec3_matches(ov.value, {2, 2, 2}) do found_scale_ov = true
				}
			}
		}
		testing.expect(t, found_scale_ov, "editing a base field should capture a new override on the root NS")
		// And it must not have been written as a native transform.
		for tr in sf.transforms {
			testing.expect(t, strings.compare(tr.name, "TransformC_Variant") != 0, "base content must not leak into the variant file as a transform")
		}
		engine.scene_file_destroy(&sf)
	}
}

@(test)
test_create_scene_variant_file :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	// Write the variant OUTSIDE the scanned fixtures dir so a mid-test failure
	// can't leave a meta-less .scene that breaks future asset_db_init scans.
	out_path := "moonhug/tests/fixtures/_TestC_Variant.scene"
	defer os.remove(out_path)

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	base_path := "moonhug/tests/fixtures/nested_scenes/TestC.scene"
	ok := engine.scene_create_variant_file(base_path, out_path)
	testing.expect(t, ok, "creating a variant file should succeed")
	if !ok do return

	// File on disk: a single root NS (transform_parent 0) over TestC, no transforms.
	guid_c, _ := uuid.read("ee7d67e6-2c06-41a5-a1f2-3b021b642202")
	guid_c_a := engine.Asset_GUID(guid_c)
	{
		sf, fok := engine.scene_file_load(out_path)
		testing.expect(t, fok, "variant file should load")
		if fok {
			testing.expect_value(t, len(sf.nested_scenes), 1)
			if len(sf.nested_scenes) == 1 {
				ns := sf.nested_scenes[0]
				testing.expect_value(t, ns.transform_parent, engine.Local_ID(0))
				testing.expect(t, ns.source_prefab == guid_c_a, "variant NS should point at TestC")
				testing.expect_value(t, len(ns.overrides), 0)
			}
			testing.expect_value(t, len(sf.transforms), 0)
			engine.scene_file_destroy(&sf)
		}
	}

	// Load it: resolves to TestC's content via the root NS. (The editor mints
	// the .meta via asset_db_refresh; load only needs the BASE guid, already
	// indexed, so we skip the refresh — its crypto-RNG GUID mint isn't wired in
	// the test context.)
	loaded := engine.scene_load(out_path)
	testing.expect(t, loaded != nil, "created variant should load + resolve")
	if loaded == nil do return
	tc_mem.scene = loaded

	root_c := find_transform_named(&tc_mem.world, loaded, "RootC", false)
	testing.expect(t, root_c != {}, "variant should resolve the base root (RootC)")

	// The resolved variant must look like the base scene — NO extra wrapper/Root
	// transform. TestC.scene has exactly one transform named "RootC"; the variant
	// must too (the placeholder adopts the base root, it is not a separate node).
	rootc_count := 0
	it_rc := engine.pool_iterator(&tc_mem.world.transforms)
	for tr, _ in engine.pool_next(&it_rc) {
		if tr.scene == loaded && strings.compare(tr.name, "RootC") == 0 {
			rootc_count += 1
		}
	}
	testing.expect_value(t, rootc_count, 1)

	// Re-saving an opened variant must NOT emit the placeholder root (or any base
	// content) as a transform — the file stays transforms:[] + the root NS.
	resave_path := "moonhug/tests/fixtures/_TestC_Variant_resave.scene"
	defer os.remove(resave_path)
	testing.expect(t, engine.scene_save(loaded, resave_path))
	{
		sf, fok := engine.scene_file_load(resave_path)
		testing.expect(t, fok)
		if fok {
			testing.expect_value(t, len(sf.transforms), 0)
			testing.expect_value(t, len(sf.nested_scenes), 1)
			if len(sf.nested_scenes) == 1 {
				testing.expect_value(t, sf.nested_scenes[0].transform_parent, engine.Local_ID(0))
			}
			engine.scene_file_destroy(&sf)
		}
	}
}

// Variant-as-nested: a normal scene nesting a variant as a child. The hosted
// resolve path materializes the inner variant's base + variant-overrides +
// variant-additions under the host.
@(test)
test_variant_nested_in_scene :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostVariant.scene")
	testing.expect(t, loaded != nil, "HostVariant.scene should load")
	if loaded == nil do return
	tc_mem.scene = loaded

	host := find_transform_named(&tc_mem.world, loaded, "VariantHost", false)
	testing.expect(t, host != {}, "VariantHost should be present as a native host")

	// The variant's overridden TransformC and its added child resolve nested
	// under the host.
	tc_variant := find_transform_named(&tc_mem.world, loaded, "TransformC_Variant", true)
	testing.expect(t, tc_variant != {}, "variant override should resolve through the nested variant")
	if tc_variant != {} {
		tt := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_variant))
		if tt != nil do testing.expect_value(t, tt.position, [3]f32{71, 81, 91})
	}

	extra := find_transform_named(&tc_mem.world, loaded, "VariantExtra", true)
	testing.expect(t, extra != {}, "variant's added child should resolve through the nested variant")

	// Override ownership (Unity model): the NESTED variant's OWN overrides are
	// baked into its baseline — they must NOT show as the host's editable/
	// revertable overrides. Only the host scene's own overrides on the nested
	// content are editable from here (there are none in this fixture).
	if tc_variant != {} {
		tt := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_variant))
		if tt != nil {
			imm_host := engine.transform_immediate_nested_host(tc_variant)
			testing.expect(t, imm_host != {}, "nested content should have a host")
			// VariantC overrides TransformC's name + position; from the host
			// scene those are baked, not active overrides.
			testing.expect(t, !engine.nested_scene_has_root_override(loaded, imm_host, tt.local_id, "name"),
				"inner variant's own 'name' override must be baked, not editable from the host")
			testing.expect(t, !engine.nested_scene_has_root_override(loaded, imm_host, tt.local_id, "position"),
				"inner variant's own 'position' override must be baked, not editable from the host")
		}
	}
}

// An override on the variant's OWN ROOT transform (not a child) must persist
// across save+reload, same as a child override.
@(test)
test_variant_root_override_round_trip :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_variant_root_ov.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/VariantC.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	// Change the variant's ROOT transform (RootC, the scene root) position.
	root_c := find_transform_named(&tc_mem.world, loaded, "RootC", false)
	testing.expect(t, root_c != {})
	if root_c == {} do return
	rt := engine.pool_get(&tc_mem.world.transforms, engine.Handle(root_c))
	if rt == nil do return
	root_lid := rt.local_id
	rt.position = {12, 34, 56}

	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	// The saved root NS must carry a position override on the base root lid.
	{
		sf, fok := engine.scene_file_load(tc_mem.path)
		testing.expect(t, fok)
		if fok {
			found := false
			for ns in sf.nested_scenes {
				if ns.transform_parent != 0 do continue
				for ov in ns.overrides {
					if ov.target.local_id == root_lid && strings.compare(ov.property_path, "position") == 0 &&
						override_vec3_matches(ov.value, {12, 34, 56}) {
						found = true
					}
				}
			}
			testing.expect(t, found, "root-transform override must be saved on the root NS")
			engine.scene_file_destroy(&sf)
		}
	}

	// Reload: the override is applied to the live root.
	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded
	root_c2 := find_transform_named(&tc_mem.world, reloaded, "RootC", false)
	testing.expect(t, root_c2 != {})
	if root_c2 == {} do return
	rt2 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(root_c2))
	if rt2 == nil do return
	testing.expect_value(t, rt2.position, [3]f32{12, 34, 56})
}

// An override on a COMPONENT of the variant's root (e.g. Light.color)
// must persist across save+reload — the root's inherited components are baked
// baseline, so changes to them are overrides like any nested content.
@(test)
test_variant_root_component_override_round_trip :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_variant_root_comp.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/SpriteRootVariant.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	// The variant overrides the root Light color to blue at load.
	root_tH := engine.Transform_Handle(loaded.root.handle)
	_, lt := engine.transform_get_comp(root_tH, engine.Light)
	testing.expect(t, lt != nil, "variant root should carry the inherited Light")
	if lt == nil do return
	testing.expect_value(t, lt.color, [4]f32{0, 0, 1, 1})

	// Override it again (green) and round-trip.
	lt.color = {0, 1, 0, 1}
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded
	_, lt2 := engine.transform_get_comp(engine.Transform_Handle(reloaded.root.handle), engine.Light)
	testing.expect(t, lt2 != nil)
	if lt2 == nil do return
	testing.expect_value(t, lt2.color, [4]f32{0, 1, 0, 1})
}

// Nesting a variant inside a scene, saving, and reloading must keep the nested
// variant. Regression for inner placeholder NS records leaking into the file.
@(test)
test_variant_nested_in_scene_round_trip :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_hostvariant_rt.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostVariant.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded
	tcv := find_transform_named(&tc_mem.world, loaded, "TransformC_Variant", true)
	testing.expect(t, tcv != {}, "sanity: nested variant resolves before save")

	// Edit nested-variant content in the HOST scene: this must be captured as an
	// override on the host's NS-for-VariantC and reload.
	if tcv != {} {
		ct := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tcv))
		if ct != nil do ct.position = {7, 7, 7}
	}

	testing.expect(t, engine.scene_save(loaded, tc_mem.path), "save should succeed")

	// The saved file must NOT contain leaked inner NS records: every persisted
	// NS must have a host transform present in the file (transform_parent points
	// at a transform that exists, or transform_parent == 0 for a root variant).
	{
		sf, fok := engine.scene_file_load(tc_mem.path)
		testing.expect(t, fok)
		if fok {
			tr_lids := make(map[engine.Local_ID]bool, 0, context.temp_allocator)
			for tr in sf.transforms do tr_lids[tr.local_id] = true
			for ns in sf.nested_scenes {
				if ns.transform_parent == 0 do continue
				testing.expect(t, tr_lids[ns.transform_parent],
					fmt.tprintf("persisted NS host transform_parent=%d must exist in file (no leaked inner records)", ns.transform_parent))
			}
			engine.scene_file_destroy(&sf)
		}
	}

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	testing.expect(t, find_transform_named(&tc_mem.world, reloaded, "VariantHost", false) != {},
		"host should survive round-trip")
	tcv2 := find_transform_named(&tc_mem.world, reloaded, "TransformC_Variant", true)
	testing.expect(t, tcv2 != {}, "nested variant must still be present after save + reload")
	if tcv2 != {} {
		ct2 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tcv2))
		testing.expect(t, ct2 != nil)
		if ct2 != nil {
			testing.expect_value(t, ct2.position, [3]f32{7, 7, 7})
		}
	}
}

// A prefab that nests its own variant (CycleA nests CycleAVariant, which is a
// variant of CycleA) is a malformed nesting cycle. Resolve must detect it and
// skip rather than recurse forever / overflow the stack.
@(test)
test_variant_nesting_cycle_does_not_crash :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	// Load the cyclic variant directly, and the prefab that nests it. Neither
	// should crash; both should return a finite scene.
	v := engine.scene_load("moonhug/tests/fixtures/nested_scenes/CycleAVariant.scene")
	testing.expect(t, v != nil, "cyclic variant should load without crashing")

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/CycleA.scene")
	testing.expect(t, loaded != nil, "prefab nesting its own variant should load without crashing")
	if loaded == nil do return
	tc_mem.scene = loaded

	// The native root + host resolve; the cycle is broken (finite transform set).
	testing.expect(t, find_transform_named(&tc_mem.world, loaded, "CycleARoot", false) != {})
	count := 0
	it_c := engine.pool_iterator(&tc_mem.world.transforms)
	for tr, _ in engine.pool_next(&it_c) {
		if tr.scene == loaded {
			count += 1
		}
	}
	testing.expect(t, count < 100, fmt.tprintf("transform count should be finite/small, got %d", count))
}

// Reverting an override on nested-variant content must restore the value to the
// variant's BAKED baseline (its own inherited value), not a value from the
// variant's unresolved file.
@(test)
test_variant_nested_revert :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_variant_nested_revert.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostVariant.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	tcv := find_transform_named(&tc_mem.world, loaded, "TransformC_Variant", true)
	testing.expect(t, tcv != {})
	if tcv == {} do return
	ct := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tcv))
	if ct == nil do return
	// VariantC's baked baseline for TransformC position is {71,81,91}.
	testing.expect_value(t, ct.position, [3]f32{71, 81, 91})

	// Override it in the host, save+reload so the override lands on the host NS.
	ct.position = {7, 7, 7}
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))
	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	tcv2 := find_transform_named(&tc_mem.world, reloaded, "TransformC_Variant", true)
	testing.expect(t, tcv2 != {})
	if tcv2 == {} do return
	ct2 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tcv2))
	if ct2 == nil do return
	testing.expect_value(t, ct2.position, [3]f32{7, 7, 7})

	// Find the host NS + target that owns the override.
	owning_ns: ^engine.NestedScene
	owning_target: engine.PPtr
	for &nsr in reloaded.nested_scenes {
		for ov in nsr.overrides {
			if strings.compare(ov.property_path, "position") == 0 && override_vec3_matches(ov.value, {7, 7, 7}) {
				owning_ns = &nsr
				owning_target = ov.target
				break
			}
		}
		if owning_ns != nil do break
	}
	testing.expect(t, owning_ns != nil, "host should own the nested-content override")
	if owning_ns == nil do return

	engine.nested_scene_revert_override(reloaded, owning_ns, owning_target, "position", &ct2.position)

	// Override removed, and the field restored to the variant's baked baseline.
	for ov in owning_ns.overrides {
		testing.expect(t, !(engine.pptr_equals(ov.target, owning_target) && strings.compare(ov.property_path, "position") == 0),
			"override should be removed after revert")
	}
	testing.expect_value(t, ct2.position, [3]f32{71, 81, 91})
}

// Reproduces the editor workflow: open a variant, nest another variant inside
// it, save, reload — the nested variant must persist. This is the variant-of-
// variant nesting case where inner placeholder NS records leaked into the file.
@(test)
test_variant_nest_variant_round_trip :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_variant_nest_variant.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	// Open VariantC (itself a variant of TestC).
	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/VariantC.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded
	engine.sm_scene_set_active(loaded)

	// Nest a second VariantC under the variant's root.
	variant_guid, _ := uuid.read("ba583c80-c557-4eae-8a6e-fa440602cef2")
	root_tH := engine.Transform_Handle(loaded.root.handle)
	nested := engine.scene_instantiate_guid_nested(engine.Asset_GUID(variant_guid), root_tH)
	testing.expect(t, nested != {}, "nesting a variant under a variant should succeed")
	if nested == {} do return

	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	// No leaked inner NS records in the file.
	{
		sf, fok := engine.scene_file_load(tc_mem.path)
		testing.expect(t, fok)
		if fok {
			tr_lids := make(map[engine.Local_ID]bool, 0, context.temp_allocator)
			for tr in sf.transforms do tr_lids[tr.local_id] = true
			for ns in sf.nested_scenes {
				if ns.transform_parent == 0 do continue
				testing.expect(t, tr_lids[ns.transform_parent],
					fmt.tprintf("persisted NS host transform_parent=%d must exist in file", ns.transform_parent))
			}
			engine.scene_file_destroy(&sf)
		}
	}

	// Reload: both the variant's own content and the nested variant survive.
	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	// Two TransformC_Variant instances (the host variant's own + the nested one).
	count := 0
	it_cv := engine.pool_iterator(&tc_mem.world.transforms)
	for tr, _ in engine.pool_next(&it_cv) {
		if tr.scene == reloaded && strings.compare(tr.name, "TransformC_Variant") == 0 {
			count += 1
		}
	}
	testing.expect(t, count >= 2, fmt.tprintf("expected the host variant + nested variant content after reload, got %d", count))
}

// Reproduces the editor bug: open a variant (VariantC), nest ANOTHER variant
// under its root (variant-in-variant — same shape as bullet_Variant > c_Variant),
// then EDIT the nested variant's content. The edit must be captured as an
// override on the host variant's root NS and survive save + reload.
@(test)
test_variant_nested_in_variant_edit_round_trip :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_variant_in_variant_edit.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	// Open VariantC (itself a variant of TestC).
	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/VariantC.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded
	engine.sm_scene_set_active(loaded)

	// Nest a second VariantC under the variant's root.
	variant_guid, _ := uuid.read("ba583c80-c557-4eae-8a6e-fa440602cef2")
	root_tH := engine.Transform_Handle(loaded.root.handle)
	nested := engine.scene_instantiate_guid_nested(engine.Asset_GUID(variant_guid), root_tH)
	testing.expect(t, nested != {}, "nesting a variant under a variant should succeed")
	if nested == {} do return

	// Record the host root's child order BEFORE editing, so we can assert it is
	// stable across the edit + reload (the reported "siblings reorder" symptom).
	root_t := engine.pool_get(&tc_mem.world.transforms, engine.Handle(root_tH))
	testing.expect(t, root_t != nil)
	order_before := make([dynamic]string, 0, 8, context.temp_allocator)
	if root_t != nil {
		for ch in root_t.children {
			cht, ok := engine.scene_ref_resolve_transform(loaded, ch, root_tH)
			if !ok do continue
			c := engine.pool_get(&tc_mem.world.transforms, engine.Handle(cht))
			if c != nil do append(&order_before, strings.clone(c.name, context.temp_allocator))
		}
	}

	// Find the nested variant's content transform and edit a field that is not
	// already overridden by the inner variant (scale; inner overrides name/pos).
	// There are two TransformC_Variant instances now (host's own + the nested);
	// pick the one whose enclosing host is the freshly-nested instance.
	target_tH: engine.Transform_Handle = {}
	it_t := engine.pool_iterator(&tc_mem.world.transforms)
	for tr, ih in engine.pool_next(&it_t) {
		if tr.scene != loaded do continue
		if strings.compare(tr.name, "TransformC_Variant") != 0 do continue
		th := ih
		th.type_key = .Transform
		h := engine.Transform_Handle(th)
		if engine.transform_nested_enclosing_host(h) == nested {
			target_tH = h
			break
		}
	}
	testing.expect(t, target_tH != {}, "nested variant's content transform should resolve")
	if target_tH == {} do return
	ct := engine.pool_get(&tc_mem.world.transforms, engine.Handle(target_tH))
	if ct == nil do return
	ct.scale = {3, 3, 3}

	testing.expect(t, engine.scene_save(loaded, tc_mem.path), "save should succeed")

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	// (1) The edited scale must survive reload (the "changes are gone" symptom).
	rroot_tH := engine.Transform_Handle(reloaded.root.handle)
	got_tH: engine.Transform_Handle = {}
	want_scale := [3]f32{3, 3, 3}
	it_g := engine.pool_iterator(&tc_mem.world.transforms)
	for tr, ih in engine.pool_next(&it_g) {
		if tr.scene != reloaded do continue
		if strings.compare(tr.name, "TransformC_Variant") != 0 do continue
		if tr.scale == want_scale {
			th := ih
			th.type_key = .Transform
			got_tH = engine.Transform_Handle(th)
			break
		}
	}
	testing.expect(t, got_tH != {}, "edited nested-variant scale {3,3,3} must persist across save+reload")

	// (2) The host root's child order must be unchanged (the "siblings reorder"
	// symptom).
	rroot_t := engine.pool_get(&tc_mem.world.transforms, engine.Handle(rroot_tH))
	testing.expect(t, rroot_t != nil)
	if rroot_t != nil {
		order_after := make([dynamic]string, 0, 8, context.temp_allocator)
		for ch in rroot_t.children {
			cht, ok := engine.scene_ref_resolve_transform(reloaded, ch, rroot_tH)
			if !ok do continue
			c := engine.pool_get(&tc_mem.world.transforms, engine.Handle(cht))
			if c != nil do append(&order_after, strings.clone(c.name, context.temp_allocator))
		}
		testing.expect_value(t, len(order_after), len(order_before))
		if len(order_after) == len(order_before) {
			for i in 0 ..< len(order_before) {
				testing.expect(t, strings.compare(order_before[i], order_after[i]) == 0,
					fmt.tprintf("sibling order changed at %d: before=%s after=%s", i, order_before[i], order_after[i]))
			}
		}
	}
}

// Variant-edit propagation into a nesting host is covered in
// packages/prefabs_example/tests against that package's committed scenes.

// THE central prefab-chain test — the hermetic counterpart to the scenario
// tests in packages/prefabs_example/tests, which run on committed editable
// files and so can never pin authored values. This one builds the chain from
// scratch through the AUTHORING APIs (variant file creation, nesting,
// override capture on save) and asserts EXACT values end to end:
//   (1) authoring captured the deep override on the root variant NS with the
//       exact edited value,
//   (2) editing inherited content and saving to the SAME path (the way the
//       editor overwrites the open file) persists across reload, without the
//       root child order drifting,
//   (3) the override applies when the variant is NESTED, not only top-level,
//   (4) reverting the override restores the exact inherited base value.
@(test)
test_prefab_chain_authoring_semantics :: proc(t: ^testing.T) {
	fx: Fixture_Chain
	defer fixture_chain_destroy(&fx)
	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	fx_ok: bool
	fx, fx_ok = fixture_chain_author(t, tc_mem, "moonhug/tests/_fx_chain_semantics")
	if !fx_ok do return
	tmp := fx.bv_path

	// (1) Authoring capture is exact: the file's root variant NS carries the
	// color override with the value the edit wrote.
	{
		sf, ok := engine.scene_file_load(tmp)
		testing.expect(t, ok, "authored bullet_Variant file loads")
		if !ok do return
		defer engine.scene_file_destroy(&sf)
		captured := false
		for &ns in sf.nested_scenes {
			if ns.transform_parent != 0 do continue
			for ov in ns.overrides {
				if ov.property_path != "color" do continue
				arr, is_arr := ov.value.(json.Array)
				if !is_arr || len(arr) < 4 do continue
				got: [4]f32
				for k in 0 ..< 4 do got[k] = f32(arr[k].(json.Float))
				if fixture_color_close(got, FIXTURE_COLOR_DEEP) do captured = true
			}
		}
		testing.expect(t, captured, "authoring must capture the deep override on the root NS with the exact value")
	}

	loaded := engine.scene_load(tmp)
	testing.expect(t, loaded != nil, "bullet_Variant.scene should load")
	if loaded == nil do return
	tc_mem.scene = loaded
	engine.sm_scene_set_active(loaded)

	root_tH := engine.Transform_Handle(loaded.root.handle)
	root_t := engine.pool_get(&tc_mem.world.transforms, engine.Handle(root_tH))
	testing.expect(t, root_t != nil)
	order_before := make([dynamic]string, 0, 8, context.temp_allocator)
	if root_t != nil {
		for ch in root_t.children {
			cht, ok := engine.scene_ref_resolve_transform(loaded, ch, root_tH)
			if !ok do continue
			c := engine.pool_get(&tc_mem.world.transforms, engine.Handle(cht))
			if c != nil do append(&order_before, strings.clone(c.name, context.temp_allocator))
		}
	}

	// Find a Light on nested-owned (inherited) content and change color.
	edited_lid: engine.Local_ID = 0
	new_color := [4]f32{0.123, 0.456, 0.789, 1}
	it_e := engine.pool_iterator(&tc_mem.world.transforms)
	for tr, ih in engine.pool_next(&it_e) {
		if tr.scene != loaded do continue
		if !tr.nested_owned do continue
		th := ih
		th.type_key = .Transform
		h := engine.Transform_Handle(th)
		_, lt := engine.transform_get_comp(h, engine.Light)
		if lt != nil {
			lt.color = new_color
			edited_lid = tr.local_id
			break
		}
	}
	testing.expect(t, edited_lid != 0, "should find a Light on inherited content to edit")
	if edited_lid == 0 do return

	testing.expect(t, engine.scene_save(loaded, tmp), "save should succeed")

	reloaded := engine.scene_load(tmp)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	// (1) edited color survives reload.
	found := false
	it_f := engine.pool_iterator(&tc_mem.world.transforms)
	for tr, ih in engine.pool_next(&it_f) {
		if tr.scene != reloaded do continue
		th := ih
		th.type_key = .Transform
		h := engine.Transform_Handle(th)
		_, lt := engine.transform_get_comp(h, engine.Light)
		if lt != nil && lt.color == new_color do found = true
	}
	testing.expect(t, found, "edited inherited-c_Variant color must persist across save+reload")

	// (2b) root child order stable.
	rroot_tH := engine.Transform_Handle(reloaded.root.handle)
	rroot_t := engine.pool_get(&tc_mem.world.transforms, engine.Handle(rroot_tH))
	if rroot_t != nil {
		order_after := make([dynamic]string, 0, 8, context.temp_allocator)
		for ch in rroot_t.children {
			cht, ok := engine.scene_ref_resolve_transform(reloaded, ch, rroot_tH)
			if !ok do continue
			c := engine.pool_get(&tc_mem.world.transforms, engine.Handle(cht))
			if c != nil do append(&order_after, strings.clone(c.name, context.temp_allocator))
		}
		testing.expect_value(t, len(order_after), len(order_before))
		if len(order_after) == len(order_before) {
			for i in 0 ..< len(order_before) {
				testing.expect(t, strings.compare(order_before[i], order_after[i]) == 0,
					fmt.tprintf("sibling order changed at %d: before=%s after=%s", i, order_before[i], order_after[i]))
			}
		}
	}

	// (4) Revert restores the EXACT inherited base value. The live world only
	// — nothing is saved, so the file keeps new_color for step (3).
	{
		root_ns: ^engine.NestedScene = nil
		for &ns in reloaded.nested_scenes {
			if engine.nested_scene_is_root_variant(reloaded, &ns) {
				root_ns = &ns
				break
			}
		}
		testing.expect(t, root_ns != nil, "root variant NS")
		if root_ns == nil do return
		target: engine.PPtr
		has := false
		for ov in root_ns.overrides {
			if ov.property_path != "color" do continue
			target = ov.target
			has = true
		}
		testing.expect(t, has, "the deep color override survives on the root NS")
		if !has do return
		lt, lt_h := fixture_find_light(&tc_mem.world, reloaded, nested_only = true)
		testing.expect(t, lt != nil, "live inherited light")
		if lt == nil do return
		engine.nested_scene_revert_override(reloaded, root_ns, target, "color")
		_, lt2 := engine.transform_get_comp(lt_h, engine.Light)
		testing.expect(t, lt2 != nil)
		if lt2 != nil {
			testing.expect(t, fixture_color_close(lt2.color, FIXTURE_COLOR_BASE),
				fmt.tprintf("revert must restore the exact base %v, got %v", FIXTURE_COLOR_BASE, lt2.color))
		}
	}

	// (3) The override applies when the variant is NESTED: a fresh scene
	// instantiating bullet_Variant shows the file's current override value
	// (new_color — the revert above never saved).
	fresh_path := strings.concatenate({fx.dir, "/fresh.scene"}, context.temp_allocator)
	testing.expect(t, fixture_write_empty_scene(fresh_path, "Fresh"), "write fresh host")
	defer {
		os.remove(fresh_path)
		os.remove(strings.concatenate({fresh_path, ".meta"}, context.temp_allocator))
	}
	asset_pipeline.asset_db_refresh()
	fresh := engine.scene_load(fresh_path)
	testing.expect(t, fresh != nil, "fresh host loads")
	if fresh == nil do return
	tc_mem.scene = fresh
	engine.sm_scene_set_active(fresh)
	nested := engine.scene_instantiate_guid_nested(fx.bv_guid, engine.Transform_Handle(fresh.root.handle))
	testing.expect(t, nested != {}, "nesting bullet_Variant should succeed")
	if nested == {} do return
	fsr, _ := fixture_find_light(&tc_mem.world, fresh)
	testing.expect(t, fsr != nil && fixture_color_close(fsr.color, new_color),
		"the deep override must apply to nested content with the exact file value")
}

// USER-REPORTED REGRESSION: host scene overrides a color DEEP inside a nested
// variant instance (host -> bullet_Variant -> c). The variant's own value for
// that color is then edited and saved. Reverting the host's override must
// restore the variant's CURRENT baked value — not the value from before the
// variant edit.
@(test)
test_host_override_revert_after_source_edit :: proc(t: ^testing.T) {
	dir := "moonhug/tests/_tmp_revert_stale"
	_ = os.make_directory(dir)
	defer os.remove(dir)
	c_path := strings.concatenate({dir, "/c.scene"}, context.temp_allocator)
	bullet_path := strings.concatenate({dir, "/bullet.scene"}, context.temp_allocator)
	bv_path := strings.concatenate({dir, "/bullet_Variant.scene"}, context.temp_allocator)
	host_path := strings.concatenate({dir, "/host.scene"}, context.temp_allocator)
	defer {
		for p in ([]string{c_path, bullet_path, bv_path, host_path}) {
			_ = os.remove(p)
			_ = os.remove(strings.concatenate({p, ".meta"}, context.temp_allocator))
		}
	}

	COLOR_BASE := [4]f32{0.5, 0, 0, 1}       // authored in c.scene
	COLOR_HOST := [4]f32{0, 0, 1, 1}         // host override
	COLOR_VARIANT := [4]f32{0.9, 0.9, 0.1, 1} // edited into bullet_Variant later

	c_json := `{
  "root": 1,
  "next_local_id": 10,
  "transforms": [
    {
      "local_id": 1, "name": "CRoot", "is_active": true,
      "position": [0,0,0], "rotation": [0,0,0,1], "scale": [1,1,1], "render_layer": 1,
      "parent": {"pptr": {"local_id": 0, "guid": "00000000-0000-0000-0000-000000000000"}},
      "children": [{"pptr": {"local_id": 2, "guid": "00000000-0000-0000-0000-000000000000"}}],
      "components": []
    },
    {
      "local_id": 2, "name": "C", "is_active": true,
      "position": [0,0,0], "rotation": [0,0,0,1], "scale": [1,1,1], "render_layer": 1,
      "parent": {"pptr": {"local_id": 1, "guid": "00000000-0000-0000-0000-000000000000"}},
      "children": [], "components": [{"local_id": 3}]
    }
  ],
  "nested_scenes": [], "breadcrumbs": [],
  "components": [
    {"__type": "9f36ee91-34b6-4636-a360-ee872af0436b",
     "base": {"local_id": 3, "enabled": true},
     "color": [0.5, 0, 0, 1]}
  ]
}`
	testing.expect(t, os.write_entire_file(c_path, transmute([]byte)c_json) == nil)

	engine.asset_db_init(dir)
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	w := &tc_mem.world

	find_light :: proc(w: ^engine.World, s: ^engine.Scene) -> ^engine.Light {
		it := engine.pool_iterator(&w.transforms)
		for tr, ih in engine.pool_next(&it) {
			if tr.scene != s do continue
			th := ih
			th.type_key = .Transform
			h := engine.Transform_Handle(th)
			_, lt := engine.transform_get_comp(h, engine.Light)
			if lt != nil do return lt
		}
		return nil
	}
	close_to :: proc(a, b: [4]f32) -> bool {
		d := a - b
		return d.x*d.x + d.y*d.y + d.z*d.z + d.w*d.w < 0.0001
	}

	// bullet.scene: nests c.
	c_guid, cok := engine.asset_db_get_guid(c_path)
	testing.expect(t, cok, "c.scene registered")
	{
		hostH := engine.scene_instantiate_guid_nested(engine.Asset_GUID(c_guid), engine.Transform_Handle(tc_mem.scene.root.handle))
		testing.expect(t, hostH != {}, "c should instantiate into bullet")
		testing.expect(t, engine.scene_save(tc_mem.scene, bullet_path), "save bullet")
	}

	// bullet_Variant.scene: variant of bullet.
	testing.expect(t, engine.scene_create_variant_file(bullet_path, bv_path), "create variant file")
	asset_pipeline.asset_db_refresh()
	bv_guid, bvok := engine.asset_db_get_guid(bv_path)
	testing.expect(t, bvok, "variant registered")

	// host.scene: nests bullet_Variant; override the deep c color. Starts as a
	// minimal empty file so it arrives through the normal load path.
	host_json := `{
  "root": 1,
  "next_local_id": 5,
  "transforms": [
    {
      "local_id": 1, "name": "HostRoot", "is_active": true,
      "position": [0,0,0], "rotation": [0,0,0,1], "scale": [1,1,1], "render_layer": 1,
      "parent": {"pptr": {"local_id": 0, "guid": "00000000-0000-0000-0000-000000000000"}},
      "children": [], "components": []
    }
  ],
  "nested_scenes": [], "breadcrumbs": [], "components": []
}`
	testing.expect(t, os.write_entire_file(host_path, transmute([]byte)host_json) == nil)
	asset_pipeline.asset_db_refresh()
	host := engine.scene_load(host_path)
	testing.expect(t, host != nil, "empty host loads")
	if host == nil do return
	tc_mem.scene = host
	{
		hostH := engine.scene_instantiate_guid_nested(engine.Asset_GUID(bv_guid), engine.Transform_Handle(host.root.handle))
		testing.expect(t, hostH != {}, "bullet_Variant should instantiate into host")
		lt := find_light(w, host)
		testing.expect(t, lt != nil, "live light in host")
		if lt == nil do return
		testing.expect(t, close_to(lt.color, COLOR_BASE), "pre-override color is the authored base")
		lt.color = COLOR_HOST
		testing.expect(t, engine.scene_save(host, host_path), "save host")
	}

	// Edit the variant's own value for the same color and save it.
	{
		bv := engine.scene_load(bv_path)
		testing.expect(t, bv != nil, "variant loads")
		if bv == nil do return
		tc_mem.scene = bv
		lt := find_light(w, bv)
		testing.expect(t, lt != nil, "live light in variant")
		if lt == nil do return
		lt.color = COLOR_VARIANT
		testing.expect(t, engine.scene_save(bv, bv_path), "save variant")
	}

	// Fresh host: the host override still wins over the edited variant.
	host2 := engine.scene_load(host_path)
	testing.expect(t, host2 != nil, "host reloads")
	if host2 == nil do return
	tc_mem.scene = host2
	lt := find_light(w, host2)
	testing.expect(t, lt != nil)
	if lt == nil do return
	testing.expect(t, close_to(lt.color, COLOR_HOST), fmt.tprintf("host override applies after reload (got %v)", lt.color))

	// Revert the host override: the live value must become the variant's
	// CURRENT baked color (COLOR_VARIANT), not the stale pre-edit base.
	reverted := false
	for &ns in host2.nested_scenes {
		if ns.expand_parent != {} do continue
		if engine.nested_scene_is_root_variant(host2, &ns) do continue
		for ov in ns.overrides {
			if ov.property_path != "color" do continue
			engine.nested_scene_revert_override(host2, &ns, ov.target, "color")
			reverted = true
			break
		}
		if reverted do break
	}
	testing.expect(t, reverted, "host should carry a color override to revert")
	if !reverted do return

	testing.expect(t, close_to(lt.color, COLOR_VARIANT),
		fmt.tprintf("revert must restore the variant's CURRENT color %v, got %v", COLOR_VARIANT, lt.color))
}

// Bulk Apply (the Overrides dropdown): nested_scene_apply_entries pushes the
// chosen entries into the instance's own Prefab Asset in one file write. This
// covers the SHALLOW paths — a field override patches the prefab's own row, an
// added component grafts into the prefab file — and the record drop afterward.
// SpriteDup.scene is rewritten on disk, so it is snapshotted and restored.
@(test)
test_apply_entries_shallow_field_and_added_component :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	prefab_path := "moonhug/tests/fixtures/nested_scenes/SpriteDup.scene"
	orig, read_err := os.read_entire_file(prefab_path, context.allocator)
	testing.expect(t, read_err == nil, "should read SpriteDup.scene fixture")
	if read_err != nil do return
	defer {
		_ = os.write_entire_file(prefab_path, orig)
		delete(orig)
	}

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_apply_entries_shallow.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostDup.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	sprite_tH := find_transform_named(&tc_mem.world, loaded, "SpriteA", true)
	testing.expect(t, sprite_tH != {})
	if sprite_tH == {} do return
	st := engine.pool_get(&tc_mem.world.transforms, engine.Handle(sprite_tH))
	if st == nil do return
	inner_host := engine.transform_immediate_nested_host(sprite_tH)
	if inner_host == {} do return

	// One field override plus one added component, so one apply exercises both
	// plan shapes.
	want_pos := [3]f32{7, 8, 9}
	st.position = want_pos
	_, comp_ptr := engine.transform_add_comp(sprite_tH, .Camera)
	testing.expect(t, comp_ptr != nil)
	if comp_ptr == nil do return
	comp_lid := (cast(^engine.CompData)comp_ptr).local_id
	type_guid := uuid.to_string(engine.get_guid_by_type_key(.Camera), context.temp_allocator)
	_, rec_ok := engine.nested_scene_record_component_added(
		loaded, inner_host, st.local_id, comp_lid, type_guid,
		comp_ptr, engine.get_typeid_by_type_key(.Camera),
	)
	testing.expect(t, rec_ok)

	testing.expect(t, engine.scene_save(loaded, tc_mem.path))
	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	// The NS host is the materialized instance root — locate it through the
	// native NS record rather than by name.
	native_ns: ^engine.NestedScene
	for &ns_it in reloaded.nested_scenes {
		if ns_it.expand_parent == {} {
			native_ns = &ns_it
			break
		}
	}
	testing.expect(t, native_ns != nil)
	if native_ns == nil do return
	host_h := engine.nested_scene_resolve_host_handle(reloaded, native_ns)
	testing.expect(t, host_h != {})
	if host_h == {} do return
	host_tH := engine.Transform_Handle(host_h)

	entries := engine.nested_scene_list_overrides(reloaded, native_ns)
	testing.expect(t, len(entries) > 0, "the instance should list overrides to apply")
	has_added := false
	for e in entries do if e.kind == .Added_Component do has_added = true
	testing.expect(t, has_added, "the added component should be listed")

	// Every subject is shallow, so the common target list is exactly the
	// instance's own prefab, as the owner.
	targets := engine.nested_scene_apply_targets_common(reloaded, native_ns, entries)
	testing.expect_value(t, len(targets), 1)
	if len(targets) != 1 do return
	testing.expect(t, targets[0].is_owner)

	ok := engine.nested_scene_apply_entries(reloaded, host_tH, targets[0].guid, entries)
	testing.expect(t, ok, "apply entries should succeed")

	// Visible overrides are gone from the (re-found — apply propagates) root NS;
	// the host's own root default name override is intentionally left intact.
	ns_after := engine.scene_find_nested_scene_for_host(reloaded, host_tH)
	testing.expect(t, ns_after != nil)
	if ns_after != nil {
		testing.expect_value(t, len(engine.nested_scene_list_overrides(reloaded, ns_after)), 0)
		testing.expect(t, !engine.nested_scene_has_visible_overrides(reloaded, ns_after))
		testing.expect_value(t, len(ns_after.added_components), 0)
	}

	// SpriteDup.scene on disk carries both: the position on SpriteA's row
	// (lid 2) and the component row linked under it.
	sf, fok := engine.scene_file_load(prefab_path)
	testing.expect(t, fok)
	if fok {
		pos_ok := false
		comp_link := 0
		for tr in sf.transforms {
			if tr.local_id != 2 do continue
			pos_ok = tr.position == want_pos
			for c in tr.components {
				if c.local_id == comp_lid do comp_link += 1
			}
			break
		}
		testing.expect(t, pos_ok, "SpriteA's prefab row should carry the applied position")
		testing.expect_value(t, comp_link, 1)
		engine.scene_file_destroy(&sf)
	}

	// Save + reload: the component is prefab content now — present exactly once,
	// with no addition record re-invented.
	testing.expect(t, engine.scene_save(reloaded, tc_mem.path))
	{
		sf2, f2 := engine.scene_file_load(tc_mem.path)
		testing.expect(t, f2)
		if f2 {
			count := 0
			for ns_f in sf2.nested_scenes do count += len(ns_f.added_components)
			testing.expect_value(t, count, 0)
			engine.scene_file_destroy(&sf2)
		}
	}
	engine.sm_scene_destroy_or_unload(reloaded)
	engine.sm_scene_set_active(nil)
	r2 := engine.scene_load(tc_mem.path)
	testing.expect(t, r2 != nil)
	if r2 == nil do return
	tc_mem.scene = r2
	sprite2 := find_transform_named(&tc_mem.world, r2, "SpriteA", true)
	testing.expect(t, sprite2 != {})
	if sprite2 != {} {
		st2 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(sprite2))
		n_groups := 0
		for c in st2.components {
			if c.handle.type_key == .Camera do n_groups += 1
		}
		testing.expect_value(t, n_groups, 1)
		testing.expect_value(t, st2.position, want_pos)
	}
}

// Bulk Apply, DEEP structural path: a component added to TransformC (inside
// TestC, one hop below the instance's prefab TestB) applies into TestB.scene as
// an added_components record on its NS-for-TestC — the record the file would
// carry had the component been added while editing TestB. The peer instance
// (TestB2, same prefab) picks it up through propagation. TestB.scene is
// rewritten on disk, so it is snapshotted and restored.
@(test)
test_apply_entries_deep_added_component :: proc(t: ^testing.T) {
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	testb_path := "moonhug/tests/fixtures/nested_scenes/TestB.scene"
	orig, read_err := os.read_entire_file(testb_path, context.allocator)
	testing.expect(t, read_err == nil, "should read TestB.scene fixture")
	if read_err != nil do return
	defer {
		_ = os.write_entire_file(testb_path, orig)
		delete(orig)
	}

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_apply_entries_deep.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_b1 := find_transform_named(&tc_mem.world, loaded, "TestB", false)
	tc_under_b1 := find_nested_named_under_host(&tc_mem.world, loaded, host_b1, "TransformC")
	testing.expect(t, host_b1 != {} && tc_under_b1 != {})
	if host_b1 == {} || tc_under_b1 == {} do return
	t_c := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_under_b1))
	if t_c == nil do return
	inner_host := engine.transform_immediate_nested_host(tc_under_b1)
	if inner_host == {} do return

	_, comp_ptr := engine.transform_add_comp(tc_under_b1, .Camera)
	testing.expect(t, comp_ptr != nil)
	if comp_ptr == nil do return
	comp_lid := (cast(^engine.CompData)comp_ptr).local_id
	type_guid := uuid.to_string(engine.get_guid_by_type_key(.Camera), context.temp_allocator)
	_, rec_ok := engine.nested_scene_record_component_added(
		loaded, inner_host, t_c.local_id, comp_lid, type_guid,
		comp_ptr, engine.get_typeid_by_type_key(.Camera),
	)
	testing.expect(t, rec_ok)

	testing.expect(t, engine.scene_save(loaded, tc_mem.path))
	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	host_b2 := find_transform_named(&tc_mem.world, reloaded, "TestB", false)
	testing.expect(t, host_b2 != {})
	if host_b2 == {} do return
	ns := engine.scene_find_nested_scene_for_host(reloaded, host_b2)
	testing.expect(t, ns != nil)
	if ns == nil do return

	// Apply ONLY the added-component entry, so the fixture's own field
	// overrides stay on the instance.
	entries := engine.nested_scene_list_overrides(reloaded, ns)
	which := make(map[int]bool, 0, context.temp_allocator)
	for e, i in entries {
		if e.kind == .Added_Component do which[i] = true
	}
	testing.expect_value(t, len(which), 1)
	if len(which) != 1 do return

	// Structural targets for a 1-hop subject: the record in TestB, or baked
	// into the owner TestC. Apply as a record in TestB (the closest).
	targets := engine.nested_scene_apply_targets_common(reloaded, ns, entries, &which)
	testing.expect_value(t, len(targets), 2)
	if len(targets) != 2 do return
	testing.expect(t, !targets[0].is_owner && targets[1].is_owner)

	ok := engine.nested_scene_apply_entries(reloaded, host_b2, targets[0].guid, entries, &which)
	testing.expect(t, ok, "deep structural apply should succeed")

	ns_after := engine.scene_find_nested_scene_for_host(reloaded, host_b2)
	testing.expect(t, ns_after != nil)
	if ns_after != nil {
		testing.expect_value(t, len(ns_after.added_components), 0)
	}

	// TestB.scene's NS-for-TestC now carries the record, owner un-projected to
	// TransformC's lid in TestC's own namespace (2).
	guid_c, _ := uuid.read("ee7d67e6-2c06-41a5-a1f2-3b021b642202")
	guid_c_a := engine.Asset_GUID(guid_c)
	sf, fok := engine.scene_file_load(testb_path)
	testing.expect(t, fok)
	if fok {
		found := false
		for ns_f in sf.nested_scenes {
			if ns_f.source_prefab != guid_c_a do continue
			for ac in ns_f.added_components {
				testing.expect_value(t, ac.owner.guid, guid_c_a)
				testing.expect_value(t, ac.owner.local_id, engine.Local_ID(2))
				testing.expect_value(t, ac.local_id, comp_lid)
				found = true
			}
		}
		testing.expect(t, found, "TestB.scene NS-for-TestC should gain the added_components record")
		engine.scene_file_destroy(&sf)
	}

	// Propagation re-resolves both TestB instances — the PEER (TestB2) now has
	// the component too, since the record is shared prefab state.
	check_instance :: proc(t: ^testing.T, world: ^engine.World, s: ^engine.Scene, host_name: string) {
		host := find_transform_named(world, s, host_name, false)
		tc := find_nested_named_under_host(world, s, host, "TransformC")
		testing.expectf(t, host != {} && tc != {}, "%s/TransformC should be live", host_name)
		if tc == {} do return
		tct := engine.pool_get(&world.transforms, engine.Handle(tc))
		n := 0
		for c in tct.components {
			if c.handle.type_key == .Camera do n += 1
		}
		testing.expectf(t, n == 1, "%s/TransformC should carry the component once, has %d", host_name, n)
	}
	check_instance(t, &tc_mem.world, reloaded, "TestB")
	check_instance(t, &tc_mem.world, reloaded, "TestB2")
}

// Apply through a VARIANT chain, closest target: HostVariant hosts VariantC
// (a variant of TestC). A field override on variant content lists two targets —
// the variant (as a record on its root NS, since its file has no base rows)
// and the base TestC (baked). Applying to the VARIANT replaces its root NS's
// existing override for the same field. VariantC.scene is rewritten on disk,
// so it is snapshotted and restored.
@(test)
test_apply_variant_record_target :: proc(t: ^testing.T) {

	variant_path := "moonhug/tests/fixtures/nested_scenes/VariantC.scene"
	orig, read_err := os.read_entire_file(variant_path, context.allocator)
	testing.expect(t, read_err == nil)
	if read_err != nil do return
	defer {
		_ = os.write_entire_file(variant_path, orig)
		delete(orig)
	}

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_apply_variant_rec.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	// AFTER setup: the asset index parses typed SceneFiles, which needs the
	// Asset_GUID unmarshaler serialization.init (inside setup) registers —
	// indexing before that silently yields no root_info, and the variant
	// chain below depends on it.
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostVariant.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_v := find_transform_named(&tc_mem.world, loaded, "VariantHost", false)
	tc_v := find_nested_named_under_host(&tc_mem.world, loaded, host_v, "TransformC_Variant")
	testing.expect(t, host_v != {} && tc_v != {})
	if host_v == {} || tc_v == {} do return

	t_c := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_v))
	if t_c == nil do return
	want_pos := [3]f32{200, 300, 400}
	t_c.position = want_pos
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	guid_v, _ := uuid.read("ba583c80-c557-4eae-8a6e-fa440602cef2")
	guid_v_a := engine.Asset_GUID(guid_v)
	guid_c, _ := uuid.read("ee7d67e6-2c06-41a5-a1f2-3b021b642202")
	guid_c_a := engine.Asset_GUID(guid_c)

	owning_ns: ^engine.NestedScene
	owning_target: engine.PPtr
	vr_outer: for &ns_iter in reloaded.nested_scenes {
		if ns_iter.expand_parent != {} do continue
		for ov in ns_iter.overrides {
			if strings.compare(ov.property_path, "position") == 0 && override_vec3_matches(ov.value, want_pos) {
				owning_ns = &ns_iter
				owning_target = ov.target
				break vr_outer
			}
		}
	}
	testing.expect(t, owning_ns != nil)
	if owning_ns == nil do return

	// Two targets, closest first: the variant (record), then the base (owner).
	targets := engine.nested_scene_apply_targets(reloaded, owning_ns, owning_target)
	testing.expect_value(t, len(targets), 2)
	if len(targets) != 2 do return
	testing.expect(t, !targets[0].is_owner && targets[0].guid == guid_v_a,
		"closest target should be the variant, as a record")
	testing.expect(t, targets[1].is_owner && targets[1].guid == guid_c_a,
		"deepest target should be the base TestC, baked")

	testing.expect(t, engine.nested_scene_apply_override(reloaded, owning_ns, owning_target, "position", 2))

	// VariantC.scene's root NS holds the applied value — REPLACING its previous
	// position override for the same row, not duplicating it.
	sf, fok := engine.scene_file_load(variant_path)
	testing.expect(t, fok)
	if fok {
		n_pos := 0
		val_ok := false
		for ns_f in sf.nested_scenes {
			if ns_f.transform_parent != 0 do continue
			for ov in ns_f.overrides {
				if ov.target.local_id != 2 || strings.compare(ov.property_path, "position") != 0 do continue
				n_pos += 1
				val_ok = override_vec3_matches(ov.value, want_pos)
			}
		}
		testing.expect_value(t, n_pos, 1)
		testing.expect(t, val_ok, "the variant's position override should hold the applied value")
		engine.scene_file_destroy(&sf)
	}

	// Live value survives propagation (it is the new baseline through the variant).
	host_v2 := find_transform_named(&tc_mem.world, reloaded, "VariantHost", false)
	tc_v2 := find_nested_named_under_host(&tc_mem.world, reloaded, host_v2, "TransformC_Variant")
	testing.expect(t, tc_v2 != {})
	if tc_v2 != {} {
		t_c2 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_v2))
		if t_c2 != nil do testing.expect_value(t, t_c2.position, want_pos)
	}
}

// Apply through a VARIANT chain, owner target: the value bakes into the base
// TestC's own row, and the variant's SHADOWING override for the same field is
// cleared (shallower-wins would mask the bake otherwise). Both files are
// rewritten on disk, so both are snapshotted and restored.
@(test)
test_apply_variant_owner_bake_clears_variant_override :: proc(t: ^testing.T) {

	variant_path := "moonhug/tests/fixtures/nested_scenes/VariantC.scene"
	base_path := "moonhug/tests/fixtures/nested_scenes/TestC.scene"
	orig_v, ev := os.read_entire_file(variant_path, context.allocator)
	orig_c, ec := os.read_entire_file(base_path, context.allocator)
	testing.expect(t, ev == nil && ec == nil)
	if ev != nil || ec != nil do return
	defer {
		_ = os.write_entire_file(variant_path, orig_v); delete(orig_v)
		_ = os.write_entire_file(base_path, orig_c); delete(orig_c)
	}

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_apply_variant_own.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	// AFTER setup: the asset index parses typed SceneFiles, which needs the
	// Asset_GUID unmarshaler serialization.init (inside setup) registers —
	// indexing before that silently yields no root_info, and the variant
	// chain below depends on it.
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostVariant.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_v := find_transform_named(&tc_mem.world, loaded, "VariantHost", false)
	tc_v := find_nested_named_under_host(&tc_mem.world, loaded, host_v, "TransformC_Variant")
	testing.expect(t, host_v != {} && tc_v != {})
	if host_v == {} || tc_v == {} do return

	t_c := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_v))
	if t_c == nil do return
	want_pos := [3]f32{111, 222, 333}
	t_c.position = want_pos
	testing.expect(t, engine.scene_save(loaded, tc_mem.path))

	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	owning_ns: ^engine.NestedScene
	owning_target: engine.PPtr
	vo_outer: for &ns_iter in reloaded.nested_scenes {
		if ns_iter.expand_parent != {} do continue
		for ov in ns_iter.overrides {
			if strings.compare(ov.property_path, "position") == 0 && override_vec3_matches(ov.value, want_pos) {
				owning_ns = &ns_iter
				owning_target = ov.target
				break vo_outer
			}
		}
	}
	testing.expect(t, owning_ns != nil)
	if owning_ns == nil do return

	// Level 1 = the owner (base TestC).
	testing.expect(t, engine.nested_scene_apply_override(reloaded, owning_ns, owning_target, "position"))

	// TestC.scene's own TransformC row carries the baked value.
	{
		sf, fok := engine.scene_file_load(base_path)
		testing.expect(t, fok)
		if fok {
			found := false
			for tr in sf.transforms {
				if tr.local_id != 2 do continue
				testing.expect_value(t, tr.position, want_pos)
				found = true
			}
			testing.expect(t, found)
			engine.scene_file_destroy(&sf)
		}
	}

	// VariantC.scene's shadowing position override is GONE (its name override stays).
	{
		sf, fok := engine.scene_file_load(variant_path)
		testing.expect(t, fok)
		if fok {
			has_pos := false
			has_name := false
			for ns_f in sf.nested_scenes {
				if ns_f.transform_parent != 0 do continue
				for ov in ns_f.overrides {
					if ov.target.local_id != 2 do continue
					if strings.compare(ov.property_path, "position") == 0 do has_pos = true
					if strings.compare(ov.property_path, "name") == 0 do has_name = true
				}
			}
			testing.expect(t, !has_pos, "owner bake must clear the variant's shadowing override")
			testing.expect(t, has_name, "unrelated variant overrides must survive")
			engine.scene_file_destroy(&sf)
		}
	}

	// Live value survives (baseline now comes from the base row).
	host_v2 := find_transform_named(&tc_mem.world, reloaded, "VariantHost", false)
	tc_v2 := find_nested_named_under_host(&tc_mem.world, reloaded, host_v2, "TransformC_Variant")
	testing.expect(t, tc_v2 != {})
	if tc_v2 != {} {
		t_c2 := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_v2))
		if t_c2 != nil do testing.expect_value(t, t_c2.position, want_pos)
	}
}

// STRUCTURAL apply into a variant: a component added on variant-instance
// content applies as an added_components record on the variant's root NS, and
// the flatten bakes it — the component survives propagation and a fresh load.
// VariantC.scene is rewritten on disk, so it is snapshotted and restored.
@(test)
test_apply_variant_structural_record :: proc(t: ^testing.T) {

	variant_path := "moonhug/tests/fixtures/nested_scenes/VariantC.scene"
	orig, read_err := os.read_entire_file(variant_path, context.allocator)
	testing.expect(t, read_err == nil)
	if read_err != nil do return
	defer {
		_ = os.write_entire_file(variant_path, orig)
		delete(orig)
	}

	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "moonhug/tests/fixtures/_test_apply_variant_struct.scene")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	// AFTER setup: the asset index parses typed SceneFiles, which needs the
	// Asset_GUID unmarshaler serialization.init (inside setup) registers —
	// indexing before that silently yields no root_info, and the variant
	// chain below depends on it.
	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	loaded := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostVariant.scene")
	testing.expect(t, loaded != nil)
	if loaded == nil do return
	tc_mem.scene = loaded

	host_v := find_transform_named(&tc_mem.world, loaded, "VariantHost", false)
	tc_v := find_nested_named_under_host(&tc_mem.world, loaded, host_v, "TransformC_Variant")
	testing.expect(t, host_v != {} && tc_v != {})
	if host_v == {} || tc_v == {} do return
	st := engine.pool_get(&tc_mem.world.transforms, engine.Handle(tc_v))
	if st == nil do return
	inner_host := engine.transform_immediate_nested_host(tc_v)
	if inner_host == {} do return

	_, comp_ptr := engine.transform_add_comp(tc_v, .Camera)
	testing.expect(t, comp_ptr != nil)
	if comp_ptr == nil do return
	comp_lid := (cast(^engine.CompData)comp_ptr).local_id
	type_guid := uuid.to_string(engine.get_guid_by_type_key(.Camera), context.temp_allocator)
	_, rec_ok := engine.nested_scene_record_component_added(
		loaded, inner_host, st.local_id, comp_lid, type_guid,
		comp_ptr, engine.get_typeid_by_type_key(.Camera),
	)
	testing.expect(t, rec_ok)

	testing.expect(t, engine.scene_save(loaded, tc_mem.path))
	reloaded := engine.scene_load(tc_mem.path)
	testing.expect(t, reloaded != nil)
	if reloaded == nil do return
	tc_mem.scene = reloaded

	host_v2 := find_transform_named(&tc_mem.world, reloaded, "VariantHost", false)
	ns := engine.scene_find_nested_scene_for_host(reloaded, host_v2)
	testing.expect(t, ns != nil)
	if ns == nil do return

	entries := engine.nested_scene_list_overrides(reloaded, ns)
	which := make(map[int]bool, 0, context.temp_allocator)
	for e, i in entries {
		if e.kind == .Added_Component do which[i] = true
	}
	testing.expect_value(t, len(which), 1)
	if len(which) != 1 do return

	// Structural targets: the variant's root NS record, or baked into TestC.
	// Apply to the VARIANT (closest).
	guid_v, _ := uuid.read("ba583c80-c557-4eae-8a6e-fa440602cef2")
	guid_v_a := engine.Asset_GUID(guid_v)
	targets := engine.nested_scene_apply_targets_common(reloaded, ns, entries, &which)
	testing.expect_value(t, len(targets), 2)
	if len(targets) != 2 do return
	testing.expect(t, !targets[0].is_owner && targets[0].guid == guid_v_a)

	ok := engine.nested_scene_apply_entries(reloaded, host_v2, targets[0].guid, entries, &which)
	testing.expect(t, ok, "structural apply into the variant should succeed")

	// VariantC.scene's root NS carries the record, owner in the BASE's namespace.
	guid_c, _ := uuid.read("ee7d67e6-2c06-41a5-a1f2-3b021b642202")
	guid_c_a := engine.Asset_GUID(guid_c)
	sf, fok := engine.scene_file_load(variant_path)
	testing.expect(t, fok)
	if fok {
		found := false
		for ns_f in sf.nested_scenes {
			if ns_f.transform_parent != 0 do continue
			for ac in ns_f.added_components {
				testing.expect_value(t, ac.owner.guid, guid_c_a)
				testing.expect_value(t, ac.owner.local_id, engine.Local_ID(2))
				testing.expect_value(t, ac.local_id, comp_lid)
				found = true
			}
		}
		testing.expect(t, found, "the variant's root NS should gain the added_components record")
		engine.scene_file_destroy(&sf)
	}

	// The record is gone from the host scene's NS, and the component is still
	// live after propagation — the flatten bakes it as variant content now.
	ns_after := engine.scene_find_nested_scene_for_host(reloaded, host_v2)
	testing.expect(t, ns_after != nil)
	if ns_after != nil do testing.expect_value(t, len(ns_after.added_components), 0)

	check_live :: proc(t: ^testing.T, world: ^engine.World, s: ^engine.Scene) {
		hv := find_transform_named(world, s, "VariantHost", false)
		tc := find_nested_named_under_host(world, s, hv, "TransformC_Variant")
		testing.expect(t, tc != {})
		if tc == {} do return
		tct := engine.pool_get(&world.transforms, engine.Handle(tc))
		n := 0
		for c in tct.components {
			if c.handle.type_key == .Camera do n += 1
		}
		testing.expectf(t, n == 1, "TransformC_Variant should carry the component once, has %d", n)
	}
	check_live(t, &tc_mem.world, reloaded)

	// And from a completely fresh load of the host scene.
	engine.sm_scene_destroy_or_unload(reloaded)
	engine.sm_scene_set_active(nil)
	fresh := engine.scene_load("moonhug/tests/fixtures/nested_scenes/HostVariant.scene")
	testing.expect(t, fresh != nil)
	if fresh == nil do return
	tc_mem.scene = fresh
	check_live(t, &tc_mem.world, fresh)
}

// The editor's thumbnail service instantiates a browsed scene into a scratch
// scene, renders, and destroys it again — every session, for every visible
// scene asset. This cycles that exact data flow and requires it to be clean:
// no NestedScene records left on the scratch scene (the "pruning orphan NS"
// leak), no transform slot growth, and an active scene that still serializes.
@(test)
test_scratch_instantiate_destroy_cycles_clean :: proc(t: ^testing.T) {
	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	scratch := engine.scene_new()
	engine.scene_ensure_root(scratch)
	defer engine.scene_destroy(scratch)
	root := engine.Transform_Handle(scratch.root.handle)

	alive_transforms :: proc(w: ^engine.World) -> int {
		n := 0
		it := engine.pool_iterator(&w.transforms)
		for _, _ in engine.pool_next(&it) {
			n += 1
		}
		return n
	}

	guid_a, _ := engine.asset_db_get_guid("moonhug/tests/fixtures/nested_scenes/TestA.scene")
	guid_dup, _ := engine.asset_db_get_guid("moonhug/tests/fixtures/nested_scenes/HostDup.scene")
	guid_v, _ := engine.asset_db_get_guid("moonhug/tests/fixtures/nested_scenes/HostVariant.scene")
	guids := [3]engine.Asset_GUID{
		engine.Asset_GUID(guid_a), engine.Asset_GUID(guid_dup), engine.Asset_GUID(guid_v),
	}

	baseline := -1
	for i in 0 ..< 60 {
		guid := guids[i % len(guids)]
		spawned := engine.scene_instantiate_guid(guid, root)
		testing.expect(t, spawned != {}, "instantiate should succeed")
		if spawned == {} do return
		engine.transform_destroy(spawned)

		if baseline < 0 do baseline = alive_transforms(&tc_mem.world)
		testing.expectf(t, len(scratch.nested_scenes) == 0,
			"cycle %d: scratch scene should carry no NS records, has %d", i, len(scratch.nested_scenes))
		if len(scratch.nested_scenes) != 0 do return
	}
	testing.expectf(t, alive_transforms(&tc_mem.world) == baseline,
		"transform slots should be stable across cycles (baseline %d, now %d)",
		baseline, alive_transforms(&tc_mem.world))

	// The active scene is untouched by the scratch churn and still serializes.
	testing.expect_value(t, len(tc_mem.scene.nested_scenes), 0)
	data, sok := engine.scene_serialize(tc_mem.scene)
	testing.expect(t, sok)
	if sok do delete(data)
	testing.expect(t, engine.sm_scene_get_active() == tc_mem.scene,
		"scratch instantiate must never steal the active scene")
}

// Verifies the isolated Prefab Stage world architecture:
// - Swapping uc.world + uc.active_sm isolates the prefab's World & SceneManager
//   from main_world while keeping uc.game_world pinned to main_world.
// - ctx_main_world_begin/end routes Simulation, Game View, and main-world
//   propagation back to main_world + main SceneManager + main_undo cleanly.
// - Edits in stage_world do not mutate main_world until explicitly saved and
//   propagated, and tearing down stage_world leaves zero leaks.
@(test)
test_prefab_stage_world_isolation_and_propagation :: proc(t: ^testing.T) {
	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	engine.asset_db_init("moonhug/tests/fixtures/nested_scenes")
	defer engine.asset_db_shutdown()
	defer engine.scene_lib_shutdown()

	// Load main host scene into main_world.
	main_scene := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestA.scene")
	testing.expect(t, main_scene != nil, "TestA.scene should load into main_world")
	if main_scene == nil do return
	tc_mem.scene = main_scene
	tc_mem.uc.game_world = &tc_mem.world

	main_world := &tc_mem.world
	main_undo_sentinel := rawptr(uintptr(0x1111))
	stage_undo_sentinel := rawptr(uintptr(0x2222))
	tc_mem.uc.undo = main_undo_sentinel

	// Spawn an isolated Prefab Stage world + SceneManager for TestB.
	stage_world := new(engine.World)
	engine.w_init(stage_world)
	stage_sm := new(engine.SceneManager)
	stage_sm.active_scene = -1

	tc_mem.uc.main_undo = tc_mem.uc.undo
	tc_mem.uc.world = stage_world
	tc_mem.uc.active_sm = stage_sm
	tc_mem.uc.undo = stage_undo_sentinel

	stage_scene := engine.scene_load("moonhug/tests/fixtures/nested_scenes/TestB.scene")
	testing.expect(t, stage_scene != nil, "TestB.scene should load into isolated stage_world")
	if stage_scene != nil {
		testing.expect(t, engine.ctx_in_prefab_stage(), "ctx_in_prefab_stage should be true")
		testing.expect(t, engine.ctx_world() == stage_world, "ctx_world should be stage_world")
		testing.expect(t, tc_mem.uc.game_world == main_world, "game_world must stay pinned to main_world")
		testing.expect(t, engine.sm_scene_get_active() == stage_scene, "active scene in stage_sm should be stage_scene")
		testing.expect_value(t, stage_sm.count, 1)

		// Mutating stage_world must not touch main_world.
		stage_root := engine.pool_get(&stage_world.transforms, stage_scene.root.handle)
		testing.expect(t, stage_root != nil)
		if stage_root != nil {
			stage_root.position = {42, 0, 0}
		}

		// Bracketing with ctx_main_world_begin/end routes world, SceneManager,
		// and undo back to main_world (as Simulation and Game View do).
		{
			g := engine.ctx_main_world_begin()
			testing.expect(t, !engine.ctx_in_prefab_stage(), "inside main_world guard, ctx_in_prefab_stage should be false")
			testing.expect(t, engine.ctx_world() == main_world, "inside guard, ctx_world should be main_world")
			testing.expect(t, engine.sm_scene_get_active() == main_scene, "inside guard, active scene should be main_scene")
			testing.expect(t, tc_mem.uc.undo == main_undo_sentinel, "inside guard, undo should be main_undo")
			engine.ctx_main_world_end(g)
		}

		// After guard ends, stage_world is restored cleanly.
		testing.expect(t, engine.ctx_in_prefab_stage(), "after guard, ctx_in_prefab_stage should be true again")
		testing.expect(t, engine.ctx_world() == stage_world, "after guard, ctx_world should be stage_world")
		testing.expect(t, tc_mem.uc.undo == stage_undo_sentinel, "after guard, undo should be stage_undo")

		engine.sm_scene_unload(stage_scene)
	}

	// Tear down stage_world and restore main_world.
	engine.world_destroy_all(stage_world)
	free(stage_world)
	free(stage_sm)
	tc_mem.uc.world = main_world
	tc_mem.uc.active_sm = nil
	tc_mem.uc.undo = main_undo_sentinel
	tc_mem.uc.main_undo = nil

	testing.expect(t, !engine.ctx_in_prefab_stage())
	testing.expect(t, engine.sm_scene_get_active() == main_scene)
}
