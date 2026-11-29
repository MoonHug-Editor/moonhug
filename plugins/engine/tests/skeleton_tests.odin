package engine_tests

// A Skeleton holds a character's bones as one list (component_Skeleton.odin)
// and a BoneAttachment ties an object to one of them
// (component_BoneAttachment.odin).

import "core:math"
import "core:os"
import "core:testing"
import cgltf "vendor:cgltf"
import asset_pipeline "moonhug:editor/assets"
import "moonhug:packages/engine"
import "moonhug:packages/engine/editor/importers"
import common "moonhug:tests/common"

@(private = "file")
_near3 :: proc(a, b: [3]f32) -> bool {
	return abs(a.x - b.x) < 1e-4 && abs(a.y - b.y) < 1e-4 && abs(a.z - b.z) < 1e-4
}

// A quarter turn about Z, as a stored quaternion (x, y, z, w).
@(private = "file")
_QUARTER_Z := [4]f32{0, 0, math.SQRT_TWO / 2, math.SQRT_TWO / 2}

// An arm: shoulder at the skeleton's object, elbow 2 along x, hand 1 further.
@(private = "file")
_arm :: proc(name: string) -> (engine.Transform_Handle, ^engine.Skeleton) {
	owner := engine.transform_new(name)
	_, raw := engine.transform_add_comp(owner, .Skeleton)
	s := cast(^engine.Skeleton)raw
	engine.skeleton_set_bones(s, {
		{name = "shoulder", parent = -1, rotation = engine.QUAT_IDENTITY, scale = {1, 1, 1}},
		{name = "elbow", parent = 0, position = {2, 0, 0}, rotation = engine.QUAT_IDENTITY, scale = {1, 1, 1}},
		{name = "hand", parent = 1, position = {1, 0, 0}, rotation = engine.QUAT_IDENTITY, scale = {1, 1, 1}},
	})
	return owner, s
}

@(test)
test_skeleton_places_bones_from_the_pose :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	owner, s := _arm("Rig")

	// At rest the bones sit along x.
	model := engine.skeleton_model(s)
	testing.expect(t, _near3(model[1].position, {2, 0, 0}), "the elbow at rest")
	testing.expect(t, _near3(model[2].position, {3, 0, 0}), "the hand at rest")

	// A bone is found by its name.
	hand, found := engine.skeleton_find(s, "hand")
	testing.expect(t, found && hand == 2, "hand is the third bone")
	_, none := engine.skeleton_find(s, "tail")
	testing.expect(t, !none, "no bone of that name")

	// The shoulder turns a quarter about Z: what hangs under it swings to y.
	engine.skeleton_pose(s)[0].rotation = _QUARTER_Z
	engine.skeleton_pose_changed(s)
	model = engine.skeleton_model(s)
	testing.expect(t, _near3(model[1].position, {0, 2, 0}), "the elbow swung")
	testing.expect(t, _near3(model[2].position, {0, 3, 0}), "the hand swung with it")

	// In the world the skeleton's object comes first.
	ot := engine.pool_get(&tc.world.transforms, engine.Handle(owner))
	ot.position = {10, 0, 0}
	ot.scale = {2, 2, 2}
	world := engine.skeleton_bone_world(s, hand)
	testing.expect(t, _near3(world.position, {10, 6, 0}), "the hand in the world")

	// Rest puts every bone back.
	engine.skeleton_pose_rest(s)
	testing.expect(t, _near3(engine.skeleton_model(s)[2].position, {3, 0, 0}), "the hand at rest again")
}

@(test)
test_skeleton_version_changes_with_the_bone_list :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	_, s := _arm("Rig")
	engine.skeleton_pose(s) // brings the version up to date
	before := s.version
	engine.skeleton_set_bones(s, {{name = "only", parent = -1, rotation = engine.QUAT_IDENTITY, scale = {1, 1, 1}}})
	testing.expect(t, s.version != before, "a new bone list is a new version")
	testing.expect_value(t, len(engine.skeleton_pose(s)), 1)
	_, old := engine.skeleton_find(s, "hand")
	testing.expect(t, !old, "the old names are gone")
}

