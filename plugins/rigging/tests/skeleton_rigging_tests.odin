package rigging_tests

// TwoBoneIK and SpringBones on the bones of a Skeleton, and the humanoid
// roles that find a limb from bone names (plugins/rigging/humanoid.odin).

import "core:math/linalg"
import "core:strings"
import "core:testing"
import "moonhug:packages/engine"
import common "moonhug:tests/common"
import rigging ".."

@(private = "file")
_near :: proc(a, b: [3]f32, eps: f32 = 0.002) -> bool {
	return linalg.length(a - b) < eps
}

@(private = "file")
_bone :: proc(name: string, parent: i32, pos: [3]f32 = {}) -> engine.Skeleton_Bone {
	return {name = name, parent = parent, position = pos, rotation = engine.QUAT_IDENTITY, scale = {1, 1, 1}}
}

@(private = "file")
_role_name :: proc(bones: []engine.Skeleton_Bone, roles: rigging.Humanoid_Roles, role: rigging.Humanoid_Role) -> string {
	return roles[role] >= 0 ? bones[roles[role]].name : "<none>"
}

// Bone names of three tools give the same roles. The failure it guards: a
// fallback name met first in the list won over the right bone, so the head
// was the neck.
@(test)
test_humanoid_roles_from_bone_names :: proc(t: ^testing.T) {
	check :: proc(t: ^testing.T, names: []string, want: [][2]string) {
		bones := make([]engine.Skeleton_Bone, len(names), context.temp_allocator)
		for n, i in names do bones[i] = _bone(n, i32(i) - 1)
		roles := rigging.humanoid_roles(bones)
		for pair in want {
			for role in rigging.Humanoid_Role {
				if pair[0] != _enum_name(role) do continue
				testing.expectf(t, _role_name(bones, roles, role) == pair[1], "%v in %v: got %q, want %q", role, names[1], _role_name(bones, roles, role), pair[1])
			}
		}
	}
	// The names of essentials' UAL characters.
	check(t, {"root", "pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head", "clavicle_l", "upperarm_l", "lowerarm_l", "hand_l", "index_01_l", "thigh_r", "calf_r", "foot_r", "ball_r", "ball_leaf_r"},
		{{"Hips", "pelvis"}, {"Spine", "spine_01"}, {"Chest", "spine_03"}, {"Neck", "neck_01"}, {"Head", "Head"}, {"Left_Shoulder", "clavicle_l"}, {"Left_Upper_Arm", "upperarm_l"}, {"Left_Lower_Arm", "lowerarm_l"}, {"Left_Hand", "hand_l"}, {"Right_Upper_Leg", "thigh_r"}, {"Right_Lower_Leg", "calf_r"}, {"Right_Foot", "foot_r"}, {"Right_Toes", "ball_r"}, {"Right_Hand", "<none>"}})
	check(t, {"mixamorig:Hips", "mixamorig:Spine", "mixamorig:Spine1", "mixamorig:Spine2", "mixamorig:Neck", "mixamorig:Head", "mixamorig:LeftShoulder", "mixamorig:LeftArm", "mixamorig:LeftForeArm", "mixamorig:LeftHand", "mixamorig:RightUpLeg", "mixamorig:RightLeg", "mixamorig:RightFoot", "mixamorig:RightToeBase"},
		{{"Hips", "mixamorig:Hips"}, {"Spine", "mixamorig:Spine"}, {"Chest", "mixamorig:Spine2"}, {"Head", "mixamorig:Head"}, {"Left_Shoulder", "mixamorig:LeftShoulder"}, {"Left_Upper_Arm", "mixamorig:LeftArm"}, {"Left_Lower_Arm", "mixamorig:LeftForeArm"}, {"Left_Hand", "mixamorig:LeftHand"}, {"Right_Upper_Leg", "mixamorig:RightUpLeg"}, {"Right_Lower_Leg", "mixamorig:RightLeg"}, {"Right_Foot", "mixamorig:RightFoot"}, {"Right_Toes", "mixamorig:RightToeBase"}})
	check(t, {"Root", "J_Bip_C_Hips", "J_Bip_C_Spine", "J_Bip_C_Chest", "J_Bip_C_Neck", "J_Bip_C_Head", "J_Bip_L_Shoulder", "J_Bip_L_UpperArm", "J_Bip_L_LowerArm", "J_Bip_L_Hand", "J_Bip_R_UpperLeg", "J_Bip_R_LowerLeg", "J_Bip_R_Foot", "J_Bip_R_ToeBase"},
		{{"Hips", "J_Bip_C_Hips"}, {"Chest", "J_Bip_C_Chest"}, {"Head", "J_Bip_C_Head"}, {"Left_Upper_Arm", "J_Bip_L_UpperArm"}, {"Left_Lower_Arm", "J_Bip_L_LowerArm"}, {"Left_Hand", "J_Bip_L_Hand"}, {"Right_Upper_Leg", "J_Bip_R_UpperLeg"}, {"Right_Lower_Leg", "J_Bip_R_LowerLeg"}, {"Right_Foot", "J_Bip_R_Foot"}, {"Right_Toes", "J_Bip_R_ToeBase"}})
}

