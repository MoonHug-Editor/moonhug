package animation_editor

// Clips inside a model (plugins/animation/docs/assets/AnimationClip.md "Clips inside a model"): what this package adds
// to the editor's model rows.
//
// - The selected clip's section in the Project Inspector: its settings, or a
//   remap for a clip the model no longer has.
// - The sampler that poses the editor's clip rig, for the clip preview and
//   clip thumbnails (subassets.clip_sampler).
// - The live preview of an edited .anim document, so an undone or redone
//   clip reaches the clip cache (clip_doc_preview).
//
// The clip rows themselves come from the model provider in
// plugins/engine/editor/mesh_editor, which lists parts and clips. A clip row drags as
// (model guid, clip id), which a clip field turns back into the clip's own
// guid (property_drawer_asset_guid.odin), so a clip is assigned straight from
// the model without extracting anything.

import "base:runtime"
import cgltf "vendor:cgltf"
import "core:encoding/json"
import "core:encoding/uuid"
import "core:fmt"
import "core:strings"
import "moonhug:libs/serialization"
import im "moonhug:external/odin-imgui"
import "moonhug:packages/engine"
import "moonhug:editor/inspector"
import "moonhug:editor/subassets"
import "moonhug:editor/widgets"
import anim "moonhug:packages/animation"

@(phase={key=engine.Phase.EditorInit, order=1, mode=Editor})
model_clips_install :: proc() {
	subassets.clip_sampler = _sample_clip
	subassets.register_exporter("anim", _export_model_clip)
}

// A clip inside a model as a .anim of its own: its glTF animation converted
// as the model's import converts it (its scale, its namespace rule, its rest
// rows setting), with the clip's own import settings for the new file's
// .meta. The curves are the file's, before the settings: the new file's
// import applies them, as the model's does.
@(private = "file")
_export_model_clip :: proc(ref: engine.PPtr, dst: string) -> (ok: bool, settings: any) {
	index, found := engine.mesh_clip_index(ref.guid, ref.local_id)
	if !found do return false, nil
	path, pok := engine.asset_db_get_path(uuid.Identifier(ref.guid))
	if !pok do return false, nil
	path_c := strings.clone_to_cstring(path, context.temp_allocator)
	data, res := cgltf.parse_file({}, path_c)
	if res != .success do return false, nil
	defer cgltf.free(data)
	if cgltf.load_buffers({}, data, path_c) != .success do return false, nil
	if int(index) >= len(data.animations) do return false, nil

	// The clip and its settings are temp-allocated: they live until the
	// caller has written the file and its .meta, within the frame.
	context.allocator = context.temp_allocator
	clip_settings := new(anim.Animation_Clip_Settings)
	for c in engine.mesh_clips(ref.guid) do if c.id == ref.local_id {
		if s, sok := _model_clip_settings_value(ref.guid, c.id); sok {
			engine._settings_overlay(any{clip_settings, typeid_of(anim.Animation_Clip_Settings)}, s)
		}
	}
	anim.type_on_validate_Animation_Clip_Settings(clip_settings)

	scale, strip := engine.mesh_import_options(ref.guid)
	skel, _, sok := engine.gltf_skeleton(data, scale, strip)
	if !sok do return false, nil
	clip, cok := anim.animation_clip_from_gltf(data, &data.animations[index], &skel, clip_settings.keep_rest_rows)
	if !cok do return false, nil
	if !serialization.write_asset_to_path(dst, engine.get_guid_by_type_key(engine.TypeKey.AnimationClip), clip) do return false, nil
	return true, any{clip_settings, typeid_of(anim.Animation_Clip_Settings)}
}

// A model clip's settings in the model's import settings (Mesh_Clip.settings),
// as JSON.
@(private = "file")
_model_clip_settings_value :: proc(guid: engine.Asset_GUID, id: engine.Local_ID) -> (json.Value, bool) {
	path, pok := engine.asset_db_get_path(uuid.Identifier(guid))
	if !pok do return nil, false
	settings, sok := engine.asset_pipeline_get_settings(path, context.temp_allocator)
	if !sok do return nil, false
	ms, is_mesh := settings.(engine.MeshSettings)
	if !is_mesh do return nil, false
	for c in ms.clips do if c.id == id && c.settings != nil do return c.settings, true
	return nil, false
}

@(doc_on_changed={type=anim.AnimationClip})
doc_on_changed_AnimationClip :: proc(guid: engine.Asset_GUID, doc: any) {
	anim.animation_clip_preview(engine.PPtr{guid = guid}, doc.(anim.AnimationClip))
}

@(private = "file")
_sample_clip :: proc(root: engine.Transform_Handle, clip: engine.PPtr, t: f32) -> (length: f32, ok: bool) {
	c, lok := anim.animation_clip_load(clip)
	if !lok do return 0, false
	anim.animation_clip_apply(c, root, t)
	return c.length, true
}

