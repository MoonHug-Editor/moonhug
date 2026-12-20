package engine

// Runtime component registry: lets packages OUTSIDE engine (app, plugins)
// define components without engine importing them. A package registers a
// Component_Desc per component (prebuild generates those registrations); the
// engine then stores instances in per-World ext pools and serializes them as
// guid-tagged blob records (Ext_Component_Record) in scene files.
//
// On-disk identity is the component's type GUID — NEVER TypeKey, whose numeric
// value shifts whenever the set of types changes.
//
// Everything json/reflection-shaped is handled generically here via the desc's
// typeid; only pool instantiation and lifecycle thunks are generated per
// component (they need the concrete type at compile time).

import "base:runtime"
import "core:encoding/json"
import "core:encoding/uuid"
import "core:fmt"
import "core:mem"
import "core:slice"
import "core:strings"
import "moonhug:libs/log"

Component_Desc :: struct {
	type_key:  TypeKey,
	type_guid: uuid.Identifier,
	tid:       typeid, // component type T
	ptr_tid:   typeid, // ^T — unmarshal needs a pointer-typed any

	// storage thunks (instantiated per World)
	pool_create:  proc() -> rawptr,
	pool_destroy: proc(pool: rawptr),
	make_entry:   proc(pool: rawptr) -> Pool_Entry,
	each_alive:   proc(pool: rawptr, fn: proc(key: TypeKey, comp: rawptr)),

	// The game's lifecycle hooks, nil = none: @(comp_awake),
	// @(comp_on_destroy), @(comp_on_enable), @(comp_on_disable)
	// (component_lifecycle.odin). type_reset_T, type_cleanup_T and type_on_validate_T are
	// not here: the type tables (core/type_lifecycle.odin) hold them for
	// every @(typ_guid) type, filled by register_type_guids.
	awake:       proc(comp: rawptr),
	on_destroy:  proc(comp: rawptr),
	on_enable:   proc(comp: rawptr),
	on_disable:  proc(comp: rawptr),
	// The physics contact hooks (physics_hooks.odin), nil = none.
	on_collision_enter: Physics_Hook_Proc,
	on_collision_exit:  Physics_Hook_Proc,
	on_trigger_enter:   Physics_Hook_Proc,
	on_trigger_exit:    Physics_Hook_Proc,
	on_joint_break:     Joint_Break_Proc,

	// Capability tags a reference field can name with `ref:"@Tag"` instead of
	// a type: every registered component carrying the tag is a valid target.
	// Declared on the component (`@(component={ref_tags="Output"})`), so a
	// plugin adds its own types to a field it never sees, and a disabled
	// plugin's types drop out of the picker with the plugin. The registry owns
	// the slice (component_register clones it); the strings are literals.
	ref_tags: []string,
}

// Every registered component carrying `tag`. Registration is per package at
// load, so this reads the live registry rather than any generated table — the
// set follows which plugins are actually present.
component_keys_with_ref_tag :: proc(tag: string, allocator := context.temp_allocator) -> []TypeKey {
	out := make([dynamic]TypeKey, allocator)
	for &desc, key in component_registry {
		if desc.tid == nil do continue
		for t in desc.ref_tags {
			if t == tag {
				append(&out, key)
				break
			}
		}
	}
	return out[:]
}

// Serialized external components are plain component objects (same shape as
// the typed arrays: base local_id/enabled + fields) carrying one extra key,
// EXT_TYPE_KEY, holding the component's type GUID (stable across builds).
// Keeping the shape identical to engine components means every JSON-level
// walker (override apply/diff/revert, lid collection) treats both the same.
EXT_TYPE_KEY :: "__type"

// TypeKey is a dense generated enum, so the registry is an array — every
// component lookup is an index, never a map hash. A slot with tid == nil is
// unregistered. The guid index stays a map (guids are not dense).
component_registry: [TypeKey]Component_Desc
_component_registry_by_guid: map[uuid.Identifier]TypeKey

