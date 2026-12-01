package engine

// The engine's load and unload procs, and the type of the asset a reference
// names. Every loader loads on first use (texture_load, mesh_load,
// clip_load): the first frame that draws or plays an asset pays for its file
// read, decode and GPU upload. asset_load makes that happen at a chosen time:
// a scene load loads every asset the scene references (scene_load_async.odin),
// and a game calls asset_load for an asset it picks in code.
//
// The lists of load and unload procs are the asset manager's
// (moonhug:libs/assets, asset_manager.odin), which documents the attributes:
//
//   @(asset_load={ext="png,jpg"})   asset_load_texture :: proc(ref: PPtr)
//   @(asset_unload={ext="png,jpg"}) asset_unload_texture :: proc(ref: PPtr)
//
// - A reference to a sub-asset of a scene file is a PPtr, and a loader that
//   takes one guid gets `asset_key(ref)`.
// - The manager asks the engine for the type of a reference (asset_ref_type):
//   only the engine knows the sub-assets of scene and model files.

import "base:runtime"
import "core:encoding/json"
import "core:encoding/uuid"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:time"
import assets "moonhug:libs/assets"
import core "moonhug:libs/core"
import "moonhug:libs/log"

@(init)
_asset_type_of_install :: proc "contextless" () {
	assets.asset_type_of_set(asset_ref_type)
}

// Whether loads are counted and unused assets freed: in a game, and in the
// editor while a game runs (Play mode). Outside Play mode the editor loads each
// asset on first use and frees nothing.
assets_counted :: proc() -> bool {
	return !application_is_editor() || game_running()
}

// The assets loaded when Play starts. The editor keeps one count of each
// while the game runs, so the game frees none of them and Stop reloads
// nothing.
@(private = "file")
_play_holds: [dynamic]Asset_GUID

@(phase={key=ExitingEditMode})
assets_exiting_edit_mode :: proc() {
	// Taken once per run, should the phase reach here twice.
	if _play_holds != nil do return
	context.allocator = runtime.default_allocator()
	_play_holds = make([dynamic]Asset_GUID)
	for a in assets_loaded() {
		asset_hold(PPtr{guid = a.guid})
		append(&_play_holds, a.guid)
	}
}

@(phase={key=EnteredEditMode})
assets_entered_edit_mode :: proc() {
	for guid in _play_holds do asset_release(PPtr{guid = guid})
	delete(_play_holds)
	_play_holds = nil
	// What the run left at 0 stays loaded: the editor frees nothing.
	_ = assets_unused_take()
	clear(&_waiting)
}

// The files at a count of 0, by the time they reached it. Each waits the
// Assets setting's unload_delay before it is freed, and leaves the list
// when it is counted again.
@(private = "file")
_waiting: map[Asset_GUID]time.Tick

// Loads the asset `ref` names, as asset_load does, and waits until it and
// every file it names are in their caches: the blocking load. A Lazy field
// loads with asset_load_now(lazy.ref).
asset_load_now :: proc(ref: PPtr) -> bool {
	found := asset_load(ref)
	// A job's finish can start a job of another file: again until none runs.
	for {
		waited := false
		for guid in _file_and_named(ref.guid) {
			if !asset_jobs_pending_guid(guid) do continue
			asset_jobs_wait_guid(guid)
			waited = true
		}
		if !waited do break
	}
	return found
}

// Whether a load of the file `ref` names, or of a file it names, still runs
// on a worker: a material is loading while its texture is. After asset_load,
// the background load, the asset is ready once this is false.
asset_loading :: proc(ref: PPtr) -> bool {
	for guid in _file_and_named(ref.guid) do if asset_jobs_pending_guid(guid) do return true
	return false
}

// The file `guid` and every file it names, directly or through others, as
// its loads recorded them. On the temp allocator.
@(private = "file")
_file_and_named :: proc(guid: Asset_GUID) -> []Asset_GUID {
	files := make([dynamic]Asset_GUID, context.temp_allocator)
	append(&files, guid)
	for i := 0; i < len(files); i += 1 {
		for named in asset_references(files[i]) do if !slice.contains(files[:], named) do append(&files, named)
	}
	return files[:]
}

