package engine_tests

// A model's materials and the images it holds are sub-assets of the model:
// its import writes them, a material names the model's own images, and the
// objects built from the model draw with its materials.

import "core:os"
import "core:strings"
import "core:testing"
import cgltf "vendor:cgltf"
import asset_pipeline "moonhug:editor/assets"
import "moonhug:packages/engine"
import "moonhug:packages/engine/editor/importers"
import common "moonhug:tests/common"

// textured_quads.gltf: one mesh "Quads" of two primitives, the first on
// material "Painted" (base color on image "checker", normal map on image
// "bumps"), the second on an unnamed red material. "checker" is in a buffer
// view, "bumps" a data URI, "outside" a file the model names by path.
@(private = "file")
TEXTURED_QUADS :: "moonhug/tests/fixtures/meshes/textured_quads.gltf"

@(private = "file")
_is_png :: proc(bytes: []byte) -> bool {
	return len(bytes) > 8 && strings.has_prefix(string(bytes), "\x89PNG")
}

// The import lists each material and each image the file holds inside it,
// writes their files, and keeps their ids across a reimport. An image the
// file names by path is a file of its own, no sub-asset.
@(test)
test_model_import_writes_materials_and_images :: proc(t: ^testing.T) {
	tmp :: "moonhug/tests/fixtures/_model_looks_import_tmp"
	artifact := tmp + "/quads.bin"
	defer _remove_tree(tmp)

	ms := engine.MeshSettings{scale = 1}
	testing.expect(t, importers._import_mesh(TEXTURED_QUADS, artifact, &ms), "import failed")
	testing.expect_value(t, len(ms.materials), 2)
	testing.expect_value(t, len(ms.textures), 2)
	if len(ms.materials) != 2 || len(ms.textures) != 2 do return
	testing.expect(t, ms.materials[0].name == "Painted" && ms.materials[1].name == "material_1", "materials keep the file's names, an unnamed one its index")
	testing.expect(t, ms.textures[0].name == "checker" && ms.textures[1].name == "bumps", "the two images the file holds, in file order")
	testing.expect(t, ms.textures[0].ext == "png" && ms.textures[1].ext == "png", "both are PNG")

	ids := [?]engine.Local_ID{ms.parts[0].id, ms.materials[0].id, ms.materials[1].id, ms.textures[0].id, ms.textures[1].id}
	for a, i in ids do for b in ids[i + 1:] do testing.expectf(t, a != 0 && a != b, "ids are distinct and set: %v", ids)

	for tex in ms.textures {
		bytes, err := os.read_entire_file(engine.artifact_sub_path(artifact, tex.id, context.temp_allocator), context.temp_allocator)
		testing.expectf(t, err == nil && _is_png(bytes), "%s has its image file", tex.name)
	}
	for m in ms.materials {
		testing.expectf(t, os.exists(engine.artifact_sub_path(artifact, m.id, context.temp_allocator)), "%s has its file", m.name)
	}

	testing.expect(t, importers._import_mesh(TEXTURED_QUADS, artifact, &ms), "reimport failed")
	again := [?]engine.Local_ID{ms.parts[0].id, ms.materials[0].id, ms.materials[1].id, ms.textures[0].id, ms.textures[1].id}
	testing.expect(t, again == ids, "a reimport keeps every id")
}

// Each image the model holds has texture settings of its own in the model's
// import settings: a new image starts at the defaults, a reimport keeps what
// was set, and max size scales the image's file down as a texture file's
// import does.
@(test)
test_model_image_settings :: proc(t: ^testing.T) {
	tmp :: "moonhug/tests/fixtures/_model_image_settings_tmp"
	artifact := tmp + "/quads.bin"
	defer _remove_tree(tmp)

	ms := engine.MeshSettings{scale = 1}
	testing.expect(t, importers._import_mesh(TEXTURED_QUADS, artifact, &ms), "import failed")
	if len(ms.textures) != 2 do return
	defaults := engine.default_texture_settings()
	testing.expect(t, ms.textures[0].settings.srgb == defaults.srgb && ms.textures[0].settings.max_size == 0, "a new image starts at the default settings")

	// checker is 2 x 2: a max size of 1 halves it.
	ms.textures[0].settings.max_size = 1
	ms.textures[0].settings.filter = .Nearest
	testing.expect(t, importers._import_mesh(TEXTURED_QUADS, artifact, &ms), "reimport failed")
	testing.expect(t, ms.textures[0].settings.max_size == 1 && ms.textures[0].settings.filter == .Nearest, "a reimport keeps the image's settings")
	scaled, err := os.read_entire_file(engine.artifact_sub_path(artifact, ms.textures[0].id, context.temp_allocator), context.temp_allocator)
	testing.expect(t, err == nil)
	_, source, has_header := engine.texture_artifact_split(scaled)
	testing.expectf(t, has_header && source == {2, 2}, "the image is scaled down, its file noting the 2 x 2 source: %v %v", has_header, source)
	plain, _ := os.read_entire_file(engine.artifact_sub_path(artifact, ms.textures[1].id, context.temp_allocator), context.temp_allocator)
	testing.expect(t, _is_png(plain), "the other image keeps its own bytes")
}

