package animation_tests

// A row whose path ends on a bone's name animates that bone of the Skeleton
// (clip.odin, animation_target_resolve): a bone is named by its name alone,
// after the path of the object that carries the skeleton.

import "core:testing"
import "moonhug:packages/engine"
import anim "moonhug:packages/animation"
import common "moonhug:tests/common"

@(private = "file")
_rig :: proc() -> (root, armature: engine.Transform_Handle, s: ^engine.Skeleton) {
	// The skeleton on the character's root, as a model builds it, and one
	// more on a child, for a path that walks an object first.
	root = engine.transform_new("Character")
	armature = engine.transform_new("Mount", root)
	_, on_root := engine.transform_add_comp(root, .Skeleton)
	engine.skeleton_set_bones(cast(^engine.Skeleton)on_root, {
		{name = "hips", parent = -1, rotation = engine.QUAT_IDENTITY, scale = {1, 1, 1}},
	})
	_, raw := engine.transform_add_comp(armature, .Skeleton)
	s = cast(^engine.Skeleton)raw
	engine.skeleton_set_bones(s, {
		{name = "hips", parent = -1, rotation = engine.QUAT_IDENTITY, scale = {1, 1, 1}},
		{name = "spine", parent = 0, position = {0, 1, 0}, rotation = engine.QUAT_IDENTITY, scale = {1, 1, 1}},
	})
	return
}

@(test)
test_row_path_resolves_into_a_skeleton :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	root, armature, _ := _rig()

	target, ok := anim.animation_target_resolve(root, "¤hips")
	testing.expect(t, ok && target.object == root && target.bone == 0, "a bone of the skeleton on the root, by its name alone")
	target, ok = anim.animation_target_resolve(root, "Mount/¤spine")
	testing.expect(t, ok && target.object == armature && target.bone == 1, "a bone under no top bone is still named by its name alone")
	target, ok = anim.animation_target_resolve(root, "Mount")
	testing.expect(t, ok && target.object == armature && target.bone == -1, "the object itself")
	_, ok = anim.animation_target_resolve(root, "Mount/¤hips/spine")
	testing.expect(t, !ok, "a bone is named by its own name, not by the bones above it")
	_, ok = anim.animation_target_resolve(root, "¤spine")
	testing.expect(t, !ok, "the root's skeleton has no such bone")
	_, ok = anim.animation_target_resolve(root, "Mount/¤tail")
	testing.expect(t, !ok, "no such bone")
	// With no mark the same name is an object: a child that shares a bone's
	// name is that object, and the bone is still the bone.
	_, ok = anim.animation_target_resolve(root, "hips")
	testing.expect(t, !ok, "no mark, no child of that name: nothing")
	namesake := engine.transform_new("hips", root)
	target, ok = anim.animation_target_resolve(root, "hips")
	testing.expect(t, ok && target.object == namesake && target.bone == -1, "a child named like a bone is the child")
	target, ok = anim.animation_target_resolve(root, "¤hips")
	testing.expect(t, ok && target.object == root && target.bone == 0, "the marked row is still the bone")
	// What asks for an object gets the one that carries the skeleton.
	object, found := anim._animation_resolve_target(root, "Mount/¤hips")
	testing.expect(t, found && object == armature, "a bone answers with its skeleton's object")
}

@(test)
test_clip_and_graph_write_a_bone :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	anim.animation_clip_cache_init()
	defer anim.animation_clip_cache_shutdown()

	root, armature, s := _rig()
	at := engine.pool_get(&tc.world.transforms, engine.Handle(armature))
	before := at.position

	// The direct apply.
	clip := _const_clip(.Position, {0, 3, 0, 0}, target = "Mount/¤spine")
	guid := _clip_guid(41)
	anim.animation_clip_cache[engine.PPtr{guid = guid}] = clip
	anim.animation_clip_apply(&anim.animation_clip_cache[engine.PPtr{guid = guid}], root, 0)
	testing.expect_value(t, engine.skeleton_pose(s)[1].position, [3]f32{0, 3, 0})
	testing.expect_value(t, engine.skeleton_model(s)[1].position, [3]f32{0, 3, 0})
	testing.expect_value(t, at.position, before) // the object that carries the skeleton did not move

	// The graph: the row binds to the bone, and a half weight blends toward
	// the bone's pose at bind time.
	engine.skeleton_pose_rest(s)
	g: anim.Playable_Graph
	anim.playable_graph_init(&g)
	defer anim.playable_graph_destroy(&g)
	b: anim.Animation_Binding
	anim.animation_binding_init(&b, root)
	defer anim.animation_binding_destroy(&b)
	mixer := anim.playable_add(&g, anim.Playable_Mixer{})
	anim.playable_connect(&g, mixer, anim.playable_add(&g, anim.Playable_Clip{clip = engine.PPtr{guid = guid}}), 0.5)
	pose := anim.playable_graph_evaluate(&g, mixer, &b)
	anim.animation_pose_apply(&b, pose)
	testing.expect_value(t, engine.skeleton_pose(s)[1].position, [3]f32{0, 2, 0}) // half way from rest (0,1,0) to (0,3,0)
	testing.expect_value(t, at.position, before)

	// The bone list changes: the slot finds its bone again and writes it.
	engine.skeleton_set_bones(s, {
		{name = "extra", parent = -1, rotation = engine.QUAT_IDENTITY, scale = {1, 1, 1}},
		{name = "hips", parent = -1, rotation = engine.QUAT_IDENTITY, scale = {1, 1, 1}},
		{name = "spine", parent = 1, position = {0, 1, 0}, rotation = engine.QUAT_IDENTITY, scale = {1, 1, 1}},
	})
	for _ in 0 ..< 2 {
		pose = anim.playable_graph_evaluate(&g, mixer, &b)
		anim.animation_pose_apply(&b, pose)
	}
	testing.expect_value(t, engine.skeleton_pose(s)[2].position, [3]f32{0, 2, 0})
	testing.expect_value(t, engine.skeleton_pose(s)[0].position, [3]f32{0, 0, 0})
}
