package engine_tests

// The asset catalog round trip (docs/core/AssetPipeline.md "Asset catalog"):
// a catalog built from the project's files (catalog.build) restores the
// AssetDB + artifact index under the catalog pipeline, catalog.export stages
// a self-contained relocatable data dir (boot scene stamped), and under the
// catalog pipeline refresh no-ops and runtime imports are refused.

import "core:encoding/json"
import "core:encoding/uuid"
import "core:os"
import "core:strings"
import "core:testing"
import "moonhug:packages/engine"
import asset_pipeline "moonhug:editor/assets"
import "moonhug:libs/catalog"

@(test)
test_asset_catalog_round_trip :: proc(t: ^testing.T) {
	src_dir :: "moonhug/tests/fixtures/_catalog_tmp"
	png :: src_dir + "/probe.png"
	cat :: src_dir + "/catalog.json"
	os.make_directory(src_dir)
	data, rerr := os.read_entire_file("moonhug/tests/fixtures/textures/circle-256.png", context.temp_allocator)
	testing.expect(t, rerr == nil)
	if rerr != nil do return
	testing.expect(t, os.write_entire_file(png, data) == nil)
	defer {
		os.remove(png)
		os.remove(png + ".meta")
		os.remove(cat)
		os.remove(src_dir)
		_remove_tree(engine.library_dir())
	}

	// Live mode: scan the fixture dir and import (mints meta + artifact).
	asset_pipeline.asset_pipeline_init()
	engine.asset_db_init(src_dir)
	_ = asset_pipeline.asset_pipeline_import_asset(png)

	raw_guid, gok := engine.asset_db_get_guid(png)
	testing.expect(t, gok, "scan should register the fixture")
	if !gok do return
	guid := engine.Asset_GUID(raw_guid)
	live_artifact, aok := engine.asset_pipeline_artifact_path(guid)
	testing.expect(t, aok, "import should index an artifact")
	live_artifact = strings.clone(live_artifact, context.temp_allocator)

	testing.expect(t, catalog.build_to_file("", {src_dir}, engine.library_dir(), cat), "the catalog builds from the files")
	engine.asset_db_shutdown()

	// Catalog pipeline: everything resolves from the catalog file alone.
	testing.expect(t, engine.asset_db_init_from_catalog(cat), "catalog pipeline should load the catalog")
	defer engine.asset_db_shutdown()

	path, pok := engine.asset_db_get_path(raw_guid)
	testing.expect(t, pok && path == png, "guid should resolve to the source path")
	catalog_artifact, cok := engine.asset_pipeline_artifact_path(guid)
	testing.expect(t, cok && catalog_artifact == live_artifact, "artifact key should survive the round trip")

	// The catalog is authoritative: no repair imports, no rescans.
	testing.expect(t, !asset_pipeline.asset_pipeline_import_asset(png), "catalog pipeline should refuse imports")
	asset_pipeline.asset_db_refresh() // no-op by contract — must not scan or crash
	still, sok := engine.asset_db_get_path(raw_guid)
	testing.expect(t, sok && still == png, "refresh under catalog pipeline should change nothing")
}

// catalog.export_from: one representation per asset (artifact when there is
// one, else source) copied into a self-contained data dir with a RELOCATABLE
// catalog, boot scene stamped. Proven by deleting the
// originals — every resolve must come from the export alone (including baked
// import settings, since no .meta ships). Runs the same catalog-driven path
// game builds use (builder.export_data), just without the "moonhug" root prefix
// because tests already run from the repo root.
@(test)
test_asset_catalog_export_is_self_contained :: proc(t: ^testing.T) {
	src_dir :: "moonhug/tests/fixtures/_catalog_export_tmp"
	png :: src_dir + "/probe.png"
	data_dir :: src_dir + "_data"
	os.make_directory(src_dir)
	data, rerr := os.read_entire_file("moonhug/tests/fixtures/textures/circle-256.png", context.temp_allocator)
	testing.expect(t, rerr == nil)
	if rerr != nil do return
	testing.expect(t, os.write_entire_file(png, data) == nil)
	defer {
		os.remove(png)
		os.remove(png + ".meta")
		os.remove(src_dir)
		_remove_tree(data_dir)
		_remove_tree(engine.library_dir())
	}

	asset_pipeline.asset_pipeline_init()
	engine.asset_db_init(src_dir)
	_ = asset_pipeline.asset_pipeline_import_asset(png)
	raw_guid, gok := engine.asset_db_get_guid(png)
	testing.expect(t, gok)
	if !gok do return
	guid := engine.Asset_GUID(raw_guid)

	// The editor's auto-maintained catalog, then the config-side export from it.
	testing.expect(t, catalog.build_to_file("", {src_dir}, engine.library_dir(), engine.asset_catalog_path()), "the catalog builds from the files")
	engine.asset_db_shutdown()
	// The boot asset by its guid, the way a build profile names it. The other
	// exports here name it by path.
	testing.expect(t, catalog.export_from(engine.asset_catalog_path(), data_dir, boot_scene = uuid.to_string(raw_guid, context.temp_allocator)),
		"export from the catalog should succeed")

	// Sever the working tree: source, meta and library all gone.
	os.remove(png)
	os.remove(png + ".meta")
	_remove_tree(engine.library_dir())

	cat := data_dir + "/catalog.json"
	testing.expect(t, engine.asset_db_init_from_catalog(cat), "catalog pipeline from the export")
	defer engine.asset_db_shutdown()

	path, pok := engine.asset_db_get_path(raw_guid)
	testing.expect(t, pok && strings.has_prefix(path, data_dir), "path should point into the data dir")
	// One representation: the texture has an artifact, so its source is not
	// shipped. The path stays as the settings key.
	testing.expect(t, pok && !os.exists(path), "source of an imported asset is not shipped")

	artifact, aok := engine.asset_pipeline_artifact_path(guid)
	testing.expect(t, aok && strings.has_prefix(artifact, data_dir), "artifact should point into the data dir")
	testing.expect(t, aok && os.exists(artifact), "copied artifact should exist")

	// The pinned boot asset survived as a guid stamp.
	testing.expect_value(t, engine.asset_db_boot_scene(), guid)

	// Settings come from the catalog, not a .meta (none shipped).
	settings, sok := engine.asset_pipeline_get_settings(path, context.temp_allocator)
	testing.expect(t, sok, "baked settings should resolve")
	if ts, is_tex := settings.(engine.TextureSettings); sok && is_tex {
		testing.expect(t, ts.pixels_per_unit > 0, "texture settings should carry real values")
	} else if sok {
		testing.expect(t, false, "settings should materialize as TextureSettings")
	}

	testing.expect(t, !asset_pipeline.asset_pipeline_import_asset(path), "catalog pipeline should refuse imports")
}

