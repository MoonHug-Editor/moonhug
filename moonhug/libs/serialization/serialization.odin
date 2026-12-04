package serialization

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:encoding/json"
import "core:encoding/uuid"
import strings "core:strings"
import core "moonhug:libs/core"
import "moonhug:libs/log"

TYPE_GUID_KEY :: "__type_guid"

BeforeSerializeProc :: proc(ptr: rawptr, tid: typeid, is_cleanup: bool)
AfterDeserializeProc :: proc(ptr: rawptr, tid: typeid)

// Runs a proc on every value of one type around its serialization.
//
// `type` selects the type and `priority` decides which of two procs is used.
// The proc takes the value's pointer, its typeid and `is_cleanup`: false right
// before the value is written, true right after, so it can prepare the value
// and then undo the preparation.
@(reserved)
@(extension_point={attribute="before_serialize", target="proc", fields="type priority"})
mapBeforeSerialize: map[typeid]BeforeSerializeProc
// Runs a proc on every value of one type right after it is read from a file, to
// rebuild what the file does not store.
//
// `type` selects the type and `priority` decides which of two procs is used.
// The proc takes the value's pointer and its typeid. Both hooks run for asset
// files and for copy and paste, not for scene components. A package's procs
// register from its own generated serialization_hooks_generated.odin, so a
// plugin can declare them (plugin_example's spawn_table.odin).
@(reserved)
@(extension_point={attribute="after_deserialize", target="proc", fields="type priority"})
mapAfterDeserialize: map[typeid]AfterDeserializeProc

@(phase={key=SerializationInit, order=-200})
init :: proc() {
	@(static) done := false
	if done do return
	done = true
	_hook_maps_ensure()
}

// The priority each registered hook came with, to settle two hooks for one
// type.
@(private = "file")
_before_priority: map[typeid]int
@(private = "file")
_after_priority: map[typeid]int

// The hook maps live for the program. Registrations arrive at @(init), before
// any phase runs, so the maps are made on first use.
@(private = "file")
_hook_maps_ensure :: proc() {
	if mapBeforeSerialize != nil do return
	mapBeforeSerialize = make(map[typeid]BeforeSerializeProc, runtime.default_allocator())
	mapAfterDeserialize = make(map[typeid]AfterDeserializeProc, runtime.default_allocator())
	_before_priority = make(map[typeid]int, runtime.default_allocator())
	_after_priority = make(map[typeid]int, runtime.default_allocator())
}

// Registers the @(before_serialize) proc of one type. Each package that
// declares such procs calls this from its generated
// serialization_hooks_generated.odin at @(init). Of two procs for one type the
// higher priority wins. Two at the same priority are a conflict.
register_before_serialize :: proc(tid: typeid, p: BeforeSerializeProc, priority: int) {
	_hook_maps_ensure()
	if prev, has := _before_priority[tid]; has {
		fmt.assertf(prev != priority, "two @(before_serialize) procs for %v at priority %d: give one a higher priority", tid, priority)
		if prev > priority do return
	}
	mapBeforeSerialize[tid] = p
	_before_priority[tid] = priority
}

// Registers the @(after_deserialize) proc of one type, as
// register_before_serialize does.
register_after_deserialize :: proc(tid: typeid, p: AfterDeserializeProc, priority: int) {
	_hook_maps_ensure()
	if prev, has := _after_priority[tid]; has {
		fmt.assertf(prev != priority, "two @(after_deserialize) procs for %v at priority %d: give one a higher priority", tid, priority)
		if prev > priority do return
	}
	mapAfterDeserialize[tid] = p
	_after_priority[tid] = priority
}

Run_Before_Serialize :: proc(ptr: rawptr, tid: typeid, is_cleanup: bool) {
	if cb, ok := mapBeforeSerialize[tid]; ok {
		cb(ptr, tid, is_cleanup)
	}
}

Run_After_Deserialize :: proc(ptr: rawptr, tid: typeid) {
	if cb, ok := mapAfterDeserialize[tid]; ok {
		cb(ptr, tid)
	}
}

