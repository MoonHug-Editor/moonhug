package engine

// SkinnedMeshRenderer: draws a mesh deformed by a skeleton.
//
// Skinning runs on the GPU. Every frame the joint matrix palette is built from
// the current joint transforms and uploaded, and a compute pass (gfx/skinning)
// writes the posed vertices into this renderer's own vertex buffer, which is
// then drawn with the ordinary mesh pipeline: no vertex format change and no
// shader variant in any graphics pass. The bind pose and the skin data are
// the mesh's, uploaded once and shared by every renderer of it.
// The renderers posed in a frame are skinned together, in one submit
// (gfx.skinning_flush, called by render_collect_commands).
//
// The joints are the bones of a Skeleton (component_Skeleton.odin), matched
// to the mesh's joints by name. A clip writes the skeleton's pose, this reads
// where each bone is. The skeleton is the one the renderer names, else the
// first in the parent's subtree, where a model puts it beside the mesh.
//
// A scene made while joints were objects has no Skeleton. There the joints
// are scene transforms found by name under `root_bone`, as before.
//
// The renderer's OWN transform does not move the mesh. Skin matrices already
// carry each joint's world transform, so the result is world space and the
// draw uses an identity model matrix. Moving a character means moving its root
// bone, which is the glTF rule and Unity's.

import "core:math/linalg"
import "core:slice"
import gfx "moonhug:libs/gfx"
import "moonhug:libs/log"
import "moonhug:libs/prof"

@(component={menu="Mesh/SkinnedMeshRenderer", icon="ACCESSIBILITY_NEW"})
@(typ_guid={guid = "5f2e77c4-8a3b-4d19-9e06-1c7b4a2f3d85"})
SkinnedMeshRenderer :: struct {
    using base: CompData `inspect:"-"`,

    // One material per submesh, like MeshRenderer.
    materials: [dynamic]PPtr `ext:"mat" expand`,

    // The skeleton whose bones pose the mesh. Unset takes the first Skeleton
    // in the parent's subtree, which is where a model puts it next to the mesh.
    skeleton: Ref_Local `ref:"Skeleton"`,

    // With no Skeleton to be found, the joints are objects: where their names
    // are resolved from. Unset searches the parent's subtree.
    root_bone: Ref_Local `ref:"Transform"`,

    // The passes it draws in, like MeshRenderer.
    cast_shadows: Shadow_Casting,
    reflections:  Reflection_Visibility,

    // Runtime. `joints` is parallel to the mesh's joint_names, `gpu` the
    // palette and the posed vertex buffer the compute pass writes.
    joints:      [dynamic]Transform_Handle `json:"-" inspect:"-"`,
    // Posed by a Skeleton: the component, the bone of each of the mesh's
    // joints (-1 for a joint the skeleton has no bone for) and the skeleton's
    // version they were looked up at.
    bound_skeleton: Handle `json:"-" inspect:"-"`,
    bone_of_joint:  [dynamic]i32 `json:"-" inspect:"-"`,
    bones_version:  u32 `json:"-" inspect:"-"`,
    gpu:         gfx.Skinned_Mesh `json:"-" inspect:"-"`,
    bound_guid:  Asset_GUID `json:"-" inspect:"-"`, // what `joints` was built for
    bound_part:  i32 `json:"-" inspect:"-"`,
    bound_root:  Transform_Handle `json:"-" inspect:"-"`, // the subtree it searched
    bound_ready: bool `json:"-" inspect:"-"`,
    posed_frame: u64 `json:"-" inspect:"-"`, // gfx.frame_index the skinning last ran in
    // The skin matrices the posed buffer was built from. A frame whose palette
    // is equal keeps the buffer: an idle pose costs one palette build and
    // compare, not an upload and a dispatch.
    palette:     [dynamic]matrix[4, 4]f32 `json:"-" inspect:"-"`,
    // World bounds of the posed mesh, computed by _skin_pose from the palette
    // and the bind-pose box (see there). Kept because the skinned bounds are
    // the only ones that describe where the mesh actually IS — the mesh's own
    // aabb is the bind pose in the skeleton's space, which a posed character
    // has usually left entirely. `posed_ok` says they have been computed.
    posed_min:   [3]f32 `json:"-" inspect:"-"`,
    posed_max:   [3]f32 `json:"-" inspect:"-"`,
    posed_ok:    bool `json:"-" inspect:"-"`,
}

