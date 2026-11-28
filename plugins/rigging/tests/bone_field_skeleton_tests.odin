package rigging_tests

// Which skeleton a bone name field lists in the Inspector
// (engine/editor/drawers, bone_field_skeleton): the one the component
// names, else the one on its object or the nearest above, the rule the
// components use at run time.

import "core:testing"
import "moonhug:packages/engine"
import "moonhug:packages/engine/editor/drawers"
import common "moonhug:tests/common"
import rigging ".."

@(test)
test_bone_field_lists_the_skeleton_the_component_uses :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	bone :: proc(name: string) -> engine.Skeleton_Bone {
		return {name = name, parent = -1, rotation = engine.QUAT_IDENTITY, scale = {1, 1, 1}}
	}
	// A character with its skeleton, and another skeleton elsewhere.
	character := engine.transform_new("Character")
	_, near_raw := engine.transform_add_comp(character, .Skeleton)
	near := cast(^engine.Skeleton)near_raw
	engine.skeleton_set_bones(near, {bone("hips")})
	other := engine.transform_new("Other")
	other_handle, far_raw := engine.transform_add_comp(other, .Skeleton)
	far := cast(^engine.Skeleton)far_raw
	engine.skeleton_set_bones(far, {bone("tail")})

	// A TwoBoneIK on a child of the character.
	holder := engine.transform_new("Rig", character)
	ik_handle, ik_raw := engine.transform_add_comp(holder, .TwoBoneIK)
	ik := cast(^rigging.TwoBoneIK)ik_raw
	rigging.type_reset_TwoBoneIK(ik)
	testing.expect(t, drawers.bone_field_skeleton(ik_handle.handle) == near, "with no skeleton named: the nearest above")

	ik.skeleton = engine.Ref_Local{handle = other_handle.handle}
	testing.expect(t, drawers.bone_field_skeleton(ik_handle.handle) == far, "the skeleton the component names")
	s, _ := rigging.rig_skeleton(ik.owner, ik.skeleton)
	testing.expect(t, s == far, "and the runtime agrees")

	// A BoneAttachment names none: its object's parent's.
	attached := engine.transform_new("Sword", character)
	att_handle, _ := engine.transform_add_comp(attached, .BoneAttachment)
	testing.expect(t, drawers.bone_field_skeleton(att_handle.handle) == near, "an attachment lists its parent's skeleton")

	// Nothing above: none.
	loose := engine.transform_new("Loose")
	loose_handle, _ := engine.transform_add_comp(loose, .BoneAttachment)
	testing.expect(t, drawers.bone_field_skeleton(loose_handle.handle) == nil, "no skeleton anywhere above")
}