// The export ships the boot scene's dependency CLOSURE, not the whole catalog:
// an asset the scene references by guid ships, one under a `resources` folder
// ships, an unreferenced one does not. Folders on the way to shipped assets
// ship too, so the exported tree keeps its shape. Proven the same way as the
// self-contained test: the originals are deleted before the export is read.
// A file passed as an extra root (the editor's live-scene snapshot) ships the
// assets it references and leaves the boot scene stamp alone.
@(test)
test_asset_catalog_export_ships_dependency_closure :: proc(t: ^testing.T) {
	src_dir :: "moonhug/tests/fixtures/_catalog_closure_tmp"
	used :: src_dir + "/used.png"
	unused :: src_dir + "/unused.png"
	res_dir :: src_dir + "/" + catalog.RESOURCES_DIR
	by_path :: res_dir + "/by_path.png"
	scene :: src_dir + "/boot.scene"
	data_dir :: src_dir + "_data"
	snapshot :: src_dir + "_snapshot.scene"
	live_data_dir :: src_dir + "_live_data"
	os.make_directory(src_dir)
	os.make_directory(res_dir)
	png, rerr := os.read_entire_file("moonhug/tests/fixtures/textures/circle-256.png", context.temp_allocator)
	testing.expect(t, rerr == nil)
	if rerr != nil do return
	for p in ([]string{used, by_path}) do testing.expect(t, os.write_entire_file(p, png) == nil)
	// Artifacts are content-addressed, so an identical copy would share the
	// referenced asset's artifact and ship with it. One extra byte makes the
	// unused png its own artifact.
	other := make([]byte, len(png) + 1, context.temp_allocator)
	copy(other, png)
	testing.expect(t, os.write_entire_file(unused, other) == nil)
	// A placeholder scene: the guid of `used` is not known until the scan
	// mints it, so the file is rewritten below.
	testing.expect(t, os.write_entire_file(scene, transmute([]byte)string("{}")) == nil)
	defer {
		_remove_tree(src_dir)
		_remove_tree(data_dir)
		_remove_tree(live_data_dir)
		os.remove(snapshot)
		_remove_tree(engine.library_dir())
	}

	asset_pipeline.asset_pipeline_init()
	engine.asset_db_init(src_dir)
	for p in ([]string{used, unused, by_path}) do _ = asset_pipeline.asset_pipeline_import_asset(p)
	used_guid, uok := engine.asset_db_get_guid(used)
	unused_guid, nok := engine.asset_db_get_guid(unused)
	by_path_guid, bok := engine.asset_db_get_guid(by_path)
	res_guid, fok := engine.asset_db_get_guid(res_dir)
	testing.expect(t, uok && nok && bok && fok, "scan should register every fixture, the folder included")
	if !(uok && nok && bok && fok) do return

	// The scene references `used` the way a serialized component does: its
	// guid as a string, somewhere in the text.
	scene_text := strings.concatenate({"{\"sprite\": {\"guid\": \"", uuid.to_string(used_guid, context.temp_allocator), "\"}}"}, context.temp_allocator)
	testing.expect(t, os.write_entire_file(scene, transmute([]byte)scene_text) == nil)

	// The unused asset's artifact name, taken while the live index is up, so
	// its absence from the export can be checked as a file below.
	unused_key, ukok := engine.asset_pipeline_artifact_key(engine.Asset_GUID(unused_guid))
	testing.expect(t, ukok)
	unused_key = strings.clone(unused_key, context.temp_allocator)

	testing.expect(t, catalog.build_to_file("", {src_dir}, engine.library_dir(), engine.asset_catalog_path()), "the catalog builds from the files")
	engine.asset_db_shutdown()
	testing.expect(t, catalog.export_from(engine.asset_catalog_path(), data_dir, boot_scene = scene), "export should succeed")

	// The live snapshot is not a catalog entry and references the asset the
	// boot scene does not.
	snapshot_text := strings.concatenate({"{\"mesh\": \"", uuid.to_string(unused_guid, context.temp_allocator), "\"}"}, context.temp_allocator)
	testing.expect(t, os.write_entire_file(snapshot, transmute([]byte)snapshot_text) == nil)
	testing.expect(t, catalog.export_from(engine.asset_catalog_path(), live_data_dir, boot_scene = scene, extra_roots = {snapshot}), "export with an extra root should succeed")
	live_catalog, lerr := os.read_entire_file(live_data_dir + "/catalog.json", context.temp_allocator)
	testing.expect(t, lerr == nil)
	testing.expect(t, strings.contains(string(live_catalog), uuid.to_string(unused_guid, context.temp_allocator)), "an asset the extra root references ships")
	live_unused_artifact := strings.concatenate({live_data_dir, "/artifacts/", unused_key[:2], "/", unused_key, ".bin"}, context.temp_allocator)
	testing.expect(t, os.exists(live_unused_artifact), "its artifact is copied")
	pinned_catalog, perr := os.read_entire_file(data_dir + "/catalog.json", context.temp_allocator)
	testing.expect(t, perr == nil)
	boot_of :: proc(catalog_text: string) -> string {
		KEY :: "\"boot_scene\": \""
		i := strings.index(catalog_text, KEY)
		if i < 0 || i + len(KEY) + 36 > len(catalog_text) do return ""
		return catalog_text[i + len(KEY):][:36]
	}
	testing.expect(t, boot_of(string(pinned_catalog)) != "", "the pinned export stamps a boot scene")
	testing.expect_value(t, boot_of(string(live_catalog)), boot_of(string(pinned_catalog)))
	testing.expect(t, !catalog.export_from(engine.asset_catalog_path(), live_data_dir, boot_scene = scene, extra_roots = {src_dir + "/missing.scene"}), "an extra root that cannot be read fails the export")

	_remove_tree(src_dir)
	_remove_tree(engine.library_dir())

	testing.expect(t, engine.asset_db_init_from_catalog(data_dir + "/catalog.json"), "catalog pipeline from the export")
	defer engine.asset_db_shutdown()

	_, has_used := engine.asset_db_get_path(used_guid)
	_, has_unused := engine.asset_db_get_path(unused_guid)
	_, has_by_path := engine.asset_db_get_path(by_path_guid)
	_, has_res := engine.asset_db_get_path(res_guid)
	testing.expect(t, has_used, "an asset the boot scene references ships")
	testing.expect(t, !has_unused, "an asset nothing references does not ship")
	testing.expect(t, has_by_path, "an asset under a resources folder ships")
	testing.expect(t, has_res, "the resources folder itself ships")
	testing.expect(t, os.exists(data_dir + "/" + scene), "the boot scene has no artifact, so its source is copied")
	testing.expect(t, !os.exists(data_dir + "/" + used), "an imported asset ships its artifact, not its source")
	artifact, aok := engine.asset_pipeline_artifact_path(engine.Asset_GUID(used_guid))
	testing.expect(t, aok && os.exists(artifact), "referenced artifact is copied")
	unused_artifact := strings.concatenate({data_dir, "/artifacts/", unused_key[:2], "/", unused_key, ".bin"}, context.temp_allocator)
	testing.expect(t, !os.exists(unused_artifact), "unreferenced asset ships nothing")
}

