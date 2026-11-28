---
title: "Asset Pipeline"
description: "How source assets get meta files and guids, are imported into cached artifacts, registered, loaded and built"
weight: 80
tags: ["assets", "serialization", "engine", "editor"]
path: editor
---

**What lives on disk alongside it:**
```
assets/
  textures/
    wood_planks.png          ← source, authored file
    wood_planks.png.meta     ← sidecar, committed to git

library/
  artifacts/
    3f/
      3fa8c2...bin           ← compiled output, gitignored
```
---

## 1 — Filesystem watcher → Importer dispatch
The watcher monitors assets/ for new or changed files.(Refresh Assets button)

On a change(press Refresh Assets button), it looks up the file extension in an importer registry and calls the matching handler:
```odin
Importer :: struct {
    extensions : []string,
    import_fn  : proc(src_path: string, meta: AssetMeta) -> ([]byte, bool),
}
importer_registry : map[string]Importer  // ".png" -> TextureImporter
```

## 2 — .meta files and the UUID
Every source file gets a .meta sidecar generated on first import. The UUID never changes — it's how the rest of the engine references the asset:

```odin
AssetMeta :: struct {
    // Identity — never changes after creation
    guid             : uuid.Identifier,

    // Dirty detection
    source_mtime     : i64, // maybe no need for hash
    source_hash      : u64,   // optimization when mtime is wrong
    importer_id      : string, // "TextureImporter"
    importer_version : u16,   // bump this to force reimport on all assets

   // Per-type settings (union or tagged union)
    settings         : ImportSettings,

    // Dependency graph
    deps             : []u128, // UUIDs this asset references
}

dirty_check :: proc(record: AssetRecord) -> bool {
    mtime := os.file_modified_time(record.source_path)

    // Fast path: mtime unchanged → definitely clean
    if mtime == record.last_mtime do return false

    // Slow path: mtime changed → confirm with hash
    hash := xxhash64_file(record.source_path)
    if hash == record.source_hash do return false  // false alarm

return true  // genuinely dirty
}
```

## 3 — Asset registry
The registry is the in-memory map from UUID to everything the engine needs to find or load the asset. It's rebuilt from .meta files on startup:

```odin
AssetCategory :: enum {
    Artifact,       // needs importer + artifact (png, wav, gltf)
    Asset,          // serialized directly, no compile step (ScriptableObject equiv.)
    Hybrid,         // has source + compiled output (shader)
}

AssetRecord {
    guid        = 0x1234...,
    category    = .Asset,

    source_path = "assets/data/goblin.enemy",
    cache_path  = "",   // empty — source IS the artifact

    meta,
}

```
## 4 — Compiled artifact cache
The importer writes its output to cache/artifacts/<uuid>.bin — the raw source file is never used at runtime. A texture importer would transcode PNG → your engine's internal format (RGBA8, DXT5, BC7, etc.):

```odin
TextureImporter :: proc(src: string, meta: AssetMeta) -> ([]byte, bool) {
    pixels, w, h := load_png(src)               // decode PNG
    compressed   := compress_bc7(pixels, w, h)  // platform format
    cache_write(meta.uuid, compressed)           // write to cache/
    return compressed, true
}

ImportSettings :: union {
    TextureSettings,
    AudioSettings,
}

TextureSettings :: struct {
    format    : TextureFormat, // RGBA8, BC7, ASTC_6x6, …
    mip_maps  : bool,
    filter    : FilterMode,    // Linear, Nearest, Trilinear
    wrap      : WrapMode,      // Repeat, Clamp, Mirror
    max_size  : u16,           // 0 = no limit
    srgb      : bool,
}

```

## 5 — Runtime loader
At runtime, nothing refers to paths. Entities hold a u128 UUID. The loader checks an in-memory hot cache first, then falls back to reading the compiled artifact:

```odin
asset_load :: proc(uuid: u128, $T: typeid) -> (^T, bool) {
    if hot, ok := hot_cache[uuid]; ok do return cast(^T)hot, true
    record := asset_registry[uuid] or_return
    data   := os.read_entire_file(record.cache_path) or_return
    asset  := deserialize(data, T)
    hot_cache[uuid] = asset
    return asset, true
}
```

### Reading artifacts

Every loader reads its files through `moonhug:libs/assets` (`artifact_read.odin`, re-exported by the engine), so a missing or bad file is handled one way for every asset type. A file is named by the asset's guid and a local id: 0 for the asset itself (its main artifact), else a sub-asset's id (see "Sub-asset files").

