package engine

import "core:encoding/json"
import "core:math/rand"

// A component record whose "__type" guid has no registered component in this
// binary (its package isn't compiled in). Preserved VERBATIM across load/save
// — Unity's missing-script behavior; a binary
// with the package installed reads the record back intact.
Unknown_Component :: struct {
	owner_lid: Local_ID,   // serialized transform that carried the record
	local_id:  Local_ID,   // the record's own base.local_id
	value:     json.Value, // cloned record, re-emitted on save
}

Scene :: struct {
	generation:           int,
	root:                 Ref,
	path:                 string,
	asset_guid:           Asset_GUID `json:"-"`,
	// Edited since it was loaded or last saved. Set by the editor's undo stack
	// whenever a command targeting this scene is pushed, undone or redone,
	// cleared by scene_save. Shown as a star on the scene's headers.
	dirty:                bool `json:"-"`,
	// Identity for the session, never 0. An in-place reload (Stop after Play,
	// revert) keeps it while the Scene struct itself is freed and replaced, so
	// editor state that outlives the reload (undo entries) finds the scene by
	// id. A pointer would dangle, and a guid is empty for an unsaved scene.
	session_id:           u32 `json:"-"`,
	// The world whose pools hold this scene's objects, captured at scene_new.
	// The scene manager is global while worlds are not (preview/thumbnail
	// worlds coexist with the live one), so identity stamping guards on this:
	// a transform created in one world must never bind to a scene of another.
	world:                ^World `json:"-"`,
	local_ids:            Bimap(Local_ID, Handle) `json:"-"`,
	breadcrumb_data:      map[Local_ID]Breadcrumb,
	breadcrumb_synth_seq: u32,
	nested_scenes:        [dynamic]NestedScene,
	unknown_components:   [dynamic]Unknown_Component `json:"-"`,
	// The sub-assets the scene's file holds (scene_sub_assets.odin): what a
	// save writes under `assets`. On the default allocator.
	assets:               [dynamic]Scene_Sub_Asset `json:"-"`,
	// The file the scene keeps one count of (asset_count), which counts the
	// assets the file names: its scene file, or a key of its own for a file
	// the asset database does not know. A game's load took the count, and
	// destroying the scene gives it back. Empty when nothing is counted.
	count_key:            Asset_GUID `json:"-"`,
	// The roots of the prefabs a game spawned into the scene, by the prefab
	// each counts (scene_instantiate_guid). Destroying a root gives its
	// count back.
	spawned:              map[Handle]Asset_GUID `json:"-"`,
}

@(private = "file")
_scene_session_seq: u32

scene_new :: proc() -> ^Scene {
	s := new(Scene)
	s.generation = 1 // FIX
	s.world = ctx_world()
	_scene_session_seq += 1
	s.session_id = _scene_session_seq
	return s
}

scene_destroy :: proc(s: ^Scene) {
	if s == nil do return
	_scene_sub_assets_destroy(s)
	if s.root.handle != {} {
		transform_destroy(Transform_Handle(s.root.handle))
	}
	// Ownership sweep: destroy every transform still tagged with this scene.
	// The root destroy covers the normal case — stragglers exist when the
	// root Ref was cleared or content got detached, and leaving them puts
	// live objects in the world under a soon-dangling scene pointer: they
	// keep rendering while no hierarchy lists them, and the next scene
	// reusing this allocation adopts them (a reopened scene showed twice).
	w := ctx_world()
	strays := make([dynamic]Handle, context.temp_allocator)
	it := pool_iterator(&w.transforms)
	for t, h in pool_next(&it) {
		if t.scene != s do continue
		h := h
		h.type_key = .Transform
		append(&strays, h)
	}
	for h in strays {
		// A parent's destroy recurses into children — validate per entry.
		if pool_valid(&w.transforms, h) do transform_destroy(Transform_Handle(h))
	}
	// What the destroys above left: spawned roots outside the scene's tree.
	for _, guid in s.spawned do asset_release(PPtr{guid = guid})
	delete(s.spawned)
	if s.count_key != {} do asset_release(PPtr{guid = s.count_key})
	delete(s.path)
	for &ns in s.nested_scenes {
		nested_scene_free_owned(&ns)
		delete(ns.source_of_inst)
	}
	delete(s.nested_scenes)
	for &uc in s.unknown_components {
		json.destroy_value(uc.value)
	}
	delete(s.unknown_components)
	cleanup_Bimap(&s.local_ids)
	delete(s.breadcrumb_data)
	s.generation = 0
	free(s)
}