// --- The selected clip's section in the Project Inspector -----------------------
//
// Selecting a clip under a model selects the model with that sub id, so the
// model's import settings show. This step adds, below them, the one clip's
// own settings — or, for a clip the model no longer has, a remap. Edits land in
// the model's import settings document (engine.Mesh_Clip.settings inside it,
// inspector/import_settings_docs.odin), which records them for undo, and the
// Apply button above saves the meta and reimports, which is when the bake
// picks them up. Settings live in the meta, never in the artifact, the same rule a
// standalone .anim follows.

// Typed copy of the selected clip's settings: the reflected drawer edits a
// struct, the document holds a JSON value. Re-read from the document every
// frame no widget is held, so an undo that swapped the document shows at once
// and the next edit starts from it.
@(private = "file") _clip_edit: struct {
	path:  string, // owned
	id:    engine.Local_ID,
	s:     anim.Animation_Clip_Settings,
	valid: bool,
}

//
// The copy's events are on the inspector's document allocator: the reflected
// drawer frees and allocates a typed name with the allocator in context,
// which is that one.
@(private = "file")
_clip_edit_load :: proc(path: string, clip: ^engine.Mesh_Clip) {
	context.allocator = runtime.default_allocator()
	delete(_clip_edit.path)
	_clip_edit.path = strings.clone(path)
	_clip_edit.id = clip.id
	context.allocator = inspector.doc_alloc()
	anim.type_cleanup_Animation_Clip_Settings(&_clip_edit.s)
	_clip_edit.s = {}
	if clip.settings != nil {
		engine._settings_overlay(any{&_clip_edit.s, typeid_of(anim.Animation_Clip_Settings)}, clip.settings)
	}
	anim.type_on_validate_Animation_Clip_Settings(&_clip_edit.s)
	_clip_edit.valid = true
}

// Writes the typed copy back into the meta entry as a JSON value, on the
// allocator the import settings document lives on (inspector.doc_alloc): the
// document frees the value when undo or redo replaces it, and a debug build's
// tracking allocator rejects a free of memory it never handed out.
@(private = "file")
_clip_edit_store :: proc(clip: ^engine.Mesh_Clip) {
	context.allocator = inspector.doc_alloc()
	bytes, merr := json.marshal(_clip_edit.s, {spec = .JSON}, context.temp_allocator)
	if merr != nil do return
	v, perr := json.parse(bytes, .JSON, true)
	if perr != nil do return
	if clip.settings != nil do json.destroy_value(clip.settings)
	clip.settings = v
}

@(property_drawer={type=engine.MeshSettings, order="middle"})
property_drawer_MeshSettings_clips :: proc(ctx: ^inspector.Ctx) {
	inspector.draw(ctx) // Apply + the reflected MeshSettings

	if !ctx.asset.settings do return
	if ctx.asset.sub == 0 do return
	ms := cast(^engine.MeshSettings)ctx.ptr
	idx := -1
	for c, i in ms.clips do if c.id == ctx.asset.sub { idx = i; break }
	if idx < 0 do return // a mesh part
	clip := &ms.clips[idx]

	im.Separator()
	im.SeparatorText(strings.clone_to_cstring(fmt.tprintf("Clip: %s", clip.name), context.temp_allocator))

	if clip.orphan {
		im.TextDisabled("Not in the model any more. Remap it and every reference follows.")
		if im.BeginCombo("Remap to", "choose a clip") {
			for &c, k in ms.clips {
				if c.orphan do continue
				// The index keeps two clips of one name, or of none, apart.
				if im.Selectable(fmt.ctprintf("%s##remap_%d", c.name, k)) {
					// The orphan's id is the one scenes hold, so it moves to
					// the chosen clip. That clip's own id, minted at import
					// and referenced by nothing yet, goes. Reimports match
					// clips by name, so the chosen clip keeps the id.
					c.id = clip.id
					if c.settings == nil {
						c.settings = clip.settings
						clip.settings = nil
					}
					context.allocator = inspector.doc_alloc()
					if clip.settings != nil do json.destroy_value(clip.settings)
					ordered_remove(&ms.clips, idx)
					inspector.mark_inspector_changed()
					_clip_edit.valid = false
					im.EndCombo()
					return
				}
			}
			im.EndCombo()
		}
		widgets.tooltip("Apply above to bake. The chosen clip takes this entry's id.")
		return
	}

	if !_clip_edit.valid || _clip_edit.path != ctx.asset.path || _clip_edit.id != clip.id || !im.IsAnyItemActive() {
		_clip_edit_load(ctx.asset.path, clip)
	}
	// The drawer sets the shared changed flag. Read it around this draw only,
	// and put the caller's own state back afterwards.
	outer := inspector.consume_inspector_changed()
	inspector.draw_inspector(any{&_clip_edit.s, typeid_of(anim.Animation_Clip_Settings)})
	if inspector.consume_inspector_changed() {
		_clip_edit_store(clip)
		outer = true
	}
	if outer do inspector.mark_inspector_changed()
	im.TextDisabled("Apply above to bake the clip with these settings.")
}