- `artifact_file(guid, sub)`: the file's path, present on disk. `artifact_read` returns its bytes, `artifact_load` also parses them with the loader's own proc
- in the editor a missing main artifact is imported on the spot, and a file that does not parse gets one forced reimport (an older format after an artifact bump)
- a missing sub-asset file beside a present main artifact is reported at once and not imported: the import that wrote the main artifact is the one that would have written it. The line asks for a reimport of the asset
- a reimport a read asked for that leaves the file missing or bad is not asked for again until something else reimports the asset (an edit, an Apply). Without the rule, a reimport for one broken file clears the mark of another broken file of the same asset, and the two reimport the asset in turn every frame
- a game has no importer, so there a missing or bad file is a load error. It is logged once, naming the asset, the sub-asset and the file: `[Artifact] <model> (sub-asset 44): <file> is missing`. Without the line a mesh would draw nothing, a clip would hold the rest pose and a sound would stay silent, with no hint why
- in an export, a missing file was left out because no reference the export followed names it, and the line says so: `[Artifact] <model> (sub-asset 44) is not in this export: no reference the export followed names sub-asset 44. Reference it with a PPtr, or put the asset under a resources folder`
- a file that failed is not read again until its asset reimports, so a loader called every frame costs a map lookup and logs nothing more. These marks are the only record of artifact-file failures: a loader's own failure map (`_mesh_failed`, `_shader_failed`) holds only failures that are not about a file, such as a GPU upload
- `artifact_fail(guid, sub, why)` reports a loader's own reason with the same once-only rule (a clip id the model does not list, bytes that do not decode as audio)
- a file something other than the importer makes, such as the hulls of a convex decomposition, is read with `import_missing = false`: reported, never imported. Its producer calls `artifact_written(guid, sub)` once the file is on disk, so a failure recorded before it existed no longer holds

A new asset type gets all of this by reading through these procs. Path helpers that only name a file to write (`mesh_hulls_path`) do not read and need none of it.

## Asset catalog and builds

A catalog is one dictionary file mapping asset guids to their source path, artifact key and baked import settings, the content catalog idea of addressable-asset systems, reduced to what the catalog pipeline needs. Assets read straight from source (scenes, materials, clips) carry an empty artifact key. Nothing about it is user-facing:

- a run config BUILDS it from the project's files when it needs one (`catalog.build`, moonhug:libs/catalog): every `.meta` gives an asset's guid and its settings as the JSON the game parses, and `library/artifact_db.json` gives the artifact keys. It is a projection of what the editor's last import left on disk, so there is no editor-written copy that can lag behind an Apply. A dev run writes it to `library/catalog.json`, an export writes a relocatable one beside the data
- the app loads one with `--catalog[=path]` (`asset_db_init_from_catalog`): the guid↔path maps, artifact index and import settings come from the file — nothing scans `assets/`, no `.meta` is read
- under the catalog pipeline the catalog is authoritative: refresh no-ops and runtime imports are refused with an error — a missing artifact surfaces instead of being repaired by importing

**Builds run through run configs** (docs/core/Plugins.md "Run configurations") — a config is the build config, written as straight-line code:

```odin
main :: proc() {
    rc.play({package_path = "moonhug/packages/app", out = "builds/app"}, "b794d34b-3067-4b7e-ac2d-5cd46c16c5c1") // demo_menu.scene, by asset guid
}
```