@(test)
test_bone_attachment_follows_and_drives :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	owner, s := _arm("Rig")

	// A sword that follows the hand, half a unit along the hand's x.
	sword := engine.transform_new("Sword", owner)
	_, raw := engine.transform_add_comp(sword, .BoneAttachment)
	follow := cast(^engine.BoneAttachment)raw
	engine.type_reset_BoneAttachment(follow)
	follow.enabled = true
	follow.bone = "hand"
	follow.position = {0.5, 0, 0}

	engine.bone_attachments_update()
	st := engine.pool_get(&tc.world.transforms, engine.Handle(sword))
	testing.expect(t, _near3(st.position, {3.5, 0, 0}), "the sword at the hand, plus its own step")

	// A target that drives the elbow: the bone takes the object's place, and
	// the sword follows in the same update.
	target := engine.transform_new("Elbow Target", owner)
	_, raw2 := engine.transform_add_comp(target, .BoneAttachment)
	drive := cast(^engine.BoneAttachment)raw2
	engine.type_reset_BoneAttachment(drive)
	drive.enabled = true
	drive.bone = "elbow"
	drive.mode = .Drive
	tt := engine.pool_get(&tc.world.transforms, engine.Handle(target))
	tt.position = {0, 5, 0}
	tt.rotation = engine.QUAT_IDENTITY
	tt.scale = {1, 1, 1}

	engine.bone_attachments_update()
	testing.expect(t, _near3(engine.skeleton_model(s)[1].position, {0, 5, 0}), "the elbow where its target is")
	st = engine.pool_get(&tc.world.transforms, engine.Handle(sword))
	testing.expect(t, _near3(st.position, {1.5, 5, 0}), "the sword followed the driven arm")

	// A name the skeleton does not have leaves the object alone.
	follow.bone = "tail"
	engine.type_on_validate_BoneAttachment(follow)
	st.position = {7, 7, 7}
	engine.bone_attachments_update()
	testing.expect(t, _near3(st.position, {7, 7, 7}), "no bone, no move")
	// The literals above are not the components' to free.
	follow.bone = ""
	drive.bone = ""
}

// A pose written after the frame's attachment pass, as the editor's
// Animation window preview writes one in play mode after the tick, places
// the attachments again when the frame draws. Within a frame and with no new
// pose, the pass runs once. The failure it guards: in play mode an object on
// a bone kept following the played pose while the skeleton showed the
// previewed one.
@(test)
test_bone_attachment_follows_a_pose_written_after_the_pass :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	owner, s := _arm("Rig")
	sword := engine.transform_new("Sword", owner)
	_, raw := engine.transform_add_comp(sword, .BoneAttachment)
	follow := cast(^engine.BoneAttachment)raw
	engine.type_reset_BoneAttachment(follow)
	follow.enabled = true
	follow.bone = "hand"
	defer follow.bone = "" // the literal is not the component's to free

	engine.bone_attachments_frame()
	st := engine.pool_get(&tc.world.transforms, engine.Handle(sword))
	testing.expect(t, _near3(st.position, {3, 0, 0}), "the sword at the hand")

	// Moved by hand with no pose written: the frame's pass does not run again.
	st.position = {9, 9, 9}
	engine.bone_attachments_frame()
	testing.expect(t, _near3(st.position, {9, 9, 9}), "one pass a frame while no pose changes")

	// The elbow bent up after the pass: the next call in the frame follows it.
	engine.skeleton_pose(s)[1].position = {0, 2, 0}
	engine.skeleton_pose_changed(s)
	engine.bone_attachments_frame()
	st = engine.pool_get(&tc.world.transforms, engine.Handle(sword))
	testing.expectf(t, _near3(st.position, {1, 2, 0}), "the sword follows the pose written after the pass: %v", st.position)
}

// skinned_arm.gltf: Armature over the joints root and tip (tip 2 up), a
// skinned triangle Body, and a node Prop under tip, half a unit along x.
SKINNED_ARM :: "moonhug/tests/fixtures/meshes/skinned_arm.gltf"

// A model with a skin imports its bones as a sub-asset of their own, under
// an id that a reimport keeps. A model with no skin has none.
@(test)
test_model_import_writes_its_skeleton :: proc(t: ^testing.T) {
	tmp :: "moonhug/tests/fixtures/_skeleton_import_tmp"
	artifact := tmp + "/arm.bin"
	defer _remove_tree(tmp)

	ms := engine.MeshSettings{scale = 1}
	testing.expect(t, importers._import_mesh(SKINNED_ARM, artifact, &ms), "import failed")
	// One part, no clips: the skeleton takes the id after them.
	testing.expect_value(t, ms.skeleton, engine.Local_ID(2))
	if ms.skeleton == 0 do return

	blob, err := os.read_entire_file(engine.artifact_sub_path(artifact, ms.skeleton, context.temp_allocator), context.temp_allocator)
	testing.expect(t, err == nil, "the skeleton has a file")
	if err != nil do return
	d: engine.Skeleton_Data
	defer engine.skeleton_data_destroy(&d)
	testing.expect(t, engine.skeleton_artifact_parse(blob, &d), "the file parses")
	testing.expect_value(t, len(d.bones), 2)
	if len(d.bones) != 2 do return
	testing.expect(t, d.bones[0].name == "root" && d.bones[0].parent == -1, "root hangs under no bone")
	testing.expect(t, d.bones[1].name == "tip" && d.bones[1].parent == 0, "tip hangs under root")
	testing.expect(t, _near3(d.bones[1].position, {0, 2, 0}), "tip rests 2 up")
	testing.expect(t, d.by_name["tip"] == 1, "a bone is found by name")

	// Half a file is not a skeleton.
	half: engine.Skeleton_Data
	testing.expect(t, !engine.skeleton_artifact_parse(blob[:len(blob) - 3], &half), "a cut file does not parse")

	testing.expect(t, importers._import_mesh(SKINNED_ARM, artifact, &ms), "reimport failed")
	testing.expect_value(t, ms.skeleton, engine.Local_ID(2))

	plain := engine.MeshSettings{scale = 1}
	testing.expect(t, importers._import_mesh(CUBE_GLB, tmp + "/cube.bin", &plain), "cube import failed")
	testing.expect_value(t, plain.skeleton, engine.Local_ID(0))
}

