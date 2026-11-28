package engine

// The skeleton of a glTF model: which nodes are bones and what their rest
// pose is, worked out once and read by the mesh importer (the skeleton
// sub-asset and the bind matrices), by the clip baker (which rows name a
// bone, and what happens to their keys) and by the scene built from the
// model (which nodes are objects).
//
// - A bone is a joint of a skin, or a node between a joint and a joint above
//   it. In a file with clips and no mesh, a clip library, the animated nodes
//   are the joints.
// - A node above a topmost bone is no bone. Its transform is folded into
//   that bone: the bone's rest pose, and its keys in every clip, are given
//   under the model's root. So the bone list is the rig alone, whatever
//   nodes an exporter wrapped around it, and the Skeleton sits on the
//   model's root object.
// - A uniform scale above the bones (a 0.01 on the armature of a rig made
//   in centimetres) does not stay on a bone. It goes into the positions of
//   the bones under it and into the bind matrices, so bones keep the scale
//   their own nodes have.
// - The model's import scale is applied to bone positions, as it is to
//   vertices.
// - A node stored as a matrix is read as the position, rotation and scale
//   the matrix holds.
// - A namespace before the bones' names, `mixamorig:` in `mixamorig:Hips`,
//   is stripped or kept as `strip` says (Strip_Namespaces).
// - Bone names are unique in the list: a second bone of a name gets `_2`,
//   and a node with no name is `node_<its index>`.
//
// A non-uniform scale or a mirror above the bones cannot be folded: the
// skeleton is refused with a message that names the node.

import cgltf "vendor:cgltf"
import "base:runtime"
import "core:fmt"
import "core:math/linalg"
import "core:strings"

Gltf_Skeleton :: struct {
	// The bones, a parent before its children, as the skeleton sub-asset
	// holds them.
	bones:        []Skeleton_Bone,
	// Per node, by node index.
	bone_of_node: []i32,                   // its place in `bones`, -1 for a node that is no bone
	above:        []bool,                  // no bone, and above one
	dropped:      []bool,                  // above the bones with nothing but skinned meshes under it: no object is made for it
	fold:         []Gltf_Fold,             // a topmost bone: what is above it
	spread:       []f32,                   // a bone: the uniform scale above its tree, 1 for none
	scale:        f32,                     // the model's import scale
}

// What sits above a topmost bone, at rest: `position + rotation * (scale * p)`
// takes a point under the bone's parent node to the model's root.
Gltf_Fold :: struct {
	position: [3]f32,
	rotation: quaternion128,
	scale:    f32,
}

GLTF_FOLD_NONE :: Gltf_Fold{rotation = 1, scale = 1}

// A node's own position, rotation and scale, from its fields or from its
// matrix.
gltf_node_trs :: proc(node: ^cgltf.node) -> Transform_World {
	if node.has_matrix {
		trs, _ := trs_from_matrix(transmute(matrix[4, 4]f32)node.matrix_)
		return trs
	}
	out := Transform_World{{}, QUAT_IDENTITY, {1, 1, 1}}
	if node.has_translation do out.position = node.translation
	if node.has_rotation do out.rotation = node.rotation
	if node.has_scale do out.scale = node.scale
	return out
}

// The position, rotation and scale a matrix holds. `exact` false for a
// matrix with shear, which the three cannot say: the nearest is given.
trs_from_matrix :: proc(m: matrix[4, 4]f32) -> (trs: Transform_World, exact: bool) {
	x := [3]f32{m[0, 0], m[1, 0], m[2, 0]}
	y := [3]f32{m[0, 1], m[1, 1], m[2, 1]}
	z := [3]f32{m[0, 2], m[1, 2], m[2, 2]}
	sx, sy, sz := linalg.length(x), linalg.length(y), linalg.length(z)
	trs = {{m[0, 3], m[1, 3], m[2, 3]}, QUAT_IDENTITY, {sx, sy, sz}}
	if sx < 1e-12 || sy < 1e-12 || sz < 1e-12 do return trs, false
	x, y, z = x / sx, y / sy, z / sz
	// A mirror is a negative scale on one axis.
	if linalg.dot(linalg.cross(x, y), z) < 0 {
		trs.scale.x = -sx
		x = -x
	}
	exact = abs(linalg.dot(x, y)) < 1e-3 && abs(linalg.dot(y, z)) < 1e-3 && abs(linalg.dot(x, z)) < 1e-3
	rot := matrix[3, 3]f32{
		x.x, y.x, z.x,
		x.y, y.y, z.y,
		x.z, y.z, z.z,
	}
	trs.rotation = quat_from_native(linalg.quaternion_normalize(linalg.quaternion_from_matrix3_f32(rot)))
	return trs, exact
}

