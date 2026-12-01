package engine

import "base:runtime"
import "core:math/linalg"
import "core:strings"
import core "moonhug:libs/core"

@(init)
_transform_type_key_install :: proc "contextless" () {
	core.transform_type_key = .Transform
}

@(poolable)
@(typ_guid={guid = "312927b7-3c4a-4929-9807-8216baf26a68"})
Transform :: struct {
    local_id: Local_ID `inspect:"-"`,
    scene_asset_guid: Asset_GUID `json:"-"`,
    name: string,
    is_active: bool,
    // Queued by transform_destroy_later: the object goes at the end of the
    // frame tick. Set, it keeps a second call from queueing it twice.
    destroy: bool `json:"-"`,
    // A component of this object may have a physics contact hook
    // (physics_hooks.odin). Set when such a component awakes, cleared by a
    // dispatch that finds none.
    physics_hooked: bool `json:"-"`,
    nested_owned: bool `json:"-"`,
    position: [3]f32,
    rotation: [4]f32,
    scale:    [3]f32,
    // The render layers this object is on, one bit per layer (several
    // allowed). Children do not inherit it.
    render_layer: u32 `decor:layers(domain="render")`,
    scene: ^Scene `json:"-"`,
    parent:   Ref `inspect:"-"`,
    children: [dynamic]Ref `inspect:"-"`,
    components: [dynamic]Owned `inspect:"-"`,
}

make_transform_ref :: proc(tH: Transform_Handle) -> Ref {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    lid: Local_ID
    if t != nil do lid = t.local_id
    return Ref{ pptr = PPtr{local_id = lid}, handle = Handle(tH) }
}

transform_new :: proc(name: string, parentH: Transform_Handle = {}) -> Transform_Handle {
    w := ctx_world()
    // World-guarded: in a preview world the (global) active scene is the
    // LIVE one — stamping it would register this world's handle in the live
    // scene's bimap and tag the transform with a scene it can never reach.
    s := sm_scene_active_in_world(w)

    tHandle, t := pool_create(&w.transforms)
    tHandle.type_key = .Transform
    tH := Transform_Handle(tHandle)
    t.name = strings.clone(name)
    t.is_active = true
    t.rotation = QUAT_IDENTITY
    t.scale = {1, 1, 1}
    t.render_layer = 1 << RENDER_LAYER_DEFAULT

    if s != nil {
        t.local_id = scene_new_lid(s)
        t.scene = s
        t.scene_asset_guid = s.asset_guid
        // local_ids is the scene's LIVE lid index — created objects register
        // immediately (not just at load), so lid-based resolution (undo
        // payload rebinding, pickers) and the mint collision check see them.
        bimap_insert(&s.local_ids, t.local_id, Handle(tH))
    }
    else {
        t.local_id = 1
    }

    actual_parentH := parentH
    if !pool_valid(&w.transforms, Handle(actual_parentH)) &&
        s != nil && pool_valid(&w.transforms, s.root.handle)
    {
        actual_parentH = Transform_Handle(s.root.handle)
    }

    transform_set_parent(tH, actual_parentH)

    return tH
}

transform_destroy :: proc(tH: Transform_Handle) {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return

    if pool_valid(&w.transforms, t.parent.handle) {
        transform_unlink_from_parent(tH)
    } else {
        // Un-root through the transform's OWN scene, never the active one:
        // destroys run in preview/thumbnail worlds too, where a handle VALUE
        // can coincide with a live-world handle. Resolving through the
        // active scene let a preview teardown clear the LIVE scene's root on
        // such a collision — scene_destroy then found no root, leaked every
        // transform, and the next load showed the scene twice.
        if t.scene != nil && t.scene.root.handle == Handle(tH) do scene_clear_root(t.scene)
    }

    // The root of a prefab a game spawned gives back its count of the prefab.
    if s := t.scene; s != nil && len(s.spawned) > 0 {
        key := Handle(tH)
        key.type_key = .Transform
        if guid, spawned := s.spawned[key]; spawned {
            delete_key(&s.spawned, key)
            asset_release(PPtr{guid = guid})
        }
    }

    children_copy := make([]Ref, len(t.children), context.temp_allocator)
    copy(children_copy, t.children[:])
    for child in children_copy {
        ct := pool_get(&w.transforms, child.handle)
        if ct != nil {
            ct.parent = {}
            transform_destroy(Transform_Handle(child.handle))
        }
    }
    delete(t.children)

    transform_destroy_components(tH)
    // The scene's local_ids entry is deliberately NOT removed here. The
    // nested-resolve machinery is stale-tolerant by design — entries are
    // re-pointed on the next resolve/registration, and eager removal breaks
    // the peg-rebinding chain during instance teardown/rebuild. Dead entries
    // are repaired at the next load-time registration (overwrite-if-dead).
    delete(t.name)
    t^ = {}
    pool_destroy(&w.transforms, Handle(tH))
}

