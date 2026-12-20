package engine

// BoneAttachment: ties an object to one bone of a Skeleton, for a bone that
// something has to be an object for.
//
// The object is a child of the skeleton's object. In Follow mode the bone
// moves the object: a sword in a hand, a collider on a head. The object's
// transform is written every frame as the bone's place and then `offset`. In
// Drive mode the object moves the bone: game code or physics puts the object
// somewhere and the bone takes that pose.
//
// The bone is named. Its place in the skeleton is looked up once and again
// when the skeleton's bone list changes.
//
// Attachments update once a frame, after the frame's updates and before
// anything is drawn (bone_attachments_update): Drive attachments first, so a
// driven bone's children and every Follow attachment see the result. A pose
// written after that pass, before the frame draws, places them again.

import "base:runtime"
import "core:math/linalg"
import gfx "moonhug:libs/gfx"
import "moonhug:libs/log"

Bone_Attachment_Mode :: enum u8 {
	Follow, // the bone moves the object
	Drive,  // the object moves the bone
}

@(component={menu="Mesh/BoneAttachment", icon="PET_SUPPLIES"})
@(typ_guid={guid = "3c9e5a71-d4b2-4f08-8e6c-a17f2b903d54"})
BoneAttachment :: struct {
	using base: CompData `inspect:"-"`,

	// The bone's name in the Skeleton on the object's parent.
	bone: Bone_Name,
	mode: Bone_Attachment_Mode,

	// Follow: where the object sits under the bone.
	position: [3]f32 `show_if:"mode=Follow"`,
	rotation: [4]f32 `show_if:"mode=Follow" decor:euler()`,
	scale:    [3]f32 `show_if:"mode=Follow"`,

	// Runtime: the bone's place in the skeleton, at the skeleton's version.
	index:         i32 `json:"-" inspect:"-"`,
	bones_version: u32 `json:"-" inspect:"-"`,
	warned:        bool `json:"-" inspect:"-"`,
}

type_reset_BoneAttachment :: proc(a: ^BoneAttachment) {
	a.rotation = QUAT_IDENTITY
	a.scale = {1, 1, 1}
	a.index = -1
}

type_cleanup_BoneAttachment :: proc(a: ^BoneAttachment) {
	delete(string(a.bone))
	comp_zero(a)
}

// After a load and after an edit: the bone is looked up again.
type_on_validate_BoneAttachment :: proc(a: ^BoneAttachment) {
	a.bones_version = 0
	a.index = -1
	a.warned = false
	if a.rotation == {0, 0, 0, 0} do a.rotation = QUAT_IDENTITY
}

// The skeleton an attachment belongs to: the one on its object's parent.
@(private = "file")
_attachment_skeleton :: proc(a: ^BoneAttachment) -> ^Skeleton {
	t := pool_get(&ctx_world().transforms, Handle(a.owner))
	if t == nil do return nil
	return skeleton_of(Transform_Handle(t.parent.handle))
}

// The attachment's bone in `s`, -1 when the skeleton has no bone of the name.
@(private = "file")
_attachment_bone :: proc(a: ^BoneAttachment, s: ^Skeleton) -> i32 {
	// Asked first: it brings a just loaded skeleton's version up to date.
	pose := skeleton_pose(s)
	if a.bones_version != s.version || a.index >= i32(len(pose)) {
		a.bones_version = s.version
		index, ok := skeleton_find(s, string(a.bone))
		a.index = index if ok else -1
		if !ok && !a.warned {
			a.warned = true
			log.warningf("[BoneAttachment] the skeleton on the parent of '%s' has no bone %q", _transform_name_of(Transform_Handle(a.owner)), a.bone)
		}
	}
	return a.index
}

@(private = "file")
_transform_name_of :: proc(tH: Transform_Handle) -> string {
	t := pool_get(&ctx_world().transforms, Handle(tH))
	return t != nil ? t.name : "<gone>"
}

// When each world's attachments were last brought up to date: the frame and
// the count of pose writes after the pass. The editor draws more than one
// world in a frame.
@(private = "file")
_Attachments_Pass :: struct {
	frame:  u64,
	writes: u64,
}

@(private = "file")
_attachments_pass: map[rawptr]_Attachments_Pass

// bone_attachments_update, once a frame and again when a pose was written
// since: the frame's tick runs it after the updates, and the first view that
// collects what it draws runs it once more if something posed a skeleton in
// between (the editor's Animation window preview poses after the tick), or
// for a frame with no tick (the editor outside a run).
bone_attachments_frame :: proc() {
	world := rawptr(ctx_world())
	last := _attachments_pass[world]
	if last.frame == gfx.frame_index + 1 && last.writes == skeleton_pose_writes do return
	if _attachments_pass == nil do _attachments_pass = make(map[rawptr]_Attachments_Pass, runtime.default_allocator())
	bone_attachments_update()
	// After the pass: a Drive attachment writes a pose of its own.
	_attachments_pass[world] = {gfx.frame_index + 1, skeleton_pose_writes}
}

// Brings every attachment up to date: driven bones take their objects'
// poses, then following objects take their bones' places.
bone_attachments_update :: proc() {
	w := ctx_world()
	pool := pool_get_BoneAttachment(w)
	if pool == nil do return
	for mode in Bone_Attachment_Mode {
		// Drive is second in the enum and first here.
		pass := Bone_Attachment_Mode.Drive if mode == .Follow else Bone_Attachment_Mode.Follow
		it := pool_iterator(pool)
		for a, _ in pool_next(&it) {
			if !a.enabled || a.mode != pass do continue
			t := pool_get(&w.transforms, Handle(a.owner))
			if t == nil do continue
			s := _attachment_skeleton(a)
			if s == nil do continue
			bone := _attachment_bone(a, s)
			if bone < 0 do continue
			if pass == .Drive {
				// The object's transform is the bone under the skeleton's
				// object: taken back under the bone's parent, it is the pose.
				local := Transform_World{t.position, _quat_safe(t.rotation), t.scale}
				parent := skeleton_bones(s)[bone].parent
				if parent >= 0 do local = _world_into(local, skeleton_model(s)[parent])
				skeleton_pose(s)[bone] = {local.position, local.rotation, local.scale}
				skeleton_pose_changed(s)
			} else {
				at := world_under({a.position, _quat_safe(a.rotation), a.scale}, skeleton_model(s)[bone])
				t.position, t.rotation, t.scale = at.position, at.rotation, at.scale
			}
		}
	}
}

// `world` as a value under `parent`: the inverse of world_under.
@(private = "file")
_world_into :: proc(world: Transform_World, parent: Transform_World) -> Transform_World {
	inv := linalg.quaternion_inverse(quat_to_native(parent.rotation))
	scale := [3]f32{
		parent.scale.x != 0 ? 1 / parent.scale.x : 0,
		parent.scale.y != 0 ? 1 / parent.scale.y : 0,
		parent.scale.z != 0 ? 1 / parent.scale.z : 0,
	}
	return {
		position = linalg.quaternion128_mul_vector3(inv, world.position - parent.position) * scale,
		rotation = quat_from_native(inv * quat_to_native(world.rotation)),
		scale    = world.scale * scale,
	}
}
