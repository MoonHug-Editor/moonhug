package engine

// Skeleton: a character's bones as one list on one object, not as an object
// each.
//
// A bone is a name, a parent and a rest pose. The pose of this instance, each
// bone's position, rotation and scale under its parent, is a second list
// beside it. An animation writes the pose, rigging edits it, and a
// SkinnedMeshRenderer reads where each bone ends up. Nothing walks the scene
// tree for it and no bone costs a Transform.
//
// A parent bone comes before its children in the list, so where every bone is
// follows from one pass over it. The check runs when the bones are set
// (skeleton_validate): a list out of order stops with a message.
//
// A bone is found by its name and used by its index. Whoever keeps an index
// keeps `version` with it: the number changes when the bone list does, and
// the index is looked up again.
//
// A bone that something has to be an object for, a hand that holds a sword,
// gets a BoneAttachment on an object of its own.

import "core:fmt"
import "core:math/linalg"
import "core:strings"
import "moonhug:libs/prof"

// One bone: its name, its parent's place in the list (-1 for a bone under
// the skeleton's own object) and its rest pose under that parent.
Skeleton_Bone :: struct {
	name:     string,
	parent:   i32,
	position: [3]f32,
	rotation: [4]f32,
	scale:    [3]f32,
}

// A bone's pose under its parent.
Bone_Pose :: struct {
	position: [3]f32,
	rotation: [4]f32,
	scale:    [3]f32,
}

@(component={menu="Mesh/Skeleton", icon="ACCESSIBILITY_NEW"})
@(typ_guid={guid = "b6d4c1a8-2f3e-4b57-9a10-6e8d7c5f4a21"})
Skeleton :: struct {
	using base: CompData `inspect:"-"`,

	// The bones, a parent before its children.
	bones: [dynamic]Skeleton_Bone,

	// Runtime. `pose` is parallel to `bones`. `model` is each bone under the
	// skeleton's object, worked out from the pose when it is asked for after a
	// change (`model_stale`). `version` counts changes of the bone list.
	pose:        [dynamic]Bone_Pose `json:"-" inspect:"-"`,
	model:       [dynamic]Transform_World `json:"-" inspect:"-"`,
	model_stale: bool `json:"-" inspect:"-"`,
	posed_for:   int `json:"-" inspect:"-"`, // the bone count `pose` was made for
	version:     u32 `json:"-" inspect:"-"`,
	by_name:     map[string]i32 `json:"-" inspect:"-"`,
}

type_cleanup_Skeleton :: proc(s: ^Skeleton) {
	for b in s.bones do delete(b.name)
	delete(s.bones)
	delete(s.pose)
	delete(s.model)
	delete(s.by_name)
	comp_zero(s)
}

// After a load and after every edit of the bone list in the inspector: the
// pose is made again from rest.
type_on_validate_Skeleton :: proc(s: ^Skeleton) {
	skeleton_bones_changed(s)
}

// Checks the bone list: every parent is a bone earlier in the list. A list
// out of order would pose children from parents not worked out yet.
skeleton_validate :: proc(s: ^Skeleton) {
	for b, i in s.bones {
		if b.parent >= i32(i) || b.parent < -1 {
			fmt.panicf("skeleton: bone %d %q names parent %d, a parent comes before its children", i, b.name, b.parent)
		}
	}
}

// Sets the bone list, copied. The pose goes back to rest.
skeleton_set_bones :: proc(s: ^Skeleton, bones: []Skeleton_Bone) {
	for b in s.bones do delete(b.name)
	clear(&s.bones)
	if s.bones == nil do s.bones = make([dynamic]Skeleton_Bone)
	for b in bones {
		own := b
		own.name = strings.clone(b.name)
		append(&s.bones, own)
	}
	skeleton_validate(s)
	skeleton_bones_changed(s)
}

// Says the bone list was edited in place: indices kept elsewhere are looked
// up again and the pose is made again from rest.
skeleton_bones_changed :: proc(s: ^Skeleton) {
	s.version += 1
	s.posed_for = -1
	clear(&s.by_name)
}

