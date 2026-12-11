// Compiled shader blobs embedded at build time; the runtime picks the format
// the device accepts. MSL entry point is main0 (spirv-cross convention),
// SPIR-V is main. See `mh shaders`.
//
// Built-in shaders (one vertex shader, per-shader fragment, and the skinning
// compute shader in skinning.odin): "unlit" and
// "lit", registered in init. shader_register is the seam a future custom
// shader importer plugs into — pipelines are name-keyed (see gfx.odin).
package gfx

import sdl "vendor:sdl3"

@(private) _WORLD_VERT_SPV := #load("shaders/compiled/world.vert.spv")
@(private) _WORLD_FRAG_SPV := #load("shaders/compiled/world.frag.spv")
@(private) _WORLD_VERT_MSL := #load("shaders/compiled/world.vert." + SHADER_TEXT_EXT)
@(private) _WORLD_FRAG_MSL := #load("shaders/compiled/world.frag." + SHADER_TEXT_EXT)
@(private) _LIT_FRAG_SPV   := #load("shaders/compiled/lit.frag.spv")
@(private) _LIT_FRAG_MSL   := #load("shaders/compiled/lit.frag." + SHADER_TEXT_EXT)

// The surface shader template (shaders/surface.glsl, surface_main.glsl): a
// user shader that declares `void surface(inout Surface s)` and no main() is
// compiled between these two, which the shader importer writes next to its
// artifact as include files. The sources, so the importer needs no path
// into this package.
SURFACE_GLSL      := #load("shaders/surface.glsl", string)
// The UI clip include (ui_clip.glsl): the shader importer puts it beside a
// shader it compiles, as it does the surface template.
UI_CLIP_GLSL      := #load("shaders/ui_clip.glsl", string)
SURFACE_MAIN_GLSL := #load("shaders/surface_main.glsl", string)

// num_* counts must match the shader's declared resources per SDL_GPU
// convention (vertex UBO set=1, fragment sampler2D set=2 in the GLSL source).
// The text form of a compiled shader this platform loads when the device
// takes no SPIR-V: MSL for Metal, WGSL for a browser. The `msl` parameters
// across this package carry that text form.
SHADER_TEXT_EXT :: "wgsl" when ODIN_ARCH == .wasm32 else "msl"

// SDL's WebGPU backend takes WGSL. The binding has no name for the bit yet.
SHADER_FORMAT_WGSL :: u32(1 << 6)

// The shader formats a device is asked for.
_device_shader_formats :: proc() -> sdl.GPUShaderFormat {
	when ODIN_ARCH == .wasm32 {
		return transmute(sdl.GPUShaderFormat)SHADER_FORMAT_WGSL
	} else {
		return {.SPIRV, .MSL}
	}
}

// The code, format and entry point for a device that accepts `formats`. MSL's
// entry point is main0 (the spirv-cross convention), the others keep main.
_shader_code :: proc(formats: sdl.GPUShaderFormat, spv, text: []u8) -> (format: sdl.GPUShaderFormat, entry: cstring, code: [^]u8, size: uint, ok: bool) {
	when ODIN_ARCH == .wasm32 {
		return transmute(sdl.GPUShaderFormat)SHADER_FORMAT_WGSL, "main", raw_data(text), len(text), true
	} else {
		if .MSL in formats do return {.MSL}, "main0", raw_data(text), len(text), true
		if .SPIRV in formats do return {.SPIRV}, "main", raw_data(spv), len(spv), true
		return {}, nil, nil, 0, false
	}
}

_create_shader :: proc(stage: sdl.GPUShaderStage, num_samplers, num_uniform_buffers: u32, spv, msl: []u8) -> ^sdl.GPUShader {
	formats := sdl.GetGPUShaderFormats(_gfx.device)
	info := sdl.GPUShaderCreateInfo{
		stage                = stage,
		num_samplers         = num_samplers,
		num_uniform_buffers  = num_uniform_buffers,
	}
	ok: bool
	info.format, info.entrypoint, info.code, info.code_size, ok = _shader_code(formats, spv, msl)
	if !ok do return nil
	return sdl.CreateGPUShader(_gfx.device, info)
}