@(private = "file")
_enum_name :: proc(role: rigging.Humanoid_Role) -> string {
	names := [rigging.Humanoid_Role]string {
		.Hips = "Hips", .Spine = "Spine", .Chest = "Chest", .Neck = "Neck", .Head = "Head",
		.Left_Shoulder = "Left_Shoulder", .Left_Upper_Arm = "Left_Upper_Arm", .Left_Lower_Arm = "Left_Lower_Arm", .Left_Hand = "Left_Hand",
		.Right_Shoulder = "Right_Shoulder", .Right_Upper_Arm = "Right_Upper_Arm", .Right_Lower_Arm = "Right_Lower_Arm", .Right_Hand = "Right_Hand",
		.Left_Upper_Leg = "Left_Upper_Leg", .Left_Lower_Leg = "Left_Lower_Leg", .Left_Foot = "Left_Foot", .Left_Toes = "Left_Toes",
		.Right_Upper_Leg = "Right_Upper_Leg", .Right_Lower_Leg = "Right_Lower_Leg", .Right_Foot = "Right_Foot", .Right_Toes = "Right_Toes",
	}
	return names[role]
}

// A body with a right arm and a tail, as a Skeleton on a turned and moved
// object, so the object's and the parents' rotations count.
@(private = "file")
_body :: proc() -> (owner: engine.Transform_Handle, s: ^engine.Skeleton) {
	owner = engine.transform_new("Armature")
	ot := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(owner))
	ot.position = {3, 1, -2}
	ot.rotation = engine.quat_from_euler_xyz(10, 50, -20)
	_, raw := engine.transform_add_comp(owner, .Skeleton)
	s = cast(^engine.Skeleton)raw
	engine.skeleton_set_bones(s, {
		_bone("pelvis", -1, {0, 1, 0}),
		_bone("upperarm_r", 0, {0.2, 0.4, 0}),
		_bone("lowerarm_r", 1, {0, -0.3, 0.05}),
		_bone("hand_r", 2, {0, -0.28, -0.05}),
		_bone("tail_01", 0, {0, 0, -0.1}),
		_bone("tail_02", 4, {0, 0, -0.5}),
		_bone("tail_03", 5, {0, 0, -0.5}),
		_bone("tail_end", 6, {0, 0, -0.5}),
	})
	return
}

@(private = "file")
_at :: proc(s: ^engine.Skeleton, name: string) -> [3]f32 {
	index, _ := engine.skeleton_find(s, name)
	return engine.skeleton_bone_world(s, index).position
}

