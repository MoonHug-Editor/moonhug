package engine

// The scene's image-based light and sky (component_Environment.odin).
//
//   environment_pass (frame lane) renders the first enabled Environment into
//                    cubes, only when its settings, its panorama or the sun
//                    changed: the sky itself (the source, with mips), its
//                    GGX-prefiltered reflection along the mips of a second
//                    cube, and its diffuse irradiance in a third
//   scene_sky        draws the source behind the opaque meshes
//
// The scene steps bind the reflection and irradiance cubes through
// environment_bind (scene_target_begin), the surface template lights with
// them. Without an Environment the ambient level of the first Light lights
// uniformly, as gfx's white cubes give.

import "core:math"
import "core:math/linalg"
import gfx "moonhug:libs/gfx"

ENV_SOURCE_SIZE       :: 512 // the sky's face size, what scene_sky shows
ENV_SPECULAR_SIZE     :: 128
ENV_SPECULAR_MIPS     :: 6   // roughness 0, 0.2, .. 1
ENV_IRRADIANCE_SIZE   :: 32
ENV_PREFILTER_SAMPLES :: 64

// The env_capture shader's property block (shaders/env_capture.frag.glsl).
@(private = "file")
_Capture_Params :: struct {
	face_mode:   [4]f32,
	sky_top:     [4]f32,
	sky_horizon: [4]f32,
	ground:      [4]f32,
	sun_dir:     [4]f32,
	sun_color:   [4]f32,
}

// Everything the cubes depend on: rebuilt when it changes.
@(private = "file")
_Env_Key :: struct {
	params:   _Capture_Params,
	panorama: Asset_GUID,
	has_pano: bool,
}

// A sky rendered into cubes: the source, its prefiltered reflection, its
// diffuse irradiance.
@(private = "file")
_Env_Cubes :: struct {
	source, specular, irradiance: ^gfx.Cubemap,
}

@(private = "file")
_env: struct {
	using cubes: _Env_Cubes,
	key:        _Env_Key,
	built:      bool,
	active:     bool, // an Environment drives this frame
	diffuse:    f32,
	reflection: f32,
	fog:        gfx.Fog,
}

@(render_step={summary="renders the scene's Environment into cubes for reflections and ambient light, when it changed", frame=true, reads="scene"})
environment_pass :: proc(ctx: ^Render_Ctx) {
	was_active := _env.active
	_env.active = false
	defer if _env.active != was_active do environment_version += 1
	env := _active_environment()
	if env == nil do return

	params, pano, has_pano := _capture_params(env)
	key := _Env_Key{params = params, panorama = asset_key(env.panorama), has_pano = has_pano}
	if !_env.built || key != _env.key {
		if !_env_rebuild(&_env.cubes, params, pano) do return
		_env.key = key
		_env.built = true
		environment_version += 1
	}
	_env.active = true
	_env.diffuse = env.ambient_intensity
	_env.reflection = env.reflection_intensity
	fog_color := gfx.srgb_to_linear(env.fog.color)
	_env.fog = gfx.Fog{
		mode = env.fog.mode, color = fog_color.rgb,
		density = max(env.fog.density, 0), start = env.fog.start, end = max(env.fog.end, env.fog.start + 0.01),
		height = env.fog.height, height_falloff = max(env.fog.height_falloff, 0), sky = clamp(env.fog.sky, 0, 1),
	}
}

// Hands this frame's environment to the current pass (scene_target_begin).
environment_bind :: proc() {
	if !_env.active do return
	gfx.set_environment(_env.specular, _env.irradiance, _env.diffuse, _env.reflection)
	gfx.set_fog(_env.fog)
}

@(render_step={summary="draws the Environment's sky behind the opaque meshes", reads="hdr", writes="hdr:HDR"})
scene_sky :: proc(ctx: ^Render_Ctx) {
	if !_env.active || !ctx.draw_sky do return
	scene_target_begin(ctx)
	params := gfx.Sky_Params{inv_view_proj = linalg.inverse(ctx.view.view_proj)}
	params.fog_color, params.fog_params, params.fog_more = gfx.draw_uniform_fog(_env.fog, ctx.view.cam_pos)
	sky := gfx.cubemap_texture(_env.source)
	gfx.draw_sky(gfx.SKYBOX_SHADER, []^gfx.Texture{&sky}, (^[size_of(params)]u8)(&params)[:])
	gfx.pass_end()
}