// Makes a struct a component: pooled in every world, attached to transforms,
// saved in scenes and listed in Add Component.
//
// `menu` is its path in the Component menu ("Rendering/Camera"). `ref_tags`
// names capability tags that a `has:"@Tag"` reference field matches, and `max`
// caps the pool. `icon` names the glyph on its inspector header, an ICON_MD_
// constant of moonhug:editor/icons without the prefix ("LIGHTBULB"). The
// struct also carries @(typ_guid), its identity in scene files.
@(extension_point={attribute="component", target="type", fields="menu ref_tags max icon"})
component_register :: proc(desc: Component_Desc) {
	{
		// The registry is process-global: it must never borrow the caller's
		// allocator (the test runner hands every test a scoped tracking allocator
		// that is torn down afterwards — a registry allocated there would dangle).
		context.allocator = runtime.default_allocator()
		desc := desc
		// `ref_tags` arrives as a compound literal from the generated
		// registration proc, and a slice literal is backed by THAT proc's
		// stack. The registry outlives it, so it takes its own copy — the
		// strings inside are literals and need none. A re-registration frees
		// the copy it replaces.
		if prev := component_registry[desc.type_key].ref_tags; prev != nil do delete(prev)
		desc.ref_tags = len(desc.ref_tags) > 0 ? slice.clone(desc.ref_tags) : nil
		component_registry[desc.type_key] = desc
		_component_registry_by_guid[desc.type_guid] = desc.type_key

		if desc.awake != nil do component_awake_procs[desc.type_key] = desc.awake
		if desc.on_destroy != nil do component_on_destroy_procs[desc.type_key] = desc.on_destroy
		if desc.on_enable != nil do component_on_enable_procs[desc.type_key] = desc.on_enable
		if desc.on_disable != nil do component_on_disable_procs[desc.type_key] = desc.on_disable
		_physics_hooks_register(desc)
	}

	// Outside the override block: pools belong to the WORLD and must be
	// allocated under the caller's allocator — world destroy frees them under
	// that same one (a default-heap pool makes the editor's debug tracking
	// allocator panic with a bad free at shutdown).
	if c := ctx_get(); c != nil && c.world != nil {
		_world_ensure_ext_pool(c.world, desc)
	}
}

@(private = "file")
_ext_pool_free :: proc(pool: rawptr) {
	free(pool)
}

Component_Hooks :: struct {
	awake:              proc(comp: rawptr),
	on_destroy:         proc(comp: rawptr),
	on_enable:          proc(comp: rawptr),
	on_disable:         proc(comp: rawptr),
	on_collision_enter: Physics_Hook_Proc,
	on_collision_exit:  Physics_Hook_Proc,
	on_trigger_enter:   Physics_Hook_Proc,
	on_trigger_exit:    Physics_Hook_Proc,
	on_joint_break:     Joint_Break_Proc,
	ref_tags:           []string,
}

// Generic registration helper used by generated component files: wires the
// concrete Pool(T, N) storage thunks and optional lifecycle/physics hooks once
// instead of repeating 4 closures per component in every plugin.
component_register_type :: proc($T: typeid, $KEY: TypeKey, guid: uuid.Identifier, $N: int, hooks: Component_Hooks = {}) {
	component_register(Component_Desc{
		type_key           = KEY,
		type_guid          = guid,
		tid                = typeid_of(T),
		ptr_tid            = typeid_of(^T),
		pool_create        = proc() -> rawptr { p := new(Pool(T, N)); pool_init(p); return p },
		pool_destroy       = _ext_pool_free,
		make_entry         = proc(pool: rawptr) -> Pool_Entry { return pool_make_entry(cast(^Pool(T, N))pool) },
		each_alive         = proc(pool: rawptr, fn: proc(key: TypeKey, comp: rawptr)) {
			it := pool_iterator(cast(^Pool(T, N))pool)
			for data, _ in pool_next(&it) do fn(KEY, data)
		},
		awake              = hooks.awake,
		on_destroy         = hooks.on_destroy,
		on_enable          = hooks.on_enable,
		on_disable         = hooks.on_disable,
		on_collision_enter = hooks.on_collision_enter,
		on_collision_exit  = hooks.on_collision_exit,
		on_trigger_enter   = hooks.on_trigger_enter,
		on_trigger_exit    = hooks.on_trigger_exit,
		on_joint_break     = hooks.on_joint_break,
		ref_tags           = hooks.ref_tags,
	})
}

// Instantiate the desc's pool in this world (idempotent). Registration order
// and world creation order are decoupled: w_init ensures pools for descs
// registered before the world existed, component_register for the current one.
_world_ensure_ext_pool :: proc(w: ^World, desc: Component_Desc) {
	if w.ext_pools[desc.type_key] != nil do return
	pool := desc.pool_create()
	w.ext_pools[desc.type_key] = pool
	w.pool_table[desc.type_key] = desc.make_entry(pool)
	// collect_fn stays nil: world_pool_collect falls back to the generic blob
	// path for registered external components.
}

