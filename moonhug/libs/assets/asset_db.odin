package assets

import "base:runtime"
import "core:crypto"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import "core:path/filepath"
import "core:encoding/json"
import "core:encoding/uuid"
import "moonhug:libs/log"
import core "moonhug:libs/core"

// Which pipeline feeds the AssetDB (docs/core/AssetPipeline.md "Asset catalog and
// builds"). Both end at the same loaders — they differ in where content
// comes from.
Asset_Pipeline_Kind :: enum {
    // Dev, the zero value: scan assets/, read metas, import lazily.
    Import,
    // Everything resolves from a catalog file (asset_db_init_from_catalog):
    // refresh no-ops and runtime imports are refused — the catalog is
    // authoritative, a miss is an error, never repair work.
    Catalog,
}

AssetDB :: struct {
    guid_to_path: map[uuid.Identifier]string,
    path_to_guid: map[string]uuid.Identifier,
    root_path:    string,
    pipeline:     Asset_Pipeline_Kind,
    // The catalog's pinned boot scene ({} = none) — what the app loads under
    // the catalog pipeline when no scene argument is given.
    boot_scene:   core.Asset_GUID,
    // The catalog's render pipeline ({} = the project's Rendering setting).
    render_pipeline: core.Asset_GUID,
    // Running from an export (a relocatable catalog): a missing artifact file
    // was left out by the export walk (artifact_read.odin).
    exported:     bool,

    // Root-info index for the object picker (docs/core/ObjectPicker.md): per scene
    // asset, its root transform; assets_by_type answers "scene assets whose
    // ROOT has component X" without parsing files. TypeKey keys are safe here
    // because the index is runtime-only, rebuilt from type GUIDs on change.
    root_info:      map[core.Asset_GUID]Asset_Root_Info,
    // Values are complete persistent pointers into the asset (guid + the root
    // component's local_id — the root transform's own lid for .Transform), so
    // a picker assignment IS the PPtr, same as Unity's guid+fileID.
    assets_by_type: map[core.TypeKey][dynamic]core.PPtr,

    // The sub-assets a file holds, where its indexer or its editor publishes
    // them (asset_db_sub_assets_set): a scene file's. A list of sub-assets
    // reads this, so no file is opened to fill a picker or a Project row.
    sub_assets:     map[core.Asset_GUID][]Asset_Sub_Info,
    // Counts the changes of those lists: what a list made from them is fresh
    // against (the Project window's search hits).
    sub_assets_gen: u64,

    // Refresh snapshot (Unity's SourceAssetDB idea): per path, the stamp seen
    // at the last refresh. asset_db_refresh diffs the tree against this and
    // touches ONLY what changed — no polling, no OS watcher; the caller
    // decides when to refresh (editor: on window focus + own file operations).
    // Keys are owned clones. Directories carry is_dir and no file times:
    // tracked for create/delete only (their mtimes churn with every child
    // change).
    file_state: map[string]Asset_File_Stamp,
}

// A sub-asset as a list shows it. The strings are owned by the database.
Asset_Sub_Info :: struct {
    id:      core.Local_ID,
    name:    string,
    // What the sub-asset is, spelled like a file extension without the dot:
    // "mat" and "noise" in a scene file, "mesh" and "anim" in a model,
    // "sprite" in a texture. A search's "t:" word matches it.
    kind:    string,
}

Asset_Root_Info :: struct {
    root_local_id: core.Local_ID,
    root_name:     string, // owned
    is_variant:    bool,   // file inherits a base (root NS with transform_parent == 0)
    base_prefab:   core.Asset_GUID, // is_variant only: the Base Prefab it inherits from
}

// A source file's stamp, its .meta's included: a meta changed outside the
// editor (a git checkout, a pull) is a change to the asset, since the meta
// holds its import settings.
Asset_File_Stamp :: struct {
    mtime:      time.Time,
    size:       i64,
    meta_mtime: time.Time,
    meta_size:  i64,
    is_dir:     bool, // a folder: the scan saw a directory here
}

asset_db: AssetDB

MetaFile :: struct {
    guid: string,
}

// Installed packages (docs/core/Plugins.md): every folder in packages/ (a cwd
// sibling of the assets root) is an installed package, and its assets/
// subtree is an additional asset-db root. The assets/ folder is ENSURED
// (created if missing) so package roots always resolve.
ASSET_DB_PACKAGES_DIR :: "packages"

Asset_Package_Root :: struct {
    name:        string, // package folder name
    assets_path: string, // "packages/<name>/assets"
}

