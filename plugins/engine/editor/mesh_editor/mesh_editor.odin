package mesh_editor

// Editor half of the engine's mesh components: the MeshFilter mesh/part
// picker and the model files' sub-asset provider (parts, clips, skeleton,
// materials, images, convex decompositions, in the project window). This is
// the ONE provider for model files: the registry
// keeps the last registration per extension, so a second provider for .glb
// silently replaces whichever ran first. Compiled into the editor binary only.

import "base:runtime"
import "core:encoding/uuid"
import "core:fmt"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "moonhug:packages/engine"
import im "moonhug:external/odin-imgui"
import "moonhug:editor/inspector"
import "moonhug:editor/subassets"
import "moonhug:editor/widgets"
import assets "moonhug:libs/assets"
import "core:os"
import ser "moonhug:libs/serialization"

_MODEL_EXTS := [?]string{".glb", ".gltf"}

_is_model_path :: proc(path: string) -> bool {
	ext := strings.to_lower(filepath.ext(path), context.temp_allocator)
	for e in _MODEL_EXTS do if ext == e do return true
	return false
}

@(provider_install)
mesh_editor_install :: proc() {
	for ext in _MODEL_EXTS {
		// A material of the model is a document shown read-only: never
		// editable, no store or save, the model's import writes it.
		subassets.register(ext, subassets.Provider{
			list     = _model_sub_assets,
			text     = _model_look_text,
			load     = _model_look_load,
			editable = proc(guid: engine.Asset_GUID) -> bool { return false },
		})
		// Its sub-assets in the asset database, for a search.
		assets.asset_db_add_indexer(ext, _index_model_sub_assets, reads_file = false)
	}
	// An image the model holds copies out as its bytes. A material copies
	// out as its document.
	for kind in ([]string{"png", "jpg"}) do subassets.register_exporter(kind, _export_model_image)
}

// A material of the model as JSON text (temp), false for any other sub-asset.
@(private = "file")
_model_look_text :: proc(ref: engine.PPtr) -> (string, bool) {
	if engine.mesh_look_type(ref.guid, ref.local_id) != "mat" do return "", false
	bytes, _, ok := engine.asset_source(engine.asset_key(ref))
	return string(bytes), ok
}

// A reference to the model's own image holds no guid in the text and the
// model's guid in the document.
@(private = "file")
_model_look_load :: proc(ref: engine.PPtr, text: string) -> (any, bool) {
	engine.asset_parse_begin(engine.asset_key(ref))
	defer engine.asset_parse_end()
	return ser.load_from_bytes(transmute([]byte)text)
}

// An image the model holds, written as the file it was inside the model.
@(private = "file")
_export_model_image :: proc(ref: engine.PPtr, dst: string) -> (ok: bool, settings: any) {
	type := engine.mesh_look_type(ref.guid, ref.local_id)
	if type == "" || type == "mat" do return false, nil
	bytes, _, read := engine.asset_source(engine.asset_key(ref))
	if !read do return false, nil
	return os.write_entire_file(dst, bytes) == nil, nil
}

// Publishes a model's sub-assets to the asset database, from the import
// settings in its .meta: what a search finds without loading the model. The
// same rows _model_sub_assets lists, each with what it is as its kind.
@(private = "file")
_index_model_sub_assets :: proc(guid: engine.Asset_GUID, path: string, data: []byte) {
	settings, ok := engine.asset_pipeline_get_settings(path, context.temp_allocator)
	if !ok do return
	ms, is_mesh := settings.(engine.MeshSettings)
	if !is_mesh do return
	list := make([dynamic]assets.Asset_Sub_Info, 0, len(ms.parts) + len(ms.clips) + len(ms.hull_sets), context.temp_allocator)
	for p in ms.parts do append(&list, assets.Asset_Sub_Info{id = p.id, name = p.name, kind = "mesh"})
	for c in ms.clips {
		name := c.orphan ? fmt.tprintf("%s (missing)", c.name) : c.name
		append(&list, assets.Asset_Sub_Info{id = c.id, name = name, kind = "anim"})
	}
	if ms.skeleton != 0 do append(&list, assets.Asset_Sub_Info{id = ms.skeleton, name = SKELETON_NAME, kind = "skeleton"})
	for m in ms.materials do append(&list, assets.Asset_Sub_Info{id = m.id, name = m.name, kind = "mat"})
	for t in ms.textures do append(&list, assets.Asset_Sub_Info{id = t.id, name = t.name, kind = t.ext})
	for st in ms.hull_sets do append(&list, assets.Asset_Sub_Info{id = st.id, name = hull_set_name(guid, st), kind = "hulls"})
	assets.asset_db_sub_assets_set(guid, list[:])
}