// Called from generated w_init.
_w_init_ext_pools :: proc(w: ^World) {
	for desc in component_registry {
		if desc.tid == nil do continue
		_world_ensure_ext_pool(w, desc)
	}
}

// Called from generated world_destroy_all.
_world_destroy_ext :: proc(w: ^World) {
	for desc, key in component_registry {
		if desc.tid == nil do continue
		pool := w.ext_pools[key]
		if pool == nil do continue
		if desc.each_alive != nil do desc.each_alive(pool, component_on_destroy)
		if desc.pool_destroy != nil do desc.pool_destroy(pool)
		w.ext_pools[key] = nil
		w.pool_table[key] = {}
	}
}

// True in a game binary (standalone_prepare sets it): a component of a type
// the game does not know stops it. The editor and the tests keep the record
// and go on, since there a plugin can be uninstalled under a scene.
unknown_component_stops: bool

_ext_desc_for_value :: proc(v: json.Value) -> (Component_Desc, bool) {
	obj, is_obj := v.(json.Object)
	if !is_obj do return {}, false
	tv, has_type := obj[EXT_TYPE_KEY]
	if !has_type do return {}, false
	guid_str, is_str := tv.(json.String)
	if !is_str do return {}, false
	guid, gerr := uuid.read(string(guid_str))
	if gerr != nil do return {}, false
	key, has := _component_registry_by_guid[guid]
	if !has {
		fmt.printfln("[Scene] unknown external component type %s (not registered) — skipped", string(guid_str))
		return {}, false
	}
	return component_registry[key], true
}

// json.Value -> typed component memory (ptr must point at a zeroed T of
// desc.tid). Zero → type_reset_T → JSON → type_on_validate_T: absent keys keep the
// type's reset default while the Serialization setting is on, and on_validate
// makes the result consistent (plugins/engine/docs/Components.md, "Missing
// fields and reset defaults").
// nil when the record parsed, else what the parser objected to.
_ext_value_into :: proc(desc: Component_Desc, v: json.Value, ptr: rawptr) -> json.Unmarshal_Error {
	if err := unmarshal_value_over_reset(v, ptr, desc.tid); err != nil do return err
	type_on_validate(desc.type_key, ptr)
	return nil
}

// typed component memory -> fresh json.Value.
_ext_value_from :: proc(desc: Component_Desc, ptr: rawptr) -> (json.Value, bool) {
	bytes, merr := json.marshal(any{ptr, desc.tid}, {spec = .JSON}, context.temp_allocator)
	if merr != nil do return nil, false
	v, perr := json.parse(bytes, .JSON, true)
	if perr != nil do return nil, false
	return v, true
}

// Save path: world_pool_collect fallback for external components.
_ext_collect_component :: proc(desc: Component_Desc, comp: rawptr, sf: ^SceneFile) {
	v, ok := _ext_value_from(desc, comp)
	if !ok do return
	_ext_value_stamp_type(&v, desc)
	append(&sf.components, v)
}

// Add EXT_TYPE_KEY to a freshly parsed component object. Key and value are
// allocated so json.destroy_value can free them like any parsed member.
_ext_value_stamp_type :: proc(v: ^json.Value, desc: Component_Desc) {
	obj, is_obj := v.(json.Object)
	if !is_obj do return
	key := strings.clone(EXT_TYPE_KEY)
	obj[key] = json.String(uuid.to_string(desc.type_guid))
	v^ = obj
}

