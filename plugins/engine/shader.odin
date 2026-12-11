package engine

// GUID-keyed user-shader cache (plugins/engine/docs/Materials.md): artifact blobs →
// gfx.shader_register_fragment, keyed in gfx by the guid string, plus the
// reflected material property layout (name → UBO offset). Materials
// reference a shader asset via Material.custom_shader; resolution happens in
// _resolve_material, which packs Material.properties into the shader's UBO
// layout per draw. Editing the .glsl hot-reloads: the AssetDB refresh
// reimports the changed source and drops the cache entry + gfx pipelines,
// so the next draw re-registers from the fresh artifact.

import "base:runtime"
import gfx "moonhug:libs/gfx"
import "core:encoding/uuid"
import "core:strings"

Shader_Runtime :: struct {
	name:         string, // registered gfx shader-set name (owned guid string)
	block_size:   u32,    // material UBO byte size; 0 = no property block
	num_samplers: u32,    // fragment sampler slots (max binding + 1)
	// Fragment uniform slots (max binding + 1). A shader with the UI clip
	// declares the per-draw block, slot gfx.DRAW_UNIFORM_SLOT.
	num_uniform_buffers: u32,
	// It declares the UI mask texture (ui_clip.glsl `ui_clip_tex`, sampler
	// slot gfx.CLIP_SAMPLER_SLOT). gfx binds it, it is no material row.
	clip_sampler: bool,
	properties:   []Shader_Property, // owned (names too)
	textures:     []Shader_Texture,  // owned (names too); bindings 1+ are material rows
}

// The caches live for the process and are filled from whatever context
// draws first, so every proc that allocates into them or frees from them
// pins the default allocator: a cache entry made with one allocator and freed
// with another is a bad free (the tracking allocator caught it at shutdown).
shader_cache: map[Asset_GUID]Shader_Runtime
_shader_cache_ready: bool

// Guids whose GPU registration failed (gfx rejected the compiled stages). A
// failed registration is NOT retried per call: shader_load is called per
// draw. The memo clears when the source changes (asset_on_changed_shader), giving
// one retry per edit. A missing or bad artifact file (compile error, missing
// toolchain, stale format) is recorded by the artifact reader instead
// (assets._artifact_failed, cleared when the shader reimports), never here,
// so the import the reader asks for runs once and not once per frame.
@(private = "file") _shader_failed: map[Asset_GUID]bool

shader_cache_init :: proc() {
	context.allocator = runtime.default_allocator()
	shader_cache = make(map[Asset_GUID]Shader_Runtime)
	_shader_failed = make(map[Asset_GUID]bool)
	_shader_cache_ready = true
}

shader_cache_shutdown :: proc() {
	context.allocator = runtime.default_allocator()
	for _, &sr in shader_cache {
		_shader_runtime_destroy(&sr)
	}
	delete(shader_cache)
	shader_cache = nil
	asset_cache_cleared("shader")
	delete(_shader_failed)
	_shader_failed = nil
	for _, name in _fullscreen_cache do delete(name)
	delete(_fullscreen_cache)
	_fullscreen_cache = nil
	_shader_cache_ready = false
}

_shader_runtime_destroy :: proc(sr: ^Shader_Runtime) {
	delete(sr.name)
	for prop in sr.properties {
		delete(prop.name)
	}
	delete(sr.properties)
	for tex in sr.textures {
		delete(tex.name)
	}
	delete(sr.textures)
	sr^ = {}
}

// The name of the UI mask texture in a shader with the UI clip (ui_clip.glsl).
SHADER_CLIP_TEXTURE :: "ui_clip_tex"

// Takes the UI mask texture out of a shader's reflected textures: gfx binds
// it, so it is no material row. True when the shader declares it.
@(private = "file")
_shader_take_clip_texture :: proc(textures: ^[]Shader_Texture) -> bool {
	for tex, i in textures {
		if tex.name != SHADER_CLIP_TEXTURE || tex.binding != gfx.CLIP_SAMPLER_SLOT do continue
		delete(tex.name, runtime.default_allocator())
		copy(textures[i:], textures[i + 1:])
		textures^ = textures[:len(textures) - 1]
		return true
	}
	return false
}

shader_load :: proc(guid: Asset_GUID) -> (^Shader_Runtime, bool) {
	if cached, hit := &shader_cache[guid]; hit {
		return cached, true
	}
	if !_shader_cache_ready do return nil, false
	if guid in _shader_failed do return nil, false
	context.allocator = runtime.default_allocator()
	// Headless contexts (tests, scene tooling) have no GPU device.
	if gfx.device() == nil do return nil, false

	blob, header, spv, msl, properties, textures, parse_ok := _shader_artifact_load(guid)
	if !parse_ok do return nil, false

	clip_sampler := _shader_take_clip_texture(&textures)
	guid_str := uuid.to_string(uuid.Identifier(guid), context.temp_allocator)
	// A leftover registration (cache cleared without unregister) is reused.
	if !gfx.shader_exists(guid_str) {
		caster_spv, caster_msl := _shader_artifact_caster(blob, header)
		when ODIN_ARCH == .wasm32 do _, caster_msl = _shader_artifact_wgsl(blob, header)
		if !gfx.shader_register_fragment(guid_str, spv, msl, header.num_samplers, header.num_uniform_buffers, caster_spv, caster_msl, header.caster_samplers, header.caster_uniform_buffers, clip_sampler) {
			for prop in properties do delete(prop.name)
			delete(properties)
			for tex in textures do delete(tex.name)
			delete(textures)
			_shader_failed[guid] = true
			return nil, false
		}
	}
	shader_cache[guid] = Shader_Runtime{
		name         = strings.clone(guid_str),
		block_size   = header.block_size,
		num_samplers = header.num_samplers,
		num_uniform_buffers = header.num_uniform_buffers,
		clip_sampler = clip_sampler,
		properties   = properties,
		textures     = textures,
	}
	asset_cache_added("shader", guid)
	return &shader_cache[guid], true
}