// World-space bounds of the skinned mesh as of the last pose. The skin
// matrices produce world space directly (see _skin_pose), which is why the
// draw command uses an identity model and why nothing is transformed here.
//
// False until the renderer has been skinned at least once. Before that the
// only bounds available are the bind pose's, which sit wherever the skeleton
// was authored rather than where the object is, so this reports nothing rather
// than reporting somewhere wrong.
skinned_mesh_world_bounds :: proc(smr: ^SkinnedMeshRenderer) -> (lo, hi: [3]f32, ok: bool) {
    if smr == nil || !smr.posed_ok do return {}, {}, false
    return smr.posed_min, smr.posed_max, true
}

type_cleanup_SkinnedMeshRenderer :: proc(smr: ^SkinnedMeshRenderer) {
    if smr.bound_ready do gfx.skinned_mesh_destroy(&smr.gpu)
    delete(smr.joints)
    delete(smr.bone_of_joint)
    delete(smr.palette)
    if smr.materials != nil do delete(smr.materials)
    comp_zero(smr)
}

// False when a joint that RESOLVED at bind time is dead now: the skeleton was
// rebuilt under us by a delete and recreate, an undo, or a prefab reload.
// Holding the dead handle would pose that joint's bind pose forever, so the
// binding is thrown away and the names are resolved again.
//
// A joint that never resolved stays zero and is not a reason to rebind — it is
// already reported at bind time and rebinding would just repeat the search.
skin_joints_alive :: proc(smr: ^SkinnedMeshRenderer) -> bool {
    w := ctx_world()
    for h in smr.joints {
        if h == {} do continue
        if !pool_valid(&w.transforms, Handle(h)) do return false
    }
    return true
}

// Re-resolve the joints by name. Renaming a bone is not observable from here —
// no hierarchy version exists and names are written directly — so a rename after
// bind needs this. A deleted joint or a repointed root bone rebinds on its own.
@(inspector_button={label="Rebind Joints", row=-1})
skinned_mesh_rebind :: proc(smr: ^SkinnedMeshRenderer) {
    smr.bound_ready = false
}

// The subtree joint names are looked up in: the explicit root bone, else the
// renderer's parent (mesh and armature usually sit side by side), else the
// renderer itself.
@(private = "file")
_skin_search_root :: proc(smr: ^SkinnedMeshRenderer) -> Transform_Handle {
    w := ctx_world()
    if world_pool_valid(w, smr.root_bone.handle) {
        if base := cast(^CompData)world_pool_get(w, smr.root_bone.handle); base != nil {
            return base.owner
        }
    }
    if t := pool_get(&w.transforms, Handle(smr.owner)); t != nil && t.parent.handle != {} {
        return Transform_Handle(t.parent.handle)
    }
    return smr.owner
}

// The Skeleton that poses the mesh: the one the renderer names, else the
// first in the search root's subtree. Nil when the joints are objects.
@(private = "file")
_skin_skeleton :: proc(smr: ^SkinnedMeshRenderer, root: Transform_Handle) -> ^Skeleton {
    w := ctx_world()
    if smr.skeleton.handle.type_key == .Skeleton && world_pool_valid(w, smr.skeleton.handle) {
        return cast(^Skeleton)world_pool_get(w, smr.skeleton.handle)
    }
    return _skeleton_under(root)
}

// The Skeleton found at the last bind, nil when the joints are objects or it
// is gone. No search: this runs every frame.
@(private = "file")
_skin_bound_skeleton :: proc(smr: ^SkinnedMeshRenderer) -> ^Skeleton {
    if smr.bound_skeleton.type_key != .Skeleton do return nil
    w := ctx_world()
    if !world_pool_valid(w, smr.bound_skeleton) do return nil
    return cast(^Skeleton)world_pool_get(w, smr.bound_skeleton)
}

@(private = "file")
_skeleton_under :: proc(tH: Transform_Handle) -> ^Skeleton {
    if s := skeleton_of(tH); s != nil do return s
    t := pool_get(&ctx_world().transforms, Handle(tH))
    if t == nil do return nil
    for ch in t.children {
        if s := _skeleton_under(Transform_Handle(ch.handle)); s != nil do return s
    }
    return nil
}

