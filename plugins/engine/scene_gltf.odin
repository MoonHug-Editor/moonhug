package engine

// glTF → .scene extraction, used by the editor's "Assets/Extract Assets"
// (asset_extract_gltf.odin) — the Unity model-prefab analog: a scene asset
// whose transform hierarchy mirrors the glTF nodes (names + local TRS), so
// extracted AnimationClip target paths resolve. Each mesh-bearing node
// carries MeshFilter (part = its glTF mesh, node-local artifact) +
// MeshRenderer (that mesh's material order), so animated node transforms
// move real geometry; the root carries the Animation component when a clip
// guid is provided. Lives in the engine next to the mesh importer's cgltf
// use so it's testable without the editor.

import cgltf "vendor:cgltf"
import "base:runtime"
import "core:fmt"
import "core:strings"

// Transform name for a glTF node. Unnamed nodes get "node_<index>" so
// sibling placeholders stay unique — animation channel paths
// (animation_clip_from_gltf) and the extracted scene hierarchy
// (scene_from_gltf) must produce IDENTICAL names or clips won't resolve.
gltf_node_name :: proc(data: ^cgltf.data, node: ^cgltf.node) -> string {
	if node.name != nil && len(string(node.name)) > 0 do return string(node.name)
	return fmt.tprintf("node_%d", cgltf.node_index(data, node))
}

// One glTF mesh's materials in ITS submesh order: first appearance across
// its triangle primitives (asset_importer_mesh buckets a part the same way).
// Index into the result = submesh index; nil = the "no material" bucket.
gltf_mesh_materials :: proc(mesh: ^cgltf.mesh, alloc := context.temp_allocator) -> [dynamic]^cgltf.material {
	order := make([dynamic]^cgltf.material, alloc)
	for &prim in mesh.primitives {
		if prim.type != .triangles do continue
		found := false
		for m in order {
			if m == prim.material {
				found = true
				break
			}
		}
		if !found do append(&order, prim.material)
	}
	return order
}

// Author a .scene at out_path: root named `name`, children mirroring the
// glTF node tree, mesh-bearing nodes wired to their part of the model.
// `material_guids` is indexed by glTF material index (data.materials order,
// empty guids stay white); an empty mesh guid skips the mesh components.
// `decorate_root` runs on the root before saving — the caller adds root
// components the engine doesn't know (the editor's extraction wires the
// animation package's Animation component this way). The scene is built in
// a TEMPORARY active scene and torn down after saving — the caller's active
// scene and selection are untouched.
scene_from_gltf :: proc(data: ^cgltf.data, name: string, mesh_guid: Asset_GUID, material_guids: []Asset_GUID, out_path: string, decorate_root: proc(root: Transform_Handle, user: rawptr) = nil, user: rawptr = nil) -> bool {
	prev := sm_scene_get_active()
	s := scene_new()
	sm_scene_set_active(s)
	// LIFO: unload (destroys the temp transforms, active → -1), then restore.
	defer sm_scene_set_active(prev)
	defer sm_scene_unload(s)

	root := transform_new(name)
	scene_set_root(s, root)

	if decorate_root != nil do decorate_root(root, user)

	scene_gltf_populate(data, root, mesh_guid, material_guids)
	return scene_save(s, out_path)
}

// The model's node hierarchy as LIVE transforms under `parent`, in the active
// scene and world, with MeshFilter and renderer components pointing at the
// model's parts. The write-to-file path above and the editor's clip previews
// and thumbnails (a posed model needs its skeleton) both build from this.
// `material_guids` may be nil: slots stay empty and the default material draws.
//
// A model with a skin gets a Skeleton and no object per joint: the joints,
// and the nodes between two joints, are the bones (gltf_skeleton_bones),
// which the model's import keeps as its skeleton sub-asset. The Skeleton
// names that sub-asset and sits on the object of the node the bones hang
// under, `parent` when they hang under no node. With no model guid the
// Skeleton holds the bone list itself. A node that is not a
// bone but sits under one, a mesh held in a hand, is an object under the
// skeleton's object with a BoneAttachment that follows the bone. A clip's
// row paths are the same node names either way, so they resolve.
scene_gltf_populate :: proc(data: ^cgltf.data, parent: Transform_Handle, mesh_guid: Asset_GUID, material_guids: []Asset_GUID) {
	build := _Gltf_Build{
		data           = data,
		mesh_guid      = mesh_guid,
		material_guids = material_guids,
		parent         = parent,
	}
	build.bones, build.bone_of_node, _ = gltf_skeleton_bones(data)
	for &node in data.nodes {
		if node.parent == nil do _scene_gltf_add_node(&build, &node, parent)
	}
	if len(build.bones) > 0 {
		if build.skeleton_on == {} do build.skeleton_on = parent
		_, raw := transform_add_comp(build.skeleton_on, .Skeleton)
		s := cast(^Skeleton)raw
		if mesh_guid == {} {
			skeleton_set_bones(s, build.bones)
		} else {
			// A model not imported yet gets the id its first import gives the
			// skeleton: the one after its parts and clips.
			id := mesh_skeleton_id(mesh_guid)
			if id == 0 && len(mesh_parts(mesh_guid)) == 0 do id = Local_ID(len(data.meshes) + len(data.animations) + 1)
			s.asset = PPtr{guid = mesh_guid, local_id = id}
		}
	}
}