// Load path: create pool instances for every component record. Returns
// local_id -> handle (temp allocator). Records whose guid has no registered
// desc are STASHED on `s` (when given) instead of dropped — they re-emit on
// save so a binary without that package can't destroy the data
// (Unity's missing-script behavior). Nested-prefab
// loads pass s == nil here: their records live in the prefab FILE, which host
// saves never rewrite.
// `transforms` maps the file's transform lids to the handles just created,
// so a record that cannot be read names its object.
_scene_load_ext_components :: proc(sf: ^SceneFile, s: ^Scene = nil, transforms: map[Local_ID]Handle = nil) -> map[Local_ID]Handle {
	w := ctx_world()
	out := make(map[Local_ID]Handle, context.temp_allocator)
	for &v in sf.components {
		desc, ok := _ext_desc_for_value(v)
		if !ok {
			// A game holds only the plugins its build names, so a type it does
			// not know is a plugin left out of the build. It stops here, with
			// the type and the scene, and does not run without the component.
			if unknown_component_stops {
				guid := "?"
				if obj, is_obj := v.(json.Object); is_obj {
					if tv, has := obj[EXT_TYPE_KEY]; has {
						if gs, is_str := tv.(json.String); is_str do guid = string(gs)
					}
				}
				owner, _, _ := _ext_record_owner(sf, v)
				file := "a nested prefab"
				if s != nil {
					file = s.path
					if file == "" do file = fmt.tprintf("the scene %s", uuid.to_string(uuid.Identifier(s.asset_guid), context.temp_allocator))
				}
				fmt.panicf("[Scene] %q in %s holds a component of type %s, which this game does not know. The plugin that declares it is not in this build: add it to dependencies_custom in the game package's mh_plugin.json", owner, file, guid)
			}
			_stash_unknown_component(sf, s, v)
			continue
		}
		_world_ensure_ext_pool(w, desc)
		handle, ptr := world_pool_create(w, desc.type_key)
		if ptr == nil do continue
		if err := _ext_value_into(desc, v, ptr); err != nil {
			// The type IS registered but the record won't parse into it
			// (corrupt/incompatible field). Dropping it silently loses data on
			// the next save — preserve it verbatim exactly like an unknown type.
			// Named so it can be found: the type, the object and the file.
			owner, owner_lid, lid := _ext_record_owner(sf, v)
			file := s != nil ? s.path : "a nested prefab"
			items := make([dynamic]log.Item, context.temp_allocator)
			if h, has := transforms[owner_lid]; has do append(&items, log.Item{label = owner, object = Transform_Handle(h)})
			if s != nil && !asset_guid_is_empty(s.asset_guid) do append(&items, log.Item{label = file, asset = s.asset_guid})
			log.errorf("[Scene] %v on %q (component lid %d) in %s cannot be read: %v. The record is kept as it is and not loaded, so fix the file or the type", desc.tid, owner, lid, file, err, items = items[:])
			world_pool_destroy(w, handle)
			_stash_unknown_component(sf, s, v)
			continue
		}
		base := cast(^CompData)ptr
		out[base.local_id] = handle
	}
	return out
}

// The transform whose components list holds the record's lid: its name and
// lid, and the record's lid. "?" and 0 for a record no transform lists.
@(private = "file")
_ext_record_owner :: proc(sf: ^SceneFile, v: json.Value) -> (owner: string, owner_lid, lid: Local_ID) {
	owner = "?"
	obj, is_obj := v.(json.Object)
	if !is_obj do return
	lid_ok: bool
	lid, lid_ok = _json_local_id_of(obj)
	if !lid_ok do return
	for &tr in sf.transforms {
		for c in tr.components do if c.local_id == lid do return tr.name, tr.local_id, lid
	}
	return
}

// Preserve an unresolvable record: clone it plus the lid of the transform
// whose components list references it. Records with no owner in the file are
// orphans and stay dropped.
_stash_unknown_component :: proc(sf: ^SceneFile, s: ^Scene, v: json.Value) {
	if s == nil do return
	obj, is_obj := v.(json.Object)
	if !is_obj do return
	lid, lid_ok := _json_local_id_of(obj)
	if !lid_ok || lid == 0 do return
	for &tr in sf.transforms {
		for c in tr.components {
			if c.local_id != lid do continue
			guid_str := "?"
			if tv, has := obj[EXT_TYPE_KEY]; has {
				if gs, is_str := tv.(json.String); is_str do guid_str = string(gs)
			}
			log.warningf("[Scene] Unknown component type %s (lid %d) — preserved, not loaded (package missing?)", guid_str, lid)
			append(&s.unknown_components, Unknown_Component{
				owner_lid = tr.local_id,
				local_id  = lid,
				value     = json.clone_value(v),
			})
			return
		}
	}
}

_ext_set_owner :: proc(w: ^World, h: Handle, owner: Transform_Handle) {
	ptr := world_pool_get(w, h)
	if ptr != nil do (cast(^CompData)ptr).owner = owner
}

_ext_resolve_refs :: proc(w: ^World, h: Handle, s: ^Scene, file_local: ^map[Local_ID]Handle = nil) {
	if !_type_key_valid(h.type_key) do return
	desc := component_registry[h.type_key]
	if desc.tid == nil do return
	ptr := world_pool_get(w, h)
	if ptr != nil do _resolve_refs_in_value(ptr, type_info_of(desc.tid), s, file_local)
}

