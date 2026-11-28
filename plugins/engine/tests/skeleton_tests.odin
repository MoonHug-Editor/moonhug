package engine_tests

// A Skeleton holds a character's bones as one list (component_Skeleton.odin)
// and a BoneAttachment ties an object to one of them
// (component_BoneAttachment.odin).

import "core:math"
import "core:testing"
import "moonhug:packages/engine"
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

	// A bone is found by its name, and by a step from its parent.
	hand, found := engine.skeleton_find(s, "hand")
	testing.expect(t, found && hand == 2, "hand is the third bone")
	step, stepped := engine.skeleton_find_child(s, 0, "elbow")
	testing.expect(t, stepped && step == 1, "elbow is under shoulder")
	_, none := engine.skeleton_find_child(s, -1, "elbow")
	testing.expect(t, !none, "elbow is not under the skeleton's object")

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
