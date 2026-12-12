package core

import "core:fmt"
import "core:mem"
import "core:path/filepath"
import "base:runtime"
import "core:reflect"
import "core:encoding/uuid"
import "core:strconv"
import "core:strings"

Guid_Type_Map :: map[uuid.Identifier]typeid
Type_Guid_Map :: map[typeid]uuid.Identifier
Type_PointerType_Map :: map[typeid]typeid
Guid_TypeMeta_Map :: map[uuid.Identifier]TypeMeta
Typeid_TypeMeta_Map :: map[typeid]TypeMeta

guid_to_type: Guid_Type_Map
typeid_to_guid: Type_Guid_Map
guid_to_typeMeta : Guid_TypeMeta_Map
typeid_to_typeMeta : Typeid_TypeMeta_Map
typeid_to_pointerType : Type_PointerType_Map

type_key_to_typeid_arr:      [TypeKey]typeid
type_key_to_guid_arr:        [TypeKey]uuid.Identifier
type_key_to_typeMeta_arr:    [TypeKey]TypeMeta
type_key_to_pointerType_arr: [TypeKey]typeid
typeid_to_type_key_map: map[typeid]TypeKey

@(init)
_type_guid_maps_init :: proc "contextless" () {
	context = runtime.default_context()
	alloc := runtime.default_allocator()
	guid_to_type           = make(Guid_Type_Map,        alloc)
	typeid_to_guid         = make(Type_Guid_Map,        alloc)
	guid_to_typeMeta       = make(Guid_TypeMeta_Map,    alloc)
	typeid_to_typeMeta     = make(Typeid_TypeMeta_Map,  alloc)
	typeid_to_pointerType  = make(Type_PointerType_Map, alloc)
	typeid_to_type_key_map = make(map[typeid]TypeKey,   alloc)
}

_typeid_counter : u16

FieldInfo :: struct
{
    name: string,
    offset: uintptr,
    typeId: typeid,
}

TypeMeta :: struct
{
    guid: uuid.Identifier,
    typeId: typeid,
    typeU16 : u16,
    pointer_typeId: typeid,
    size: int,
    fields: [dynamic]FieldInfo,
    // Where the type is declared, "plugins/engine/camera.odin:12", repo-relative.
    // The editor's registration passes it, a game build's does not.
    source: string,
}

typeid_to_u16 :: proc($T: typeid) -> u16 {
    @static id: u16 = max(u16)
    if id == max(u16) {
        id = _typeid_counter
        _typeid_counter += 1
    }
    return id
}

generate_type_info :: proc($T: typeid) -> TypeMeta {
    return type_info_generate(T, ^T)
}

// The same from typeids alone, so one copy of the code serves every type.
type_info_generate :: proc(T, pointer: typeid) -> TypeMeta {
    alloc := runtime.default_allocator()
    info := TypeMeta{
        typeId = T,
        typeU16 = _typeid_counter,
        pointer_typeId = pointer,
        size = type_info_of(T).size,
        fields = make([dynamic]FieldInfo, alloc),
        }
    _typeid_counter += 1
    for field in reflect.struct_fields_zipped(T) {
        append(&info.fields, FieldInfo{
            name = field.name,
            offset = field.offset,
            typeId = field.type.id,
        })
    }
    return info;
}

// Gives a type a stable guid, which scene and asset files store instead of its
// name, so renaming the type breaks nothing.
//
// `guid` is the identity. `makeProcName` names the proc that makes its
// default instance. An asset type also carries @(asset).
@(extension_point={attribute="typ_guid", target="type", fields="guid makeProcName"})
register_type :: proc($T: typeid, guid: uuid.Identifier, source := "") {
    register_type_id(T, ^T, guid, source)
}

