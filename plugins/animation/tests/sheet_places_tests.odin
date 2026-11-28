package animation_tests

// The Animation window's row order and indent by hierarchy
// (editor/sheet_places.odin): an object, then the bones of its skeleton in
// list order, then its children in order, each followed by its own subtree.
// A target with no place follows at level 0.

import "core:testing"
import "moonhug:packages/engine"
import anim "moonhug:packages/animation"
import animation_editor "moonhug:packages/animation/editor"
import common "moonhug:tests/common"

@(private = "file")
_sp_bones :: proc(on: engine.Transform_Handle, bones: []engine.Skeleton_Bone) {
	_, raw := engine.transform_add_comp(on, .Skeleton)
	engine.skeleton_set_bones(cast(^engine.Skeleton)raw, bones)
}

@(private = "file")
_sp_bone :: proc(name: string, parent: i32) -> engine.Skeleton_Bone {
	return {name = name, parent = parent, rotation = engine.QUAT_IDENTITY, scale = {1, 1, 1}}
}

// A clip with one Position channel per target, in the given order.
@(private = "file")
_sp_clip :: proc(targets: []string) -> anim.AnimationClip {
	clip := anim.AnimationClip{length = 1, frame_rate = 10}
	clip.channels = make([dynamic]anim.Animation_Channel, context.temp_allocator)
	for target in targets {
		ch := anim.Animation_Channel{target = target, path = .Position}
		ch.times = make([dynamic]f32, context.temp_allocator)
		ch.values = make([dynamic][4]f32, context.temp_allocator)
		append(&ch.times, 0)
		append(&ch.values.([dynamic][4]f32), [4]f32{})
		append(&clip.channels, ch)
	}
	return clip
}

@(private = "file")
Sp_Want :: struct {
	target: string,
	level:  int,
}

// The Object rows of `rows` are `want`, in order, each followed by its one
// Channel row at the same level.
@(private = "file")
_sp_expect :: proc(t: ^testing.T, rows: []animation_editor.Sheet_Row, want: []Sp_Want, loc := #caller_location) {
	if !testing.expect_value(t, len(rows), 2 * len(want), loc) do return
	for w, i in want {
		o := rows[2 * i]
		c := rows[2 * i + 1]
		testing.expect_value(t, o.kind, animation_editor.Sheet_Row_Kind.Object, loc)
		testing.expect_value(t, o.target, w.target, loc)
		testing.expect_value(t, o.level, w.level, loc)
		testing.expect_value(t, o.depth, 0, loc)
		testing.expect_value(t, c.kind, animation_editor.Sheet_Row_Kind.Channel, loc)
		testing.expect_value(t, c.target, w.target, loc)
		testing.expect_value(t, c.level, w.level, loc)
		testing.expect_value(t, c.depth, 1, loc)
	}
}