@(private = "file")
_Gltf_Build :: struct {
	data:           ^cgltf.data,
	mesh_guid:      Asset_GUID,
	material_guids: []Asset_GUID,
	parent:         Transform_Handle,
	// The bones in list order and each node's place in that list, by node
	// index, -1 for a node that is no bone (gltf_skeleton_bones).
	bones:          []Skeleton_Bone,
	bone_of_node:   []i32,
	// The object that carries the Skeleton: the parent of the first bone met.
	skeleton_set:   bool,
	skeleton_on:    Transform_Handle,
}

// The bones of a model with a skin, in list order: a parent before its
// children, the order the nodes are met walking the tree from its roots.
// `bone_of_node` is each node's place in the list by node index, -1 for a
// node that is no bone, and `attach` the node the bones hang under, nil when
// they hang under no node. Nothing for a model with no skin. The import
// writes this list as the model's skeleton, and the scene built from the
// model leaves these nodes out.
gltf_skeleton_bones :: proc(data: ^cgltf.data, allocator := context.temp_allocator) -> (bones: []Skeleton_Bone, bone_of_node: []i32, attach: ^cgltf.node) {
	is_bone: []bool
	is_bone, attach = gltf_bone_nodes(data, allocator)
	if is_bone == nil do return
	bone_of_node = make([]i32, len(data.nodes), allocator)
	for &at in bone_of_node do at = -1
	list := make([dynamic]Skeleton_Bone, allocator)
	walk :: proc(data: ^cgltf.data, node: ^cgltf.node, under: i32, is_bone: []bool, bone_of_node: []i32, list: ^[dynamic]Skeleton_Bone, allocator: runtime.Allocator) {
		ni := int(cgltf.node_index(data, node))
		under := under
		if is_bone[ni] {
			bone := Skeleton_Bone{name = strings.clone(gltf_node_name(data, node), allocator), parent = under, rotation = QUAT_IDENTITY, scale = {1, 1, 1}}
			if node.has_translation do bone.position = node.translation
			if node.has_rotation do bone.rotation = node.rotation
			if node.has_scale do bone.scale = node.scale
			append(list, bone)
			under = i32(len(list) - 1)
			bone_of_node[ni] = under
		} else {
			// A node that is no bone starts over: bones under it hang under
			// no bone of the list.
			under = -1
		}
		for child in node.children do walk(data, child, under, is_bone, bone_of_node, list, allocator)
	}
	for &node in data.nodes do if node.parent == nil do walk(data, &node, -1, is_bone, bone_of_node, &list, allocator)
	return list[:], bone_of_node, attach
}

// The nodes of a model that are bones, by node index: every joint of every
// skin, every node between a joint and a joint above it, and then parents of
// the topmost bones until those all hang under one node. That node is
// `attach`, nil when they hang under no node. Empty for a model with no skin.
gltf_bone_nodes :: proc(data: ^cgltf.data, allocator := context.temp_allocator) -> (is_bone: []bool, attach: ^cgltf.node) {
	if len(data.skins) == 0 do return nil, nil
	is_bone = make([]bool, len(data.nodes), allocator)
	index :: proc(data: ^cgltf.data, node: ^cgltf.node) -> int {
		return int(cgltf.node_index(data, node))
	}
	for &skin in data.skins do for joint in skin.joints do is_bone[index(data, joint)] = true
	// A node between two joints moves the lower one: a bone too.
	for &node in data.nodes {
		if !is_bone[index(data, &node)] do continue
		above := node.parent
		for above != nil && !is_bone[index(data, above)] do above = above.parent
		if above == nil do continue
		for n := node.parent; n != above; n = n.parent do is_bone[index(data, n)] = true
	}
	// One node above every topmost bone.
	for {
		attach = nil
		first, split := true, false
		for &node in data.nodes {
			if !is_bone[index(data, &node)] do continue
			if node.parent != nil && is_bone[index(data, node.parent)] do continue
			if first {
				attach = node.parent
				first = false
			} else if node.parent != attach {
				split = true
			}
		}
		if !split do break
		// Topmost bones under different nodes: their parents become bones,
		// which ends at the latest with every topmost bone under no node.
		raised := false
		for &node in data.nodes {
			i := index(data, &node)
			if !is_bone[i] || node.parent == nil || is_bone[index(data, node.parent)] do continue
			is_bone[index(data, node.parent)] = true
			raised = true
		}
		if !raised do break
	}
	return
}

