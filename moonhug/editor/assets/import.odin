package asset_pipeline

// The asset pipeline's WRITE half: scanning, importing, meta writing, import
// settings editing. Editor-side by construction — this package never links
// into a game binary, so shipped builds carry no importer code and the app
// consumes what the editor produced (artifacts, catalog). The READ half is
// the libs package moonhug:libs/assets: the artifact index, meta/settings
// reading, catalog init.
//
// Installed into the asset database at ImportersInit (editor mode): the
// refresh proc and the loaders' import request.

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:encoding/json"
import "core:encoding/uuid"
import xxh "core:hash/xxhash"
import core "moonhug:libs/core"
import assets "moonhug:libs/assets"
import "moonhug:editor/progress"

// Bump to invalidate EVERY artifact (artifact container format changes).
// v2: settings hash covers the plain settings payload (typeid-driven blob,
// no union tag in the hashed bytes).
_ARTIFACT_FORMAT_VERSION :: 2

_importer_version :: proc(importer: string) -> int {
	if desc, ok := _importers[importer]; ok do return desc.version
	return 0
}

is_importable_extension :: proc(ext: string) -> bool {
	return importer_for_extension(ext) != ""
}

// The import settings of an importable asset: its .meta's, else the
// importer's defaults when the meta carries none (a meta written by hand, or
// before the importer had settings). False when no importer claims the
// extension or it has no settings type. Applying the defaults writes them to
// the meta, so the fallback heals the file on first edit.
import_settings_or_default :: proc(source_path: string, allocator := context.allocator) -> (any, bool) {
	if settings, ok := assets.asset_pipeline_get_settings(source_path, allocator); ok do return settings, true
	return _settings_new(importer_for_extension(filepath.ext(source_path)), allocator)
}

// Fresh default-valued settings instance for an importer, allocated on
// `allocator`. Defaults come from the settings type's type_reset_<T>
// (plugins/engine/docs/Components.md, "Lifecycle procs") — none = zeroed.
_settings_new :: proc(importer: string, allocator := context.allocator) -> (settings: any, ok: bool) {
	desc, has := _importers[importer]
	if !has || desc.settings_tid == nil do return {}, false
	key, kok := core.get_type_key_by_typeid(desc.settings_tid)
	if !kok do return {}, false
	context.allocator = allocator
	return core.create_instance_by_type_key(key), true
}

// Asset database seams, both nil in a game binary: writes that need a rescan
// (scene_save) request one, and loaders self-heal missing or stale artifacts
// by importing.
@(phase={key=ImportersInit, order=0, mode=Editor})
import_pipeline_install :: proc() {
	assets.asset_db_set_refresh_proc(asset_db_refresh)
	assets.asset_pipeline_set_import_request(_import_requested)
}

@(private = "file")
_import_requested :: proc(source_path: string, force: bool) -> bool {
	return _import_asset(source_path, force)
}

asset_pipeline_init :: proc() {
	os.make_directory(assets.library_dir())
	os.make_directory(assets.artifacts_dir())
	assets._artifact_index_ensure()
}

asset_pipeline_import_all :: proc() {
	assets._artifact_index_batch_set(true) // one index write for the whole pass
	if assets.asset_db.root_path != "" && assets.asset_db.root_path != assets.ASSET_DB_PACKAGES_DIR {
		_import_directory(assets.asset_db.root_path)
	}
	for root in assets.asset_db_package_roots() {
		_import_directory(root.assets_path)
	}
	assets._artifact_index_batch_set(false)
	assets._artifact_index_prune()
	assets._cleanup_stale_artifacts()
	assets._artifact_index_save()
	fmt.printf("[Pipeline] Import pass complete\n")
}

// Imports when needed: a source whose stamp AND settings match its index entry
// (with the artifact file present) is fresh and costs one stat + one meta
// read. Anything else computes the content key — a key whose artifact already
// exists (a setting toggled back) just re-points the index, no importer runs.
asset_pipeline_import_asset :: proc(source_path: string) -> bool {
	return _import_asset(source_path, force = false)
}

// Forced: always re-runs the importer into the current key's artifact.
asset_pipeline_reimport :: proc(source_path: string) -> bool {
	return _import_asset(source_path, force = true)
}

// Reimports queued by asset_pipeline_reimport_later, owned paths. Cross-frame
// state: never borrows the caller's allocator.
@(private = "file")
_reimports_pending: [dynamic]string

// Reimports `source_path` at the start of the next frame
// (asset_pipeline_reimport_pending), before any window draws. A reimport frees
// what the asset fed, its GPU textures among them, and a window drawn earlier
// in the frame may already have queued one of them for drawing. An editor
// that writes import settings mid-frame (an Apply button) asks for this.
asset_pipeline_reimport_later :: proc(source_path: string) {
	context.allocator = runtime.default_allocator()
	for p in _reimports_pending do if p == source_path do return
	append(&_reimports_pending, strings.clone(source_path))
}

