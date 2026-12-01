package core

import "core:encoding/uuid"

Local_ID :: distinct i64
Asset_GUID :: distinct uuid.Identifier

asset_guid_is_empty :: proc(g: Asset_GUID) -> bool {
	return g == Asset_GUID{}
}

// Persistent pointer — survives serialization/reload
// guid == 0 is in same file (local). guid != 0 is cross-asset
@(typ_guid={guid="6f01aa67-b26e-4a23-bd37-38ef514b28bd"})
PPtr :: struct {
    local_id : Local_ID,
    guid : Asset_GUID,
}

// A reference to an asset that is loaded on demand: the export ships the
// asset, and a scene that names it in a field does not load it. Code loads
// it with asset_load(lazy.ref) and gives it back with asset_release. Written
// as `{"$lazy": <the reference>}`, so a scene's load can tell it from a
// reference to load. A field takes the `ext` tag like a PPtr field.
@(typ_guid={guid="d3fc186a-e77f-406b-b161-f74df9bb86b3"})
Lazy :: struct {
    ref: PPtr,
}

// The one key of a written Lazy. No field can have this name, so no other
// value is written in the same shape.
LAZY_KEY :: "$lazy"

// reference to local object
Ref_Local :: struct {
    local_id : Local_ID,
    handle : Handle `json:"-"`,
}

// reference to local or cross-asset object
@(typ_guid={guid="0e9cae0d-994c-4e0f-a530-a525064d8cd6"})
Ref :: struct {
    pptr: PPtr,
    handle : Handle `json:"-"`,
}

Owned :: distinct Ref_Local

// An object a reference picker lists: the handle to pick, its name, and its
// path from the root down ("Root/Foo/Bar", the owner's path for a component).
// The provider that found it owns the allocation.
Found_Object :: struct {
	handle: Handle,
	name:   string,
	path:   string,
}

// A loaded scene as undo remembers it: its session id, which an in-place
// reload (Stop after Play, revert) keeps.
// - Not a pointer: a reload frees the Scene struct, and a stale pointer can
//   match another scene allocated at the same address.
// - Not the asset guid: the same file can be loaded twice (Open Scene
//   Additive), and an unsaved scene has none.
// Every path that replaces a scene with a NEW one (open, nested edit, unload)
// purges its undo entries first, so nothing needs to find a scene across that.
Scene_Ref :: struct {
	id: u32, // Scene.session_id, 0 = no scene
}