// A material of the model loads by its key, its maps on the model's own
// images. An image of the model reads as its bytes. The objects built from
// the model draw with its materials, in the mesh's submesh order.
@(test)
test_model_materials_load_and_fill_the_renderer :: proc(t: ^testing.T) {
	src_dir :: "moonhug/tests/fixtures/_model_looks_asset_tmp"
	path :: src_dir + "/quads.gltf"
	os.make_directory(src_dir)
	bytes, rerr := os.read_entire_file(TEXTURED_QUADS, context.temp_allocator)
	testing.expect(t, rerr == nil)
	if rerr != nil do return
	testing.expect(t, os.write_entire_file(path, bytes) == nil)
	defer {
		_remove_tree(src_dir)
		_remove_tree(engine.library_dir())
	}

	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	engine.mesh_cache_init()
	defer engine.mesh_cache_shutdown()
	engine.material_cache_init()
	defer engine.material_cache_shutdown()
	asset_pipeline.asset_pipeline_init()
	engine.asset_db_init(src_dir)
	defer engine.asset_db_shutdown()
	testing.expect(t, asset_pipeline.asset_pipeline_import_asset(path), "import")
	raw_guid, gok := engine.asset_db_get_guid(path)
	testing.expect(t, gok)
	if !gok do return
	model := engine.Asset_GUID(raw_guid)

	looks := engine.mesh_looks(model)
	testing.expect(t, len(looks.materials) == 2 && len(looks.textures) == 2, "the model lists two materials and two images")
	if len(looks.materials) != 2 || len(looks.textures) != 2 do return
	painted := engine.PPtr{guid = model, local_id = looks.materials[0].id}
	red := engine.PPtr{guid = model, local_id = looks.materials[1].id}
	checker := engine.PPtr{guid = model, local_id = looks.textures[0].id}
	bumps := engine.PPtr{guid = model, local_id = looks.textures[1].id}

	testing.expect_value(t, engine.asset_type(engine.asset_key(painted)), "mat")
	testing.expect_value(t, engine.asset_type(engine.asset_key(checker)), "png")
	// A preload goes by the same types: the material's proc, the texture's.
	testing.expect_value(t, engine.asset_ref_type(painted), "mat")
	testing.expect_value(t, engine.asset_ref_type(checker), "png")
	testing.expect_value(t, engine.asset_ref_type(engine.PPtr{guid = model, local_id = engine.mesh_parts(model)[0].id}), "gltf")
	image, _, iok := engine.asset_source(engine.asset_key(bumps))
	testing.expect(t, iok && _is_png(image), "an image of the model reads as its bytes")

	mat, mok := engine.material_load(engine.asset_key(painted))
	testing.expect(t, mok, "the model's material loads by its key")
	if mok {
		testing.expectf(t, mat.texture == checker, "the base color is the model's checker: %v", mat.texture)
		testing.expectf(t, mat.lit.normal_map == bumps, "the normal map is the model's bumps: %v", mat.lit.normal_map)
	}
	plain, pok := engine.material_load(engine.asset_key(red))
	testing.expect(t, pok, "the second material loads")
	if pok {
		c := plain.color
		testing.expectf(t, abs(c.r - 1) < 1e-4 && c.g == 0 && c.b == 0 && c.a == 1, "the second material is red: %v", c)
	}

	data, res := cgltf.parse_file({}, path)
	testing.expect(t, res == .success)
	if res != .success do return
	defer cgltf.free(data)
	testing.expect(t, cgltf.load_buffers({}, data, path) == .success)

	root := engine.transform_new("Model")
	engine.scene_gltf_populate(data, root, model)
	quads, found := engine.transform_find(root, "Quads")
	testing.expect(t, found, "the mesh node is an object")
	if !found do return
	_, mr := engine.transform_get_comp(quads, engine.MeshRenderer)
	testing.expect(t, mr != nil, "it has a MeshRenderer")
	if mr == nil do return
	testing.expectf(t, len(mr.materials) == 2 && mr.materials[0] == painted && mr.materials[1] == red, "its slots are the model's materials in submesh order: %v", mr.materials)
}
