package animation_editor

// The .anim importer (plugins/animation/docs/assets/AnimationClip.md).
//
// A clip needs no format conversion — the source is already the runtime shape —
// so this exists for its SETTINGS. Making the clip importer-backed is what puts
// wrap, frame rate, cycle offset and the trim range in the .meta instead of the
// file, which is what lets extraction rewrite a clip without losing them.
//
// The artifact is the source with the settings baked in, so the runtime reads
// one file and never opens a meta.

import "core:encoding/json"
import "core:os"
import "moonhug:packages/engine"
import "moonhug:libs/serialization"
import asset_pipeline "moonhug:editor/assets"
import "moonhug:packages/engine/editor/importers"
import "moonhug:libs/log"
import anim "moonhug:packages/animation"
import cgltf "vendor:cgltf"

_ANIM_EXTS := []string{".anim"}

@(importer)
animation_importer :: proc() -> asset_pipeline.Importer_Desc {
	return {
		name         = "animation",
		version      = 1,
		extensions   = _ANIM_EXTS,
		settings_tid = typeid_of(anim.Animation_Clip_Settings),
		run          = _import_animation,
	}
}

@(phase={key=ImportersInit, order=1, mode=Editor})
animation_importers_init :: proc() {
	@(static) done := false
	if done do return
	done = true
	// The mesh importer hands every glTF animation here, so a model's clips
	// bake to its own artifacts and need no extraction to be played.
	importers.gltf_clip_baker = bake_gltf_clip
	importers.gltf_clip_extractor = {write = _extract_gltf_clip, decorate = _play_extracted_clip}
}

// One glTF animation as a standalone .anim, for extraction: the curves only.
// Its settings live in the .meta beside it, like any .anim.
@(private = "file")
_extract_gltf_clip :: proc(data: ^cgltf.data, an: ^cgltf.animation, out_path: string) -> bool {
	clip, ok := anim.animation_clip_from_gltf(data, an)
	if !ok do return false
	return serialization.write_asset_to_path(out_path, engine.get_guid_by_type_key(engine.TypeKey.AnimationClip), clip)
}

// An Animation component playing `clip` on the root of the extracted scene.
@(private = "file")
_play_extracted_clip :: proc(root: engine.Transform_Handle, clip: engine.PPtr) {
	_, a_raw := engine.transform_add_comp(root, .Animation)
	(cast(^anim.Animation)a_raw).clip = clip
}

// One glTF animation to one clip artifact, the same bytes _import_animation
// writes for a standalone .anim, so the runtime loader reads both alike.
// `settings` is the clip's entry in the model's meta (engine.Mesh_Clip), a
// JSON value because the type is this package's. Zeroed, the entry on top,
// then on_validate: a field the entry lacks is zero, and zero means default.
bake_gltf_clip :: proc(data: ^cgltf.data, an: ^cgltf.animation, skel: ^engine.Gltf_Skeleton, settings: json.Value, out_path: string) -> bool {
	// The clip is built on the temp allocator (animation_clip_from_gltf), so
	// the settings and everything the bake adds to the clip go there too, and
	// nothing of it is freed by hand.
	context.allocator = context.temp_allocator
	s: anim.Animation_Clip_Settings
	if settings != nil {
		engine._settings_overlay(any{&s, typeid_of(anim.Animation_Clip_Settings)}, settings)
	}
	anim.type_on_validate_Animation_Clip_Settings(&s)
	clip, ok := anim.animation_clip_from_gltf(data, an, skel, s.keep_rest_rows)
	if !ok do return false
	anim.animation_clip_apply_settings(&clip, s)
	return serialization.write_asset_to_path(
		out_path, engine.get_guid_by_type_key(engine.TypeKey.AnimationClip), clip)
}

@(private = "file")
_import_animation :: proc(source_path, artifact_path: string, settings: rawptr) -> bool {
	data, read_err := os.read_entire_file(source_path, context.temp_allocator)
	if read_err != nil {
		log.errorf("[Pipeline] Failed to read clip: %s", source_path)
		return false
	}

	clip: anim.AnimationClip
	if json.unmarshal(data, &clip, .JSON, context.allocator) != nil {
		log.errorf("[Pipeline] Failed to parse clip: %s", source_path)
		return false
	}
	defer anim.type_cleanup_AnimationClip(&clip)

	// Settings are absent for a clip whose meta predates them: the defaults
	// then apply, which is the clip as authored.
	s := anim.Animation_Clip_Settings{frame_rate = anim.ANIMATION_FRAME_RATE_DEFAULT}
	if settings != nil do s = (cast(^anim.Animation_Clip_Settings)settings)^
	anim.animation_clip_apply_settings(&clip, s)

	return serialization.write_asset_to_path(
		artifact_path, engine.get_guid_by_type_key(engine.TypeKey.AnimationClip), clip)
}
