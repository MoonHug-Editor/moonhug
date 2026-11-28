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
import "core:fmt"
import "moonhug:libs/log"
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
// `materials` is indexed by glTF material index (data.materials order, an
// empty reference stays white). Nil takes the model's own material
// sub-assets. An empty mesh guid skips the mesh components.
// `decorate_root` runs on the root before saving — the caller adds root
// components the engine doesn't know (the editor's extraction wires the
// animation package's Animation component this way). The scene is built in
// a TEMPORARY active scene and torn down after saving — the caller's active
// scene and selection are untouched.
scene_from_gltf :: proc(data: ^cgltf.data, name: string, mesh_guid: Asset_GUID, materials: []PPtr, out_path: string, decorate_root: proc(root: Transform_Handle, user: rawptr) = nil, user: rawptr = nil) -> bool {
	prev := sm_scene_get_active()
	s := scene_new()
	sm_scene_set_active(s)
	// LIFO: unload (destroys the temp transforms, active → -1), then restore.
	defer sm_scene_set_active(prev)
	defer sm_scene_unload(s)

	root := transform_new(name)
	scene_set_root(s, root)

	if decorate_root != nil do decorate_root(root, user)

	scene_gltf_populate(data, root, mesh_guid, materials)
	return scene_save(s, out_path)
}

// The model's node hierarchy as LIVE transforms under `parent`, in the active
// scene and world, with MeshFilter and renderer components pointing at the
// model's parts. The write-to-file path above and the editor's clip previews
// and thumbnails (a posed model needs its skeleton) both build from this.
// `materials` is indexed by glTF material index. Nil takes the model's own
// material sub-assets, which its import makes (asset_importer_mesh.odin).
//
// A model with a skin gets a Skeleton on `parent`, the model's root object,
// and no object per bone (gltf_skeleton.odin says which nodes are bones).
// The Skeleton names the skeleton sub-asset the model's import keeps. With
// no model guid it holds the bone list itself.
// - A node above the bones is folded into them, so it is an object only
//   when something other than skinned meshes is under it. A skinned mesh
//   under a node that is no object hangs under the nearest object above.
// - A node that is not a bone but sits under one, a mesh held in a hand, is
//   an object under `parent` with a BoneAttachment that follows the bone.
// - An object's position takes the model's import scale, as vertices do.
scene_gltf_populate :: proc(data: ^cgltf.data, parent: Transform_Handle, mesh_guid: Asset_GUID, materials: []PPtr) {
	materials := materials
	if materials == nil && mesh_guid != {} {
		own := mesh_looks(mesh_guid).materials
		list := make([]PPtr, len(own), context.temp_allocator)
		for m, i in own do list[i] = PPtr{guid = mesh_guid, local_id = m.id}
		materials = list
	}
	build := _Gltf_Build{
		data           = data,
		mesh_guid      = mesh_guid,
		materials      = materials,
		parent         = parent,
	}
	message: string
	ok: bool
	scale, strip := mesh_import_options(mesh_guid)
	build.skel, message, ok = gltf_skeleton(data, scale, strip)
	if !ok {
		log.errorf("[Model] no objects are made from this model: %s", message)
		return
	}
	for &node in data.nodes {
		if node.parent == nil do _scene_gltf_add_node(&build, &node, parent)
	}
	if len(build.skel.bones) > 0 {
		_, raw := transform_add_comp(parent, .Skeleton)
		s := cast(^Skeleton)raw
		if mesh_guid == {} {
			skeleton_set_bones(s, build.skel.bones)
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
	materials:      []PPtr,
	// The model's root object: it carries the Skeleton, and objects that
	// follow a bone hang under it.
	parent:         Transform_Handle,
	skel:           Gltf_Skeleton,
}

// One object per glTF node that is no bone and not folded away, recursing
// into children. Names come from gltf_node_name, the same rule a clip's
// object rows use, so they resolve. A mesh node gets
// MeshFilter{part = its glTF mesh} and a renderer with the materials in the
// mesh's own submesh order.
_scene_gltf_add_node :: proc(build: ^_Gltf_Build, node: ^cgltf.node, parent: Transform_Handle, under_bone: i32 = -1) {
	data, mesh_guid, skel := build.data, build.mesh_guid, &build.skel
	ni := int(cgltf.node_index(data, node))
	if at := skel.bone_of_node[ni]; at >= 0 {
		// A bone: an entry of the skeleton's list, no object. One that draws
		// a mesh itself gets an object that follows it, named for the mesh so
		// no object under the root answers to a bone's name.
		if node.mesh != nil && mesh_guid != {} {
			bone := skel.bones[at]
			holder := transform_new(fmt.tprintf("%s Mesh", bone.name), build.parent)
			spread := skel.spread[ni]
			_scene_gltf_attach(holder, bone.name, {{}, QUAT_IDENTITY, {spread, spread, spread}}, node.skin == nil)
			_scene_gltf_add_mesh(build, node, holder)
		}
		for child in node.children do _scene_gltf_add_node(build, child, parent, at)
		return
	}
	// A node above the bones with nothing of its own to show: no object. What
	// is under it hangs under the object above.
	if skel.dropped[ni] {
		for child in node.children do _scene_gltf_add_node(build, child, parent)
		return
	}

	// An object. Under a bone it hangs on the model's root and follows the
	// bone from where its node sat. A skinned mesh is posed by the skeleton
	// whatever its own transform, so it follows nothing.
	tH := transform_new(gltf_node_name(data, node), build.parent if under_bone >= 0 else parent)
	w := ctx_world()
	t := pool_get(&w.transforms, Handle(tH))
	trs := gltf_node_trs(node)
	trs.position *= skel.scale
	if under_bone >= 0 {
		// The uniform scale above the bones is not on the bone: it is here.
		spread := skel.spread[cgltf.node_index(data, node.parent)]
		trs.position *= spread
		trs.scale *= spread
	}
	t.position, t.rotation, t.scale = trs.position, trs.rotation, trs.scale
	if under_bone >= 0 {
		_scene_gltf_attach(tH, skel.bones[under_bone].name, {t.position, _quat_safe(t.rotation), t.scale}, node.skin == nil)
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
	a.bone = Bone_Name(strings.clone(bone))
	a.mode = .Follow
	a.position, a.rotation, a.scale = offset.position, offset.rotation, offset.scale
	a.index = -1
}

// The mesh components of a node that draws a mesh, on `tH`.
@(private = "file")
_scene_gltf_add_mesh :: proc(build: ^_Gltf_Build, node: ^cgltf.node, tH: Transform_Handle) {
	data, mesh_guid, material_refs := build.data, build.mesh_guid, build.materials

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
		materials := make([dynamic]PPtr, context.temp_allocator)
		for m in gltf_mesh_materials(node.mesh) {
			r: PPtr
			if m != nil {
				mi := int(cgltf.material_index(data, m))
				if mi < len(material_refs) do r = material_refs[mi]
			}
			append(&materials, r)
		}
		if node.skin != nil {
			_, smr_raw := transform_add_comp(tH, .SkinnedMeshRenderer)
			smr := cast(^SkinnedMeshRenderer)smr_raw
			if smr.materials == nil do smr.materials = make([dynamic]PPtr)
			for r in materials do append(&smr.materials, r)
		} else {
			_, mr_raw := transform_add_comp(tH, .MeshRenderer)
			mr := cast(^MeshRenderer)mr_raw
			for r in materials do append(&mr.materials, r)
		}
	}
}
