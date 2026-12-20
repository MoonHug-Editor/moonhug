package engine

comp_init_base :: proc(comp: rawptr, owner: Transform_Handle) {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(owner))
    base := cast(^CompData)comp
    base.owner = owner
    base.enabled = true
    if t != nil && t.scene != nil {
        base.local_id = scene_new_lid(t.scene)
    }
}

transform_add_comp :: proc(tH: Transform_Handle, key: TypeKey) -> (Owned, rawptr) {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return {}, nil

    handle, pComp := world_pool_create(w, key)
    if pComp == nil do return {}, nil

    comp_init_base(pComp, tH)
    type_reset(key, pComp)

    base := cast(^CompData)pComp
    owned := Owned{handle = handle, local_id = base.local_id}
    if t.scene != nil && base.local_id != 0 {
        bimap_insert(&t.scene.local_ids, base.local_id, handle)
    }
    append(&t.components, owned)
    // Added on its own while the game runs: awake now. Inside a creation
    // batch the outermost creation awakes it with the rest.
    component_awake(key, pComp)
    return owned, pComp
}

// Key-based get, the primitive under the typed accessors — for generic
// machinery that works in (TypeKey, rawptr) space and callers that hoist
// the key out of a hot loop. Symmetric with transform_add_comp.
transform_get_comp_key :: proc(tH: Transform_Handle, key: TypeKey) -> (Owned, rawptr) {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return {}, nil
    owned, idx := transform_find_comp(t, key)
    if idx < 0 do return {}, nil
    return owned, world_pool_get(w, owned.handle)
}

// Typed lookup for a component whose TypeKey and pool capacity are known at
// compile time. Shared by generated transform_get_comp and per-plugin get_comp.
transform_get_ext_comp :: #force_inline proc(tH: Transform_Handle, $T: typeid, $KEY: TypeKey, $N: int) -> (Owned, ^T) {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return {}, nil
    owned, _ := transform_find_comp(t, KEY)
    if owned.handle.type_key == INVALID_TYPE_KEY do return owned, nil
    pool := cast(^Pool(T, N))w.ext_pools[KEY]
    if pool == nil do return owned, nil
    return owned, pool_get(pool, owned.handle)
}

// The generated transform_get_comp's fallback: types without a generated
// fast path (package components) resolve through the type-key registry.
// No map lookup — every Owned entry carries its TypeKey, and key -> typeid
// is an array, so one pass over the (short) component list compares typeids.
_transform_get_comp_registered :: proc(tH: Transform_Handle, $T: typeid) -> (Owned, ^T) {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return {}, nil
    for c in t.components {
        if !_type_key_valid(c.handle.type_key) do continue
        if get_typeid_by_type_key(c.handle.type_key) != T do continue
        return c, cast(^T)world_pool_get(w, c.handle)
    }
    return {}, nil
}

// The generated transform_destroy_comp's fallback, same registry contract.
_transform_destroy_comp_registered :: proc(tH: Transform_Handle, $T: typeid) {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return
    for c, idx in t.components {
        if !_type_key_valid(c.handle.type_key) do continue
        if get_typeid_by_type_key(c.handle.type_key) != T do continue
        if ptr := world_pool_get(w, c.handle); ptr != nil do component_on_destroy(c.handle.type_key, ptr)
        world_pool_destroy(w, c.handle)
        ordered_remove(&t.components, idx)
        return
    }
}

transform_get_or_add_comp :: proc(tH: Transform_Handle, $T: typeid) -> (Owned, ^T) {
    owned, pComp := transform_get_comp(tH, T)
    if pComp != nil do return owned, pComp
    key, ok := get_type_key_by_typeid(T)
    if !ok do return {}, nil
    new_owned, raw := transform_add_comp(tH, key)
    return new_owned, cast(^T)raw
}

transform_remove_comp :: proc(tH: Transform_Handle, comp_handle: Handle) {
    w := ctx_world()
    t := pool_get(&w.transforms, Handle(tH))
    if t == nil do return
    for i in 0 ..< len(t.components) {
        c := t.components[i]
        if c.handle.index == comp_handle.index && c.handle.generation == comp_handle.generation && c.handle.type_key == comp_handle.type_key {
            // An unknown component's entry has no instance (its package is
            // missing): the record goes with transform_remove_unknown_comp.
            if world_pool_valid(w, comp_handle) {
                if ptr := world_pool_get(w, comp_handle); ptr != nil do component_on_destroy(comp_handle.type_key, ptr)
                world_pool_destroy(w, comp_handle)
            }
            ordered_remove(&t.components, i)
            return
        }
    }
}

// The lifecycle tables (reset, cleanup, on_validate) are core's
// (core/type_lifecycle.odin): any @(typ_guid) type has them.