// The editor's missing-component row removes through this: detaches the
// preserved record AND the owning transform's dangling components entry (its
// handle never resolves — the package isn't compiled in). Returns the entry's
// list index for undo, or ok=false when no record matched.
transform_remove_unknown_comp :: proc(tH: Transform_Handle, comp_local_id: Local_ID) -> (list_index: int, ok: bool) {
	w := ctx_world()
	t := pool_get(&w.transforms, Handle(tH))
	if t == nil || t.scene == nil do return -1, false
	s := t.scene
	found := false
	for &uc, i in s.unknown_components {
		if uc.owner_lid != t.local_id || uc.local_id != comp_local_id do continue
		json.destroy_value(uc.value)
		ordered_remove(&s.unknown_components, i)
		found = true
		break
	}
	if !found do return -1, false
	list_index = -1
	for i in 0 ..< len(t.components) {
		if t.components[i].local_id == comp_local_id {
			list_index = i
			ordered_remove(&t.components, i)
			break
		}
	}
	return list_index, true
}

// Undo of transform_remove_unknown_comp: re-stashes the record (cloning
// `value` — caller keeps ownership) and re-inserts the components entry at
// its old list index (append when out of range).
transform_restore_unknown_comp :: proc(tH: Transform_Handle, comp_local_id: Local_ID, value: json.Value, list_index: int) {
	w := ctx_world()
	t := pool_get(&w.transforms, Handle(tH))
	if t == nil || t.scene == nil do return
	append(&t.scene.unknown_components, Unknown_Component{
		owner_lid = t.local_id,
		local_id  = comp_local_id,
		value     = json.clone_value(value),
	})
	idx := list_index
	if idx < 0 || idx > len(t.components) do idx = len(t.components)
	inject_at(&t.components, idx, Owned{handle = {type_key = INVALID_TYPE_KEY}, local_id = comp_local_id})
}

// Authored lids are minted RANDOMLY in [1, 2^52) — Unity's fileID model.
// Random identity (instead of a persisted counter) means two branches adding
// objects to the same scene merge without lid collisions, and no allocator
// state exists to persist, repair, or drift with load history. Bit 52 stays
// clear — composed instance lids own it (nested_lid_compose) — and everything
// fits below 2^53 so a lid survives any f64/json round-trip exactly.
AUTHORED_LID_MASK :: (Local_ID(1) << 52) - 1

// Mints a lid unused by anything registered in the scene. local_ids is fed by
// load, create, add-component and remap, and destroy deliberately leaves
// entries behind (stale-tolerant design, see transform_destroy) — so the
// check covers every lid ever used this session, live or dead. Conservative
// is correct here: a dead lid must not be reissued while references to it may
// still exist in undo payloads or other files.
scene_new_lid :: proc(s: ^Scene) -> Local_ID {
	for {
		id := Local_ID(rand.uint64()) & AUTHORED_LID_MASK
		if id == 0 do continue
		if _, taken := bimap_get(&s.local_ids, id); taken do continue
		if id in s.breadcrumb_data do continue
		if _, is_ns := scene_nested_scene_by_local_id(s, id); is_ns do continue
		if scene_sub_asset_has_local(s, id) do continue
		return id
	}
}

scene_set_root :: proc(s: ^Scene, tH: Transform_Handle) {
	if s == nil do return
	w := ctx_world()
	t := pool_get(&w.transforms, Handle(tH))
	if t == nil do return
	if pool_valid(&w.transforms, t.parent.handle) {
		transform_unlink_from_parent(tH)
	}
	t.parent = {}
	// The root of `s` belongs to `s`. A transform created while another scene
	// was active carries THAT scene's tag and lid registration (transform_new
	// stamps the active scene) — without the migration, everything ever
	// parented under this root lands its records in the wrong scene's
	// metadata: the editor's thumbnail scratch scene leaked NestedScene
	// records into the open scene this way.
	if t.scene != s {
		_transform_remap_scene(tH, s)
	}
	s.root = Ref{ pptr = PPtr{local_id = t.local_id}, handle = Handle(tH) }
}