// Remap support for scene paste/instantiate. Records are round-tripped through
// a typed temp instance so local_ids AND Ref_Local/Ref fields inside the blob
// go through the exact machinery typed components use. Two phases because the
// generated remap assigns new ids for all objects first (transform component
// lists need them) and rewrites refs last, when the remap table is complete.
_Ext_Remap_Temp :: struct {
	desc: Component_Desc,
	ptr:  rawptr,
	val:  ^json.Value,
}

_scene_file_remap_ext_begin :: proc(sf: ^SceneFile, s: ^Scene, remap: ^map[Local_ID]Local_ID, mapper: proc(user: rawptr, old: Local_ID) -> Local_ID = nil, user: rawptr = nil) -> [dynamic]_Ext_Remap_Temp {
	temps := make([dynamic]_Ext_Remap_Temp, context.temp_allocator)
	for &v in sf.components {
		desc, ok := _ext_desc_for_value(v)
		if !ok do continue
		ti := type_info_of(desc.tid)
		ptr, aerr := mem.alloc(ti.size, ti.align) // zero-initialized
		if aerr != nil do continue
		if _ext_value_into(desc, v, ptr) != nil {
			mem.free(ptr)
			continue
		}
		base := cast(^CompData)ptr
		new_id := _remap_new_id(s, mapper, user, base.local_id)
		remap[base.local_id] = new_id
		base.local_id = new_id
		append(&temps, _Ext_Remap_Temp{desc = desc, ptr = ptr, val = &v})
	}
	return temps
}

_scene_file_remap_ext_finish :: proc(temps: [dynamic]_Ext_Remap_Temp, remap: ^map[Local_ID]Local_ID) {
	for &t in temps {
		_remap_refs_in_value(t.ptr, type_info_of(t.desc.tid), remap)
		if v, ok := _ext_value_from(t.desc, t.ptr); ok {
			_ext_value_stamp_type(&v, t.desc)
			json.destroy_value(t.val^)
			t.val^ = v
		}
		type_cleanup(t.desc.type_key, t.ptr)
		mem.free(t.ptr)
	}
}

// Called from generated scene_file_destroy.
_scene_file_destroy_ext :: proc(sf: ^SceneFile) {
	for &v in sf.components {
		json.destroy_value(v)
	}
	delete(sf.components)
}

// Rewrite each component record through its registered type: parse into the
// typed struct (missing keys take the type's reset default), then re-marshal. The result has
// the SAME field set the LIVE struct produces on save, so an override diff of
// (normalized prefab base) vs (live content) never fires on fields the prefab
// file simply omitted (a field added to a component after the prefab was
// authored). Records whose type isn't registered pass through untouched.
// Returns fresh bytes on the temp allocator; nil bytes leaves the input unusable.
_normalize_component_records :: proc(raw: []byte, allocator := context.temp_allocator) -> ([]byte, bool) {
	// Everything below allocates on temp: the parsed tree and every rewritten
	// record are transient, freed together by the frame's free_all — no manual
	// destroy_value (mixing temp/default frees is what triggers bad-free).
	prev := context.allocator
	context.allocator = context.temp_allocator
	defer context.allocator = prev

	root, perr := json.parse(raw, .JSON, true)
	if perr != nil do return nil, false
	obj, is_obj := root.(json.Object)
	if !is_obj do return nil, false
	comps_val, has := obj["components"]
	if !has {
		out, merr := json.marshal(root, {spec = .JSON}, allocator)
		return out, merr == nil
	}
	arr, is_arr := comps_val.(json.Array)
	if !is_arr {
		out, merr := json.marshal(root, {spec = .JSON}, allocator)
		return out, merr == nil
	}

	for &rec, i in arr {
		desc, ok := _ext_desc_for_value(rec)
		if !ok do continue // unknown type: leave verbatim
		ti := type_info_of(desc.tid)
		ptr, aerr := mem.alloc(ti.size, ti.align) // zero, temp-allocated
		if aerr != nil do continue
		// Match the LOAD path exactly (world_pool_create yields a zeroed slot,
		// then _ext_value_into fills absent keys with reset defaults), so a
		// field absent from the file compares equal to the live struct's.
		if _ext_value_into(desc, rec, ptr) != nil do continue // corrupt: leave verbatim
		nv, nok := _ext_value_from(desc, ptr)
		if !nok do continue
		_ext_value_stamp_type(&nv, desc)
		arr[i] = nv // old rec is temp too; freed with the tree
	}
	obj["components"] = arr

	out, merr := json.marshal(json.Value(obj), {spec = .JSON}, allocator)
	return out, merr == nil
}