// One transform per glTF node, recursing into children. Names come from
// gltf_node_name — the same rule as animation channel targets, so clips
// resolve. Matrix-transform nodes (has_matrix, no TRS) keep identity —
// authoring tools overwhelmingly export TRS. Mesh nodes get
// MeshFilter{part = mesh index + 1} + MeshRenderer{materials in the mesh's
// own submesh order}.
_scene_gltf_add_node :: proc(build: ^_Gltf_Build, node: ^cgltf.node, parent: Transform_Handle, under_bone: i32 = -1) {
	data, mesh_guid := build.data, build.mesh_guid
	ni := int(cgltf.node_index(data, node))
	if build.bone_of_node != nil && build.bone_of_node[ni] >= 0 {
		// A bone: an entry of the skeleton's list, no object. The first one
		// met says which object carries the skeleton.
		if !build.skeleton_set {
			build.skeleton_set = true
			build.skeleton_on = parent
		}
		at := build.bone_of_node[ni]
		bone := build.bones[at]
		// A bone that draws a mesh itself: an object that follows it.
		if node.mesh != nil && mesh_guid != {} {
			holder := transform_new(bone.name, build.skeleton_on)
			_scene_gltf_attach(holder, bone.name, {{}, QUAT_IDENTITY, {1, 1, 1}}, node.skin == nil)
			_scene_gltf_add_mesh(build, node, holder)
		}
		for child in node.children do _scene_gltf_add_node(build, child, parent, at)
		return
	}

	// An object. Under a bone it hangs on the skeleton's object and follows
	// the bone from where its node sat. A skinned mesh is posed by the
	// skeleton whatever its own transform, so it follows nothing.
	tH := transform_new(gltf_node_name(data, node), build.skeleton_on if under_bone >= 0 else parent)
	w := ctx_world()
	t := pool_get(&w.transforms, Handle(tH))
	if node.has_translation do t.position = node.translation
	if node.has_rotation do t.rotation = node.rotation
	if node.has_scale do t.scale = node.scale
	if under_bone >= 0 {
		_scene_gltf_attach(tH, build.bones[under_bone].name, {t.position, _quat_safe(t.rotation), t.scale}, node.skin == nil)
	}
	_scene_gltf_add_mesh(build, node, tH)

	for child in node.children {
		_scene_gltf_add_node(build, child, tH)
	}
}

// A BoneAttachment on `tH` that follows `bone` from `offset`. Not for a
// skinned mesh (`follows` false): the skeleton poses it wherever it is.
@(private = "file")
_scene_gltf_attach :: proc(tH: Transform_Handle, bone: string, offset: Transform_World, follows: bool) {
	if !follows do return
	_, raw := transform_add_comp(tH, .BoneAttachment)
	a := cast(^BoneAttachment)raw
	a.bone = strings.clone(bone)
	a.mode = .Follow
	a.position, a.rotation, a.scale = offset.position, offset.rotation, offset.scale
	a.index = -1
}

// The mesh components of a node that draws a mesh, on `tH`.
@(private = "file")
_scene_gltf_add_mesh :: proc(build: ^_Gltf_Build, node: ^cgltf.node, tH: Transform_Handle) {
	data, mesh_guid, material_guids := build.data, build.mesh_guid, build.material_guids

	if node.mesh != nil && mesh_guid != {} {
		_, mf_raw := transform_add_comp(tH, .MeshFilter)
		mf := cast(^MeshFilter)mf_raw
		// The part reference is by persistent id from the model's imported
		// part table. A not-yet-imported model falls back to index + 1 —
		// exactly what the importer's first mint assigns, so the reference
		// is already correct when the import lands.
		mi := int(cgltf.mesh_index(data, node.mesh))
		parts := mesh_parts(mesh_guid)
		id := mi < len(parts) ? parts[mi].id : Local_ID(mi + 1)
		mf.mesh = PPtr{guid = mesh_guid, local_id = id}

		// A node with a SKIN gets the skinned renderer: its mesh is stored in
		// bind space and only means anything once joint transforms deform it.
		// A static MeshRenderer would draw the bind pose forever.
		materials := make([dynamic]Asset_GUID, context.temp_allocator)
		for m in gltf_mesh_materials(node.mesh) {
			g: Asset_GUID
			if m != nil {
				mi := int(cgltf.material_index(data, m))
				if mi < len(material_guids) do g = material_guids[mi]
			}
			append(&materials, g)
		}
		if node.skin != nil {
			_, smr_raw := transform_add_comp(tH, .SkinnedMeshRenderer)
			smr := cast(^SkinnedMeshRenderer)smr_raw
			if smr.materials == nil do smr.materials = make([dynamic]PPtr)
			for g in materials do append(&smr.materials, PPtr{guid = g})
		} else {
			_, mr_raw := transform_add_comp(tH, .MeshRenderer)
			mr := cast(^MeshRenderer)mr_raw
			for g in materials do append(&mr.materials, PPtr{guid = g})
		}
	}
}