_render_environment_shutdown :: proc() {
	for c in ([]^_Env_Cubes{&_env.cubes, &_studio}) {
		gfx.cubemap_destroy(c.source)
		gfx.cubemap_destroy(c.specular)
		gfx.cubemap_destroy(c.irradiance)
	}
	_env = {}
	_studio = {}
}

// Goes up when the sky environment_preview_bind gives changes: a scene's
// Environment rebuilt, or one starting or ending. The editor's previews
// render again then.
environment_version: u64

// A neutral sky for the editor's asset previews when the open scene has no
// Environment, built once: a grey-blue top, a bright horizon, a darker ground.
@(private = "file") _studio: _Env_Cubes

// The sky environment_preview_bind gives, made ready: the studio sky is
// rendered into its cubes the first time. Outside a pass, as cube rendering
// must be.
environment_preview_prepare :: proc() {
	if _env.active && _env.built do return
	if _studio.source != nil do return
	p: _Capture_Params
	p.face_mode = {0, 0, 0, 1} // procedural, no rotation, exposure 1
	p.sky_top = gfx.srgb_to_linear({0.42, 0.47, 0.55, 1})
	p.sky_horizon = gfx.srgb_to_linear({0.78, 0.78, 0.76, 1})
	p.ground = gfx.srgb_to_linear({0.30, 0.29, 0.28, 1})
	// Where the previews' key light comes from (asset_previews.odin _PV_KEY).
	p.sun_dir = {-0.56, 0.61, 0.18, math.cos(math.to_radians(f32(2)))}
	p.sun_color = {1.6, 1.5, 1.4, 0}
	if !_env_rebuild(&_studio, p, gfx.white_texture()) {
		gfx.cubemap_destroy(_studio.source)
		gfx.cubemap_destroy(_studio.specular)
		gfx.cubemap_destroy(_studio.irradiance)
		_studio = {}
	}
}

// Lights the CURRENT pass with a sky, for a picture of an asset: the open
// scene's Environment as its last render built it, or the studio sky when it
// has none (environment_preview_prepare made it). `turn` turns it around Y,
// in radians, with the preview's light.
environment_preview_bind :: proc(turn: f32 = 0) {
	if _env.active && _env.built {
		gfx.set_environment(_env.specular, _env.irradiance, _env.diffuse, _env.reflection, turn)
		return
	}
	if _studio.source != nil do gfx.set_environment(_studio.specular, _studio.irradiance, 0.6, 0.8, turn)
}

// The first enabled Environment on an active object, nil when none.
@(private = "file")
_active_environment :: proc() -> ^Environment {
	w := ctx_world()
	if w == nil do return nil
	it := pool_iterator(pool_get_Environment(w))
	for e in pool_next(&it) {
		if e.enabled && transform_active_in_hierarchy(e.owner) do return e
	}
	// When rendering an isolated Prefab Stage with no Environment of its own,
	// borrow the main world's Environment so sky light and reflections match.
	if uc := ctx_get(); uc != nil && uc.game_world != nil && uc.game_world != w {
		prev := uc.world
		uc.world = uc.game_world
		defer uc.world = prev
		g_it := pool_iterator(pool_get_Environment(uc.game_world))
		for e in pool_next(&g_it) {
			if e.enabled && transform_active_in_hierarchy(e.owner) do return e
		}
	}
	return nil
}