// register_type from typeids alone: `pointer` is ^T. The generated type list
// goes through this, so the registration code exists once, not once per type.
register_type_id :: proc(T, pointer: typeid, guid: uuid.Identifier, source := "") {
    if T in typeid_to_guid {
        panic("Type '?' is already registered.")
    }
    if guid in guid_to_type {
        panic("GUID '?' is already used by another type.")
    }

    guid_to_type[guid] = T
    typeid_to_guid[T] = guid
    typeMeta := type_info_generate(T, pointer)
    typeMeta.source = source
    typeid_to_typeMeta[T] = typeMeta
    guid_to_typeMeta[guid] = typeMeta
    typeid_to_pointerType[T] = pointer
}

// One type of the generated list (type_registration_generated.odin): what
// register_type, register_type_key and type_no_embed_set take, as data.
Type_Row :: struct {
    type:     typeid,
    pointer:  typeid, // ^type
    guid:     string,
    key:      TypeKey,
    source:   string,
    no_embed: bool,
}

// One register_pointer_type of the generated list: T, [2]T, [3]T, [4]T, the
// same four as [dynamic], and the pointer type of each, in that order.
Pointer_Row :: struct {
    types:    [8]typeid,
    pointers: [8]typeid,
}

// Registers one row: the type, its key, and its no_embed mark.
register_type_row :: proc(r: Type_Row) {
    register_type_id(r.type, r.pointer, uuid.read(r.guid) or_else uuid.Identifier{}, r.source)
    if r.no_embed do type_no_embed_set(r.type)
    register_type_key_id(r.type, r.key)
}

register_pointer_row :: proc(r: Pointer_Row) {
    for t, i in r.types do typeid_to_pointerType[t] = r.pointers[i]
}

// The asset types that opt out of embedded assets (`no_embed` in their
// @(asset)). Process-global: never borrows the caller's allocator.
@(private = "file")
_no_embed: map[typeid]bool

type_no_embed_set :: proc(tid: typeid) {
	context.allocator = runtime.default_allocator()
	_no_embed[tid] = true
}

type_no_embed :: proc(tid: typeid) -> bool {
	return _no_embed[tid]
}

register_pointer_type :: proc($T: typeid) {
	typeid_to_pointerType[T]                = ^T
	typeid_to_pointerType[[2]T]             = ^[2]T
	typeid_to_pointerType[[3]T]             = ^[3]T
	typeid_to_pointerType[[4]T]             = ^[4]T

	typeid_to_pointerType[[dynamic]T]       = ^[dynamic]T
	typeid_to_pointerType[[dynamic][2]T]    = ^[dynamic][2]T
	typeid_to_pointerType[[dynamic][3]T]    = ^[dynamic][3]T
	typeid_to_pointerType[[dynamic][4]T]    = ^[dynamic][4]T
}

register_type_key :: proc($T: typeid, key: TypeKey) {
    register_type_key_id(T, key)
}

register_type_key_id :: proc(T: typeid, key: TypeKey) {
    type_key_to_typeid_arr[key]      = T
    type_key_to_guid_arr[key]        = typeid_to_guid[T]
    type_key_to_typeMeta_arr[key]    = typeid_to_typeMeta[T]
    type_key_to_pointerType_arr[key] = typeid_to_pointerType[T]
    typeid_to_type_key_map[T]        = key
}

// True once register_type_guids ran. The SerializationInit dispatch asserts
// it: subscribers look type keys up (tween.register_node).
type_keys_registered :: proc() -> bool {
    return len(typeid_to_type_key_map) > 0
}

get_typeid_by_type_key :: proc(key: TypeKey) -> typeid {
    return type_key_to_typeid_arr[key]
}

get_guid_by_type_key :: proc(key: TypeKey) -> uuid.Identifier {
    return type_key_to_guid_arr[key]
}

get_typeMeta_by_type_key :: proc(key: TypeKey) -> TypeMeta {
    return type_key_to_typeMeta_arr[key]
}

get_pointerType_by_type_key :: proc(key: TypeKey) -> typeid {
    return type_key_to_pointerType_arr[key]
}