// Sub-asset files (<key>_s<id>.bin) ship only when a reference names their
// id, the main artifact only when a reference names the asset itself or an
// id with no file of its own, and an asset used whole ships everything.
// Synthetic catalog and artifacts, no import: the rule is the export's alone.
@(test)
test_asset_catalog_export_ships_used_sub_asset_files :: proc(t: ^testing.T) {
	src_dir :: "moonhug/tests/fixtures/_catalog_subs_tmp"
	lib :: src_dir + "/library"
	data_dir :: src_dir + "_data"
	defer {
		_remove_tree(src_dir)
		_remove_tree(data_dir)
	}

	MODEL :: "11111111-2222-4333-8444-555555555555"
	TEXTURE :: "22222222-2222-4333-8444-555555555555"
	RES_MODEL :: "33333333-2222-4333-8444-555555555555"
	MODEL_KEY :: "ab0123456789abcdef0123456789abcd"
	TEXTURE_KEY :: "cd0123456789abcdef0123456789abcd"
	RES_KEY :: "ef0123456789abcdef0123456789abcd"

	// A model with a part (1), three clips (5, 6, 7), a skeleton (900) and
	// one shared fan-out file. A texture whose slices have no files.
	files := [?]string{
		"ab/" + MODEL_KEY + ".bin", "ab/" + MODEL_KEY + "_s1.bin", "ab/" + MODEL_KEY + "_s5.bin",
		"ab/" + MODEL_KEY + "_s6.bin", "ab/" + MODEL_KEY + "_s7.bin", "ab/" + MODEL_KEY + "_s900.bin",
		"ab/" + MODEL_KEY + "_shared.bin",
		"cd/" + TEXTURE_KEY + ".bin",
		"ef/" + RES_KEY + ".bin", "ef/" + RES_KEY + "_s1.bin", "ef/" + RES_KEY + "_s2.bin",
	}
	for f in files {
		path := strings.concatenate({lib, "/artifacts/", f}, context.temp_allocator)
		catalog.ensure_parent_dirs(path)
		testing.expect(t, os.write_entire_file(path, transmute([]byte)string("bin")) == nil)
	}
	sources := [?]string{src_dir + "/model.glb", src_dir + "/tex.png", src_dir + "/resources/res.glb"}
	for f in sources {
		catalog.ensure_parent_dirs(f)
		testing.expect(t, os.write_entire_file(f, transmute([]byte)string("src")) == nil)
	}

	cf := catalog.File{version = catalog.VERSION}
	cf.assets = make(map[string]catalog.Entry, context.temp_allocator)
	cf.assets[MODEL] = {path = sources[0], artifact = MODEL_KEY}
	cf.assets[TEXTURE] = {path = sources[1], artifact = TEXTURE_KEY}
	cf.assets[RES_MODEL] = {path = sources[2], artifact = RES_KEY}

	// Each scene is a boot scene of its own export.
	scene :: proc(cf: ^catalog.File, guid, path, text: string) {
		catalog.ensure_parent_dirs(path)
		_ = os.write_entire_file(path, transmute([]byte)text)
		cf.assets[guid] = {path = path}
	}
	shipped :: proc(data_dir, dir, name: string) -> bool {
		return os.exists(strings.concatenate({data_dir, "/artifacts/", dir, "/", name}, context.temp_allocator))
	}

	// Sub-assets only: a clip pretty-printed with the guid first, the part
	// compact, the skeleton with its local id first, a slice of the texture.
	subs := src_dir + "/subs.scene"
	scene(&cf, "44444444-2222-4333-8444-555555555555", subs, `{"clip": {
  "guid": "` + MODEL + `",
  "local_id": 6
}, "mesh": {"guid":"` + MODEL + `","local_id":1}, "skeleton": {"local_id": 900, "guid": "` + MODEL + `"},
"sprite": {"guid": "` + TEXTURE + `", "local_id": 42}}`)
	testing.expect(t, catalog.export(&cf, lib, data_dir, boot_scene = subs), "export the sub-asset scene")
	testing.expect(t, shipped(data_dir, "ab", MODEL_KEY + "_s1.bin"), "the referenced part ships")
	testing.expect(t, shipped(data_dir, "ab", MODEL_KEY + "_s6.bin"), "the referenced clip ships")
	testing.expect(t, shipped(data_dir, "ab", MODEL_KEY + "_s900.bin"), "the referenced skeleton ships, local id written first")
	testing.expect(t, !shipped(data_dir, "ab", MODEL_KEY + "_s5.bin"), "an unreferenced clip does not ship")
	testing.expect(t, !shipped(data_dir, "ab", MODEL_KEY + "_s7.bin"), "an unreferenced clip does not ship")
	testing.expect(t, !shipped(data_dir, "ab", MODEL_KEY + ".bin"), "the whole model does not ship when only its sub-assets are used")
	testing.expect(t, shipped(data_dir, "ab", MODEL_KEY + "_shared.bin"), "a fan-out without the sub-asset marker always ships")
	testing.expect(t, shipped(data_dir, "cd", TEXTURE_KEY + ".bin"), "a slice has no file of its own, so its texture ships")
	testing.expect(t, shipped(data_dir, "ef", RES_KEY + "_s1.bin") && shipped(data_dir, "ef", RES_KEY + "_s2.bin") && shipped(data_dir, "ef", RES_KEY + ".bin"), "an asset under resources ships whole")

	// The asset itself: a PPtr with id 0, and a guid that is no PPtr's even
	// with a "local_id" key after it.
	itself := src_dir + "/itself.scene"
	scene(&cf, "55555555-2222-4333-8444-555555555555", itself, `{"mesh": {"guid": "` + MODEL + `", "local_id": 0}, "model": "` + MODEL + `", "local_id": 5}`)
	testing.expect(t, catalog.export(&cf, lib, data_dir, boot_scene = itself), "export the whole-model scene")
	testing.expect(t, shipped(data_dir, "ab", MODEL_KEY + ".bin"), "a reference with no local id ships the main artifact")
	for name in ([]string{MODEL_KEY + "_s1.bin", MODEL_KEY + "_s5.bin", MODEL_KEY + "_s6.bin", MODEL_KEY + "_s7.bin", MODEL_KEY + "_s900.bin"}) {
		testing.expect(t, !shipped(data_dir, "ab", name), "the asset itself ships no sub-asset file")
	}

	// A component payload held as a JSON string escapes its quotes: the
	// PPtr inside still names a sub-asset, local id after or before the guid.
	escaped := src_dir + "/escaped.scene"
	scene(&cf, "66666666-2222-4333-8444-555555555555", escaped, `{"added_components": [{"json": "{\"clip\":{\"guid\":\"` + MODEL + `\",\"local_id\":5},\"skeleton\":{\"local_id\": 900, \"guid\": \"` + MODEL + `\"}}"}]}`)
	testing.expect(t, catalog.export(&cf, lib, data_dir, boot_scene = escaped), "export the escaped-payload scene")
	testing.expect(t, shipped(data_dir, "ab", MODEL_KEY + "_s5.bin"), "a clip named inside an escaped payload ships")
	testing.expect(t, shipped(data_dir, "ab", MODEL_KEY + "_s900.bin"), "a skeleton named inside an escaped payload ships, local id first")
	testing.expect(t, !shipped(data_dir, "ab", MODEL_KEY + ".bin"), "an escaped PPtr does not count as the asset itself")
	testing.expect(t, !shipped(data_dir, "ab", MODEL_KEY + "_s6.bin"), "an unreferenced clip does not ship")
}