// A refresh of the asset db (asset_db_refresh) at the start of the next
// frame, before any window draws: for an editor that writes asset files
// mid-frame, since a refresh reimports the files that changed.
@(private = "file")
_refresh_pending: bool

asset_db_refresh_later :: proc() {
	_refresh_pending = true
}

// Runs the queued refresh, then the queued reimports. Once per frame, before
// any window draws.
asset_pipeline_reimport_pending :: proc() {
	// On the caller's allocator, as the refresh on focus runs: the asset db
	// frees its paths with it.
	if _refresh_pending {
		_refresh_pending = false
		asset_db_refresh()
	}
	context.allocator = runtime.default_allocator()
	for len(_reimports_pending) > 0 {
		path := pop_front(&_reimports_pending)
		defer delete(path)
		asset_pipeline_reimport(path)
	}
}

@(private = "file")
_import_asset :: proc(source_path: string, force: bool) -> bool {
	// Under the catalog pipeline content is fixed: a missing artifact is an
	// error to surface, never something to repair by importing.
	if assets.asset_db.pipeline == .Catalog {
		fmt.eprintf("[Pipeline] import of %s refused: the catalog pipeline has no importers\n", source_path)
		return false
	}
	ext := filepath.ext(source_path)
	if !is_importable_extension(ext) do return false

	meta_path := strings.concatenate({source_path, ".meta"}, context.temp_allocator)
	import_meta := assets._read_import_meta(meta_path)
	if import_meta.guid == "" do return false
	defer delete(import_meta.guid)

	guid, parse_err := uuid.read(import_meta.guid)
	if parse_err != nil do return false

	info, stat_err := os.stat(source_path, context.temp_allocator)
	if stat_err != nil do return false
	mtime := info.modification_time._nsec
	size := info.size

	// The freshness stamp, not the bare settings hash: it also carries the
	// importer's version, so bumping a version reimports every asset of that
	// kind even when source and settings are unchanged. The fast path below
	// never computes the artifact key, which is where the version otherwise
	// lives, so without it a version bump changed nothing.
	settings_hex := _freshness_hex(import_meta.settings, importer_for_extension(ext))
	if !force {
		if e, has := assets._artifact_index_lookup(guid); has &&
		   e.mtime == mtime && e.size == size && e.settings == settings_hex {
			if os.exists(assets._artifact_key_path(e.artifact, context.temp_allocator)) {
				return false
			}
		}
	}

	data, read_err := os.read_entire_file(source_path, context.temp_allocator)
	if read_err != nil do return false
	key := _artifact_key(data, import_meta.settings, importer_for_extension(ext))
	artifact_path := assets._artifact_key_path(key, context.temp_allocator)

	if force || !os.exists(artifact_path) {
		assets._ensure_artifact_dir(artifact_path)
		if !_run_import(source_path, artifact_path, import_meta.settings) do return false

		// An importer may REFINE its settings during the run (the mesh
		// importer maintains its part id table — Unity's
		// internalIDToNameTable). Persist the refinement and move the
		// artifacts under the refined content key, so the next refresh sees
		// a fresh entry instead of importing a second time.
		if refined_hex := _freshness_hex(import_meta.settings, importer_for_extension(ext)); refined_hex != settings_hex {
			_write_import_meta(meta_path, import_meta)
			refined_key := _artifact_key(data, import_meta.settings, importer_for_extension(ext))
			refined_path := assets._artifact_key_path(refined_key, context.temp_allocator)
			// The refined key fans out under its own two-char prefix, which
			// rarely matches the original's. Without the directory the rename
			// fails, the index points at a file that is not there, and the
			// artifact is only found again by the next load's reimport.
			assets._ensure_artifact_dir(refined_path)
			// Fan-out files move with the main artifact (the catalog export
			// walks them the same way). Listed before the main file moves,
			// the importer probes them beside it.
			fanout := _importer_artifacts(importer_for_extension(ext), artifact_path)
			if os.rename(artifact_path, refined_path) != nil {
				fmt.printf("[Pipeline] cannot move %s to its refined key %s\n", artifact_path, refined_path)
				return false
			}
			old_base := strings.trim_suffix(artifact_path, ".bin")
			new_base := strings.trim_suffix(refined_path, ".bin")
			for f in fanout {
				if f == artifact_path || !strings.has_prefix(f, old_base) do continue
				os.rename(f, strings.concatenate({new_base, f[len(old_base):]}, context.temp_allocator))
			}
			key = refined_key
			settings_hex = refined_hex
		}
	}

	assets._artifact_index_set(guid, key, mtime, size, settings_hex)
	assets._artifact_index_save()
	assets._notify_reimported(guid)
	return true
}

