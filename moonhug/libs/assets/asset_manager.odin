package assets

// The asset manager: the runtime state of every loaded asset. The asset
// database knows which assets exist. The manager knows which are loaded,
// how large they are, and which assets each one names. Each type's cache
// keeps its own data and reports to the manager:
//
//   texture_cache[guid] = tex
//   assets.asset_cache_added("texture", guid, gfx.texture_bytes(tex.gfx))
//   ...
//   delete_key(&texture_cache, guid)
//   assets.asset_cache_removed("texture", guid)
//
// - The table lists asset FILES, by guid. A cache entry of a sub-asset (a
//   model's material, a scene's noise map) is keyed by core.asset_key, and
//   the manager adds it to the row of the file it comes from. A model with
//   two mesh parts, a skeleton and three clips is one row of six entries.
// - `cache` names the cache, so two caches can hold one key (a scene file's
//   bytes and its unpacked prefab). It is a string literal, kept as given.
// - `part` tells apart the entries one cache keeps under one key (a model's
//   mesh parts).
// - `bytes` is what the entry costs in memory, an estimate: GPU memory for a
//   texture or a mesh, the data for a file kept as bytes. 0 when the cache
//   does not know.
// - Adding an entry that is in the table replaces its bytes. Removing an
//   entry that is not in the table does nothing: an unload proc runs for any
//   changed asset, loaded or not.
// - A reference is an asset file that another asset's file names. A load
//   proc that loads the assets its file names records them
//   (asset_reference_note).
// - Main thread only, like the caches.
//
// The data assets read once at startup (render layers, groups, input
// actions, the render pipeline) are not in the table: they stay loaded for
// the whole run.

import "base:runtime"
import "core:encoding/uuid"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import core "moonhug:libs/core"

// One loaded asset file.
Loaded_Asset :: struct {
	guid:       core.Asset_GUID,
	// The file's extension, lower case without the dot. "" for a guid the
	// asset database does not know.
	type:       string,
	bytes:      int, // the sum over its entries
	entries:    int, // cache entries loaded from the file
	// The asset files its load named. Valid until the next note.
	references: []core.Asset_GUID,
}

@(private = "file")
_Entry_Key :: struct {
	cache: string,
	key:   core.Asset_GUID,
	part:  i64,
}

@(private = "file")
_Entry :: struct {
	file:  core.Asset_GUID,
	bytes: int,
}

@(private = "file")
_Row :: struct {
	bytes:   int,
	entries: int,
}

@(private = "file")
_entries: map[_Entry_Key]_Entry

@(private = "file")
_rows: map[core.Asset_GUID]_Row

// The asset files each asset's load named, by the naming file.
@(private = "file")
_references: map[core.Asset_GUID][dynamic]core.Asset_GUID

// The cache `cache` holds the asset `key` names: an asset file's guid, or the
// core.asset_key of a sub-asset.
asset_cache_added :: proc(cache: string, key: core.Asset_GUID, bytes := 0, part: i64 = 0) {
	if _is_empty(key) do return
	context.allocator = runtime.default_allocator()
	ek := _Entry_Key{cache, key, part}
	if e, has := &_entries[ek]; has {
		row := &_rows[e.file]
		row.bytes += bytes - e.bytes
		e.bytes = bytes
		return
	}
	file := key
	if ref, sub := core.asset_key_ref(key); sub do file = ref.guid
	_entries[ek] = _Entry{file = file, bytes = bytes}
	// A map index of a missing key gives no pointer: map_entry inserts it.
	_, row, _, _ := map_entry(&_rows, file)
	row.entries += 1
	row.bytes += bytes
}

// The cache `cache` dropped the asset `key` names.
asset_cache_removed :: proc(cache: string, key: core.Asset_GUID, part: i64 = 0) {
	ek := _Entry_Key{cache, key, part}
	e, has := _entries[ek]
	if !has do return
	delete_key(&_entries, ek)
	_row_drop(e)
}

// The cache `cache` dropped everything it held: its shutdown.
asset_cache_cleared :: proc(cache: string) {
	doomed := make([dynamic]_Entry_Key, context.temp_allocator)
	for ek in _entries do if ek.cache == cache do append(&doomed, ek)
	for ek in doomed {
		e := _entries[ek]
		delete_key(&_entries, ek)
		_row_drop(e)
	}
}

@(private = "file")
_row_drop :: proc(e: _Entry) {
	row, has := &_rows[e.file]
	if !has do return
	row.entries -= 1
	row.bytes -= e.bytes
	if row.entries <= 0 do delete_key(&_rows, e.file)
}