// The name a model's skeleton is listed under: a model has one.
SKELETON_NAME :: "Skeleton"

// Parts first, then the clips baked from the model's animations
// (engine.Mesh_Clip), then its skeleton, then its materials and the images
// it holds (engine.Mesh_Looks), then its convex decompositions
// (engine.Mesh_Hull_Set).
// An orphan clip, gone from the model but still referenced, stays listed so
// its section can remap it.
_model_sub_assets :: proc(path: string, allocator: runtime.Allocator) -> []subassets.Sub_Asset {
	guid, ok := engine.asset_db_get_guid(path)
	if !ok do return nil
	parts := engine.mesh_parts(engine.Asset_GUID(guid))
	clips := engine.mesh_clips(engine.Asset_GUID(guid))
	sets := engine.mesh_hull_sets(engine.Asset_GUID(guid))
	skeleton := engine.mesh_skeleton_id(engine.Asset_GUID(guid))
	looks := engine.mesh_looks(engine.Asset_GUID(guid))
	count := len(parts) + len(clips) + len(sets) + len(looks.materials) + len(looks.textures)
	if count == 0 && skeleton == 0 do return nil
	out := make([dynamic]subassets.Sub_Asset, 0, count + 1, allocator)
	for p in parts do append(&out, subassets.Sub_Asset{id = p.id, name = p.name})
	for c in clips {
		name := c.orphan ? fmt.aprintf("%s (missing)", c.name, allocator = allocator) : c.name
		append(&out, subassets.Sub_Asset{id = c.id, name = name, kind = "anim"})
	}
	if skeleton != 0 do append(&out, subassets.Sub_Asset{id = skeleton, name = SKELETON_NAME, kind = "skeleton"})
	for m in looks.materials do append(&out, subassets.Sub_Asset{id = m.id, name = m.name, kind = "mat"})
	for t in looks.textures do append(&out, subassets.Sub_Asset{id = t.id, name = t.name, kind = t.ext})
	for st in sets do append(&out, subassets.Sub_Asset{id = st.id, name = strings.clone(hull_set_name(engine.Asset_GUID(guid), st), allocator)})
	return out[:]
}

// A convex decomposition's name, from what it is: "Hulls 8, 0.050", the
// remesh resolution when it is not the default, and the part's name first
// when it decomposes a part. Temp-allocated.
hull_set_name :: proc(guid: engine.Asset_GUID, s: engine.Mesh_Hull_Set) -> string {
	name := fmt.tprintf("Hulls %d, %.3f", s.max_hulls, s.concavity)
	if s.remesh_resolution != engine.MESH_HULL_REMESH_DEFAULT do name = fmt.tprintf("%s, remesh %d", name, s.remesh_resolution)
	if s.part == 0 do return name
	for p in engine.mesh_parts(guid) do if p.id == s.part do return fmt.tprintf("%s %s", p.name, name)
	return fmt.tprintf("(missing part) %s", name)
}

_mesh_display :: proc(ref: engine.PPtr) -> string {
	if engine.asset_guid_is_empty(ref.guid) do return "None"
	path, pok := engine.asset_db_get_path(uuid.Identifier(ref.guid))
	if !pok do return fmt.tprintf("%v", ref.guid)
	base := filepath.stem(filepath.base(path))
	if ref.local_id == 0 do return base
	for p in engine.mesh_parts(ref.guid) {
		if p.id == ref.local_id do return fmt.tprintf("%s/%s", base, p.name)
	}
	return fmt.tprintf("%s/(missing)", base)
}