_import_directory :: proc(dir_path: string) {
	handle, err := os.open(dir_path)
	if err != nil do return
	defer os.close(handle)

	entries, read_err := os.read_dir(handle, -1, context.temp_allocator)
	if read_err != nil do return
	defer os.file_info_slice_delete(entries, context.temp_allocator)

	for entry in entries {
		if strings.has_prefix(entry.name, ".") do continue

		full_path := assets.asset_path_join({dir_path, entry.name})

		if entry.type == .Directory {
			_import_directory(full_path)
		} else {
			if strings.has_suffix(entry.name, ".meta") do continue
			progress.report(full_path)
			ext := filepath.ext(entry.name)
			if is_importable_extension(ext) {
				asset_pipeline_import_asset(full_path)
			}
		}
	}
}

asset_pipeline_save_settings :: proc(source_path: string, settings: any) -> bool {
	meta_path := strings.concatenate({source_path, ".meta"}, context.temp_allocator)

	import_meta := assets._read_import_meta(meta_path)
	if import_meta.guid == "" do return false
	defer delete(import_meta.guid)

	// The value must be the meta's own settings type — the importer string
	// in the meta decides the type, not the caller.
	desc, ok := _importers[import_meta.importer]
	if !ok || desc.settings_tid != settings.id do return false

	import_meta.settings = settings
	return _write_import_meta(meta_path, import_meta)
}

asset_pipeline_ensure_import_meta :: proc(asset_path: string) {
	ext := filepath.ext(asset_path)
	if !is_importable_extension(ext) do return

	meta_path := strings.concatenate({asset_path, ".meta"})
	defer delete(meta_path)

	existing := assets._read_import_meta(meta_path)
	if existing.guid != "" && existing.importer != "" {
		delete(existing.guid)
		return
	}

	guid_id: uuid.Identifier
	if existing.guid != "" {
		parsed, parse_err := uuid.read(existing.guid)
		if parse_err == nil {
			guid_id = parsed
		}
		delete(existing.guid)
	}

	if guid_id == {} {
		if g, ok := assets._read_meta(meta_path); ok {
			guid_id = g
		} else {
			guid_id = assets._generate_guid()
		}
	}

	guid_str := uuid.to_string(guid_id)
	defer delete(guid_str)

	importer_name := importer_for_extension(ext)
	settings, _ := _settings_new(importer_name, context.temp_allocator)

	new_meta := assets.ImportMeta{
		guid     = guid_str,
		importer = importer_name,
		settings = settings,
	}

	_write_import_meta(meta_path, new_meta)
}

@(private = "file")
_write_import_meta :: proc(meta_path: string, meta: assets.ImportMeta) -> bool {
	prev := context.allocator
	context.allocator = context.temp_allocator
	defer context.allocator = prev

	// Keys the pipeline does not own stay as they are (asset_meta_set_value).
	obj := _meta_foreign_keys(meta_path)
	obj["guid"] = json.String(meta.guid)
	obj["importer"] = json.String(meta.importer)
	if meta.settings.data != nil {
		bytes, merr := json.marshal(meta.settings, {spec = .JSON})
		if merr != nil do return false
		v, perr := json.parse(bytes, .JSON, true)
		if perr != nil do return false
		if sobj, is_obj := v.(json.Object); is_obj {
			// The type tag settings materialization reads (engine
			// _read_import_meta resolves it via create_instance_by_guid).
			sobj["__type_guid"] = json.String(uuid.to_string(core.get_guid_by_typeid(meta.settings.id)))
			obj["settings"] = sobj
		}
	}

	return _meta_write_object(meta_path, obj)
}

// The keys the import pipeline writes itself. Every other top-level key of a
// .meta belongs to a package and survives every write of the meta.
@(private = "file")
_META_OWN_KEYS :: [?]string{"guid", "importer", "settings"}

// The .meta's top-level keys the pipeline does not own, temp-allocated. An
// empty object when there is no meta yet.
@(private = "file")
_meta_foreign_keys :: proc(meta_path: string) -> json.Object {
	obj := make(json.Object, context.temp_allocator)
	data, rerr := os.read_entire_file(meta_path, context.temp_allocator)
	if rerr != nil do return obj
	root, perr := json.parse(data, .JSON, true, context.temp_allocator)
	if perr != nil do return obj
	old, is_obj := root.(json.Object)
	if !is_obj do return obj
	outer: for k, v in old {
		for own in _META_OWN_KEYS do if k == own do continue outer
		obj[k] = v
	}
	return obj
}

