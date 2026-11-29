package engine

// Skeleton: a character's bones as one list on one object, not as an object
// each.
//
// The bones belong to the model: its import writes them as a sub-asset
// (skeleton_asset.odin), and the component names that sub-asset. A bone is a
// name, a parent and a rest pose. What the component holds itself is the pose
// of this instance, each bone's position, rotation and scale under its
// parent. An animation writes the pose, rigging edits it, and a
// SkinnedMeshRenderer reads where each bone ends up. Nothing walks the scene
// tree for it and no bone costs a Transform.
//
// A parent bone comes before its children in the list, so where every bone is
// follows from one pass over it. The check runs when a list is read or set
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

// The name of a bone of a Skeleton, in a component that works on one bone.
// Saved as a plain string. The Inspector draws it as a list of the bones of
// the Skeleton on the component's object, else the nearest one above it
// (skeleton_above).
Bone_Name :: distinct string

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

	// The skeleton of a model: where the bones come from.
	asset: PPtr `ext:"skeleton"`,
	// The bones drawn in the Scene view (the editor's Skeleton gizmo). Off by
	// default: a character's bones are many lines.
	show_bones: bool,

	// Runtime. `data` is the bone list: the asset's, shared by every instance
	// and looked up again when a model reimports (`epoch`, `serial`), or a
	// list of the component's own that code set (`own`). `pose` is parallel
	// to the bones. `model` is each bone under the skeleton's object, worked
	// out from the pose when it is asked for after a change (`model_stale`).
	// `version` counts changes of the bone list.
	data:        ^Skeleton_Data `json:"-" inspect:"-"`,
	own:         bool `json:"-" inspect:"-"`,
	ready:       bool `json:"-" inspect:"-"`,
	epoch:       u32 `json:"-" inspect:"-"`,
	serial:      u64 `json:"-" inspect:"-"`,
	pose:        [dynamic]Bone_Pose `json:"-" inspect:"-"`,
	model:       [dynamic]Transform_World `json:"-" inspect:"-"`,
	model_stale: bool `json:"-" inspect:"-"`,
	version:     u32 `json:"-" inspect:"-"`,
}

type_cleanup_Skeleton :: proc(s: ^Skeleton) {
	_skeleton_own_free(s)
	delete(s.pose)
	delete(s.model)
	comp_zero(s)
}

// After a load and after an edit in the inspector: the bones are read again
// from the asset the component names. A list code set stays while the
// component names no asset.
type_on_validate_Skeleton :: proc(s: ^Skeleton) {
	if s.asset != {} do _skeleton_own_free(s)
	_skeleton_bones_changed(s)
}

// The bone list is another one: indices kept elsewhere are looked up again,
// and the pose is made again from rest at the next read.
@(private = "file")
_skeleton_bones_changed :: proc(s: ^Skeleton) {
	s.version += 1
	s.ready = false
	skeleton_pose_writes += 1
}

@(private = "file")
_skeleton_own_free :: proc(s: ^Skeleton) {
	if s.own && s.data != nil {
		skeleton_data_destroy(s.data)
		free(s.data)
	}
	s.data, s.own = nil, false
}

// Checks a bone list: every parent is a bone earlier in the list. A list out
// of order would pose children from parents not worked out yet.
skeleton_validate :: proc(bones: []Skeleton_Bone) {
	for b, i in bones {
		if b.parent >= i32(i) || b.parent < -1 {
			fmt.panicf("skeleton: bone %d %q names parent %d, a parent comes before its children", i, b.name, b.parent)
		}
	}
}

// Gives the component a bone list of its own, copied, in place of a model's:
// for a skeleton built in code. The pose goes back to rest.
skeleton_set_bones :: proc(s: ^Skeleton, bones: []Skeleton_Bone) {
	skeleton_validate(bones)
	_skeleton_own_free(s)
	s.asset = {}
	s.data = new(Skeleton_Data)
	s.data.bones = make([]Skeleton_Bone, len(bones))
	for b, i in bones {
		s.data.bones[i] = b
		s.data.bones[i].name = strings.clone(b.name)
	}
	skeleton_data_index(s.data)
	s.own = true
	_skeleton_bones_changed(s)
}

// The bones: the asset's, or the list code set. Empty while the asset is not
// there. Read only, and good until a model reimports.
skeleton_bones :: proc(s: ^Skeleton) -> []Skeleton_Bone {
	_skeleton_ready(s)
	return s.data != nil ? s.data.bones : nil
}

// The pose, made when the bone list is new. A scene load only names the
// asset, so everything that reads the bones or the pose asks here.
@(private = "file")
_skeleton_ready :: proc(s: ^Skeleton) {
	if s.ready && (s.own || s.epoch == _skeleton_epoch) do return
	if !s.own {
		// A model reimported, or the first read: the asset's list, which is
		// the one already posed unless it was read again from its file.
		s.epoch = _skeleton_epoch
		data := skeleton_asset(s.asset)
		same := s.ready && data == s.data && (data == nil || data.serial == s.serial)
		s.data = data
		s.serial = data != nil ? data.serial : 0
		if same do return
	}
	bones: []Skeleton_Bone
	if s.data != nil do bones = s.data.bones
	if s.pose == nil do s.pose = make([dynamic]Bone_Pose)
	if s.model == nil do s.model = make([dynamic]Transform_World)
	resize(&s.pose, len(bones))
	resize(&s.model, len(bones))
	for b, i in bones do s.pose[i] = {b.position, _quat_safe(b.rotation), b.scale}
	s.version += 1
	s.ready = true
	s.model_stale = true
}

// The bone with this name. A model's import gives each bone a name of its
// own. In a list set from code the first bone of a name answers for it.
skeleton_find :: proc(s: ^Skeleton, name: string) -> (index: i32, ok: bool) {
	_skeleton_ready(s)
	if s.data == nil do return -1, false
	index, ok = s.data.by_name[name]
	return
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
	skeleton_pose_writes += 1
}

// Puts every bone back in its rest pose.
skeleton_pose_rest :: proc(s: ^Skeleton) {
	for b, i in skeleton_bones(s) do s.pose[i] = {b.position, _quat_safe(b.rotation), b.scale}
	s.model_stale = true
	skeleton_pose_writes += 1
}

// Counts pose writes to any skeleton (skeleton_pose_changed), and new bone
// lists, set or reimported: what is placed from bones
// (bone_attachments_frame) is placed again when it moved.
skeleton_pose_writes: u64

// Where each bone is under the skeleton's own object, from the pose: one
// pass, a parent before its children. Kept until the pose changes.
skeleton_model :: proc(s: ^Skeleton) -> []Transform_World {
	_skeleton_ready(s)
	if !s.model_stale || s.data == nil do return s.model[:]
	prof.zone()
	s.model_stale = false
	bones := s.data.bones
	#no_bounds_check for i in 0 ..< len(bones) {
		p := &s.pose[i]
		parent := bones[i].parent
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

// The Skeleton on `tH`, else on the nearest object above it, with its
// component handle. Nil for none.
skeleton_above :: proc(tH: Transform_Handle) -> (s: ^Skeleton, handle: Handle) {
	w := ctx_world()
	for at := tH; at != {}; {
		if owned, found := transform_get_comp(at, Skeleton); found != nil do return found, owned.handle
		t := pool_get(&w.transforms, Handle(at))
		if t == nil do break
		at = Transform_Handle(t.parent.handle)
	}
	return nil, {}
}

// The Skeleton on `tH`, nil for none.
skeleton_of :: proc(tH: Transform_Handle) -> ^Skeleton {
	_, s := transform_get_comp(tH, Skeleton)
	return s
}