- `rc.play` is `rc.build`, `rc.export_data`, `rc.run_build` in a row, and the toolbar modifiers turn the same call into a dev run, a run of the last build, or a build with no run, so one config and one button cover every way of playing. The three steps stay public for a config that needs something between them
- `rc.export_data` stages `<out>_data` beside the binary — the `Game` + `Game_Data` layout — from a catalog built from the project's files (`catalog.build` then `catalog.export`, moonhug:libs/catalog — a leaf package, so config binaries stay small): the boot scene's DEPENDENCY CLOSURE (every asset it references, transitively) and a RELOCATABLE catalog whose paths and `artifacts/` fan-out resolve relative to its own directory. The data dir moves as one unit and is self-contained — the round-trip test boots it with the working tree's `assets/` and `library/` deleted
- one representation per asset: an asset with an artifact ships the artifact (mesh parts and baked clips included) and not its source, an asset without one (scene, material, prefab) ships its source. Every runtime loader reads the artifact first and reaches the source only through an import request, which the catalog pipeline refuses, so the artifact's existence is the whole rule and no importer declares anything. The entry keeps its path as the key for settings and type lookups
- what ships: the boot scene, everything under any folder named `resources` (for assets the game loads by path at runtime, which the walk cannot see), and everything they reference. References are found by harvesting guid strings from each asset's bytes and baked settings, and from each sub-asset file that ships (a model's material names its images, the empty guid naming the model itself), so every asset type is covered by one rule and the walk can only ship too much, never too little, as long as every sub-asset reference is a PPtr. Of an asset with sub-asset files, only the files something references ship (see "Sub-asset files" below). An unreferenced asset outside `resources` does not ship. With no pinned scene the whole catalog ships
- the config's `scene` pins the boot scene. It is the scene's asset guid, so a rename or a move keeps the config valid. A moonhug-relative path works too. The export stamps the guid into the catalog: every launch of a config produces the same build. An app on the catalog pipeline with no scene argument boots the stamped scene
- a binary launched bare, with no `--catalog`, looks for `<exe>_data/catalog.json` beside itself first, so a build double-clicked in `builds/` boots its own export. Only with no data dir beside it does it fall back to the editor's in-place `library/catalog.json`
- `out` names the build, not the package: the samples all compile the app runner package but as `builds/particles_sample`, `builds/physics2d_sample` and so on, each with its own `_data`, so building one never overwrites another
- toolbar: two **Build & Run** buttons, both driving the selected config. The right one (beside the config dropdown) runs it verbatim — its own pinned scene. The middle one (beside the Simulate controls) forwards the CURRENT scene state to the run — unsaved edits on the built binary, assets still resolving through the catalog. The snapshot is an extra root of the export walk, so the assets it references ship beside the pinned scene's, and the boot scene stamp stays the pinned one. The player logs every scene reference whose asset is not in its catalog, naming the object, component and field. On both, a **click is a dev run** (build, then run against the editor's live library catalog with no export, the fast loop), **Alt = export** (build, stage the data dir, run the export, the shipping shape), **Shift = run only** (skip the compile, run the last build against the live catalog) and **Alt+Shift = run the last export** (skip the compile and the staging, run the last build against its exported data). `mh play --build-only` builds and exports without running. The rc helpers own the protocol (`rc.scene_arg`, `rc.dev_run`, `rc.run_only`, `rc.build_only`), config files never see it

The app has ONE pipeline: catalog. With no flag it boots the editor-maintained in-place `library/catalog.json` (dev runs, the Play button), with `--catalog` an export. No catalog = a clear error saying to run the editor once. The import pipeline exists only inside the editor.

### Sub-asset files

A sub-asset is something inside an asset that a reference can name on its own: a model's parts, clips, skeleton, materials, images and convex decompositions, a texture's sprite slices. A reference names it as a PPtr, `{"guid": "<asset>", "local_id": <id>}`. Local id 0 means no local id: the asset itself. Ids are unique within their asset. This section is about the sub-assets an importer makes. The ones a user makes inside a scene file, and embedded assets, are in [Sub-assets and Embedded Assets](SubAssets.md).