// Default fields, then the Mesh object row.
@(property_drawer={type=engine.MeshFilter, order="middle"})
property_drawer_MeshFilter_inspector :: proc(ctx: ^inspector.Ctx) {
	inspector.draw(ctx)
	mf := cast(^engine.MeshFilter)ctx.ptr
	mesh_ref_row(&mf.mesh)
}

// The Mesh object row for any component with a `mesh: PPtr` field, the
// sprites picker's shape: a flat list of every model and its parts. Dropping
// a model file assigns the whole model, dropping a part row (project window)
// the exact part. A change marks the inspector changed and records the
// instance override, as the default rows do. `tooltip` explains the row.
mesh_ref_row :: proc(ref: ^engine.PPtr, label: cstring = "Mesh", tooltip: cstring = "") {
	has_value := !engine.asset_guid_is_empty(ref.guid)
	display := _mesh_display(ref^)

	value_clicked, value_double, cleared: bool
	dropped: string
	dropped_ref: engine.PPtr
	dropped_ref_ok: bool
	if inspector.picker_field_row(label, display, has_value, &value_clicked, &cleared, &value_double, &dropped, &dropped_ref, &dropped_ref_ok) {
		im.OpenPopup("mesh_picker")
	}
	if tooltip != "" do widgets.tooltip(tooltip)
	if value_clicked && has_value {
		engine.inspector_request_ping_asset(ref.guid, ref.local_id)
	}
	if cleared {
		_set_mesh(ref, {})
	}
	if dropped != "" && _is_model_path(dropped) {
		if guid, gok := engine.asset_db_get_guid(dropped); gok {
			_set_mesh(ref, engine.PPtr{guid = engine.Asset_GUID(guid)})
		}
	}
	if dropped_ref_ok {
		// A model row carries parts AND clips. Only a part (or the whole
		// model, id 0) is a mesh.
		_, is_part := engine.mesh_part_index(dropped_ref.guid, dropped_ref.local_id)
		if path, pok := engine.asset_db_get_path(uuid.Identifier(dropped_ref.guid)); pok && _is_model_path(path) && (dropped_ref.local_id == 0 || is_part) {
			_set_mesh(ref, dropped_ref)
		}
	}

	if im.BeginPopup("mesh_picker") {
		search := inspector.picker_search_bar()
		if im.Selectable("None") {
			_set_mesh(ref, {})
		}
		im.Separator()
		if picked, ok := _mesh_picker_rows(search, ref^); ok {
			_set_mesh(ref, picked)
		}
		im.EndPopup()
	}
}

// Every model (whole) and every part, "model" or "model/part", name-filtered.
// Row IDs scope by list order, never by the reference.
_mesh_picker_rows :: proc(search: []string, current: engine.PPtr) -> (picked: engine.PPtr, ok: bool) {
	row :: proc(label: string, ref: engine.PPtr, current: engine.PPtr, search: []string, shown: ^int, picked: ^engine.PPtr, ok: ^bool) {
		if !widgets.search_match(label, search) do return
		shown^ += 1
		c_label := strings.clone_to_cstring(fmt.tprintf("%s##row_%d", label, shown^), context.temp_allocator)
		if im.Selectable(c_label, ref == current) {
			picked^ = ref
			ok^ = true
		}
	}

	paths := make([dynamic]string, context.temp_allocator)
	for path in assets.asset_db.path_to_guid {
		if _is_model_path(path) do append(&paths, path)
	}
	slice.cold_sort(paths[:])

	shown := 0
	for path in paths {
		guid, _ := engine.asset_db_get_guid(path)
		base := filepath.stem(filepath.base(path))
		row(base, engine.PPtr{guid = engine.Asset_GUID(guid)}, current, search, &shown, &picked, &ok)
		for p in engine.mesh_parts(engine.Asset_GUID(guid)) {
			if p.id == 0 do continue
			label := fmt.tprintf("%s/%s", base, p.name)
			row(label, engine.PPtr{guid = engine.Asset_GUID(guid), local_id = p.id}, current, search, &shown, &picked, &ok)
		}

	}
	if shown == 0 do im.TextDisabled("(no matches)")
	return picked, ok
}