// The loaded asset file `guid`, false when no cache holds anything of it.
asset_loaded :: proc(guid: core.Asset_GUID) -> (Loaded_Asset, bool) {
	row, has := _rows[guid]
	if !has do return {}, false
	return _loaded(guid, row), true
}

// Every loaded asset file, by type, then by guid. On `allocator`.
assets_loaded :: proc(allocator := context.temp_allocator) -> []Loaded_Asset {
	out := make([dynamic]Loaded_Asset, 0, len(_rows), allocator)
	for guid, row in _rows do append(&out, _loaded(guid, row))
	slice.sort_by(out[:], proc(a, b: Loaded_Asset) -> bool {
		if a.type != b.type do return a.type < b.type
		return transmute(u128)a.guid < transmute(u128)b.guid
	})
	return out[:]
}

// How many asset files of `type` are loaded, every type when "".
assets_loaded_count :: proc(type := "") -> int {
	if type == "" do return len(_rows)
	n := 0
	for guid in _rows do if _type(guid) == type do n += 1
	return n
}

@(private = "file")
_loaded :: proc(guid: core.Asset_GUID, row: _Row) -> Loaded_Asset {
	return Loaded_Asset{
		guid       = guid,
		type       = _type(guid),
		bytes      = row.bytes,
		entries    = row.entries,
		references = asset_references(guid),
	}
}

// The extension of the file `guid` names, lower case without the dot.
// Temp-allocated.
@(private = "file")
_type :: proc(guid: core.Asset_GUID) -> string {
	path, ok := asset_db_get_path(uuid.Identifier(guid))
	if !ok do return ""
	ext := filepath.ext(path)
	if len(ext) > 0 && ext[0] == '.' do ext = ext[1:]
	return strings.to_lower(ext, context.temp_allocator)
}

// Records that the file `from` names the file `to`. A load proc calls it,
// through asset_load, for each asset its file names. Nothing happens for
// an empty guid, for `from == to` (a model naming its own sub-asset), and for
// a pair already recorded.
asset_reference_note :: proc(from, to: core.Asset_GUID) {
	if _is_empty(from) || _is_empty(to) || from == to do return
	context.allocator = runtime.default_allocator()
	_, refs, _, _ := map_entry(&_references, from)
	for g in refs do if g == to do return
	append(refs, to)
}

// The asset files the load of `guid` named. Valid until the next note.
asset_references :: proc(guid: core.Asset_GUID) -> []core.Asset_GUID {
	refs, ok := _references[guid]
	return refs[:] if ok else nil
}

// An edited asset can name other assets: its references are recorded again
// on its next load. asset_changed calls it.
@(private)
_asset_references_forget :: proc(guid: core.Asset_GUID) {
	if refs, ok := _references[guid]; ok {
		delete(refs)
		delete_key(&_references, guid)
	}
}

// --- Load and unload procs ---------------------------------------------------
//
// Each asset type declares how it loads and how it unloads, side by side:
//
//   @(asset_load={ext="mp3,wav,ogg"})
//   asset_load_audio_clip :: proc(ref: engine.PPtr) { clip_load_start(ref.guid) }
//
//   @(asset_unload={ext="mp3,wav,ogg"})
//   asset_unload_audio_clip :: proc(ref: engine.PPtr) { ...stop its tracks, clip_unload(ref.guid) }
//
// - The name is the contract: `asset_load_<name>` and `asset_unload_<name>`,
//   the name free.
// - `ext` lists the types the proc handles: file extensions without the dot,
//   or the type of a sub-asset ("mat", "noise"): a scene file's, or a
//   material or an image a model's import made.
// - Several procs can name one type. Each gets the reference and acts only
//   when it is its own: a model's file holds mesh parts and clips, the mesh
//   proc loads a part id and the animation proc loads a clip id.
// - A load proc starts the asset's load on a worker thread, or calls the
//   type's loader when the load is small. A loaded asset costs a cache
//   lookup. It loads the assets its file names with asset_load, which
//   records each as a reference of its asset.
// - An unload proc drops the asset from its type's cache, after its users
//   let go of it: a playing audio track stops. A reference with no local id
//   names the whole file, and the proc drops every entry of it.
// - An asset changed in the editor goes through the unload procs of its
//   file's type, after its jobs end and before it is imported again
//   (asset_changed).

// A load or an unload proc.
Asset_Proc :: proc(ref: core.PPtr)

@(private = "file")
_Proc_Entry :: struct {
	type: string, // "png", lower case, no dot
	call: Asset_Proc,
}

@(private = "file")
_loads: [dynamic]_Proc_Entry