// The scene built from a skinned model has the Skeleton on the model's root
// object, naming the model's skeleton and holding no bone list. The node
// above the bones is no object, an object under a joint follows its bone,
// and a reimport gives the Skeleton the new list with a new version.
@(test)
test_scene_from_a_skinned_model_names_its_skeleton :: proc(t: ^testing.T) {
	src_dir :: "moonhug/tests/fixtures/_skeleton_asset_tmp"
	path :: src_dir + "/arm.gltf"
	os.make_directory(src_dir)
	bytes, rerr := os.read_entire_file(SKINNED_ARM, context.temp_allocator)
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
	asset_pipeline.asset_pipeline_init()
	engine.asset_db_init(src_dir)
	defer engine.asset_db_shutdown()
	testing.expect(t, asset_pipeline.asset_pipeline_import_asset(path), "import")
	raw_guid, gok := engine.asset_db_get_guid(path)
	testing.expect(t, gok)
	if !gok do return
	model := engine.Asset_GUID(raw_guid)
	id := engine.mesh_skeleton_id(model)
	testing.expect(t, id != 0, "the model lists a skeleton")

	data, res := cgltf.parse_file({}, path)
	testing.expect(t, res == .success)
	if res != .success do return
	defer cgltf.free(data)
	testing.expect(t, cgltf.load_buffers({}, data, path) == .success)

	root := engine.transform_new("Character")
	engine.scene_gltf_populate(data, root, model)

	_, armature := engine.transform_find_in_children(root, "Armature")
	testing.expect(t, !armature, "the node above the bones, with nothing else under it, is no object")
	_, no_root := engine.transform_find_in_children(root, "root")
	testing.expect(t, !no_root, "a joint is no object")
	_, body := engine.transform_find(root, "Body")
	testing.expect(t, body, "the skinned mesh is an object under the root")
	s := engine.skeleton_of(root)
	testing.expect(t, s != nil, "the Skeleton sits on the model's root object")
	if s == nil do return
	testing.expect(t, s.asset == engine.PPtr{guid = model, local_id = id}, "it names the model's skeleton")

	bones := engine.skeleton_bones(s)
	testing.expect_value(t, len(bones), 2)
	if len(bones) != 2 do return
	tip, tok := engine.skeleton_find(s, "tip")
	testing.expect(t, tok && tip == 1, "tip is found by name")
	testing.expect(t, _near3(engine.skeleton_model(s)[1].position, {0, 2, 0}), "the pose starts at rest")

	// Prop sat under the tip joint: an object under the skeleton's object
	// that follows the bone.
	prop, pok := engine.transform_find(root, "Prop")
	testing.expect(t, pok, "the node under a joint is an object")
	if !pok do return
	engine.bone_attachments_update()
	pt := engine.pool_get(&tc.world.transforms, engine.Handle(prop))
	testing.expect(t, _near3(pt.position, {0.5, 2, 0}), "Prop follows tip")

	// A second Skeleton on the same asset reads the same list.
	other := engine.transform_new("Other")
	_, raw := engine.transform_add_comp(other, .Skeleton)
	s2 := cast(^engine.Skeleton)raw
	s2.asset = s.asset
	testing.expect(t, raw_data(engine.skeleton_bones(s2)) == raw_data(bones), "instances share one bone list")

	// A reimport reads the list again, and whoever kept an index learns it.
	version := s.version
	engine.skeleton_pose(s)[1].position = {0, 9, 0}
	testing.expect(t, asset_pipeline.asset_pipeline_reimport(path), "reimport")
	testing.expect_value(t, len(engine.skeleton_bones(s)), 2)
	testing.expect(t, s.version != version, "the version changes with a reimport")
	testing.expect(t, _near3(engine.skeleton_pose(s)[1].position, {0, 2, 0}), "the pose is made again from rest")
}