shader_unload :: proc(guid: Asset_GUID) {
	context.allocator = runtime.default_allocator()
	if sr, hit := &shader_cache[guid]; hit {
		gfx.shader_unregister(sr.name)
		_shader_runtime_destroy(sr)
		delete_key(&shader_cache, guid)
		asset_cache_removed("shader", guid)
	}
	if name, hit := _fullscreen_cache[guid]; hit {
		gfx.fullscreen_unregister(name)
		delete(name)
		delete_key(&_fullscreen_cache, guid)
	}
}

// A .glsl asset as a FULLSCREEN shader (gfx.draw_fullscreen): a post effect
// or a blit, drawn over a whole target with `frag_uv` as its only input, its
// inputs as samplers at set=2 and its property block at set=3, binding=1,
// the way a material shader declares them. The same artifact the importer
// writes for any fragment shader, registered with the fullscreen vertex
// stage instead of the world one. Returns the gfx name to draw with.
// Headless contexts and a failed compile return false, the failed memo
// clears when the source changes, as for shader_load.
shader_load_fullscreen :: proc(guid: Asset_GUID) -> (name: string, ok: bool) {
	if cached, hit := _fullscreen_cache[guid]; hit do return cached, true
	context.allocator = runtime.default_allocator()
	if !_shader_cache_ready || guid in _shader_failed || gfx.device() == nil do return "", false

	_, header, spv, msl, properties, textures, parse_ok := _shader_artifact_load(guid)
	if !parse_ok do return "", false
	// The inputs a draw gives: the samplers the shader declares, the UI mask
	// texture left out (gfx binds white there).
	inputs := u32(1)
	_shader_take_clip_texture(&textures)
	for tex in textures do inputs = max(inputs, tex.binding + 1)
	for prop in properties do delete(prop.name)
	delete(properties)
	for tex in textures do delete(tex.name)
	delete(textures)

	guid_str := uuid.to_string(uuid.Identifier(guid), context.temp_allocator)
	name = strings.concatenate({"fullscreen:", guid_str})
	if !gfx.fullscreen_exists(name) {
		if !gfx.fullscreen_register(name, spv, msl, header.num_samplers, header.num_uniform_buffers, inputs) {
			delete(name)
			_shader_failed[guid] = true
			return "", false
		}
	}
	if _fullscreen_cache == nil do _fullscreen_cache = make(map[Asset_GUID]string)
	_fullscreen_cache[guid] = name
	return name, true
}

@(private = "file")
_fullscreen_cache: map[Asset_GUID]string

// The shader's artifact, read and parsed. artifact_load imports a missing one
// in the editor (needs the toolchain), reimports a stale one once, and
// reports and marks a failure once. `blob` is temp memory, properties and
// textures are owned by the caller.
@(private = "file")
_Shader_Read :: struct {
	blob:       []u8,
	header:     Shader_Artifact_Header,
	spv, msl:   []u8,
	properties: []Shader_Property,
	textures:   []Shader_Texture,
}

@(private = "file")
_shader_artifact_load :: proc(guid: Asset_GUID) -> (blob: []u8, header: Shader_Artifact_Header, spv, msl: []u8, properties: []Shader_Property, textures: []Shader_Texture, ok: bool) {
	r: _Shader_Read
	parse :: proc(data: []byte, r: ^_Shader_Read) -> (ok: bool) {
		r.blob = data
		r.header, r.spv, r.msl, r.properties, r.textures, ok = _shader_artifact_parse(data)
		return
	}
	if !artifact_load(guid, 0, "shader", &r, parse) do return
	// A browser build loads the WGSL form as the text form. An artifact
	// without it (imported on a machine with no naga) registers nothing.
	when ODIN_ARCH == .wasm32 do r.msl, _ = _shader_artifact_wgsl(r.blob, r.header)
	return r.blob, r.header, r.spv, r.msl, r.properties, r.textures, true
}

// A changed, removed or reimported .glsl leaves the cache. Reimport is
// mtime-guarded, so refresh passes that didn't touch the source are free. A
// changed source clears the
// failed memo — the edit earns one fresh compile attempt. When the compile
// fails, the index keeps pointing at the last GOOD artifact (it only
// re-points on success), so the next shader_load re-registers the previous
// working pipelines instead of dropping the draw.
@(asset_unload={ext="glsl,shadergraph"})
asset_unload_shader :: proc(ref: PPtr) {
	delete_key(&_shader_failed, ref.guid)
	// The REIMPORT is editor-side (asset_on_changed_shader_reimport in the
	// engine editor half), here only the eviction, so the next load
	// re-registers from whatever artifact the index points at.
	shader_unload(ref.guid)
}