// An asset with sub-asset files has one for every sub-asset it lists, so a
// referenced id with no file (a file an importer forgot) fails the export, naming the asset, the id and the
// file. Shipping the main artifact instead would leave the game without the
// data. An asset with no sub-asset file at all keeps its sub-assets in the
// main artifact (a texture's slices) and ships it.
@(test)
test_asset_catalog_export_fails_on_a_missing_sub_asset_file :: proc(t: ^testing.T) {
	src_dir :: "moonhug/tests/fixtures/_catalog_subs_missing_tmp"
	lib :: src_dir + "/library"
	data_dir :: src_dir + "_data"
	defer {
		_remove_tree(src_dir)
		_remove_tree(data_dir)
	}

	MODEL :: "11111111-2222-4333-8444-555555555555"
	MODEL_KEY :: "ab0123456789abcdef0123456789abcd"
	for f in ([]string{"ab/" + MODEL_KEY + ".bin", "ab/" + MODEL_KEY + "_s1.bin"}) {
		path := strings.concatenate({lib, "/artifacts/", f}, context.temp_allocator)
		catalog.ensure_parent_dirs(path)
		testing.expect(t, os.write_entire_file(path, transmute([]byte)string("bin")) == nil)
	}
	model_src := src_dir + "/model.glb"
	catalog.ensure_parent_dirs(model_src)
	testing.expect(t, os.write_entire_file(model_src, transmute([]byte)string("src")) == nil)

	cf := catalog.File{version = catalog.VERSION}
	cf.assets = make(map[string]catalog.Entry, context.temp_allocator)
	cf.assets[MODEL] = {path = model_src, artifact = MODEL_KEY}
	boot := src_dir + "/boot.scene"
	testing.expect(t, os.write_entire_file(boot, transmute([]byte)string(`{"mesh": {"guid": "` + MODEL + `", "local_id": 1}, "skeleton": {"guid": "` + MODEL + `", "local_id": 77}}`)) == nil)
	cf.assets["44444444-2222-4333-8444-555555555555"] = {path = boot}

	testing.expect(t, !catalog.export(&cf, lib, data_dir, boot_scene = boot), "a referenced sub-asset without its file fails the export")

	// The same model with only the part referenced exports, the part alone.
	testing.expect(t, os.write_entire_file(boot, transmute([]byte)string(`{"mesh": {"guid": "` + MODEL + `", "local_id": 1}}`)) == nil)
	testing.expect(t, catalog.export(&cf, lib, data_dir, boot_scene = boot), "every referenced sub-asset has its file")
	testing.expect(t, os.exists(data_dir + "/artifacts/ab/" + MODEL_KEY + "_s1.bin"), "the part ships")
	testing.expect(t, !os.exists(data_dir + "/artifacts/ab/" + MODEL_KEY + ".bin"), "the main artifact does not")
}