@(private = "file")
_meta_write_object :: proc(meta_path: string, obj: json.Object) -> bool {
	opts := json.Marshal_Options{
		spec       = .JSON,
		pretty     = true,
		use_spaces = true,
		spaces     = 2,
		sort_maps_by_key = true, // json.Object is a map — deterministic files
	}
	data, err := json.marshal(json.Value(obj), opts, context.temp_allocator)
	if err != nil do return false
	return os.write_entire_file(meta_path, data) == nil
}

// A package's own top-level key in an asset's .meta: data that travels with
// the asset (moves, renames, duplicates and commits with it) and is no
// import setting, so changing it never reimports the asset. The physics3d
// package keeps there what a hull file was computed from. Allocated on
// `allocator`.
asset_meta_value :: proc(source_path, key: string, allocator := context.allocator) -> (json.Value, bool) {
	meta_path := strings.concatenate({source_path, ".meta"}, context.temp_allocator)
	data, rerr := os.read_entire_file(meta_path, context.temp_allocator)
	if rerr != nil do return nil, false
	root, perr := json.parse(data, .JSON, true, context.temp_allocator)
	if perr != nil do return nil, false
	obj, is_obj := root.(json.Object)
	if !is_obj do return nil, false
	v, has := obj[key]
	if !has do return nil, false
	return json.clone_value(v, allocator), true
}

// Sets a package's key in an asset's .meta, or removes it for a nil value.
// The meta must exist. The pipeline's own keys cannot be set this way.
asset_meta_set_value :: proc(source_path, key: string, value: json.Value) -> bool {
	for own in _META_OWN_KEYS do assert(key != own, "asset_meta_set_value: the import pipeline owns this key")
	meta_path := strings.concatenate({source_path, ".meta"}, context.temp_allocator)
	data, rerr := os.read_entire_file(meta_path, context.temp_allocator)
	if rerr != nil do return false
	root, perr := json.parse(data, .JSON, true, context.temp_allocator)
	if perr != nil do return false
	obj, is_obj := root.(json.Object)
	if !is_obj do return false
	if value == nil {
		if key not_in obj do return true
		delete_key(&obj, key)
	} else {
		obj[key] = value
	}
	return _meta_write_object(meta_path, obj)
}

// --- Content keys -------------------------------------------------------------

// The hash of an asset's import settings, part of its freshness stamp and of
// its artifact key. Map keys are written sorted: a map's own order depends on
// where its memory is, and settings may hold a raw JSON object, which is a map.
settings_hash_hex :: proc(settings: any) -> string {
	if settings.data == nil do return "0000000000000000"
	data, merr := json.marshal(settings, {spec = .JSON, sort_maps_by_key = true}, context.temp_allocator)
	if merr != nil do return "0000000000000000"
	return fmt.tprintf("%016x", xxh.XXH3_64(data))
}

// What the index remembers about the inputs of an asset's last import, other
// than the source's mtime and size: its settings and the importer version and
// artifact format they were imported under.
@(private = "file")
_freshness_hex :: proc(settings: any, importer: string) -> string {
	return fmt.tprintf("%s|v%d|f%d", settings_hash_hex(settings), _importer_version(importer), _ARTIFACT_FORMAT_VERSION)
}

// The artifact key: 128-bit hash of the source bytes, seeded by everything
// else that shapes the importer's output. Same inputs -> same key, on any
// machine.
@(private = "file")
_artifact_key :: proc(content: []byte, settings: any, importer: string) -> string {
	header := fmt.tprintf("moonhug-artifact|%s|v%d|f%d|s%s",
		importer, _importer_version(importer), _ARTIFACT_FORMAT_VERSION,
		settings_hash_hex(settings))
	seed := xxh.XXH3_64(transmute([]u8)header)
	return fmt.tprintf("%032x", xxh.XXH3_128_with_seed(content, seed))
}

// Every artifact file the importer wrote for one source, temp-allocated: the
// importer's own list, or the main artifact alone.
@(private = "file")
_importer_artifacts :: proc(importer: string, artifact_path: string) -> []string {
	if desc, ok := _importers[importer]; ok && desc.artifacts != nil {
		return desc.artifacts(artifact_path, context.temp_allocator)
	}
	out := make([]string, 1, context.temp_allocator)
	out[0] = artifact_path
	return out
}

@(private = "file")
_run_import :: proc(source_path: string, artifact_path: string, settings: any) -> bool {
	ext := filepath.ext(source_path)
	name := importer_for_extension(ext)
	if desc, ok := _importers[name]; ok && desc.run != nil {
		// Hand over the typed instance only when it IS the desc's type (a
		// stale meta importer string can disagree with the extension).
		ptr := settings.id == desc.settings_tid ? settings.data : nil
		return desc.run(source_path, artifact_path, ptr)
	}
	return false
}