load_from_file :: proc(filepath: string) -> (file_data: any, ok: bool) {
    // Validate filepath
    if filepath == "" || len(filepath) < 5 {
        log.error(fmt.tprintf("Invalid filepath: %s", filepath))
        return any{}, false
    }

    // Read file
    data, read_ok := os.read_entire_file(filepath, context.allocator)
    if read_ok != nil {
        log.error(fmt.tprintf("Failed to read file: %s", filepath))
        return any{}, false
    }
    defer delete(data)
    file_data, ok = load_from_bytes(data)
    if ok do log.info(fmt.tprintf("Loaded from %s", filepath))
    return
}

// The marshaled object `object` with `__type_guid` as its first member. An
// object with no members, a struct whose fields are all `json:"-"` or that
// has none, gets the guid alone.
@(private)
_write_with_type_guid :: proc(b: ^strings.Builder, guid_str: string, object: []byte) {
    assert(len(object) >= 2 && object[0] == '{', "an asset marshals to a JSON object")
    strings.write_string(b, "{\n  \"")
    strings.write_string(b, TYPE_GUID_KEY)
    strings.write_string(b, "\": \"")
    strings.write_string(b, guid_str)
    strings.write_byte(b, '"')
    members := strings.trim_left_space(string(object[1:]))
    if members == "}" {
        strings.write_string(b, "\n}")
        return
    }
    strings.write_string(b, ",\n  ")
    strings.write_string(b, members)
}

// An asset from the bytes its file holds: the type its `__type_guid` names,
// zeroed, with the bytes read over the type's reset defaults. The same for a
// file and for a sub-asset another file holds.
load_from_bytes :: proc(data: []byte) -> (file_data: any, ok: bool) {
    // Parse JSON
    json_data, err := json.parse(data)
    if err != nil {
        log.error(fmt.tprintf("Failed to parse JSON: %v", err))
        return any{}, false
    }
    defer json.destroy_value(json_data)

    // Extract root object
    root, ok_root := json_data.(json.Object)
    if !ok_root {
        log.error("JSON root is not an object")
        return any{}, false
    }

    // Get __typ_guid from root (inside object, no "data" wrapper)
    guid_value, ok_guid := root[TYPE_GUID_KEY]
    if !ok_guid {
        log.error("Missing __typ_guid field")
        return any{}, false
    }

    guid_str, ok_guid_str := guid_value.(json.String)
    if !ok_guid_str {
        log.error("__typ_guid is not a string")
        return any{}, false
    }

    guid, guid_parse_err := uuid.read(guid_str)
    if guid_parse_err != nil {
        log.error(fmt.tprintf("Invalid UUID in __type_guid: %s", guid_str))
        return any{}, false
    }

    // A type no installed plugin declares: the asset's plugin is missing.
    if _, known := core.get_typeid_by_guid_ok(guid); !known {
        log.error(fmt.tprintf("Unknown __typ_guid %s: no installed plugin declares this asset type", guid_str))
        return any{}, false
    }
    // Zeroed, then the file over the type's reset defaults: a field the file
    // lacks keeps its default.
    instance := core.create_zero_instance_by_guid(guid)
    unmarshal_err := core.unmarshal_over_reset_object(data, root, instance.data, instance.id, json.DEFAULT_SPECIFICATION, context.allocator)
    if unmarshal_err != nil {
        log.error(fmt.tprintf("Failed to unmarshal JSON: %v", unmarshal_err))
        core.unmarshal_error_free(unmarshal_err)
        // What the fields read so far own, then the instance itself.
        core.type_cleanup_by_typeid(instance.id, instance.data)
        free(instance.data)
        return any{}, false
    }

    core.type_on_validate_by_typeid(instance.id, instance.data)
    result := instance
    if cb, ok := mapAfterDeserialize[result.id]; ok {
        cb(result.data, result.id)
    }
    return result, true
}