// Where a registered type is declared: the repo-relative file and the line of
// its declaration. Not ok in a game build, and for a type registered without
// a source.
type_source :: proc(T: typeid) -> (path: string, line: int, ok: bool) {
    meta, found := typeid_to_typeMeta[T]
    if !found do return
    colon := strings.last_index_byte(meta.source, ':')
    if colon <= 0 do return
    n, n_ok := strconv.parse_int(meta.source[colon + 1:])
    if !n_ok do return

    normalized, _ := filepath.replace_separators(
        meta.source[:colon],
        '/',
        context.temp_allocator,
    )
    return normalized, n, true
}

get_type_key_by_typeid :: proc(T: typeid) -> (TypeKey, bool) {
    key, ok := typeid_to_type_key_map[T]
    return key, ok
}

// A zeroed instance on context.allocator, for hydration: unmarshal_over_reset
// puts the JSON on top of the type's reset defaults. Never type_reset_T it first,
// a reset may allocate and the unmarshal would allocate over it.
create_zero_instance_by_type_key :: proc(key: TypeKey) -> any {
    tid := type_key_to_typeid_arr[key]
    ti := type_info_of(tid)
    ptr, err := mem.alloc(ti.size, ti.align)
    if err != nil {
        panic(fmt.tprintf("Failed to allocate memory for type '%v'", tid))
    }
    mem.zero(ptr, ti.size)
    return any{ ptr, tid }
}

create_zero_instance_by_guid :: proc(guid: uuid.Identifier) -> any {
    return create_zero_instance_by_type_key(_type_key_of_guid(guid))
}

// A new instance on context.allocator: zeroed, then the type's type_reset_T
// (type_lifecycle.odin) for its defaults. For a value that is new, not one
// loaded from data (create_zero_instance_* and unmarshal_over_reset).
create_instance_by_type_key :: proc(key: TypeKey) -> any {
    inst := create_zero_instance_by_type_key(key)
    type_reset(key, inst.data)
    return inst
}

create_instance_by_guid :: proc(guid: uuid.Identifier) -> any {
    return create_instance_by_type_key(_type_key_of_guid(guid))
}

@(private = "file")
_type_key_of_guid :: proc(guid: uuid.Identifier) -> TypeKey {
    tid := get_typeid_by_guid(guid)
    key, ok := typeid_to_type_key_map[tid]
    // A missing key would read as TypeKey(0), another type.
    fmt.assertf(ok, "%v has no TypeKey (register_type_key)", tid)
    return key
}

get_guid_by_typeid :: proc(T: typeid) -> uuid.Identifier {
    guid, ok := get_guid_by_typeid_ok(T)
    if !ok do panic(fmt.tprintf("Unknown GUID for T: %v", T))
    return guid
}

// The guid of `T`, false for a type without @(typ_guid).
get_guid_by_typeid_ok :: proc(T: typeid) -> (uuid.Identifier, bool) {
    if key, ok := typeid_to_type_key_map[T]; ok do return type_key_to_guid_arr[key], true
    guid, ok := typeid_to_guid[T]
    return guid, ok
}

get_typeid_by_guid :: proc(guid: uuid.Identifier) -> typeid {
    if T, ok := guid_to_type[guid]; ok {
        return T
    }
    panic(fmt.tprintf("Unknown GUID: %s", guid))
}

// Non-panicking variant for callers resolving guids from data files, where an
// unknown guid is dangling data (a removed type), not an invariant violation.
get_typeid_by_guid_ok :: proc(guid: uuid.Identifier) -> (typeid, bool) {
    T, ok := guid_to_type[guid]
    return T, ok
}

get_pointer_typeid_by_typeid :: proc(T: typeid) -> (result: typeid, ok: bool) {
    if key, key_ok := typeid_to_type_key_map[T]; key_ok {
        return type_key_to_pointerType_arr[key], true
    }
    if ptr_tid, map_ok := typeid_to_pointerType[T]; map_ok {
        return ptr_tid, true
    }
    return nil, false
}