// A sub-asset's file can name other assets: a model's material names the
// model's own image with the empty guid and an image beside the model by its
// guid. Both ship with the material, and nothing the material does not name.
// A model under resources ships whole, and what its files name ships too.
@(test)
test_asset_catalog_export_follows_references_inside_sub_asset_files :: proc(t: ^testing.T) {
	src_dir :: "moonhug/tests/fixtures/_catalog_sub_refs_tmp"
	lib :: src_dir + "/library"
	data_dir :: src_dir + "_data"
	defer {
		_remove_tree(src_dir)
		_remove_tree(data_dir)
	}

	MODEL :: "11111111-2222-4333-8444-555555555555"
	BESIDE :: "22222222-2222-4333-8444-555555555555"
	RES_MODEL :: "33333333-2222-4333-8444-555555555555"
	RES_IMAGE :: "77777777-2222-4333-8444-555555555555"
	MODEL_KEY :: "ab0123456789abcdef0123456789abcd"
	BESIDE_KEY :: "cd0123456789abcdef0123456789abcd"
	RES_KEY :: "ef0123456789abcdef0123456789abcd"
	RES_IMAGE_KEY :: "990123456789abcdef0123456789abcd"

	// The model: a part (1), a material (2) on its own image (3) and on the
	// image beside it, a second material (4) on its second image (5).
	material := `{"texture": {"guid": "00000000-0000-0000-0000-000000000000", "local_id": 3}, "normal_map": {"guid": "` + BESIDE + `", "local_id": 0}}`
	other := `{"texture": {"local_id": 5, "guid": "00000000-0000-0000-0000-000000000000"}}`
	res_material := `{"texture": {"guid": "` + RES_IMAGE + `", "local_id": 0}}`
	files := [?][2]string{
		{"ab/" + MODEL_KEY + ".bin", "bin"}, {"ab/" + MODEL_KEY + "_s1.bin", "bin"}, {"ab/" + MODEL_KEY + "_s2.bin", material},
		{"ab/" + MODEL_KEY + "_s3.bin", "png"}, {"ab/" + MODEL_KEY + "_s4.bin", other}, {"ab/" + MODEL_KEY + "_s5.bin", "png"},
		{"cd/" + BESIDE_KEY + ".bin", "png"},
		{"ef/" + RES_KEY + ".bin", "bin"}, {"ef/" + RES_KEY + "_s1.bin", res_material},
		{"99/" + RES_IMAGE_KEY + ".bin", "png"},
	}
	for f in files {
		path := strings.concatenate({lib, "/artifacts/", f[0]}, context.temp_allocator)
		catalog.ensure_parent_dirs(path)
		testing.expect(t, os.write_entire_file(path, transmute([]byte)f[1]) == nil)
	}
	sources := [?]string{src_dir + "/model.glb", src_dir + "/beside.png", src_dir + "/resources/res.glb", src_dir + "/res_image.png"}
	for f in sources {
		catalog.ensure_parent_dirs(f)
		testing.expect(t, os.write_entire_file(f, transmute([]byte)string("src")) == nil)
	}
	cf := catalog.File{version = catalog.VERSION}
	cf.assets = make(map[string]catalog.Entry, context.temp_allocator)
	cf.assets[MODEL] = {path = sources[0], artifact = MODEL_KEY}
	cf.assets[BESIDE] = {path = sources[1], artifact = BESIDE_KEY}
	cf.assets[RES_MODEL] = {path = sources[2], artifact = RES_KEY}
	cf.assets[RES_IMAGE] = {path = sources[3], artifact = RES_IMAGE_KEY}
	boot := src_dir + "/boot.scene"
	testing.expect(t, os.write_entire_file(boot, transmute([]byte)string(`{"mesh": {"guid": "` + MODEL + `", "local_id": 1}, "materials": [{"guid": "` + MODEL + `", "local_id": 2}]}`)) == nil)
	cf.assets["44444444-2222-4333-8444-555555555555"] = {path = boot}

	shipped :: proc(dir, name: string) -> bool {
		return os.exists(strings.concatenate({data_dir, "/artifacts/", dir, "/", name}, context.temp_allocator))
	}
	testing.expect(t, catalog.export(&cf, lib, data_dir, boot_scene = boot), "export")
	testing.expect(t, shipped("ab", MODEL_KEY + "_s2.bin"), "the material the scene names ships")
	testing.expect(t, shipped("ab", MODEL_KEY + "_s3.bin"), "the model's own image the material names ships")
	testing.expect(t, shipped("cd", BESIDE_KEY + ".bin"), "the image beside the model the material names ships")
	testing.expect(t, !shipped("ab", MODEL_KEY + "_s4.bin") && !shipped("ab", MODEL_KEY + "_s5.bin"), "the other material and its image do not ship")
	testing.expect(t, shipped("ef", RES_KEY + "_s1.bin") && shipped("99", RES_IMAGE_KEY + ".bin"), "a model under resources ships whole, with the image its material names")
}