// Seconds until the file `guid`, waiting at a count of 0, is freed. False
// when it does not wait: counted, never loaded, or in the editor outside Play.
asset_unload_in :: proc(guid: Asset_GUID) -> (seconds: f32, waiting: bool) {
	since, has := _waiting[guid]
	if !has do return 0, false
	left := f64(asset_unload_delay()) - time.duration_seconds(time.tick_since(since))
	return f32(max(left, 0)), true
}

// Seconds a file waits at a count of 0 before a game frees it: the Assets
// project setting's unload_delay.
asset_unload_delay :: proc() -> f32 {
	_ensure_asset_settings()
	return max(asset_settings.unload_delay, 0)
}

// Run once per counted frame, after the frame's destroys (frame_tick):
//
// - The defaults packages keep (asset_keep) load once, so the files they
//   name are counted for them.
// - A file whose count reached 0 starts to wait. A file counted again stops.
// - A file that waited the Assets setting's unload_delay is freed through the
//   unload procs of its type, after any load of its still running ends. An
//   asset under a `resources` folder stays: code loads those by path. A type
//   with no unload proc stays too.
// - What left memory and what stayed is logged, by type.
//
// The editor frees nothing outside Play mode.
assets_unused_frame :: proc() {
	if !assets_counted() {
		_ = assets_unused_take()
		return
	}
	assets.asset_keeps_load()
	now := time.tick_now()
	{
		// Each time a file reaches 0 its wait starts again, so a file used
		// while it waited waits the whole delay after that use.
		context.allocator = runtime.default_allocator()
		for guid in assets_unused_take() do _waiting[guid] = now
	}
	if len(_waiting) == 0 do return
	delay := f64(asset_unload_delay())
	due := make([dynamic]Asset_GUID, context.temp_allocator)
	counted_again := make([dynamic]Asset_GUID, context.temp_allocator)
	for guid, since in _waiting {
		if asset_count(guid) > 0 {
			append(&counted_again, guid)
		} else if time.duration_seconds(time.tick_diff(since, now)) >= delay {
			append(&due, guid)
		}
	}
	for guid in counted_again do delete_key(&_waiting, guid)
	freed := make([dynamic]string, context.temp_allocator)
	kept := make([dynamic]string, context.temp_allocator)
	for guid in due {
		delete_key(&_waiting, guid)
		_, was_loaded := asset_loaded(guid)
		type := asset_ref_type(PPtr{guid = guid})
		if type == "" do type = "unknown"
		// A file in no cache can still hold records: a level's scene file.
		if !_under_resources(guid) {
			asset_jobs_wait_guid(guid)
			asset_unload(PPtr{guid = guid})
		}
		if !was_loaded do continue
		_, still := asset_loaded(guid)
		append(&kept if still else &freed, type)
	}
	if len(freed) > 0 do log.infof("[Assets] freed %d assets (%s)", len(freed), _by_type(freed[:]))
	if len(kept) > 0 do log.infof("[Assets] %d assets have a count of 0 and stay loaded (%s)", len(kept), _by_type(kept[:]))
}

@(phase={key=EngineShutdown, order=15})
engine_shutdown_unused_assets :: proc() {
	delete(_waiting)
	_waiting = nil
	delete(_play_holds)
	_play_holds = nil
}

// Whether the file `guid` is under a folder named `resources`, at any depth.
@(private = "file")
_under_resources :: proc(guid: Asset_GUID) -> bool {
	path, ok := asset_db_get_path(uuid.Identifier(guid))
	if !ok do return false
	rest := path
	for part in strings.split_iterator(&rest, "/") do if part == "resources" do return true
	return false
}