scene_ensure_root :: proc(s: ^Scene) {
	if s == nil do return
	w := ctx_world()
	if pool_valid(&w.transforms, s.root.handle) do return
	tH := transform_new("Root")
	scene_set_root(s, tH)
}

scene_clear_root :: proc(s: ^Scene) {
	if s == nil do return
	s.root = {}
}

@(private)
_scene_find_transform_local_id :: proc(s: ^Scene, id: Local_ID, include_nested: bool) -> (Transform_Handle, bool) {
	if s == nil || id == 0 do return {}, false
	if breadcrumb_is_placeholder(s, id) do return {}, false
	w := ctx_world()
	it := pool_iterator(&w.transforms)
	for tr, h in pool_next(&it) {
		if tr.scene != s do continue
		if tr.nested_owned {
			// Composed contents carry deterministic host-namespace lids
			// (plugins/engine/docs/NestedPrefabs.md), so matching them can't collide with
			// outer lids. Their scene_asset_guid is the SOURCE scene's — the
			// mismatch filter below only applies to outer transforms.
			if !include_nested do continue
		} else if !asset_guid_is_empty(s.asset_guid) && !asset_guid_is_empty(tr.scene_asset_guid) && tr.scene_asset_guid != s.asset_guid {
			continue
		}
		if tr.local_id == id {
			h := h
			h.type_key = .Transform
			return Transform_Handle(h), true
		}
	}
	return {}, false
}

// Undo-grade lookup: outer transforms only — structural/value undo must never
// target nested-scene contents.
scene_find_outer_transform_local_id :: proc(s: ^Scene, id: Local_ID) -> (Transform_Handle, bool) {
	return _scene_find_transform_local_id(s, id, include_nested = false)
}

// Selection-grade lookup: also matches nested-scene contents. Use it to FIND
// an object (selection restore, reveal, display). A write through it must go
// the inspector's way and record a prefab override (inspector.property_set_json)
// — a raw write into instance content is lost on the next resolve.
scene_find_selectable_transform_local_id :: proc(s: ^Scene, id: Local_ID) -> (Transform_Handle, bool) {
	return _scene_find_transform_local_id(s, id, include_nested = true)
}

scene_ref_resolve_transform :: proc(s: ^Scene, r: Ref, parent_for_local_id: Transform_Handle = {}) -> (Transform_Handle, bool) {
	if s == nil do return {}, false
	w := ctx_world()
	parent_h := Handle(parent_for_local_id)
	use_parent := parent_for_local_id != Transform_Handle{}

	if pool_valid(&w.transforms, r.handle) {
		t := pool_get(&w.transforms, r.handle)
		if t != nil && t.scene == s {
			if use_parent {
				if t.parent.handle == parent_h {
					return Transform_Handle(r.handle), true
				}
			} else {
				return Transform_Handle(r.handle), true
			}
		}
	}
	if r.pptr.local_id == 0 do return {}, false
	if !pptr_guid_is_empty(r.pptr.guid) do return {}, false
	if breadcrumb_is_placeholder(s, r.pptr.local_id) do return {}, false
	count := 0
	last: Transform_Handle
	it := pool_iterator(&w.transforms)
	for tr, h in pool_next(&it) {
		if tr.scene != s || tr.local_id != r.pptr.local_id do continue
		if use_parent && tr.parent.handle != parent_h do continue
		count += 1
		if count > 1 {
			return {}, false
		}
		h := h
		h.type_key = .Transform
		last = Transform_Handle(h)
	}
	if count == 1 {
		return last, true
	}
	return {}, false
}

scene_hierarchy_transform_is_nested_scene_host :: proc(s: ^Scene, tH: Transform_Handle) -> bool {
	if s == nil do return false
	w := ctx_world()
	t := pool_get(&w.transforms, Handle(tH))
	if t == nil || t.scene != s do return false
	if !t.nested_owned {
		if h, ok := bimap_get(&s.local_ids, t.local_id); ok {
			if h != Handle(tH) do return false
		}
		if !asset_guid_is_empty(s.asset_guid) && !asset_guid_is_empty(t.scene_asset_guid) && t.scene_asset_guid != s.asset_guid {
			return false
		}
	}
	return scene_find_nested_scene_for_host(s, tH) != nil
}