// The pose and the name lookup, made when the bone list is new. A scene load
// fills `bones` with no call, so everything that reads the pose asks here.
@(private = "file")
_skeleton_ready :: proc(s: ^Skeleton) {
	if s.posed_for == len(s.bones) && len(s.pose) == len(s.bones) do return
	skeleton_validate(s)
	if s.pose == nil do s.pose = make([dynamic]Bone_Pose)
	if s.model == nil do s.model = make([dynamic]Transform_World)
	resize(&s.pose, len(s.bones))
	resize(&s.model, len(s.bones))
	for b, i in s.bones do s.pose[i] = {b.position, _quat_safe(b.rotation), b.scale}
	if s.by_name == nil do s.by_name = make(map[string]i32)
	clear(&s.by_name)
	// The first bone of a name answers for it.
	#reverse for b, i in s.bones do s.by_name[b.name] = i32(i)
	if s.posed_for != len(s.bones) do s.version += 1
	s.posed_for = len(s.bones)
	s.model_stale = true
}

// The bone with this name, the first one when several share it.
skeleton_find :: proc(s: ^Skeleton, name: string) -> (index: i32, ok: bool) {
	_skeleton_ready(s)
	index, ok = s.by_name[name]
	return
}

// The bone named `name` whose parent is bone `parent` (-1 for a bone under
// the skeleton's object): one step of a name path through the bones.
skeleton_find_child :: proc(s: ^Skeleton, parent: i32, name: string) -> (index: i32, ok: bool) {
	_skeleton_ready(s)
	for b, i in s.bones do if b.parent == parent && b.name == name do return i32(i), true
	return -1, false
}

// The pose, a value per bone, to read and to write. Whoever writes says so
// with skeleton_pose_changed.
skeleton_pose :: proc(s: ^Skeleton) -> []Bone_Pose {
	_skeleton_ready(s)
	return s.pose[:]
}

// Says the pose was written: where the bones are is worked out again when
// it is next asked for.
skeleton_pose_changed :: proc(s: ^Skeleton) {
	s.model_stale = true
}

// Puts every bone back in its rest pose.
skeleton_pose_rest :: proc(s: ^Skeleton) {
	_skeleton_ready(s)
	for b, i in s.bones do s.pose[i] = {b.position, _quat_safe(b.rotation), b.scale}
	s.model_stale = true
}

// Where each bone is under the skeleton's own object, from the pose: one
// pass, a parent before its children. Kept until the pose changes.
skeleton_model :: proc(s: ^Skeleton) -> []Transform_World {
	_skeleton_ready(s)
	if !s.model_stale do return s.model[:]
	prof.zone()
	s.model_stale = false
	#no_bounds_check for i in 0 ..< len(s.bones) {
		p := &s.pose[i]
		parent := s.bones[i].parent
		if parent < 0 {
			s.model[i] = {p.position, p.rotation, p.scale}
			continue
		}
		up := &s.model[parent]
		s.model[i] = {
			position = up.position + linalg.quaternion128_mul_vector3(quat_to_native(up.rotation), p.position * up.scale),
			rotation = quat_from_native(quat_to_native(up.rotation) * quat_to_native(p.rotation)),
			scale    = up.scale * p.scale,
		}
	}
	return s.model[:]
}

// Where bone `index` is in the world: the skeleton's object, then the bone
// under it.
skeleton_bone_world :: proc(s: ^Skeleton, index: i32) -> Transform_World {
	root := transform_world(Transform_Handle(s.owner))
	model := skeleton_model(s)
	if index < 0 || int(index) >= len(model) do return root
	return world_under(model[index], root)
}

// `local` placed under `parent`: the step transform_world_under takes for a
// Transform, for a value that is not one.
world_under :: proc(local: Transform_World, parent: Transform_World) -> Transform_World {
	return {
		position = parent.position + linalg.quaternion128_mul_vector3(quat_to_native(parent.rotation), local.position * parent.scale),
		rotation = quat_from_native(quat_to_native(parent.rotation) * quat_to_native(local.rotation)),
		scale    = parent.scale * local.scale,
	}
}

// The Skeleton on `tH`, nil for none.
skeleton_of :: proc(tH: Transform_Handle) -> ^Skeleton {
	_, s := transform_get_comp(tH, Skeleton)
	return s
}