// The handle of a Skeleton component.
@(private = "file")
_skeleton_handle :: proc(s: ^Skeleton) -> Handle {
    owned, _ := transform_get_comp(Transform_Handle(s.owner), Skeleton)
    return owned.handle
}

// Looks each of the mesh's joints up among the skeleton's bones, by name.
@(private = "file")
_skin_bind_bones :: proc(smr: ^SkinnedMeshRenderer, mesh: ^Mesh, s: ^Skeleton) {
    if smr.bone_of_joint == nil do smr.bone_of_joint = make([dynamic]i32)
    clear(&smr.bone_of_joint)
    missing := 0
    for name in mesh.joint_names {
        index, ok := skeleton_find(s, name)
        if !ok {
            index = -1
            missing += 1
        }
        append(&smr.bone_of_joint, index)
    }
    if missing > 0 {
        log.infof("[Skin] %d of %d joints have no bone in the skeleton on %q: those vertices keep their bind pose",
            missing, len(mesh.joint_names), _transform_name(Transform_Handle(s.owner)))
    }
    smr.bound_skeleton = _skeleton_handle(s)
    smr.bones_version = s.version
}

// Resolve every joint name to a transform and allocate the skinning buffers.
// Rebuilt when the referenced mesh changes; a joint that never resolves stays
// zero and contributes its bind pose, so a partial skeleton deforms what it
// can rather than collapsing the mesh.
@(private = "file")
_skin_bind :: proc(smr: ^SkinnedMeshRenderer, mesh: ^Mesh, guid: Asset_GUID, part: i32) -> bool {
    root := _skin_search_root(smr)
    // The search root counts as part of the binding: repointing root_bone must
    // re-resolve the joints, not keep the ones found under the old subtree.
    if smr.bound_ready && smr.bound_guid == guid && smr.bound_part == part && smr.bound_root == root {
        return true
    }
    if smr.bound_ready do gfx.skinned_mesh_destroy(&smr.gpu)
    clear(&smr.joints)
    // A new buffer holds nothing yet, so the next pose is built whatever it is.
    clear(&smr.palette)
    smr.bound_ready = false
    smr.posed_ok = false

    smr.bound_skeleton = {}
    if s := _skin_skeleton(smr, root); s != nil {
        _skin_bind_bones(smr, mesh, s)
    } else {
        missing := 0
        if smr.joints == nil do smr.joints = make([dynamic]Transform_Handle)
        for name in mesh.joint_names {
            h, ok := transform_find_in_children(root, name)
            if !ok do missing += 1
            append(&smr.joints, h)
        }
        if missing > 0 {
            log.infof("[Skin] %d of %d joints not found under %q — those vertices keep their bind pose",
                missing, len(mesh.joint_names), _transform_name(root))
        }
    }

    smr.gpu = gfx.skinned_mesh_create(int(mesh.skin_gpu.vertex_count), len(mesh.inverse_binds), mesh.gpu.ibuf, mesh.gpu.index_count)
    if smr.gpu.index_count == 0 do return false

    smr.bound_guid, smr.bound_part, smr.bound_root, smr.bound_ready = guid, part, root, true
    return true
}

@(private = "file")
_transform_name :: proc(h: Transform_Handle) -> string {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(h))
    return t != nil ? t.name : "<gone>"
}

// A skeleton's joints while their world values are worked out (_skin_pose).
@(private = "file")
_Joint_Worlds :: struct {
    handles: []Transform_Handle,
    worlds:  []Transform_World,
    done:    []bool,
    index:   map[Transform_Handle]int, // a joint's place in `handles`
}

// Joint `j`'s world value, the same as transform_world gives: from its
// parent's when the parent is a joint, worked out once and kept.
@(private = "file")
_joint_world :: proc(w: ^World, joints: ^_Joint_Worlds, j: int) -> Transform_World {
    if joints.done[j] do return joints.worlds[j]
    h := joints.handles[j]
    world := Transform_World{{}, QUAT_IDENTITY, {1, 1, 1}}
    if t := pool_get(&w.transforms, Handle(h)); t != nil {
        parent := Transform_Handle(t.parent.handle)
        if !pool_valid(&w.transforms, Handle(parent)) {
            world = {t.position, _quat_safe(t.rotation), t.scale}
        } else if pj, is_joint := joints.index[parent]; is_joint && pj != j {
            world = transform_world_under(t, _joint_world(w, joints, pj))
        } else {
            world = transform_world_under(t, transform_world(parent))
        }
    }
    joints.worlds[j] = world
    joints.done[j] = true
    return world
}