_set_mesh :: proc(field: ^engine.PPtr, ref: engine.PPtr) {
	if field^ == ref do return
	field^ = ref
	inspector.mark_inspector_changed()
	inspector.record_nested_override(field, typeid_of(engine.PPtr), "mesh", true)
}

// --- The selected image's section in the Project Inspector ----------------------
//
// Selecting an image a model holds selects the model with that sub id, so the
// model's import settings show. This step adds, below them, the image's own
// texture settings (engine.Mesh_Texture.settings), what a texture file shows.
// Edits land in the model's import settings document, which records them for
// undo, and Apply saves the meta and reimports: max size takes effect at that
// import, the rest when the texture loads again after it.

// Typed copy of the selected image's settings, re-read from the document every
// frame no widget is held, so an undo that swapped the document shows at once.
// Its sprite list is its own, on the document's allocator (inspector.doc_alloc):
// the reflected drawer edits it with that allocator in context.
@(private = "file") _image_edit: struct {
	path:  string, // owned
	id:    engine.Local_ID,
	s:     engine.TextureSettings,
	valid: bool,
}

@(property_drawer={type=engine.MeshSettings, order="middle"})
property_drawer_MeshSettings_images :: proc(ctx: ^inspector.Ctx) {
	inspector.draw(ctx)
	if !ctx.asset.settings || ctx.asset.sub == 0 do return
	ms := cast(^engine.MeshSettings)ctx.ptr
	tex: ^engine.Mesh_Texture
	for &t in ms.textures do if t.id == ctx.asset.sub do tex = &t
	if tex == nil do return // a part, a clip or something else

	im.Separator()
	im.SeparatorText(strings.clone_to_cstring(fmt.tprintf("Image: %s", tex.name), context.temp_allocator))

	if !_image_edit.valid || _image_edit.path != ctx.asset.path || _image_edit.id != tex.id || !im.IsAnyItemActive() {
		{
			context.allocator = runtime.default_allocator()
			delete(_image_edit.path)
			_image_edit.path = strings.clone(ctx.asset.path)
		}
		_image_edit.id = tex.id
		context.allocator = inspector.doc_alloc()
		engine.type_cleanup_TextureSettings(&_image_edit.s)
		_image_edit.s = _texture_settings_clone(tex.settings, inspector.doc_alloc())
		engine.type_on_validate_TextureSettings(&_image_edit.s)
		_image_edit.valid = true
	}
	// The drawer sets the shared changed flag. Read it around this draw only,
	// and put the caller's own state back afterwards.
	outer := inspector.consume_inspector_changed()
	inspector.draw_inspector(any{&_image_edit.s, typeid_of(engine.TextureSettings)})
	if inspector.consume_inspector_changed() {
		// The document's values live on its allocator: the old ones go, a
		// copy of the edit takes their place.
		context.allocator = inspector.doc_alloc()
		engine.type_cleanup_TextureSettings(&tex.settings)
		tex.settings = _texture_settings_clone(_image_edit.s, inspector.doc_alloc())
		outer = true
	}
	if outer do inspector.mark_inspector_changed()
	im.TextDisabled("Apply above to import the image with these settings.")
}

// `s` with its sprite list and the sprites' names copied onto `allocator`.
@(private = "file")
_texture_settings_clone :: proc(s: engine.TextureSettings, allocator: runtime.Allocator) -> engine.TextureSettings {
	out := s
	out.sprites = make([dynamic]engine.Sprite_Rect, len(s.sprites), allocator)
	for r, i in s.sprites {
		out.sprites[i] = r
		out.sprites[i].name = strings.clone(r.name, allocator)
	}
	return out
}