// Temp-allocated, sorted by name. Empty when packages/ doesn't exist (tests,
// bare projects).
asset_db_package_roots :: proc() -> []Asset_Package_Root {
    handle, err := os.open(ASSET_DB_PACKAGES_DIR)
    if err != nil do return nil
    defer os.close(handle)
    entries, rerr := os.read_dir(handle, -1, context.temp_allocator)
    if rerr != nil do return nil
    defer os.file_info_slice_delete(entries, context.temp_allocator)

    roots := make([dynamic]Asset_Package_Root, context.temp_allocator)
    for entry in entries {
        if strings.has_prefix(entry.name, ".") do continue
        // A symlinked package (samples installed via symlink) reads as
        // .Symlink here — follow it, everything below resolves normally.
        if entry.type != .Directory {
            full, _ := filepath.join({ASSET_DB_PACKAGES_DIR, entry.name}, context.temp_allocator)
            if entry.type != .Symlink || !os.is_dir(full) do continue
        }
        assets_path, _ := filepath.join({ASSET_DB_PACKAGES_DIR, entry.name, "assets"}, context.temp_allocator)
        os.make_directory(assets_path) // ensure — no-op when it exists
        append(&roots, Asset_Package_Root{name = strings.clone(entry.name, context.temp_allocator), assets_path = assets_path})
    }
    slice.cold_sort_by(roots[:], proc(a, b: Asset_Package_Root) -> bool { return a.name < b.name })
    return roots[:]
}

// Storage init + a scan request through the refresh seam. The scan itself is
// editor-side (editor/assets) — with no refresh proc installed (a
// binary without the pipeline) the maps just start empty.
asset_db_init :: proc(root: string) {
    asset_db.root_path = strings.clone(root)
    asset_db.guid_to_path = make(map[uuid.Identifier]string)
    asset_db.path_to_guid = make(map[string]uuid.Identifier)
    asset_db.root_info = make(map[core.Asset_GUID]Asset_Root_Info)
    asset_db.assets_by_type = make(map[core.TypeKey][dynamic]core.PPtr)
    asset_db.file_state = make(map[string]Asset_File_Stamp)
    asset_db_request_refresh()
}

asset_db_shutdown :: proc() {
    _catalog_pipeline_reset()
    _artifact_failed_reset()
    _free_maps()
    _free_root_index()
    for path in asset_db.file_state {
        delete(path)
    }
    delete(asset_db.file_state)
    delete(asset_db.root_path)
    // Zero everything: scene_save's refresh trigger tests root_path != "" —
    // a dangling freed string here would send refreshes walking garbage in
    // any later db-less context (test pollution).
    asset_db = {}
}

// Joins path parts with '/', the separator of every asset path on every
// platform, temp-allocated. filepath.join uses '\' on Windows, and a path
// built with it is another key than the same path the asset db holds, so a
// Project window row, a selection or a file operation would not find its
// asset. Paths handed to the system (a process's arguments) need neither.
asset_path_join :: proc(parts: []string) -> string {
    joined, _ := filepath.join(parts, context.temp_allocator)
    slashed, _ := filepath.replace_separators(joined, '/', context.temp_allocator)
    return slashed
}

asset_db_clean_path :: proc(path: string) -> string {
    clean_path, _ := filepath.clean(path, context.temp_allocator)
    slash_path, _ := filepath.replace_separators(clean_path, '/', context.temp_allocator)
    return slash_path
}

_free_maps :: proc() {
    for _, v in asset_db.guid_to_path {
        delete(v)
    }
    delete(asset_db.guid_to_path)
    delete(asset_db.path_to_guid)
}

_free_root_index :: proc() {
    for _, info in asset_db.root_info {
        delete(info.root_name)
    }
    delete(asset_db.root_info)
    for _, arr in asset_db.assets_by_type {
        delete(arr)
    }
    delete(asset_db.assets_by_type)
    asset_db.root_info = nil
    asset_db.assets_by_type = nil
    for _, list in asset_db.sub_assets do _sub_infos_free(list)
    delete(asset_db.sub_assets)
    asset_db.sub_assets = nil
}

@(private = "file")
_sub_infos_free :: proc(list: []Asset_Sub_Info) {
    // The lists live on the default allocator, whoever frees them.
    context.allocator = runtime.default_allocator()
    for e in list {
        delete(e.name)
        delete(e.kind)
    }
    delete(list)
}

// Sets the sub-assets the file `guid` holds, in the order a list shows them.
// The strings are cloned. An empty list forgets the file's.
// Two callers keep it true: the file's indexer, from the file's bytes, and
// the editor of an open file, from what it holds in memory, edits not yet
// saved included.
asset_db_sub_assets_set :: proc(guid: core.Asset_GUID, list: []Asset_Sub_Info) {
    // Database state never borrows the caller's allocator.
    context.allocator = runtime.default_allocator()
    asset_db.sub_assets_gen += 1
    if old, has := asset_db.sub_assets[guid]; has {
        _sub_infos_free(old)
        delete_key(&asset_db.sub_assets, guid)
    }
    if len(list) == 0 do return
    if asset_db.sub_assets == nil do asset_db.sub_assets = make(map[core.Asset_GUID][]Asset_Sub_Info)
    stored := make([]Asset_Sub_Info, len(list))
    for e, i in list {
        stored[i] = e
        stored[i].name = strings.clone(e.name)
        stored[i].kind = strings.clone(e.kind)
    }
    asset_db.sub_assets[guid] = stored
}