@(private = "file")
_unloads: [dynamic]_Proc_Entry

// The asset whose load proc runs now, if any.
@(private = "file")
_asking: core.Asset_GUID

// The type of the asset a reference names. The engine sets it, since only
// the engine knows the type of a sub-asset inside a scene or a model file.
// The default is the extension of the file.
@(private = "file")
_type_of: proc(ref: core.PPtr) -> string = _file_type_of

@(private = "file")
_file_type_of :: proc(ref: core.PPtr) -> string {
	return _type(ref.guid)
}

// Sets the proc that gives the type of the asset a reference names.
asset_type_of_set :: proc "contextless" (p: proc(ref: core.PPtr) -> string) {
	_type_of = p if p != nil else _file_type_of
}

// The type of the asset `ref` names, lower case without a dot. "" for an
// unknown guid.
asset_type_of :: proc(ref: core.PPtr) -> string {
	return _type_of(ref)
}

// Declares `asset_load_<name>`, which loads one asset into its type's cache.
// `ext` lists the asset types it loads, separated by commas.
@(extension_point={attribute="asset_load", target="proc", fields="ext"})
asset_load_add :: proc(ext: string, load: Asset_Proc) {
	_procs_add(&_loads, ext, load)
}

// Declares `asset_unload_<name>`, which drops one asset from its type's
// cache. `ext` lists the asset types it unloads, separated by commas.
@(extension_point={attribute="asset_unload", target="proc", fields="ext"})
asset_unload_add :: proc(ext: string, unload: Asset_Proc) {
	_procs_add(&_unloads, ext, unload)
}

// Registry state never borrows the caller's allocator.
@(private = "file")
_procs_add :: proc(list: ^[dynamic]_Proc_Entry, ext: string, call: Asset_Proc) {
	context.allocator = runtime.default_allocator()
	rest := ext
	for part in strings.split_iterator(&rest, ",") {
		type := strings.trim_space(part)
		if len(type) > 0 && type[0] == '.' do type = type[1:]
		if type == "" do continue
		type = strings.to_lower(type, context.temp_allocator)
		known := false
		for e in list do if e.type == type && e.call == call do known = true
		if !known do append(list, _Proc_Entry{type = strings.clone(type), call = call})
	}
}

// Loads the asset `ref` names now, so its first use does not. False when no
// load proc knows the asset's type: the asset then loads on first use.
// Called inside another asset's load proc, it records a reference from that
// asset to this one. A scene still loading holds what it asks for
// (asset_holders.odin).
asset_load :: proc(ref: core.PPtr) -> bool {
	type := _type_of(ref)
	if type == "" do return false
	asset_holder_note(ref.guid)
	asset_reference_note(_asking, ref.guid)
	asking := _asking
	_asking = ref.guid
	defer _asking = asking
	found := false
	for e in _loads {
		if e.type != type do continue
		e.call(ref)
		found = true
	}
	return found
}

// Drops the asset `ref` names from the caches of its type, through each
// unload proc of the type. A reference with no local id drops the whole
// file.
asset_unload :: proc(ref: core.PPtr) {
	type := _type_of(ref)
	if type == "" do return
	_unload_type(ref, type)
}

// The unload procs of a changed file, by the type its path gives: the file
// may be gone from the asset database. A change with no path (an import of
// a file the database does not list) runs every unload proc once, and each
// drops only what its cache holds.
@(private)
_asset_unload_changed :: proc(guid: core.Asset_GUID, path: string) {
	ext := filepath.ext(path)
	if len(ext) > 0 && ext[0] == '.' do ext = ext[1:]
	if ext != "" {
		_unload_type(core.PPtr{guid = guid}, strings.to_lower(ext, context.temp_allocator))
		return
	}
	called := make([dynamic]Asset_Proc, context.temp_allocator)
	outer: for e in _unloads {
		for c in called do if c == e.call do continue outer
		append(&called, e.call)
		e.call(core.PPtr{guid = guid})
	}
}

@(private = "file")
_unload_type :: proc(ref: core.PPtr, type: string) {
	for e in _unloads do if e.type == type do e.call(ref)
}

@(private = "file")
_is_empty :: proc(guid: core.Asset_GUID) -> bool {
	return guid == {}
}

// Frees the table and the references. The caches drop their assets first.
@(phase={key=EngineShutdown, order=-10})
engine_shutdown_asset_manager :: proc() {
	delete(_entries)
	delete(_rows)
	for _, refs in _references do delete(refs)
	delete(_references)
	_entries = nil
	_rows = nil
	_references = nil
}