// "mat 2, png 3": how often each type is in `types`, by name.
@(private = "file")
_by_type :: proc(types: []string) -> string {
	counts := make(map[string]int, context.temp_allocator)
	for type in types do counts[type] += 1
	names := make([dynamic]string, 0, len(counts), context.temp_allocator)
	for type in counts do append(&names, type)
	slice.sort(names[:])
	b := strings.builder_make(context.temp_allocator)
	for type, i in names {
		if i > 0 do strings.write_string(&b, ", ")
		strings.write_string(&b, type)
		strings.write_byte(&b, ' ')
		strings.write_int(&b, counts[type])
	}
	return strings.to_string(b)
}

// The type of the asset `ref` names, lower case without a dot: the type of a
// scene file's sub-asset, of a material or an image a model holds, else the
// extension of the file. "" for an unknown guid, and for an object of a
// scene.
asset_ref_type :: proc(ref: PPtr) -> string {
	ext := _asset_file_ext(ref.guid)
	if ref.local_id == 0 do return ext
	switch ext {
	case "scene":
		return scene_sub_asset_type(ref)
	case "glb", "gltf":
		if type := mesh_look_type(ref.guid, ref.local_id); type != "" do return type
	}
	return ext
}

// The extension of the file `guid` names, lower case without a dot. "" for
// an unknown guid.
@(private = "file")
_asset_file_ext :: proc(guid: Asset_GUID) -> string {
	path, ok := asset_db_get_path(uuid.Identifier(guid))
	if !ok do return ""
	ext := filepath.ext(path)
	if len(ext) > 0 do ext = ext[1:]
	return strings.to_lower(ext, context.temp_allocator)
}

// --- The engine's asset types ---------------------------------------------------

@(asset_load={ext="png,jpg,jpeg,bmp,hdr,noise"})
asset_load_texture :: proc(ref: PPtr) {
	// A sprite is {texture, sprite id}: the texture holds every sprite. A
	// texture another file holds (a noise map of a scene file, an image of a
	// model) loads by its key.
	texture_load_start(ref.guid if _asset_file_ext(ref.guid) == asset_ref_type(ref) else asset_key(ref))
}

@(asset_load={ext="glb,gltf"})
asset_load_mesh :: proc(ref: PPtr) {
	// A clip id of the model is the animation plugin's.
	if part, ok := mesh_ref_part(ref); ok do mesh_load_start(ref.guid, part)
}

// The material, its shader and its textures. The material is a small file
// and loads here. Each texture starts its own load.
@(asset_load={ext="mat"})
asset_load_material :: proc(ref: PPtr) {
	mat, ok := material_load(asset_key(ref))
	if !ok do return
	if mat.custom_shader != {} do asset_load(mat.custom_shader)
	textures := [5]PPtr{mat.texture, mat.lit.metallic_roughness_map, mat.lit.normal_map, mat.lit.occlusion_map, mat.lit.emission_map}
	for t in textures do if t != {} do asset_load(t)
	for mt in mat.textures do if mt.texture != {} do asset_load(mt.texture)
}

@(asset_load={ext="glsl,shadergraph"})
asset_load_shader :: proc(ref: PPtr) {
	shader_load(ref.guid)
}

// --- The references of a scene file --------------------------------------------

// What scene_file_asset_refs found in one scene file.
Scene_Asset_Refs :: struct {
	assets: [dynamic]PPtr, // every asset that is not a scene, once each
	scenes: [dynamic]Asset_GUID, // the nested prefabs, once each
	// What the two lists hold, so a reference is listed once at the cost of
	// one lookup. A nested prefab is its guid with local id -1.
	seen:   map[PPtr]struct{},
}

// Marks `key` as listed in `out`. False when it was listed already. The set
// lives on the lists' allocator.
@(private)
_refs_mark :: proc(out: ^Scene_Asset_Refs, key: PPtr) -> bool {
	if key in out.seen do return false
	if out.seen == nil do out.seen = make(map[PPtr]struct{}, out.assets.allocator)
	out.seen[key] = {}
	return true
}

// Frees the lists and the set.
@(private)
_refs_destroy :: proc(r: ^Scene_Asset_Refs) {
	delete(r.assets)
	delete(r.scenes)
	delete(r.seen)
	r^ = {}
}