@(test)
test_sheet_rows_follow_the_hierarchy :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	defer free_all(context.temp_allocator)

	root := engine.transform_new("R")
	body := engine.transform_new("Body", root)
	engine.transform_new("Prop", root)
	engine.transform_new("Arm", body)
	_sp_bones(root, {_sp_bone("root", -1), _sp_bone("pelvis", 0), _sp_bone("thigh_l", 1)})

	clip := _sp_clip({"Prop", "¤thigh_l", "Body/Arm", "", "Missing", "¤pelvis", "Body", "¤root", "Body/Gone"})
	places := animation_editor.sheet_places(&clip, root, context.temp_allocator)
	rows := animation_editor.sheet_rows(&clip, nil, nil, context.temp_allocator, places)
	_sp_expect(t, rows, {
		{"", 0},
		{"¤root", 1},
		{"¤pelvis", 2},
		{"¤thigh_l", 3},
		{"Body", 1},
		{"Body/Arm", 2},
		{"Prop", 1},
		// No place: last, in the clip's order, at level 0.
		{"Missing", 0},
		{"Body/Gone", 0},
	})
	// The keys of the example.
	testing.expect_value(t, len(places["¤root"].key), 1)
	testing.expect_value(t, places["¤root"].key[0], -3)
	testing.expect_value(t, places["¤thigh_l"].key[0], -1)
	testing.expect_value(t, len(places["Body/Arm"].key), 2)
	testing.expect(t, "Missing" not_in places, "an unresolved target has no place")

	// What an Alt press on an arrow folds: the row's target and every target
	// under it. Each target here has two rows, its Object row first.
	subtree :: proc(rows: []animation_editor.Sheet_Row, target: string) -> []string {
		for r, i in rows do if r.kind == .Object && r.target == target {
			return animation_editor.sheet_rows_subtree(rows, i, context.temp_allocator)
		}
		return nil
	}
	same :: proc(a: []string, b: []string) -> bool {
		if len(a) != len(b) do return false
		for v, i in a do if v != b[i] do return false
		return true
	}
	testing.expect(t, same(subtree(rows, "¤root"), {"¤root", "¤pelvis", "¤thigh_l"}), "a bone and the bones under it")
	testing.expect(t, same(subtree(rows, "¤pelvis"), {"¤pelvis", "¤thigh_l"}), "a bone lower down")
	testing.expect(t, same(subtree(rows, "Body"), {"Body", "Body/Arm"}), "an object and its child, not its sibling")
	testing.expect(t, same(subtree(rows, "Prop"), {"Prop"}), "the last resolved target stops before the unresolved ones")
	testing.expect(t, len(subtree(rows, "")) == 7, "the animated object holds every resolved target")
	testing.expect(t, len(animation_editor.sheet_rows_subtree(rows, 1, context.temp_allocator)) == 0, "a property row has no subtree")
}

@(test)
test_sheet_rows_two_skeletons :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	defer free_all(context.temp_allocator)

	root := engine.transform_new("Character")
	engine.transform_new("Hat", root)
	mount := engine.transform_new("Mount", root)
	_sp_bones(root, {_sp_bone("hips", -1), _sp_bone("spine", 0), _sp_bone("tail", -1)})
	_sp_bones(mount, {_sp_bone("hips", -1), _sp_bone("neck", 0), _sp_bone("head", 1)})

	clip := _sp_clip({"Mount/¤head", "¤tail", "Mount", "¤spine", "Hat", "Mount/¤hips", "¤hips"})
	places := animation_editor.sheet_places(&clip, root, context.temp_allocator)
	rows := animation_editor.sheet_rows(&clip, nil, nil, context.temp_allocator, places)
	_sp_expect(t, rows, {
		{"¤hips", 1},
		{"¤spine", 2},
		{"¤tail", 1},
		{"Hat", 1},
		{"Mount", 1},
		{"Mount/¤hips", 2},
		{"Mount/¤head", 4},
	})
}

@(test)
test_sheet_rows_without_places_keep_clip_order :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	defer free_all(context.temp_allocator)

	root := engine.transform_new("R")
	engine.transform_new("Body", root)
	_sp_bones(root, {_sp_bone("root", -1), _sp_bone("pelvis", 0)})

	clip := _sp_clip({"Body", "¤pelvis", "", "Missing", "¤root"})
	rows := animation_editor.sheet_rows(&clip, nil, nil, context.temp_allocator)
	_sp_expect(t, rows, {{"Body", 0}, {"¤pelvis", 0}, {"", 0}, {"Missing", 0}, {"¤root", 0}})
	// An animated object that is gone gives no places: the same rows.
	places := animation_editor.sheet_places(&clip, {}, context.temp_allocator)
	rows = animation_editor.sheet_rows(&clip, nil, nil, context.temp_allocator, places)
	_sp_expect(t, rows, {{"Body", 0}, {"¤pelvis", 0}, {"", 0}, {"Missing", 0}, {"¤root", 0}})
}