// The sub-assets the database knows the file `guid` holds. Borrowed until
// the file's list is set again.
asset_db_sub_assets :: proc(guid: core.Asset_GUID) -> []Asset_Sub_Info {
    return asset_db.sub_assets[guid]
}

// The scan/refresh machinery is editor-side (editor/assets/asset_scan.odin):
// game binaries run the catalog pipeline only and never scan. Engine code
// that needs a refresh after writing an asset (scene_save) requests one
// through this seam, installed by the editor and nil in the app.
_refresh_proc: proc()

asset_db_set_refresh_proc :: proc(p: proc()) {
    _refresh_proc = p
}

asset_db_request_refresh :: proc() {
    if _refresh_proc != nil do _refresh_proc()
}

// Forgets the asset at `path`. The scan tells the asset hooks afterwards,
// once it knows whether the asset left the project or moved (asset_hooks.odin).
_asset_removed :: proc(path: string) {
    path := path
    path = asset_db_clean_path(path)
    guid, ok := asset_db.path_to_guid[path]
    if !ok do return
    stored := asset_db.guid_to_path[guid] // the one owned clone (used as key AND value)
    delete_key(&asset_db.path_to_guid, path)
    delete_key(&asset_db.guid_to_path, guid)
    _index_remove(core.Asset_GUID(guid))
    delete(stored)
}

// A fresh guid for an importer minting an identity.
asset_db_new_guid :: proc() -> core.Asset_GUID {
    return core.Asset_GUID(_generate_guid())
}

// Indexers fill the database's indexes for an asset: the root-info index
// from a scene's bytes, a file's sub-asset list. One registers per extension
// (the engine registers ".scene" at @(init)), and asset_db_reindex reads a
// file only when an indexer that asked for its bytes matches it. One that
// did not (`reads_file = false`) gets no bytes: it reads what it needs
// itself, such as the import settings in the file's .meta.
Asset_Indexer :: proc(guid: core.Asset_GUID, path: string, data: []byte)

@(private = "file")
_Indexer_Entry :: struct {
    ext:        string, // static literal
    proc_:      Asset_Indexer,
    reads_file: bool,
}

@(private = "file")
_indexers: [dynamic]_Indexer_Entry

asset_db_add_indexer :: proc(ext: string, indexer: Asset_Indexer, reads_file := true) {
    for e in _indexers {
        if e.ext == ext && e.proc_ == indexer do return
    }
    context.allocator = runtime.default_allocator()
    append(&_indexers, _Indexer_Entry{ext = ext, proc_ = indexer, reads_file = reads_file})
}

// Clears the asset's index entries and runs the indexers registered for its
// extension. Called by the refresh for every created or modified path.
asset_db_reindex :: proc(path: string) {
    path := path
    path = asset_db_clean_path(path)
    ext := filepath.ext(path)
    matched, reads := false, false
    for e in _indexers do if e.ext == ext {
        matched = true
        reads ||= e.reads_file
    }
    if !matched do return
    guid, ok := asset_db.path_to_guid[path]
    if !ok do return
    _index_remove(core.Asset_GUID(guid))
    data: []byte
    if reads {
        read_err: os.Error
        data, read_err = os.read_entire_file(path, context.temp_allocator)
        if read_err != nil do return
    }
    for e in _indexers do if e.ext == ext do e.proc_(core.Asset_GUID(guid), path, data)
}

// One index entry: the asset's root carries a component of `key` whose local
// id is `local_id`.
Asset_Index_Entry :: struct {
    key:      core.TypeKey,
    local_id: core.Local_ID,
}

// Sets an asset's root info and its index entries. The indexer calls it once
// per asset, after asset_db_reindex cleared the old entries. The root name is
// cloned.
asset_db_index_set :: proc(guid: core.Asset_GUID, info: Asset_Root_Info, entries: ..Asset_Index_Entry) {
    if old, has := asset_db.root_info[guid]; has do delete(old.root_name)
    stored := info
    stored.root_name = strings.clone(info.root_name)
    asset_db.root_info[guid] = stored
    for e in entries do _index_add(e.key, guid, e.local_id)
}

// Scene assets whose root transform carries a component of `key`, as complete
// cross-asset PPtrs (guid + root component local_id). Empty when none.
asset_db_assets_with_root_type :: proc(key: core.TypeKey) -> []core.PPtr {
    arr, ok := asset_db.assets_by_type[key]
    if !ok do return nil
    return arr[:]
}

