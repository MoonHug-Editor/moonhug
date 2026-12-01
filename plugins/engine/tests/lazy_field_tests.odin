package engine_tests

// A Lazy field in the inspector (core.Lazy): its row records undo as a Lazy,
// and an edit inside a prefab instance is saved in the lazy form, so the
// scene's load leaves the asset alone.

import "core:os"
import "core:strings"
import "core:testing"
import asset_pipeline "moonhug:editor/assets"
import "moonhug:editor/inspector"
import "moonhug:editor/undo"
import "moonhug:packages/engine"

// A picked asset is one undo step, and undo and redo give the field its
// values back. No engine component has a Lazy field, so the row edits a Lazy
// at a reference field's address: a Lazy is a PPtr in memory.
@(test)
test_lazy_row_pick_records_and_undoes :: proc(t: ^testing.T) {
	tc_mem := new(TestCtx)
	defer free(tc_mem)
	s := setup_undo(tc_mem)
	context.user_ptr = &tc_mem.uc
	defer teardown_undo(tc_mem, s)
	#assert(size_of(engine.Lazy) == size_of(engine.PPtr))

	a := engine.transform_new("A")
	_, a_ptr := engine.transform_add_comp(a, .MeshFilter)
	mf := cast(^engine.MeshFilter)a_ptr
	original := engine.PPtr{guid = {7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7}}
	mf.mesh = original

	prev := inspector.multi_set_peers(nil)
	defer inspector.multi_set_peers(prev)
	undo.push_component_owner(_comp_handle(a, .MeshFilter))
	defer undo.pop_owner()

	before_steps := s.top
	h := Row_Harness{
		field_ptr = &mf.mesh,
		field_tid = typeid_of(engine.Lazy),
		offset    = offset_of(engine.MeshFilter, mesh),
		label     = "skin",
	}
	pick :: proc(p: rawptr) {
		(cast(^engine.Lazy)p).ref = engine.PPtr{guid = {8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8}, local_id = 3}
	}
	row_replay(&h, {frame_popup_write(pick)})
	picked := mf.mesh

	testing.expect(t, s.top == before_steps + 1, "a picked asset is one undo step")
	testing.expect(t, picked.local_id == 3, "the pick landed")
	undo.apply_undo(s)
	testing.expect_value(t, mf.mesh, original)
	undo.apply_redo(s)
	testing.expect_value(t, mf.mesh, picked)
}

// An edit of a Lazy field inside a prefab instance is saved as an override in
// the lazy form: the host scene's load does not load the asset. The same edit
// recorded as a plain reference would.
@(test)
test_lazy_override_is_saved_lazy :: proc(t: ^testing.T) {
	fx: Fixture_Chain
	defer fixture_chain_destroy(&fx)
	tc_mem := new(TestCtx)
	defer free(tc_mem)
	setup(tc_mem, "")
	context.user_ptr = &tc_mem.uc
	defer teardown(tc_mem)

	fx_ok: bool
	fx, fx_ok = fixture_chain_author(t, tc_mem, "moonhug/tests/_fx_lazy_override")
	if !fx_ok do return
	s := tc_mem.scene
	if !testing.expect(t, s != nil) do return

	lt, lt_tH := fixture_find_light(&tc_mem.world, s, nested_only = true)
	if !testing.expect(t, lt != nil && lt_tH != {}, "the host nests a prefab light") do return
	comp, _ := engine.transform_get_comp(lt_tH, engine.Light)
	p, pok := inspector.inspect_comp(comp.handle)
	if !testing.expect(t, pok && p.nested_host != {}) do return

	// A real asset file: the scene's load lists only what the asset database knows.
	skin_path := strings.concatenate({fx.dir, "/skin.mat"}, context.temp_allocator)
	if !testing.expect(t, os.write_entire_file(skin_path, transmute([]byte)string(`{"color": [1, 0, 0, 1]}`)) == nil) do return
	// Before the fixture's own cleanup, which removes only its files and
	// then the folder.
	defer {
		os.remove(skin_path)
		os.remove(strings.concatenate({skin_path, ".meta"}, context.temp_allocator))
	}
	asset_pipeline.asset_db_refresh()
	skin_raw, skin_known := engine.asset_db_get_guid(skin_path)
	if !testing.expect(t, skin_known, "the skin is in the asset database") do return
	skin := engine.Asset_GUID(skin_raw)
	// Whether the host scene, as a save writes it, names `skin` as an asset
	// to load.
	loads_skin :: proc(t: ^testing.T, s: ^engine.Scene, skin: engine.Asset_GUID) -> bool {
		bytes, ok := engine.scene_serialize(s)
		if !testing.expect(t, ok) do return false
		defer delete(bytes)
		sf: engine.SceneFile
		if !testing.expect(t, engine.scene_file_unmarshal(bytes, &sf) == nil) do return false
		defer engine.scene_file_destroy(&sf)
		refs: engine.Scene_Asset_Refs
		refs.assets = make([dynamic]engine.PPtr, context.temp_allocator)
		refs.scenes = make([dynamic]engine.Asset_GUID, context.temp_allocator)
		engine.scene_file_asset_refs(&sf, {}, &refs)
		for r in refs.assets do if r.guid == skin do return true
		return false
	}

	engine.inspector_set_nested_host(p.nested_host)
	engine.inspector_set_nested_local_id(p.nested_lid)
	defer {
		engine.inspector_set_nested_host({})
		engine.inspector_set_nested_local_id(0)
	}
	lazy := engine.Lazy{ref = {guid = skin}}
	inspector.record_nested_override(&lazy, typeid_of(engine.Lazy), "skin", true)
	testing.expect(t, engine.nested_scene_has_root_override(s, p.nested_host, p.nested_lid, "skin"), "the edit is an override")
	testing.expect(t, !loads_skin(t, s, skin), "a Lazy override does not load with the scene")

	// The same value recorded as a plain reference loads with the scene.
	inspector.record_nested_override(&lazy.ref, typeid_of(engine.PPtr), "skin", true)
	testing.expect(t, loads_skin(t, s, skin), "a plain reference override does")
}