// Build the palette from the current joint world transforms and, when it
// changed, queue it for the skinning pass (render_collect_commands runs it).
@(private = "file")
_skin_pose :: proc(smr: ^SkinnedMeshRenderer, mesh: ^Mesh) {
    prof.zone()
    w := ctx_world()
    // skin[j] = joint world * inverse bind. The inverse bind puts a vertex into
    // the joint's local space at bind time, the world matrix puts it back where
    // the joint is now.
    //
    // A joint's world value is its parent's and its own step. The parent is a
    // joint too for all but the skeleton's root, so each joint's value is
    // worked out once and its children read it: one step a joint, where
    // asking transform_world for each walked every chain to the scene's root.
    palette := make([]matrix[4, 4]f32, len(mesh.inverse_binds), context.temp_allocator)
    if s := _skin_bound_skeleton(smr); s != nil {
        // Posed by a Skeleton: each bone under the skeleton's object, which
        // is one pass over the bone list (skeleton_model), then the object's
        // own place in the world.
        if smr.bones_version != s.version do _skin_bind_bones(smr, mesh, s)
        rw := transform_world(Transform_Handle(s.owner))
        root := trs_matrix(rw.position, rw.rotation, rw.scale)
        model := skeleton_model(s)
        joints := min(len(palette), len(smr.bone_of_joint), len(mesh.inverse_binds))
        for j in joints ..< len(palette) do palette[j] = linalg.MATRIX4F32_IDENTITY
        #no_bounds_check for j in 0 ..< joints {
            b := smr.bone_of_joint[j]
            if b < 0 || int(b) >= len(model) {
                palette[j] = linalg.MATRIX4F32_IDENTITY
                continue
            }
            m := &model[b]
            palette[j] = root * trs_matrix(m.position, m.rotation, m.scale) * mesh.inverse_binds[j]
        }
        _skin_palette_set(smr, mesh, palette)
        return
    }
    n := min(len(palette), len(smr.joints))
    joints := _Joint_Worlds{
        handles = smr.joints[:n],
        worlds  = make([]Transform_World, n, context.temp_allocator),
        done    = make([]bool, n, context.temp_allocator),
        index   = make(map[Transform_Handle]int, n, context.temp_allocator),
    }
    for h, j in joints.handles do joints.index[h] = j
    for j in 0 ..< len(palette) {
        palette[j] = linalg.MATRIX4F32_IDENTITY
        if j >= n do continue
        if !pool_valid(&w.transforms, Handle(joints.handles[j])) do continue
        tw := _joint_world(w, &joints, j)
        palette[j] = trs_matrix(tw.position, tw.rotation, tw.scale) * mesh.inverse_binds[j]
    }
    _skin_palette_set(smr, mesh, palette)
}