// A node's own matrix.
gltf_node_local_matrix :: proc(node: ^cgltf.node) -> matrix[4, 4]f32 {
	flat: [16]f32
	cgltf.node_transform_local(node, &flat[0])
	return transmute(matrix[4, 4]f32)flat // cgltf is column-major, as Odin is
}

// The skeleton of a model, temp-allocated. `scale` is the model's import
// scale. `ok` false with a message when the nodes above the bones cannot be
// folded. A model with no bones gives an empty list and tables that say so.
gltf_skeleton :: proc(data: ^cgltf.data, scale: f32 = 1, strip: Strip_Namespaces = .Auto, allocator := context.temp_allocator) -> (skel: Gltf_Skeleton, message: string, ok: bool) {
	n := len(data.nodes)
	index :: proc(data: ^cgltf.data, node: ^cgltf.node) -> int {
		return int(cgltf.node_index(data, node))
	}
	skel.scale = scale > 0 ? scale : 1
	skel.bone_of_node = make([]i32, n, allocator)
	skel.above = make([]bool, n, allocator)
	skel.dropped = make([]bool, n, allocator)
	skel.fold = make([]Gltf_Fold, n, allocator)
	skel.spread = make([]f32, n, allocator)
	for i in 0 ..< n {
		skel.bone_of_node[i] = -1
		skel.fold[i] = GLTF_FOLD_NONE
		skel.spread[i] = 1
	}

	is_bone := make([]bool, n, context.temp_allocator)
	any_bone := false
	for &skin in data.skins do for joint in skin.joints {
		is_bone[index(data, joint)] = true
		any_bone = true
	}
	// A clip library: clips and no mesh. What its clips animate are the bones
	// of a skeleton in another model.
	if !any_bone && len(data.meshes) == 0 {
		for &an in data.animations do for &ch in an.channels {
			if ch.target_node == nil do continue
			#partial switch ch.target_path {
			case .translation, .rotation, .scale:
				is_bone[index(data, ch.target_node)] = true
				any_bone = true
			}
		}
	}
	if !any_bone do return skel, "", true

	// A node between two bones moves the lower one: a bone too.
	for &node in data.nodes {
		if !is_bone[index(data, &node)] do continue
		above := node.parent
		for above != nil && !is_bone[index(data, above)] do above = above.parent
		if above == nil do continue
		for at := node.parent; at != above; at = at.parent do is_bone[index(data, at)] = true
	}
	for &node in data.nodes {
		if !is_bone[index(data, &node)] do continue
		for at := node.parent; at != nil; at = at.parent do skel.above[index(data, at)] = true
	}
	for i in 0 ..< n do if is_bone[i] do skel.above[i] = false

	// The bones in list order: the order the nodes are met walking the tree
	// from its roots, so a parent comes before its children.
	Walk :: struct {
		data:    ^cgltf.data,
		skel:    ^Gltf_Skeleton,
		is_bone: []bool,
		list:    [dynamic]Skeleton_Bone,
		names:   map[string]int,
		message: string,
		alloc:   runtime.Allocator,
		strip:   bool, // the bones' names lose their namespace
	}
	walk := Walk{data = data, skel = &skel, is_bone = is_bone, alloc = allocator, strip = _gltf_strips(data, is_bone, strip)}
	walk.list = make([dynamic]Skeleton_Bone, allocator)
	walk.names = make(map[string]int, context.temp_allocator)

	visit :: proc(w: ^Walk, node: ^cgltf.node, under: i32, world: matrix[4, 4]f32, spread: f32) {
		ni := int(cgltf.node_index(w.data, node))
		under, spread := under, spread
		local := gltf_node_local_matrix(node)
		if w.is_bone[ni] {
			trs := gltf_node_trs(node)
			if under < 0 {
				// A topmost bone: what is above it goes into its rest pose.
				fold, exact := _gltf_fold(world)
				if !exact && w.message == "" {
					above := node.parent != nil ? gltf_node_name(w.data, node.parent) : "the file's root"
					w.message = fmt.aprintf("the nodes above bone %q, up from %q, hold a scale that is not the same on every axis, or a mirror: apply it in the modelling tool", gltf_node_name(w.data, node), above, allocator = w.alloc)
				}
				w.skel.fold[ni] = fold
				spread = fold.scale
				trs.position = (fold.position + linalg.quaternion128_mul_vector3(fold.rotation, trs.position * fold.scale)) * w.skel.scale
				trs.rotation = quat_from_native(linalg.quaternion_normalize(fold.rotation * quat_to_native(_quat_safe(trs.rotation))))
			} else {
				trs.position *= spread * w.skel.scale
			}
			w.skel.spread[ni] = spread
			// A name once per list: a second bone of a name gets a number.
			name := gltf_node_name(w.data, node)
			if w.strip do name = gltf_name_without_namespace(name)
			unique := name
			for count := 2; (unique in w.names); count += 1 {
				unique = fmt.tprintf("%s_%d", name, count)
			}
			unique = strings.clone(unique, w.alloc)
			w.names[unique] = len(w.list)
			append(&w.list, Skeleton_Bone{name = unique, parent = under, position = trs.position, rotation = _quat_safe(trs.rotation), scale = trs.scale})
			under = i32(len(w.list) - 1)
			w.skel.bone_of_node[ni] = under
		} else {
			// A node that is no bone starts over: a bone under it hangs under
			// no bone of the list.
			under = -1
			spread = 1
		}
		at := world * local
		for child in node.children do visit(w, child, under, at, spread)
	}
	for &node in data.nodes do if node.parent == nil do visit(&walk, &node, -1, linalg.MATRIX4F32_IDENTITY, 1)
	skel.bones = walk.list[:]
	if walk.message != "" do return skel, walk.message, false

	// A node above the bones is an object only when something other than
	// skinned meshes is under it.
	content :: proc(data: ^cgltf.data, skel: ^Gltf_Skeleton, node: ^cgltf.node) -> bool {
		ni := int(cgltf.node_index(data, node))
		if skel.bone_of_node[ni] >= 0 do return false
		if !skel.above[ni] && !(node.mesh != nil && node.skin != nil) do return true
		for child in node.children do if content(data, skel, child) do return true
		return false
	}
	for &node in data.nodes {
		ni := index(data, &node)
		if skel.above[ni] do skel.dropped[ni] = !content(data, &skel, &node)
	}
	return skel, "", true
}