// Adds every asset reference in the scene file `sf` to `out`, skipping what
// `out` already lists. `owner` is the file's guid: a reference with the empty
// guid names a sub-asset of this file. A reference is a guid string, or
// {local_id, guid}. The walk reads the components, the sub-asset records and
// the override records of nested prefabs. It does not open the nested
// prefabs: they are in `out.scenes` for the caller to walk.
//
// A scene a field names is not listed: a list of levels would load every
// level's assets. A script that spawns a prefab from a field calls
// asset_load on it.
scene_file_asset_refs :: proc(sf: ^SceneFile, owner: Asset_GUID, out: ^Scene_Asset_Refs) {
	for c in sf.components do _refs_walk(c, owner, out)
	for a in sf.assets do _refs_walk(a.data, owner, out)
	for &ns in sf.nested_scenes {
		if !asset_guid_is_empty(ns.source_prefab) && _refs_mark(out, PPtr{guid = ns.source_prefab, local_id = -1}) {
			append(&out.scenes, ns.source_prefab)
		}
		for ov in ns.overrides do _refs_walk(ov.value, owner, out)
		for ac in ns.added_components do _refs_walk_text(ac.json, owner, out)
		for ao in ns.added_objects do _refs_walk_text(ao.json, owner, out)
	}
}

@(private = "file")
_refs_walk_text :: proc(text: string, owner: Asset_GUID, out: ^Scene_Asset_Refs) {
	if text == "" do return
	v, err := json.parse_string(text, parse_integers = true, allocator = context.temp_allocator)
	if err != nil do return
	_refs_walk(v, owner, out)
}

@(private = "file")
_refs_walk :: proc(v: json.Value, owner: Asset_GUID, out: ^Scene_Asset_Refs) {
	#partial switch x in v {
	case json.Object:
		// {"lazy": ...}: an asset loaded on demand (core.Lazy), not with the
		// scene.
		if len(x) == 1 && "lazy" in x do return
		// {local_id, guid}: one reference, to a sub-asset.
		if gs, has := x["guid"].(json.String); has && "local_id" in x {
			if guid, ok := _refs_guid(gs); ok {
				_refs_add(PPtr{guid = guid, local_id = _refs_int(x["local_id"])}, owner, out)
				return
			}
		}
		for k, child in x {
			if k == "__type" || k == "__type_guid" do continue
			_refs_walk(child, owner, out)
		}
	case json.Array:
		for child in x do _refs_walk(child, owner, out)
	case json.String:
		if guid, ok := _refs_guid(x); ok do _refs_add(PPtr{guid = guid}, owner, out)
	}
}

// A guid string, the zero guid included ("this file").
@(private = "file")
_refs_guid :: proc(s: string) -> (Asset_GUID, bool) {
	if len(s) != 36 do return {}, false
	id, err := uuid.read(s)
	if err != nil do return {}, false
	return Asset_GUID(id), true
}

@(private = "file")
_refs_int :: proc(v: json.Value) -> Local_ID {
	#partial switch x in v {
	case json.Integer: return Local_ID(x)
	case json.Float:   return Local_ID(x)
	}
	return 0
}

@(private = "file")
_refs_add :: proc(ref: PPtr, owner: Asset_GUID, out: ^Scene_Asset_Refs) {
	ref := ref
	if asset_guid_is_empty(ref.guid) {
		// The empty guid with a local id: a sub-asset of this file, or one
		// of its objects. Only the first is an asset.
		if ref.local_id == 0 || asset_guid_is_empty(owner) do return
		ref.guid = owner
		if scene_sub_asset_type(ref) == "" do return
	} else {
		if _, is_type := core.get_typeid_by_guid_ok(uuid.Identifier(ref.guid)); is_type do return
	}
	if ref in out.seen do return
	type := asset_ref_type(ref)
	if type == "" || type == "scene" do return
	_refs_mark(out, ref)
	append(&out.assets, ref)
}