@(test)
test_asset_catalog_export_rejects_unknown_boot_scene :: proc(t: ^testing.T) {
	src_dir :: "moonhug/tests/fixtures/_catalog_boot_tmp"
	png :: src_dir + "/probe.png"
	data_dir :: src_dir + "_data"
	os.make_directory(src_dir)
	data, rerr := os.read_entire_file("moonhug/tests/fixtures/textures/circle-256.png", context.temp_allocator)
	testing.expect(t, rerr == nil)
	if rerr != nil do return
	testing.expect(t, os.write_entire_file(png, data) == nil)
	defer {
		os.remove(png)
		os.remove(png + ".meta")
		os.remove(src_dir)
		_remove_tree(data_dir)
		_remove_tree(engine.library_dir())
	}

	asset_pipeline.asset_pipeline_init()
	engine.asset_db_init(src_dir)
	_ = asset_pipeline.asset_pipeline_import_asset(png)
	testing.expect(t, catalog.build_to_file("", {src_dir}, engine.library_dir(), engine.asset_catalog_path()))
	engine.asset_db_shutdown()

	testing.expect(t, !catalog.export_from(engine.asset_catalog_path(), data_dir, boot_scene = "assets/not_in_catalog.scene"),
		"a boot scene missing from the catalog should fail the export")
}