@(test)
test_two_bone_ik_bends_a_limb_of_bones :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	owner, s := _body()
	target := engine.transform_new("Target")
	shoulder := _at(s, "upperarm_r")
	upper_len := linalg.length(_at(s, "lowerarm_r") - shoulder)
	fore_len := linalg.length(_at(s, "hand_r") - _at(s, "lowerarm_r"))
	// Within reach of the shoulder, off the arm's plane.
	goal := shoulder + [3]f32{0.25, 0.2, 0.15}
	engine.transform_set_world_position(target, goal)

	// On a child of the skeleton's object: the skeleton is the nearest above.
	holder := engine.transform_new("Rig", owner)
	_, raw := engine.transform_add_comp(holder, .TwoBoneIK)
	ik := cast(^rigging.TwoBoneIK)raw
	rigging.type_reset_TwoBoneIK(ik)
	ik.enabled = true
	ik.limb = .Right_Arm
	ik.target = engine.Ref_Local{handle = engine.Handle(target)}

	found, bones, ok := rigging.two_bone_bones(ik)
	testing.expect(t, ok && found == s && bones == {1, 2, 3}, "the right arm is found by role")

	rigging.two_bone_apply(ik)
	testing.expectf(t, _near(_at(s, "hand_r"), goal), "the hand reaches the target: %v, want %v", _at(s, "hand_r"), goal)
	testing.expect(t, _near(_at(s, "upperarm_r"), shoulder), "the shoulder stays")
	testing.expect(t, abs(linalg.length(_at(s, "lowerarm_r") - shoulder) - upper_len) < 0.001, "the upper arm keeps its length")
	testing.expect(t, abs(linalg.length(_at(s, "hand_r") - _at(s, "lowerarm_r")) - fore_len) < 0.001, "the forearm keeps its length")

	// The limb's end by name gives the same limb: the two bones above it.
	engine.skeleton_pose_rest(s)
	ik.limb = .Custom
	ik.tip_bone = engine.Bone_Name(strings.clone("hand_r"))
	rigging.type_on_validate_TwoBoneIK(ik)
	rigging.two_bone_apply(ik)
	testing.expectf(t, _near(_at(s, "hand_r"), goal), "the hand named by tip_bone reaches the target: %v", _at(s, "hand_r"))

	// Weight 0 leaves the pose alone.
	engine.skeleton_pose_rest(s)
	rest := _at(s, "hand_r")
	ik.weight = 0
	rigging.two_bone_apply(ik)
	testing.expect(t, _near(_at(s, "hand_r"), rest), "weight 0 leaves the pose")

	// A limb the skeleton does not have solves nothing.
	ik.weight = 1
	ik.limb = .Left_Leg
	rigging.type_on_validate_TwoBoneIK(ik)
	rigging.two_bone_apply(ik)
	testing.expect(t, _near(_at(s, "hand_r"), rest), "a missing limb leaves the pose")
}

@(test)
test_spring_bones_swing_a_chain_of_bones :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	DT :: f32(1.0 / 60)
	owner, s := _body()
	_, raw := engine.transform_add_comp(owner, .SpringBones)
	sp := cast(^rigging.SpringBones)raw
	rigging.type_reset_SpringBones(sp)
	sp.enabled = true
	sp.stiffness = 4
	sp.root_bone = engine.Bone_Name(strings.clone("tail_01"))

	rest_end := _at(s, "tail_end")
	hand := _at(s, "hand_r")
	for _ in 0 ..< 30 do rigging.spring_bones_step(sp, DT)
	testing.expectf(t, _near(_at(s, "tail_end"), rest_end), "a still chain keeps its pose: %v, want %v", _at(s, "tail_end"), rest_end)
	testing.expect_value(t, len(sp.joints), 3)
	testing.expect_value(t, len(rigging.spring_bones_segments(sp)), 3)

	// The body jumps up: the tail's end lags, the bones keep their lengths,
	// and a bone outside the chain moves with the body.
	engine.transform_set_world_position(owner, [3]f32{3, 2, -2})
	rigging.spring_bones_step(sp, DT)
	end := _at(s, "tail_end")
	testing.expectf(t, end.y < rest_end.y + 0.9, "the tail's end lags behind the body: %v", end)
	for pair in ([][2]string{{"tail_01", "tail_02"}, {"tail_02", "tail_03"}, {"tail_03", "tail_end"}}) {
		d := linalg.length(_at(s, pair[1]) - _at(s, pair[0]))
		testing.expectf(t, abs(d - 0.5) < 0.001, "%v keeps its length: %v", pair[0], d)
	}
	testing.expect(t, _near(_at(s, "hand_r"), hand + {0, 1, 0}), "a bone outside the chain is untouched")

	// Then it swings back to the pose.
	for _ in 0 ..< 600 do rigging.spring_bones_step(sp, DT)
	testing.expectf(t, _near(_at(s, "tail_end"), rest_end + {0, 1, 0}, 0.02), "the chain returns to its pose: %v", _at(s, "tail_end"))

	// A pose written from outside is the new one to return to.
	tail, _ := engine.skeleton_find(s, "tail_01")
	engine.skeleton_pose(s)[tail].rotation = engine.quat_from_euler_xyz(0, 90, 0)
	engine.skeleton_pose_changed(s)
	want := _at(s, "tail_end")
	for _ in 0 ..< 600 do rigging.spring_bones_step(sp, DT)
	testing.expectf(t, _near(_at(s, "tail_end"), want, 0.02), "the chain settles on the pose written from outside: %v, want %v", _at(s, "tail_end"), want)
}