asset_db_get_root_info :: proc(guid: core.Asset_GUID) -> (Asset_Root_Info, bool) {
    info, ok := asset_db.root_info[guid]
    return info, ok
}

// The refresh-tracked file stamp (mtime + size) — a cheap freshness key for
// caches derived from asset contents (the editor's thumbnails).
asset_db_get_stamp :: proc(path: string) -> (Asset_File_Stamp, bool) {
    clean_path := asset_db_clean_path(path)
    stamp, ok := asset_db.file_state[clean_path]
    return stamp, ok
}

// Whether the last refresh saw a folder at `path`, with no file system call:
// a search tells folders from files for every hit.
asset_db_is_dir :: proc(path: string) -> bool {
    clean_path := asset_db_clean_path(path)
    stamp, ok := asset_db.file_state[clean_path]
    return ok && stamp.is_dir
}

_index_add :: proc(key: core.TypeKey, guid: core.Asset_GUID, local_id: core.Local_ID) {
    arr := asset_db.assets_by_type[key]
    append(&arr, core.PPtr{local_id = local_id, guid = guid})
    asset_db.assets_by_type[key] = arr
}

_index_remove :: proc(guid: core.Asset_GUID) {
    asset_db_sub_assets_set(guid, nil)
    if info, ok := asset_db.root_info[guid]; ok {
        delete(info.root_name)
        delete_key(&asset_db.root_info, guid)
    }
    // Collect keys first — mutating values while iterating a map is unsafe.
    keys := make([dynamic]core.TypeKey, context.temp_allocator)
    for key in asset_db.assets_by_type {
        append(&keys, key)
    }
    for key in keys {
        arr := asset_db.assets_by_type[key]
        for i := 0; i < len(arr); {
            if arr[i].guid == guid {
                unordered_remove(&arr, i)
            } else {
                i += 1
            }
        }
        asset_db.assets_by_type[key] = arr
    }
}

asset_db_get_path :: proc(guid: uuid.Identifier) -> (string, bool) {
    if path, ok := asset_db.guid_to_path[guid]; ok {
        return path, true
    }
    return "", false
}

asset_db_get_guid :: proc(path: string) -> (uuid.Identifier, bool) {
    clean_path := asset_db_clean_path(path)
    if guid, ok := asset_db.path_to_guid[clean_path]; ok {
        return guid, true
    }
    return {}, false
}

_register_asset :: proc(path: string, guid: uuid.Identifier) {
    path := path
    path = asset_db_clean_path(path)

    // Idempotent: modified assets re-register on every refresh; blindly
    // re-cloning would desync the single owned clone shared by both maps.
    if existing, ok := asset_db.path_to_guid[path]; ok {
        if existing == guid do return
        // guid changed (meta edited externally) — drop the old registration.
        _asset_removed(path)
    }
    // Same guid at two paths (a copied package/asset WITH its metas): keep the
    // first registration and complain loudly — references would silently
    // resolve to whichever won otherwise.
    if other, taken := asset_db.guid_to_path[guid]; taken && other != path {
        guid_str := uuid.to_string(guid, context.temp_allocator)
        log.errorf("[AssetDB] duplicate guid %s: %s and %s — second one NOT registered (delete one .meta to mint a fresh guid)", guid_str, other, path)
        return
    }
    p := strings.clone(path)
    asset_db.guid_to_path[guid] = p
    asset_db.path_to_guid[p] = guid
}

_read_meta :: proc(meta_path: string) -> (uuid.Identifier, bool) {
    data, read_err := os.read_entire_file(meta_path, context.temp_allocator)
    if read_err != nil do return {}, false

    result: MetaFile
    unmarshal_err := json.unmarshal(data, &result)
    if unmarshal_err != nil {
        return {}, false
    }
    defer delete(result.guid)

    if result.guid == "" {
        return {}, false
    }

    id, parse_err := uuid.read(result.guid)
    if parse_err != nil {
        return {}, false
    }

    return id, true
}

_write_meta :: proc(meta_path: string, guid: uuid.Identifier) {
    guid_str := uuid.to_string(guid)
    defer delete(guid_str)
    meta := MetaFile{guid = guid_str}
    opts := json.Marshal_Options{
        spec       = .JSON,
        pretty     = true,
        use_spaces = true,
        spaces     = 2,
    }
    data, err := json.marshal(meta, opts)
    if err != nil do return
    defer delete(data)

    _ = os.write_entire_file(meta_path, data)
}

_generate_guid :: proc() -> uuid.Identifier {
    // uuid.generate_v4 asserts unless the context random generator is
    // cryptographic — supply one instead of depending on the caller's context
    // (the test runner installs a seeded, non-crypto generator).
    context.random_generator = crypto.random_generator()
    return uuid.generate_v4()
}