// A build's overrides of project settings: the exported catalog carries
// them, the asset an override names ships though nothing in the boot asset
// names it, and a game that opens the export reads each override over the
// setting's file.
@(test)
test_asset_catalog_export_carries_settings_overrides :: proc(t: ^testing.T) {
	src_dir :: "moonhug/tests/fixtures/_catalog_overrides_tmp"
	boot :: src_dir + "/boot.png"
	other :: src_dir + "/other.png"
	data_dir :: src_dir + "_data"
	os.make_directory(src_dir)
	data, rerr := os.read_entire_file("moonhug/tests/fixtures/textures/circle-256.png", context.temp_allocator)
	testing.expect(t, rerr == nil)
	if rerr != nil do return
	testing.expect(t, os.write_entire_file(boot, data) == nil)
	testing.expect(t, os.write_entire_file(other, data) == nil)
	defer {
		os.remove(boot)
		os.remove(boot + ".meta")
		os.remove(other)
		os.remove(other + ".meta")
		os.remove(src_dir)
		_remove_tree(data_dir)
		_remove_tree(engine.library_dir())
		engine.project_settings_overlays_clear()
	}

	asset_pipeline.asset_pipeline_init()
	engine.asset_db_init(src_dir)
	_ = asset_pipeline.asset_pipeline_import_asset(boot)
	_ = asset_pipeline.asset_pipeline_import_asset(other)
	other_guid, gok := engine.asset_db_get_guid(other)
	testing.expect(t, gok)
	testing.expect(t, catalog.build_to_file("", {src_dir}, engine.library_dir(), engine.asset_catalog_path()))
	engine.asset_db_shutdown()
	named := uuid.to_string(other_guid, context.temp_allocator)

	overrides := make(map[string]string, context.temp_allocator)
	overrides["test_overlay_probe"] = strings.concatenate({`{"pipeline": "`, named, `"}`}, context.temp_allocator)
	testing.expect(t, catalog.export_from(engine.asset_catalog_path(), data_dir, boot_scene = boot, project_settings = overrides))
	bytes, cerr := os.read_entire_file(data_dir + "/catalog.json", context.temp_allocator)
	testing.expect(t, cerr == nil)
	cf, pok := catalog.parse(bytes)
	testing.expect(t, pok)
	testing.expect_value(t, cf.project_settings["test_overlay_probe"], overrides["test_overlay_probe"])
	testing.expect(t, named in cf.assets, "the asset the override names ships")

	// The game's side: opening the export registers the override, and the
	// setting's owner reads it with no file of the setting in the project.
	Probe :: struct {
		pipeline: engine.Asset_GUID,
		rate:     f32,
	}
	testing.expect(t, engine.asset_db_init_from_catalog(data_dir + "/catalog.json"), "the game opens the export")
	probe := Probe{rate = 30}
	testing.expect(t, engine.project_settings_load("Test Overlay Probe", &probe), "the override reads with no file")
	testing.expect_value(t, uuid.Identifier(probe.pipeline), other_guid)
	testing.expect_value(t, probe.rate, f32(30))
	engine.asset_db_shutdown()

	testing.expect(t, catalog.export_from(engine.asset_catalog_path(), data_dir, boot_scene = boot))
	bytes, cerr = os.read_entire_file(data_dir + "/catalog.json", context.temp_allocator)
	testing.expect(t, cerr == nil)
	cf, pok = catalog.parse(bytes)
	testing.expect(t, pok)
	testing.expect(t, named not_in cf.assets, "without the override the unused asset stays out")
	testing.expect_value(t, len(cf.project_settings), 0)

	// A catalog without overrides drops the ones an earlier catalog registered.
	testing.expect(t, engine.asset_db_init_from_catalog(data_dir + "/catalog.json"))
	fresh := Probe{rate = 30}
	testing.expect(t, !engine.project_settings_load("Test Overlay Probe", &fresh), "no override and no file")
	testing.expect_value(t, fresh.pipeline, engine.Asset_GUID{})
	engine.asset_db_shutdown()
}