transform_unlink_from_parent :: proc(tH: Transform_Handle) {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return
    if !pool_valid(&w.transforms, t.parent.handle) do return

    p := pool_get(&w.transforms, t.parent.handle)
    for i in 0 ..< len(p.children) {
        if p.children[i].handle == Handle(tH) {
            ordered_remove(&p.children, i)
            break
        }
    }
    t.parent = {}
}

_transform_remap_scene :: proc(tH: Transform_Handle, s: ^Scene) {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return
    old_scene := t.scene
    t.scene = s
    if s != nil && !t.nested_owned {
        if old_scene != nil && t.local_id != 0 {
            bimap_remove_by_key(&old_scene.local_ids, t.local_id)
        }
        t.local_id = scene_new_lid(s)
        bimap_insert(&s.local_ids, t.local_id, Handle(tH))
        for &c in t.components {
            raw := world_pool_get(w, c.handle)
            if raw == nil do continue
            base := cast(^CompData)raw
            if old_scene != nil && base.local_id != 0 {
                bimap_remove_by_key(&old_scene.local_ids, base.local_id)
            }
            base.local_id = scene_new_lid(s)
            c.local_id = base.local_id
            bimap_insert(&s.local_ids, base.local_id, c.handle)
        }
    }
    for child in t.children {
        _transform_remap_scene(Transform_Handle(child.handle), s)
    }
}

// `keep_world` is Unity's SetParent worldPositionStays: locals are recomputed
// against the new parent so the object does not move. Default false — scene
// loading and instantiate set parents with AUTHORED locals. Non-uniform
// parent scale is approximated componentwise, like the TRS chain in
// transform_world.
transform_set_parent :: proc(tH: Transform_Handle, new_parent: Transform_Handle, index: int = -1, keep_world := false) {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return

    tw: Transform_World
    if keep_world do tw = transform_world(tH)

    if pool_valid(&w.transforms, t.parent.handle) {
        transform_unlink_from_parent(tH)
    } else {
        // The transform's OWN scene — same cross-world collision hazard as
        // transform_destroy above.
        if t.scene != nil && t.scene.root.handle == Handle(tH) do scene_clear_root(t.scene)
    }

    new_scene: ^Scene
    if pool_valid(&w.transforms, Handle(new_parent)) {
        np := pool_get(&w.transforms, Handle(new_parent))
        new_scene = np.scene
    } else {
        new_scene = sm_scene_active_in_world(w)
    }

    if new_scene != t.scene {
        _transform_remap_scene(tH, new_scene)
    }

    t.parent = make_transform_ref(new_parent)
    if pool_valid(&w.transforms, Handle(new_parent)) {
        np := pool_get(&w.transforms, Handle(new_parent))
        child_ref := make_transform_ref(tH)
        if index >= 0 && index <= len(np.children) {
            inject_at(&np.children, index, child_ref)
        } else {
            append(&np.children, child_ref)
        }
    } else {
        if new_scene != nil {
            new_scene.root = make_transform_ref(tH)
        }
    }

    if keep_world {
        if pool_valid(&w.transforms, Handle(new_parent)) {
            p := transform_world(new_parent)
            safe := [3]f32{
                p.scale.x != 0 ? p.scale.x : 1,
                p.scale.y != 0 ? p.scale.y : 1,
                p.scale.z != 0 ? p.scale.z : 1,
            }
            inv_rot := linalg.quaternion_inverse(quat_to_native(p.rotation))
            t.position = linalg.quaternion128_mul_vector3(inv_rot, tw.position - p.position) / safe
            t.rotation = quat_from_native(inv_rot * quat_to_native(tw.rotation))
            t.scale = tw.scale / safe
        } else {
            t.position = tw.position
            t.rotation = tw.rotation
            t.scale = tw.scale
        }
    }
}

transform_active_in_hierarchy :: proc(tH: Transform_Handle) -> bool {
    w := ctx_world()
    current := tH
    for pool_valid(&w.transforms, Handle(current)) {
        t := pool_get(&w.transforms, Handle(current))
        if !t.is_active do return false
        current = Transform_Handle(t.parent.handle)
    }
    return true
}

// Whether `tH` is `ancestor` or an object under it.
transform_is_under :: proc(tH, ancestor: Transform_Handle) -> bool {
    w := ctx_world()
    h := tH
    for _ in 0 ..< 4096 {
        if h == ancestor do return true
        t := pool_get(&w.transforms, Handle(h))
        if t == nil || t.parent.handle == {} do return false
        h = Transform_Handle(t.parent.handle)
    }
    return false
}

Transform_World :: struct {
    position: [3]f32,
    rotation: [4]f32,
    scale:    [3]f32,
}

_quat_safe :: proc(q: [4]f32) -> [4]f32 {
    if q == {0, 0, 0, 0} do return QUAT_IDENTITY
    return q
}

transform_world :: proc(tH: Transform_Handle) -> Transform_World {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return {{}, QUAT_IDENTITY, {1, 1, 1}}

    rot := _quat_safe(t.rotation)

    if !pool_valid(&w.transforms, t.parent.handle) {
        return {t.position, rot, t.scale}
    }

    return transform_world_under(t, transform_world(Transform_Handle(t.parent.handle)))
}

