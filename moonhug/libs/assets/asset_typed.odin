package assets

// Reading a plain .asset file as one known type, for code that owns an asset
// type and reads it outside the asset documents: layer names, a collision
// matrix. A field the file lacks keeps its reset default (Components.md
// "Missing fields and reset defaults"). A file of another type does not load.

// Used inside the polymorphic procs only: a build that instantiates neither
// (the editor with no plugins) would otherwise see them as unused.
@(require) import "core:encoding/json"
@(require) import "core:encoding/uuid"
@(require) import "core:os"
import core "moonhug:libs/core"

// Parses `data` as a T asset. ok=false when the file names another type or
// does not parse, with nothing left allocated.
asset_parse_as :: proc(data: []u8, $T: typeid) -> (v: T, ok: bool) {
	Header :: struct {
		type_guid: string `json:"__type_guid"`,
	}
	h: Header
	if json.unmarshal(data, &h, allocator = context.temp_allocator) != nil do return {}, false
	id, id_err := uuid.read(h.type_guid)
	if id_err != nil || id != core.get_guid_by_typeid(T) do return {}, false
	if uerr := core.unmarshal_over_reset(data, &v, typeid_of(T)); uerr != nil {
		if e, is_ut := uerr.(json.Unsupported_Type_Error); is_ut do delete(e.field)
		core.type_cleanup_by_typeid(typeid_of(T), &v)
		return {}, false
	}
	return v, true
}

// Reads the asset `guid` names as a T. ok=false when the asset is missing,
// unreadable or of another type.
asset_load_as :: proc(guid: core.Asset_GUID, $T: typeid) -> (v: T, ok: bool) {
	path, has := asset_db_get_path(uuid.Identifier(guid))
	if !has do return {}, false
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return {}, false
	return asset_parse_as(data, T)
}