// Takes a new palette: when it differs from the last one, the posed bounds
// are worked out again and the skinning pass is queued.
@(private = "file")
_skin_palette_set :: proc(smr: ^SkinnedMeshRenderer, mesh: ^Mesh, palette: []matrix[4, 4]f32) {
    if slice.equal(palette, smr.palette[:]) do return
    if smr.palette == nil do smr.palette = make([dynamic]matrix[4, 4]f32)
    resize(&smr.palette, len(palette))
    copy(smr.palette[:], palette)

    // The posed vertices live on the GPU, so the bounds come from the palette:
    // every posed vertex is a weighted mix of its joints' images of a bind-pose
    // point, and each image lies inside that joint's image of the bind box. The
    // union of the eight transformed corners over every joint therefore
    // contains the whole posed mesh. Looser than the exact box, but a bound,
    // and 8 corners per joint instead of a pass over every vertex.
    //
    // A joint's image of the box is the box's centre moved by the matrix and
    // its half size through the matrix's absolute values: the same box the
    // eight corners give, for one product a joint.
    lo := [3]f32{max(f32), max(f32), max(f32)}
    hi := [3]f32{min(f32), min(f32), min(f32)}
    centre := (mesh.aabb_min + mesh.aabb_max) * 0.5
    half := (mesh.aabb_max - mesh.aabb_min) * 0.5
    c4 := [4]f32{centre.x, centre.y, centre.z, 1}
    for &m in palette {
        at := (m * c4).xyz
        reach := [3]f32{
            abs(m[0, 0]) * half.x + abs(m[0, 1]) * half.y + abs(m[0, 2]) * half.z,
            abs(m[1, 0]) * half.x + abs(m[1, 1]) * half.y + abs(m[1, 2]) * half.z,
            abs(m[2, 0]) * half.x + abs(m[2, 1]) * half.y + abs(m[2, 2]) * half.z,
        }
        lo = linalg.min(lo, at - reach)
        hi = linalg.max(hi, at + reach)
    }
    if len(palette) > 0 do smr.posed_min, smr.posed_max, smr.posed_ok = lo, hi, true

    gfx.skinned_mesh_pose(&smr.gpu, mesh.skin_gpu, palette)
}

// Hand every enabled SkinnedMeshRenderer's draw to `out`. Called from the
// render collector once PER VIEW, so the draw command is appended for each
// view but the skinning itself runs once per frame per renderer — the frame
// stamp below. Skinning is a pure function of the bind pose and the current
// joint transforms, so a second view in the same frame would upload the same
// palette and queue the same pass again.
@(render_collector)
collect_skinned_meshes :: proc(view: Render_View, out: ^[dynamic]Render_Command) {
    prof.zone()
    if view.quads_only do return
    w := ctx_world()
    it := pool_iterator(skinned_mesh_renderers(w))
    for smr, _ in pool_next(&it) {
        if !smr.enabled do continue
        t := pool_get(&w.transforms, Handle(smr.owner))
        if t == nil || !transform_active_in_hierarchy(smr.owner) do continue
        if t.render_layer & view.layer_mask == 0 do continue
        draws, double_sided := render_pass_includes(view.pass, smr.cast_shadows, smr.reflections)
        if !draws do continue

        _, mf := transform_get_comp(Transform_Handle(smr.owner), MeshFilter)
        if mf == nil || asset_guid_is_empty(mf.mesh.guid) do continue
        part, part_ok := mesh_filter_part(mf)
        if !part_ok do continue
        mesh, mesh_ok := mesh_load(mf.mesh.guid, part)
        if !mesh_ok || !mesh_is_skinned(mesh) do continue

        // Checked before the bind, so a frame is never drawn through a palette
        // that holds a dead joint.
        if smr.bound_ready && !skin_joints_alive(smr) do smr.bound_ready = false
        // The skeleton it was bound to went away: bound again. One added
        // where the joints were objects takes Rebind Joints.
        if smr.bound_ready && smr.bound_skeleton != {} && _skin_bound_skeleton(smr) == nil do smr.bound_ready = false
        if !_skin_bind(smr, mesh, mf.mesh.guid, part) do continue
        // Safe because nothing moves a joint between two collects of one
        // frame: the editor loop runs sim_tick and preview.apply_all before
        // the scene and Game windows draw and preview.restore_all after both
        // (editor/main.odin), and the app loop updates, then renders.
        if smr.posed_frame != gfx.frame_index {
            _skin_pose(smr, mesh)
            smr.posed_frame = gfx.frame_index
        }
        // Culled after posing: the posed bounds are the box to test, and
        // another view this frame (the shadow pass) may still draw it.
        if view.cull && smr.posed_ok && !frustum_intersects_aabb(view.frustum, smr.posed_min, smr.posed_max) do continue

        // Identity model: skin matrices already produced world space.
        append(out, Render_Command{
            owner   = Transform_Handle(smr.owner),
            variant = Draw_Mesh{
                mesh      = mf.mesh.guid,
                part      = part,
                materials = asset_keys(smr.materials[:]),
                model     = linalg.MATRIX4F32_IDENTITY,
                skinned   = &smr.gpu.mesh,
                layers    = t.render_layer,
                double_sided = double_sided,
            },
        })
    }
}