// The capture shader's inputs: the sky's colors in linear, the sun from the
// first enabled directional Light, the panorama when its texture loads.
@(private = "file")
_capture_params :: proc(env: ^Environment) -> (p: _Capture_Params, pano: gfx.Texture, has_pano: bool) {
	mode := f32(0)
	switch env.sky {
	case .Procedural: mode = 0
	case .Panorama:   mode = 1
	case .Color:      mode = 2
	}
	pano = gfx.white_texture()
	if env.sky == .Panorama {
		if t, ok := texture_load(asset_key(env.panorama)); ok && env.panorama != {} {
			pano = t.gfx^
			has_pano = true
			if gfx.texture_is_hdr(t.gfx) do p.sun_color.w = 1 // linear already, not sRGB
		} else {
			mode = 0 // no texture yet: the procedural sky stands in
		}
	}
	p.face_mode = {0, mode, math.to_radians(env.panorama_rotation), max(env.exposure, 0)}
	p.sky_top = gfx.srgb_to_linear(env.sky_top)
	p.sky_horizon = gfx.srgb_to_linear(env.sky_horizon)
	p.ground = gfx.srgb_to_linear(env.ground)
	p.sun_dir = {0, 1, 0, 1}
	if sun, ok := _sun(); ok {
		to_sun := linalg.normalize0(-sun.direction)
		p.sun_dir = {to_sun.x, to_sun.y, to_sun.z, math.cos(math.to_radians(max(env.sun_size, 0.01)))}
		c := gfx.srgb_to_linear({sun.color.r, sun.color.g, sun.color.b, 1})
		p.sun_color.rgb = {c.r * sun.intensity, c.g * sun.intensity, c.b * sun.intensity}
	}
	return
}

// The first enabled directional Light, as gfx takes it.
@(private = "file")
_sun :: proc() -> (gfx.Light, bool) {
	w := ctx_world()
	if w == nil do return {}, false
	it := pool_iterator(pool_get_Light(w))
	for l in pool_next(&it) {
		if !l.enabled || l.type != .Directional || !transform_active_in_hierarchy(l.owner) do continue
		return light_to_gfx(l, transform_world(Transform_Handle(l.owner))), true
	}
	return {}, false
}

// Renders the sky into `cubes`' source cube, then the reflection's mips and
// the irradiance from it. False when the cubes cannot be made (no device).
@(private = "file")
_env_rebuild :: proc(cubes: ^_Env_Cubes, params: _Capture_Params, pano: gfx.Texture) -> bool {
	if cubes.source == nil {
		cubes.source = gfx.cubemap_create(ENV_SOURCE_SIZE, i32(math.log2(f32(ENV_SOURCE_SIZE))) + 1)
		cubes.specular = gfx.cubemap_create(ENV_SPECULAR_SIZE, ENV_SPECULAR_MIPS)
		cubes.irradiance = gfx.cubemap_create(ENV_IRRADIANCE_SIZE, 1)
	}
	if cubes.source == nil || cubes.specular == nil || cubes.irradiance == nil do return false

	p := params
	inputs := []gfx.Texture{pano}
	for face in 0 ..< i32(6) {
		p.face_mode.x = f32(face)
		gfx.cubemap_render(cubes.source, face, 0, gfx.ENV_CAPTURE_SHADER, inputs, (^[size_of(p)]u8)(&p)[:])
	}
	gfx.cubemap_generate_mips(cubes.source)

	_env_prefilter(cubes.source, cubes.specular)
	_env_irradiance(cubes.source, cubes.irradiance)
	return true
}

// Renders the diffuse light from `source` (with its mips filled) into
// `irradiance`, reading the source's mip of 32 pixels: the environment's,
// and a reflection probe's (render_probes.odin).
_env_irradiance :: proc(source, irradiance: ^gfx.Cubemap) {
	input := []gfx.Texture{gfx.cubemap_texture(source)}
	lod := max(math.log2(f32(source.size)) - math.log2(f32(32)), 0)
	for face in 0 ..< i32(6) {
		q := [4]f32{f32(face), lod, 0, 0}
		gfx.cubemap_render(irradiance, face, 0, gfx.ENV_IRRADIANCE_SHADER, input, (^[size_of(q)]u8)(&q)[:])
	}
}

// Renders `source` (with its mips filled) GGX-prefiltered into `specular`,
// roughness rising along its ENV_SPECULAR_MIPS mips: the environment's
// reflection, and a reflection probe's (render_probes.odin).
_env_prefilter :: proc(source, specular: ^gfx.Cubemap) {
	input := []gfx.Texture{gfx.cubemap_texture(source)}
	for mip in 0 ..< i32(ENV_SPECULAR_MIPS) {
		rough := f32(mip) / f32(ENV_SPECULAR_MIPS - 1)
		for face in 0 ..< i32(6) {
			q := [4]f32{f32(face), rough, f32(source.size), ENV_PREFILTER_SAMPLES}
			gfx.cubemap_render(specular, face, mip, gfx.ENV_PREFILTER_SHADER, input, (^[size_of(q)]u8)(&q)[:])
		}
	}
}