- an importer writes the data of each sub-asset that has data of its own to `<key>_s<id>.bin` beside the main artifact (`assets.artifact_sub_path`). A model's parts, clips, skeleton, materials, images and convex decompositions each get one, an empty part included. A sprite slice has none: it is a rect of its texture
- the export ships a `_s<id>` file only when some reference in the closure names that id. Unused clips of an animation library stay behind, and so does a model's whole-mesh artifact when a scene only uses its parts
- the main artifact ships when a reference names the asset itself
- an asset with no `_s` file at all keeps its sub-assets in its main artifact, so a reference to one of its ids ships the main artifact (a slice reads its texture's main artifact)
- an asset with at least one `_s` file has one for every sub-asset. A referenced id without its file (a convex decomposition never computed, a file an importer forgot) FAILS the export, naming the asset, the id and the expected file: compute or reimport it first, or remove the reference. An artifact folder that cannot be listed fails it too. Every check runs before the data dir is touched, so a failed export leaves the last one in place
- an asset used whole ships every file: a root, anything under `resources`, every asset of an export with no boot scene
- a fan-out file without the `_s` marker holds data several sub-assets share and always ships with its asset
- the walk reads `local_id` on either side of a `"guid"` key, so the rule does not depend on a writer's key order. A quote may be escaped (`\"`), since a scene can hold a component's fields as a JSON string, and a PPtr inside one is still a PPtr. Any other place a guid appears names the asset itself

The rule needs no importer knowledge, so a new importer gets per-sub-asset shipping by naming its files this way. It holds two contracts:

- a `_s<id>` file holds only what that sub-asset needs. Data it shares with others goes in the main artifact or an unmarked fan-out
- whatever names a sub-asset stores a PPtr, never a bare id field next to a guid field. The walk cannot pair the two, and the file would not ship

## Read/write split

The pipeline's WRITE half lives in the editor shell, `moonhug:editor/assets` (package `asset_pipeline`), and never links into a game binary: the importer registry, the import drivers (`asset_pipeline_import_all/import_asset/ reimport`), the AssetDB scan (`asset_db_refresh` — tree walk, meta minting, orphan pruning), meta writing, import-settings saving. The progress API is its own editor subpackage (`moonhug:editor/progress` — `progress.begin/report/end`). The engine's importers (texture, mesh, shader) and the glTF clip hooks are `moonhug:packages/engine/editor/importers`, which registers them at ImportersInit like any package importer. The mesh and material assets they produce are described in [Meshes](../../plugins/engine/docs/Meshes.md) and [Materials](../../plugins/engine/docs/Materials.md). Package importers follow the same split — the audio importer lives in `packages/audio/editor/`, its settings type stays in the runtime package so the catalog pipeline materializes settings in game binaries too (settings objects carry `__type_guid`, read registry-free via `_settings_from_value`).

The READ half is the libs package `moonhug:libs/assets`, which the game and the editor both stand on: the AssetDB storage and lookups (guid↔path maps, root-info index, meta primitives), the artifact index, artifact path resolution, meta/settings reading, catalog init. It imports core and no engine, and the engine re-exports it by alias (`engine.asset_db_get_path`). The database variable has no alias, code reads it as `assets.asset_db`. The database knows no asset type, the engine registers what it knows:

- `asset_db_add_indexer(ext, proc)`: fills the root-info index from a file's bytes through `asset_db_index_set`. The engine registers `.scene` (`plugins/engine/scene_asset_index.odin`). `asset_db_reindex` reads a changed file only when an indexer matches its extension.
- `@(asset_on_changed={ext="mat"})` on a proc named `asset_on_changed_<name>` (`moonhug/libs/assets/asset_hooks.odin`): runs when an asset changes on disk, with its guid, its path and an `Asset_Change`: `.Modified` (the scan found a created or modified source, before the import), `.Removed` (the asset left the project, never for a rename or move), `.Reimported` (the pipeline rebuilt the artifact). `ext` filters by extension, with or without the dot, absent = every asset. The generated registration adds every hook at init, and only the editor fires them. The material, shader, texture and mesh caches drop entries there, the shader hot reload reimports an edited `.glsl` on `.Modified`, and the editor drops a removed asset's open document and its undo steps on `.Removed`.
- `Importer_Desc.artifacts`: every artifact file an importer wrote for one source, so the pipeline moves fan-out files (mesh parts and clips) with the main artifact. `assets.artifact_files` lists the main artifact and every fan-out beside it.

The Project window opens assets through `asset_pipeline.Asset_Actions` (`open`, `open_additive`, `create_variant`), which `plugins/engine/editor/importers` installs at EditorInit: a scene loads and becomes active. A package opens its own asset type in its own editor with `asset_open_handler_add(ext, proc)`, which a double click or Enter on the asset runs before the installed `open` (the shadergraph plugin opens `.shadergraph` this way).

An importable asset whose `.meta` has no `settings` block (one written by hand) shows the importer's default settings in the inspector (`import_settings_or_default`), and Apply writes them to the meta.

Seams connect the halves, all installed at the editor's ImportersInit and nil in the app:

- `asset_db_set_refresh_proc` — engine code requests a scan through it: `asset_db_init` (storage init, paired with `asset_db_shutdown` in the engine) and scene_save both do
- `asset_pipeline_set_import_request` — loader self-heal: a missing or stale artifact at load (fresh clone, format bump) reimports in the editor and is a plain load error in the app

## UX

Per ImporterSettings struct of each type:
    - when file of supported extension is selected in Project window, resolve property drawer to show settings in Project Inspector window, with apply button at top
    - when pressing apply it should reimport resource

*.asset and *.scene files keep special inspector behavior for now