// write_asset_to_path writes a default asset (guid + marshaled data) to file_path. Used by Create Asset menu.
write_asset_to_path :: proc(file_path: string, guid: uuid.Identifier, data: any) -> bool {
    if file_path == "" || len(file_path) < 5 {
        log.error("write_asset_to_path: invalid file path")
        return false
    }
    if cb, ok := mapBeforeSerialize[data.id]; ok {
        cb(data.data, data.id, false)
    }
    opts := json.Marshal_Options{
        spec    = .JSON,
        pretty  = true,
        use_spaces = true,
        spaces  = 2,
    }
    raw_bytes, marshal_err := json.marshal(data, opts)
    if marshal_err != nil {
        log.error(fmt.tprintf("write_asset_to_path: JSON marshal failed: %v", marshal_err))
        return false
    }
    data_bytes := core.json_canonicalize_floats(raw_bytes)
    delete(raw_bytes)
    defer delete(data_bytes)
    if cb, ok_cb := mapBeforeSerialize[data.id]; ok_cb {
        cb(data.data, data.id, true)
    }
    guid_str := uuid.to_string(guid)
    defer delete(guid_str)
    builder := strings.builder_make()
    defer strings.builder_destroy(&builder)
    _write_with_type_guid(&builder, guid_str, data_bytes)
    full_json := strings.to_string(builder)
    if write_err := os.write_entire_file(file_path, transmute([]byte)full_json); write_err != nil {
        log.error(fmt.tprintf("write_asset_to_path: failed to write %s", file_path))
        return false
    }
    log.info(fmt.tprintf("Created asset: %s", file_path))
    return true
}

save_to_file :: proc(filepath: string, file_data: any) -> bool {
    if filepath == "" || len(filepath) < 5 {
        log.error(fmt.tprintf("Invalid filepath: %s", filepath))
        return false
    }

    tid := file_data.id
    if cb, ok := mapBeforeSerialize[tid]; ok {
        cb(file_data.data, tid, false)
    }

    guid := core.get_guid_by_typeid(tid)

    opts := json.Marshal_Options{
        spec    = .JSON,
        pretty  = true,
        use_spaces = true,
        spaces  = 2,
    }
    raw_bytes, marshal_err := json.marshal(file_data, opts)
    if marshal_err != nil {
        log.error(fmt.tprintf("JSON marshal failed: %v", marshal_err))
        return false
    }
    data_bytes := core.json_canonicalize_floats(raw_bytes)
    delete(raw_bytes)
    defer delete(data_bytes)
    if cb, ok := mapBeforeSerialize[tid]; ok {
        cb(file_data.data, tid, true)
    }

    guid_str := uuid.to_string(guid)
    defer delete(guid_str)
    builder := strings.builder_make()
    defer strings.builder_destroy(&builder)
    _write_with_type_guid(&builder, guid_str, data_bytes)

    full_json := strings.to_string(builder)

    if write_err := os.write_entire_file(filepath, transmute([]byte)full_json); write_err != nil {
        log.error(fmt.tprintf("Failed to write file: %s", filepath))
        return false
    }

    log.info(fmt.tprintf("Saved successfully to %s", filepath))
    return true
}

// An asset as the text its file would hold, `__type_guid` first: what
// save_to_file writes. On `allocator`. For a sub-asset another file holds.
save_to_text :: proc(file_data: any, allocator := context.temp_allocator) -> (text: string, ok: bool) {
    tid := file_data.id
    if cb, has := mapBeforeSerialize[tid]; has do cb(file_data.data, tid, false)
    raw_bytes, marshal_err := json.marshal(file_data, {spec = .JSON}, context.temp_allocator)
    if cb, has := mapBeforeSerialize[tid]; has do cb(file_data.data, tid, true)
    if marshal_err != nil || len(raw_bytes) < 2 do return "", false
    data_bytes := core.json_canonicalize_floats(raw_bytes, context.temp_allocator)
    guid_str := uuid.to_string(core.get_guid_by_typeid(tid), context.temp_allocator)
    body := string(data_bytes[1:])
    sep := strings.has_prefix(body, "}") ? "" : ","
    return strings.concatenate({`{"`, TYPE_GUID_KEY, `":"`, guid_str, `"`, sep, body}, allocator), true
}