// A name without its namespace: what follows the last ':', or the whole
// name when there is none.
gltf_name_without_namespace :: proc(name: string) -> string {
	at := strings.last_index_byte(name, ':')
	return name[at + 1:] if at >= 0 else name
}

// A name's namespace, "" for none.
@(private = "file")
_gltf_namespace :: proc(name: string) -> string {
	at := strings.last_index_byte(name, ':')
	return name[:at] if at >= 0 else ""
}

// Whether the bones of `data` lose their namespaces: always for On, never
// for Off, and for Auto when the bones have one namespace or none.
@(private = "file")
_gltf_strips :: proc(data: ^cgltf.data, is_bone: []bool, strip: Strip_Namespaces) -> bool {
	switch strip {
	case .On:  return true
	case .Off: return false
	case .Auto:
	}
	first := ""
	for &node, i in data.nodes {
		if !is_bone[i] do continue
		ns := _gltf_namespace(gltf_node_name(data, &node))
		if ns == "" do continue
		if first == "" do first = ns
		if ns != first do return false
	}
	return true
}

// What a matrix above a topmost bone folds to. `exact` false when it holds a
// scale that differs by axis, a shear or a mirror.
@(private = "file")
_gltf_fold :: proc(world: matrix[4, 4]f32) -> (fold: Gltf_Fold, exact: bool) {
	trs, no_shear := trs_from_matrix(world)
	s := trs.scale
	mean := (abs(s.x) + abs(s.y) + abs(s.z)) / 3
	uniform := s.x > 0 && abs(s.x - mean) <= mean * 1e-3 && abs(s.y - mean) <= mean * 1e-3 && abs(s.z - mean) <= mean * 1e-3
	// A scale within a thousandth of 1 is rounding in the file.
	if abs(mean - 1) < 1e-3 do mean = 1
	return {trs.position, quat_to_native(trs.rotation), mean}, no_shear && uniform
}

// The bone a node is, as a name in the model's skeleton. "" for no bone.
gltf_bone_name :: proc(skel: ^Gltf_Skeleton, data: ^cgltf.data, node: ^cgltf.node) -> string {
	b := skel.bone_of_node[cgltf.node_index(data, node)]
	return b >= 0 ? skel.bones[b].name : ""
}

// Whether the bone a node is hangs under no bone.
gltf_bone_is_top :: proc(skel: ^Gltf_Skeleton, data: ^cgltf.data, node: ^cgltf.node) -> bool {
	b := skel.bone_of_node[cgltf.node_index(data, node)]
	return b >= 0 && skel.bones[b].parent < 0
}