// A transform's world value from its parent's `p`: one step of the chain
// transform_world walks. For code that has the parent's value already, a
// skeleton computing every joint, and so walks each chain once.
transform_world_under :: proc(t: ^Transform, p: Transform_World) -> Transform_World {
    rot := _quat_safe(t.rotation)
    world_scale := p.scale * t.scale
    world_rot   := quat_from_native(quat_to_native(p.rotation) * quat_to_native(rot))
    world_pos   := p.position + linalg.quaternion128_mul_vector3(quat_to_native(p.rotation), t.position * p.scale)
    return {world_pos, world_rot, world_scale}
}

// A UI node (RectTransform under a Canvas) answers with its pivot on the
// canvas plane (ui_canvas.odin); everything else with its transform chain.
transform_world_position :: proc(tH: Transform_Handle) -> [3]f32 {
    if p, ok := rect_transform_world_position(tH); ok do return p
    return transform_world(tH).position
}
transform_world_rotation :: proc(tH: Transform_Handle) -> [4]f32 { return transform_world(tH).rotation }
transform_world_scale    :: proc(tH: Transform_Handle) -> [3]f32 { return transform_world(tH).scale }

// Writes a WORLD position into the parent-relative t.position (inverse of the
// parent chain in transform_world). Gizmos drag in world space; this keeps
// the drag correct for children of rotated/scaled parents.
transform_set_world_position :: proc(tH: Transform_Handle, world_pos: [3]f32) {
    if rect_transform_set_world_position(tH, world_pos) do return // UI: into anchored_position
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return

    if !pool_valid(&w.transforms, t.parent.handle) {
        t.position = world_pos
        return
    }

    p := transform_world(Transform_Handle(t.parent.handle))
    inv_rot := linalg.quaternion_inverse(quat_to_native(_quat_safe(p.rotation)))
    local := linalg.quaternion128_mul_vector3(inv_rot, world_pos - p.position)
    safe_scale := [3]f32{
        p.scale.x != 0 ? p.scale.x : 1,
        p.scale.y != 0 ? p.scale.y : 1,
        p.scale.z != 0 ? p.scale.z : 1,
    }
    t.position = local / safe_scale
}

// Writes a WORLD rotation into the parent-relative t.rotation:
// world = parent_world * local  =>  local = inverse(parent_world) * world.
transform_set_world_rotation :: proc(tH: Transform_Handle, world_rot: [4]f32) {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return

    if !pool_valid(&w.transforms, t.parent.handle) {
        t.rotation = _quat_safe(world_rot)
        return
    }

    p := transform_world(Transform_Handle(t.parent.handle))
    inv_parent := linalg.quaternion_inverse(quat_to_native(_quat_safe(p.rotation)))
    local := inv_parent * quat_to_native(_quat_safe(world_rot))
    t.rotation = quat_from_native(linalg.quaternion_normalize(local))
}

_transform_append_name_suffix :: proc(tH: Transform_Handle, suffix: string) {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return
    old := t.name
    t.name = strings.concatenate({old, suffix})
    delete(old)
}

transform_get_sibling_index :: proc(tH: Transform_Handle) -> int {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return -1

    if pool_valid(&w.transforms, t.parent.handle) {
        p := pool_get(&w.transforms, t.parent.handle)
        for i in 0 ..< len(p.children) {
            if p.children[i].handle == Handle(tH) do return i
        }
    } else {
        if t.scene != nil && t.scene.root.handle == Handle(tH) do return 0
    }
    return -1
}

// Destroys the object at the end of the current frame tick, after every
// update stage, instead of now: for code that runs inside an update loop over
// a pool. A second call before then does nothing.
transform_destroy_later :: proc(tH: Transform_Handle) {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil || t.destroy do return
    t.destroy = true
    // Cross-frame state: the queue outlives whatever allocator the caller is
    // on, so it pins the default one.
    if w.destroy_queue.allocator.procedure == nil {
        w.destroy_queue = make([dynamic]Transform_Handle, runtime.default_allocator())
    }
    append(&w.destroy_queue, tH)
}

// Destroys every object transform_destroy_later queued, in queue order. The
// frame tick runs it after its last stage. An object queued while the queue
// runs (by a @(comp_on_destroy) proc) goes in the same pass. An object already
// gone, with its parent or by a direct destroy, is skipped.
transform_destroy_pending :: proc() {
    w := ctx_world()
    for i := 0; i < len(w.destroy_queue); i += 1 {
        transform_destroy(w.destroy_queue[i])
    }
    clear(&w.destroy_queue)
}

// Drops the queue without destroying: Stop and quit take every object down
// on their own. An object that stays (a scene the run did not load) loses its
// mark, so it can be queued again.
_destroy_queue_drop :: proc(w: ^World) {
    for tH in w.destroy_queue {
        if t := pool_get(&w.transforms, Handle(tH)); t != nil do t.destroy = false
    }
    clear(&w.destroy_queue)
}