// A build's other scenes ship as roots: an extra root that is a catalog
// entry, by guid, ships itself whole.
@(test)
test_asset_catalog_export_extra_root_entry_ships :: proc(t: ^testing.T) {
	src_dir :: "moonhug/tests/fixtures/_catalog_extra_entry_tmp"
	boot :: src_dir + "/boot.png"
	other :: src_dir + "/other.png"
	data_dir :: src_dir + "_data"
	os.make_directory(src_dir)
	data, rerr := os.read_entire_file("moonhug/tests/fixtures/textures/circle-256.png", context.temp_allocator)
	testing.expect(t, rerr == nil)
	if rerr != nil do return
	testing.expect(t, os.write_entire_file(boot, data) == nil)
	testing.expect(t, os.write_entire_file(other, data) == nil)
	defer {
		os.remove(boot)
		os.remove(boot + ".meta")
		os.remove(other)
		os.remove(other + ".meta")
		os.remove(src_dir)
		_remove_tree(data_dir)
		_remove_tree(engine.library_dir())
	}

	asset_pipeline.asset_pipeline_init()
	engine.asset_db_init(src_dir)
	_ = asset_pipeline.asset_pipeline_import_asset(boot)
	_ = asset_pipeline.asset_pipeline_import_asset(other)
	other_guid, gok := engine.asset_db_get_guid(other)
	testing.expect(t, gok)
	testing.expect(t, catalog.build_to_file("", {src_dir}, engine.library_dir(), engine.asset_catalog_path()))
	engine.asset_db_shutdown()
	named := uuid.to_string(other_guid, context.temp_allocator)

	testing.expect(t, catalog.export_from(engine.asset_catalog_path(), data_dir, boot_scene = boot, extra_roots = {named}))
	bytes, cerr := os.read_entire_file(data_dir + "/catalog.json", context.temp_allocator)
	testing.expect(t, cerr == nil)
	cf, pok := catalog.parse(bytes)
	testing.expect(t, pok)
	testing.expect(t, named in cf.assets, "the extra root ships")
	testing.expect_value(t, cf.boot_scene == named, false)
}

@(test)
test_asset_catalog_version_mismatch_rejected :: proc(t: ^testing.T) {
	src_dir :: "moonhug/tests/fixtures/_catalog_ver_tmp"
	cat :: src_dir + "/catalog.json"
	os.make_directory(src_dir)
	defer {
		os.remove(cat)
		os.remove(src_dir)
	}

	stale := catalog.File{version = catalog.VERSION + 1}
	data, merr := json.marshal(stale, {spec = .JSON}, context.temp_allocator)
	testing.expect(t, merr == nil)
	testing.expect(t, os.write_entire_file(cat, data) == nil)

	testing.expect(t, !engine.asset_db_init_from_catalog(cat), "future catalog version should be rejected")
}

// A catalog built from the files after an Apply names the new artifact and
// settings: nothing is cached between an import and a build.
@(test)
test_asset_catalog_built_from_files_follows_an_apply :: proc(t: ^testing.T) {
	src_dir :: "moonhug/tests/fixtures/_catalog_apply_tmp"
	png :: src_dir + "/probe.png"
	os.make_directory(src_dir)
	data, rerr := os.read_entire_file("moonhug/tests/fixtures/textures/circle-256.png", context.temp_allocator)
	testing.expect(t, rerr == nil)
	if rerr != nil do return
	testing.expect(t, os.write_entire_file(png, data) == nil)
	defer {
		os.remove(png)
		os.remove(png + ".meta")
		os.remove(src_dir)
		_remove_tree(engine.library_dir())
	}
	asset_pipeline.asset_pipeline_init()
	engine.asset_db_init(src_dir)
	defer engine.asset_db_shutdown()
	_ = asset_pipeline.asset_pipeline_import_asset(png)
	raw_guid, gok := engine.asset_db_get_guid(png)
	testing.expect(t, gok)
	if !gok do return
	guid := engine.Asset_GUID(raw_guid)
	guid_str := uuid.to_string(raw_guid, context.temp_allocator)

	built_entry :: proc(guid_str: string) -> catalog.Entry {
		cf, ok := catalog.build("", {src_dir}, engine.library_dir())
		if !ok do return {}
		return cf.assets[guid_str]
	}
	old_key, _ := engine.asset_pipeline_artifact_key(guid)
	testing.expect(t, built_entry(guid_str).artifact == old_key, "the catalog names the imported artifact")

	// An Apply: new settings, then the reimport.
	settings, sok := engine.asset_pipeline_get_settings(png, context.temp_allocator)
	testing.expect(t, sok)
	if !sok do return
	ts := cast(^engine.TextureSettings)settings.data
	ts.filter = .Nearest if ts.filter == .Linear else .Linear
	testing.expect(t, asset_pipeline.asset_pipeline_save_settings(png, settings))
	testing.expect(t, asset_pipeline.asset_pipeline_import_asset(png), "the new settings reimport")
	new_key, _ := engine.asset_pipeline_artifact_key(guid)
	testing.expect(t, new_key != old_key, "the reimport has a new artifact")
	entry := built_entry(guid_str)
	testing.expect(t, entry.artifact == new_key, "the next build names the new artifact")
	testing.expect(t, strings.contains(entry.settings, "__type_guid"), "and carries the settings the game parses")
}
