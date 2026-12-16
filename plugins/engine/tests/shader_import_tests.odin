package engine_tests

// User shader importer tests (plugins/engine/docs/Materials.md). The compile tests need the
// optional toolchain (glslc + spirv-cross) and self-skip when it's absent —
// artifact parsing is covered toolchain-free.

import "core:fmt"
import "core:hash/xxhash"
import "core:os"
import "core:strings"
import "core:sync"
import "core:testing"
import "core:thread"
import gfx "moonhug:libs/gfx"
import "moonhug:packages/engine"
import "moonhug:packages/engine/editor/importers"
import "moonhug:libs/wgsl"

_toolchain_available :: proc() -> bool {
	state, _, _, err := os.process_exec({command = []string{"glslc", "--version"}}, context.temp_allocator)
	if err != nil do return false
	if !state.exited || state.exit_code != 0 do return false
	state, _, _, err = os.process_exec({command = []string{"spirv-cross", "--help"}}, context.temp_allocator)
	return err == nil
}

// The compile tests below check what a shader's own source compiles to, so
// they run with the project's UiMask setting on Manual Include: the importer
// adds nothing. The clip tests at the end set it themselves.
@(private = "file")
_clip_mode :: proc(mode: engine.UiMask_Shader_Clip) -> engine.UiMask_Shader_Clip {
	prev := engine.ui_mask_shader_clip() // loads the setting once, before it is set
	engine.ui_mask_settings.shader_clip = mode
	return prev
}

@(test)
test_shader_import_compiles_fixture :: proc(t: ^testing.T) {
	if !_toolchain_available() {
		testing.expect(t, true) // toolchain is an optional dependency
		return
	}
	prev_clip := _clip_mode(.Manual_Include)
	defer _clip_mode(prev_clip)


	artifact := "moonhug/tests/fixtures/shaders/_test_shader_artifact.bin"
	defer os.remove(artifact)

	ok := importers._import_shader("moonhug/tests/fixtures/shaders/test.glsl", artifact, nil)
	testing.expect(t, ok, "test.glsl import failed")

	blob, read_err := os.read_entire_file(artifact, context.temp_allocator)
	testing.expect(t, read_err == nil, "artifact not written")

	header, spv, msl, props, texs, parse_ok := engine._shader_artifact_parse(blob, context.temp_allocator)
	testing.expect(t, parse_ok, "artifact failed to parse")
	testing.expect(t, len(spv) > 0 && len(spv) % 4 == 0, "SPIR-V blob missing or unaligned")
	testing.expect(t, len(msl) > 0, "MSL blob missing")
	testing.expect_value(t, header.num_samplers, u32(1))
	testing.expect_value(t, header.num_uniform_buffers, u32(0))
	testing.expect_value(t, header.block_size, u32(0))
	testing.expect(t, len(props) == 0, "fixture has no property block")
	testing.expect(t, len(texs) == 1 && texs[0].binding == 0, "one reflected sampler at binding 0")
	testing.expect(t, header.caster_spv_len == 0 && header.caster_msl_len == 0, "a shader with its own main() has no caster: depth passes use depth.frag")

	// SPIR-V magic word.
	magic := (^u32)(raw_data(spv))^
	testing.expect_value(t, magic, u32(0x07230203))

	// The WGSL form, when naga is installed: the sampler as its two parts at
	// the bindings SDL's WebGPU backend expects.
	if wgsl.available() {
		text, _ := engine._shader_artifact_wgsl(blob, header)
		testing.expect(t, strings.contains(string(text), "@group(2) @binding(0)") && strings.contains(string(text), "@group(2) @binding(1)"), "WGSL blob missing or without the split sampler")
	}
}

// A shader with a MaterialUBO at set=3 binding=1: reflected member offsets
// land in the artifact, and num_uniform_buffers covers the sparse binding.
@(test)
test_shader_import_reflects_properties :: proc(t: ^testing.T) {
	if !_toolchain_available() {
		testing.expect(t, true)
		return
	}
	prev_clip := _clip_mode(.Manual_Include)
	defer _clip_mode(prev_clip)


	artifact := "moonhug/tests/fixtures/shaders/_test_props_artifact.bin"
	defer os.remove(artifact)

	ok := importers._import_shader("moonhug/tests/fixtures/shaders/test_props.glsl", artifact, nil)
	testing.expect(t, ok, "test_props.glsl import failed")

	blob, _ := os.read_entire_file(artifact, context.temp_allocator)
	header, _, _, props, _, parse_ok := engine._shader_artifact_parse(blob, context.temp_allocator)
	testing.expect(t, parse_ok, "artifact failed to parse")
	testing.expect_value(t, header.num_uniform_buffers, u32(2)) // binding 1 → slots 0..1
	testing.expect_value(t, header.block_size, u32(32))         // std140: float + pad + vec4
	testing.expect(t, len(props) == 2, "two reflected properties")
	if len(props) != 2 do return
	testing.expect(t, props[0].name == "mix_amount" && props[0].offset == 0 && props[0].size == 4, "float member")
	testing.expect(t, props[1].name == "rim_color" && props[1].offset == 16 && props[1].size == 16, "vec4 member")
}

// The view-dependent contract: frag_world_pos (vertex output loc 3) and the
// LightUBO's cam_pos member compile and reflect — LightUBO members must NOT
// leak into the property table (only binding 1 is the property block).
@(test)
test_shader_import_view_dependent_contract :: proc(t: ^testing.T) {
	if !_toolchain_available() {
		testing.expect(t, true)
		return
	}
	prev_clip := _clip_mode(.Manual_Include)
	defer _clip_mode(prev_clip)


	artifact := "moonhug/tests/fixtures/shaders/_test_specular_artifact.bin"
	defer os.remove(artifact)

	ok := importers._import_shader("moonhug/tests/fixtures/shaders/test_specular.glsl", artifact, nil)
	testing.expect(t, ok, "test_specular.glsl import failed")

	blob, _ := os.read_entire_file(artifact, context.temp_allocator)
	header, _, _, props, _, parse_ok := engine._shader_artifact_parse(blob, context.temp_allocator)
	testing.expect(t, parse_ok, "artifact failed to parse")
	testing.expect_value(t, header.num_uniform_buffers, u32(2)) // LightUBO(0) + MaterialUBO(1)
	testing.expect(t, len(props) == 2, "only MaterialUBO members are properties")
	if len(props) != 2 do return
	testing.expect(t, props[0].name == "spec_color" && props[0].offset == 0 && props[0].size == 16, "vec4 member")
	testing.expect(t, props[1].name == "shininess" && props[1].offset == 16 && props[1].size == 4, "float member")
}

// A surface shader compiles inside the template, which declares the shadow
// map and the environment cubes at the top sampler slots: the importer
// accepts every slot gfx binds (gfx.MAX_FRAGMENT_SAMPLERS).
@(test)
test_shader_import_surface_template :: proc(t: ^testing.T) {
	if !_toolchain_available() {
		testing.expect(t, true)
		return
	}
	prev_clip := _clip_mode(.Manual_Include)
	defer _clip_mode(prev_clip)


	artifact := "moonhug/tests/fixtures/shaders/_test_surface_artifact.bin"
	defer os.remove(artifact)
	defer os.remove_all(strings.concatenate({artifact, ".inc"}, context.temp_allocator))

	ok := importers._import_shader("moonhug/tests/fixtures/shaders/test_surface.glsl", artifact, nil)
	testing.expect(t, ok, "test_surface.glsl import failed")

	blob, _ := os.read_entire_file(artifact, context.temp_allocator)
	header, _, _, props, _, parse_ok := engine._shader_artifact_parse(blob, context.temp_allocator)
	testing.expect(t, parse_ok, "artifact failed to parse")
	testing.expect_value(t, header.num_samplers, u32(gfx.MAX_FRAGMENT_SAMPLERS))
	testing.expect(t, len(props) == 1 && props[0].name == "tint_strength", "the material block's one member")

	// The caster: the same surface() for depth passes, declaring the
	// per-draw block (the alpha cutoff) at its slot.
	caster_spv, caster_msl := engine._shader_artifact_caster(blob, header)
	testing.expect(t, len(caster_spv) > 0 && len(caster_spv) % 4 == 0, "caster SPIR-V present and aligned")
	if len(caster_spv) >= 4 do testing.expect_value(t, (^u32)(raw_data(caster_spv))^, u32(0x07230203))
	testing.expect(t, len(caster_msl) > 0, "caster MSL present")
	testing.expect_value(t, header.caster_uniform_buffers, u32(gfx.LIGHT_LIST_SLOT + 1))
}

// Samplers past binding 0 reflect into the texture table (multi-texture
// materials); num_samplers covers the highest binding.
@(test)
test_shader_import_reflects_textures :: proc(t: ^testing.T) {
	if !_toolchain_available() {
		testing.expect(t, true)
		return
	}
	prev_clip := _clip_mode(.Manual_Include)
	defer _clip_mode(prev_clip)


	artifact := "moonhug/tests/fixtures/shaders/_test_multitex_artifact.bin"
	defer os.remove(artifact)

	ok := importers._import_shader("moonhug/tests/fixtures/shaders/test_multitex.glsl", artifact, nil)
	testing.expect(t, ok, "test_multitex.glsl import failed")

	blob, _ := os.read_entire_file(artifact, context.temp_allocator)
	header, _, _, _, texs, parse_ok := engine._shader_artifact_parse(blob, context.temp_allocator)
	testing.expect(t, parse_ok, "artifact failed to parse")
	testing.expect_value(t, header.num_samplers, u32(3))
	testing.expect(t, len(texs) == 3, "three reflected samplers")
	if len(texs) != 3 do return
	// spirv-cross lists resources in declaration order.
	testing.expect(t, texs[0].name == "tex" && texs[0].binding == 0, "main sampler")
	testing.expect(t, texs[1].name == "detail_tex" && texs[1].binding == 1, "detail sampler")
	testing.expect(t, texs[2].name == "mask_tex" && texs[2].binding == 2, "mask sampler")
}

@(test)
test_shader_artifact_parse_roundtrip :: proc(t: ^testing.T) {
	spv := []u8{1, 2, 3, 4, 5, 6, 7, 8}
	msl := []u8{9, 10, 11}
	prop_name := "wobble"

	tex_name := "noise_tex"
	wgsl_text := "fn main() {}"

	header := engine.Shader_Artifact_Header{
		spv_len             = u32(len(spv)),
		msl_len             = u32(len(msl)),
		num_samplers        = 2,
		num_uniform_buffers = 2,
		block_size          = 16,
		property_count      = 1,
		texture_count       = 1,
		wgsl_len            = u32(len(wgsl_text)),
	}
	copy(header.magic[:], engine.SHADER_ARTIFACT_MAGIC)

	blob := make([dynamic]u8, context.temp_allocator)
	header_bytes := (^[size_of(engine.Shader_Artifact_Header)]u8)(&header)
	append(&blob, ..header_bytes[:])
	append(&blob, ..spv)
	append(&blob, ..msl)
	append(&blob, ..transmute([]u8)wgsl_text)
	prop_offset, prop_size, name_len: u32 = 4, 4, u32(len(prop_name))
	append(&blob, ..(^[4]u8)(&prop_offset)[:])
	append(&blob, ..(^[4]u8)(&prop_size)[:])
	append(&blob, ..(^[4]u8)(&name_len)[:])
	append(&blob, ..transmute([]u8)prop_name)
	tex_binding, tex_name_len: u32 = 1, u32(len(tex_name))
	append(&blob, ..(^[4]u8)(&tex_binding)[:])
	append(&blob, ..(^[4]u8)(&tex_name_len)[:])
	append(&blob, ..transmute([]u8)tex_name)

	parsed, p_spv, p_msl, props, texs, ok := engine._shader_artifact_parse(blob[:], context.temp_allocator)
	testing.expect(t, ok, "valid blob should parse")
	testing.expect_value(t, parsed.num_uniform_buffers, u32(2))
	testing.expect_value(t, parsed.block_size, u32(16))
	testing.expect(t, len(p_spv) == 8 && p_spv[0] == 1, "spv view wrong")
	testing.expect(t, len(p_msl) == 3 && p_msl[2] == 11, "msl view wrong")
	testing.expect(t, len(props) == 1 && props[0].name == "wobble" && props[0].offset == 4, "property round-trip")
	testing.expect(t, len(texs) == 1 && texs[0].name == "noise_tex" && texs[0].binding == 1, "texture round-trip")
	p_wgsl, p_caster_wgsl := engine._shader_artifact_wgsl(blob[:], parsed)
	testing.expect(t, string(p_wgsl) == wgsl_text && len(p_caster_wgsl) == 0, "wgsl view wrong")

	_, _, _, _, _, bad := engine._shader_artifact_parse(blob[:len(blob) - 1], context.temp_allocator)
	testing.expect(t, !bad, "truncated blob accepted")
	// A damaged count is refused before it is allocated for: more records
	// than the rest of the file could hold.
	counts := (^engine.Shader_Artifact_Header)(raw_data(blob))
	counts.property_count = max(u32)
	_, _, _, _, _, bad = engine._shader_artifact_parse(blob[:], context.temp_allocator)
	testing.expect(t, !bad, "a property count past the file's size accepted")
	counts.property_count = 1
	counts.texture_count = max(u32)
	_, _, _, _, _, bad = engine._shader_artifact_parse(blob[:], context.temp_allocator)
	testing.expect(t, !bad, "a texture count past the file's size accepted")
}

// --- The UI clip ----------------------------------------------------------------------

_CLIP_PLAIN :: `#version 450
layout(location = 0) in vec2 frag_uv;
layout(location = 1) in vec4 frag_color;
layout(set = 2, binding = 0) uniform sampler2D tex;
layout(location = 0) out vec4 out_color;
// void main() { in a comment is not the main }
/* nor is
   void main() here */
void main() {
    out_color = texture(tex, frag_uv) * frag_color;
}
`

@(test)
test_shader_inject_clip_wraps_main :: proc(t: ^testing.T) {
	plain := _CLIP_PLAIN
	out, why := importers.shader_inject_clip(plain)
	testing.expect_value(t, why, "")
	testing.expect(t, strings.contains(out, "void " + importers.SHADER_USER_MAIN + "() {\n    out_color = texture"), "the shader's main() is renamed in place")
	testing.expect(t, strings.contains(out, "// void main() { in a comment is not the main }"), "a main in a comment is left alone")
	testing.expect(t, strings.contains(out, "   void main() here */"), "in a block comment too")
	testing.expect(t, strings.contains(out, "#include \"ui_clip.glsl\""), "the include is added")
	testing.expect(t, strings.contains(out, "out_color.a *= ui_clip_at(gl_FragCoord.xy);"), "the output's alpha takes the clip")
	// The shader's own lines keep their numbers: what is added comes after.
	testing.expect(t, strings.has_prefix(out, plain[:strings.index(plain, "void main() {\n    out_color")]), "nothing is added before the shader's code")
	testing.expect_value(t, strings.count(out[:strings.index(out, "// Added by the shader importer")], "\n") - 2, strings.count(_CLIP_PLAIN, "\n"))

	// The output may have any name.
	named, _ := strings.replace_all(_CLIP_PLAIN, "out_color", "result", context.temp_allocator)
	out, why = importers.shader_inject_clip(named)
	testing.expect(t, why == "" && strings.contains(out, "result.a *= ui_clip_at"), "the output is found by its location, not its name")
	spaced, _ := strings.replace_all(_CLIP_PLAIN, "layout(location = 0) out vec4 out_color;", "layout( location=0 )  out   vec4   out_color ;", context.temp_allocator)
	out, why = importers.shader_inject_clip(spaced)
	testing.expect_value(t, why, "")

	// What it cannot wrap is said, not guessed.
	no_main, _ := strings.replace_all(_CLIP_PLAIN, "void main() {\n    out_color", "void other() {\n    out_color", context.temp_allocator)
	_, why = importers.shader_inject_clip(no_main)
	testing.expect(t, strings.contains(why, "no `void main("), why)
	no_out, _ := strings.replace_all(_CLIP_PLAIN, "layout(location = 0) out vec4 out_color;", "out vec4 out_color;", context.temp_allocator)
	_, why = importers.shader_inject_clip(no_out)
	testing.expect(t, strings.contains(why, "no `layout(location = 0) out vec4"), why)
}

// Auto Inject: a shader with nothing about the clip in it compiles with the
// per-draw block the clip reads. Manual Include: it compiles as written.
@(test)
test_shader_import_auto_inject_adds_the_clip :: proc(t: ^testing.T) {
	if !_toolchain_available() {
		testing.expect(t, true)
		return
	}
	prev := _clip_mode(.Auto_Inject)
	defer _clip_mode(prev)
	artifact := "moonhug/tests/fixtures/shaders/_test_clip_artifact.bin"
	defer os.remove(artifact)

	testing.expect(t, importers.shader_compile_source(_CLIP_PLAIN, "clip_plain.glsl", artifact), "the shader compiles with the clip added")
	blob, _ := os.read_entire_file(artifact, context.temp_allocator)
	header, _, msl, _, _, ok := engine._shader_artifact_parse(blob, context.temp_allocator)
	testing.expect(t, ok)
	testing.expect_value(t, header.num_uniform_buffers, u32(3)) // the per-draw block, slot 2
	testing.expect(t, strings.contains(string(msl), importers.SHADER_USER_MAIN), "the shader's main() runs inside the added one")

	_clip_mode(.Manual_Include)
	testing.expect(t, importers.shader_compile_source(_CLIP_PLAIN, "clip_plain.glsl", artifact), "it compiles as written")
	blob, _ = os.read_entire_file(artifact, context.temp_allocator)
	header, _, msl, _, _, ok = engine._shader_artifact_parse(blob, context.temp_allocator)
	testing.expect(t, ok)
	testing.expect_value(t, header.num_uniform_buffers, u32(0))
	testing.expect(t, !strings.contains(string(msl), importers.SHADER_USER_MAIN), "nothing is added")
}

// A shader that includes ui_clip.glsl and calls ui_clip() itself compiles in
// both settings. On Manual Include its call clips. On Auto Inject its call
// is 1 and the importer's clips, so the clip applies once.
@(test)
test_shader_import_manual_clip_in_both_settings :: proc(t: ^testing.T) {
	if !_toolchain_available() {
		testing.expect(t, true)
		return
	}
	manual, _ := strings.replace_all(_CLIP_PLAIN, "void main() {\n    out_color = texture(tex, frag_uv) * frag_color;", "#include \"ui_clip.glsl\"\nvoid main() {\n    out_color = texture(tex, frag_uv) * frag_color;\n    out_color.a *= ui_clip();", context.temp_allocator)
	artifact := "moonhug/tests/fixtures/shaders/_test_clip_manual_artifact.bin"
	defer os.remove(artifact)
	prev := _clip_mode(.Manual_Include)
	defer _clip_mode(prev)
	testing.expect(t, importers.shader_compile_source(manual, "clip_manual.glsl", artifact), "Manual Include: the shader's own call compiles")
	blob, _ := os.read_entire_file(artifact, context.temp_allocator)
	header, _, _, _, _, ok := engine._shader_artifact_parse(blob, context.temp_allocator)
	testing.expect(t, ok)
	testing.expect_value(t, header.num_uniform_buffers, u32(3))

	_clip_mode(.Auto_Inject)
	testing.expect(t, importers.shader_compile_source(manual, "clip_manual.glsl", artifact), "Auto Inject: the same shader compiles, its call is 1")
}

// Every plain fragment shader the plugins ship compiles with the UI clip
// added: Auto Inject is the default, so a shader it cannot wrap would fail to
// import in every project. Compiled artifacts are cached by content hash under
// builds/test-cache/shipped_shaders/ and cache misses run in parallel.
@(test)
test_shader_import_auto_inject_compiles_shipped_shaders :: proc(t: ^testing.T) {
	if !_toolchain_available() {
		testing.expect(t, true)
		return
	}
	prev := _clip_mode(.Auto_Inject)
	defer _clip_mode(prev)

	CACHE_DIR :: "builds/test-cache/shipped_shaders"
	os.make_directory_all(CACHE_DIR)

	paths := make([dynamic]string, context.temp_allocator)
	_collect_glsl("plugins", &paths)
	testing.expect(t, len(paths) > 5, "found the plugins' shaders")

	Job :: struct {
		path:     string,
		source:   string,
		artifact: string,
		ok:       bool,
	}
	jobs := make([dynamic]Job, context.temp_allocator)
	for path in paths {
		data, err := os.read_entire_file(path, context.temp_allocator)
		if err != nil do continue
		source := string(data)
		if strings.contains(source, "void surface(") && !strings.contains(source, "void main(") do continue
		key_input := fmt.tprintf("v1\x00%s\x00%s", gfx.UI_CLIP_GLSL, source)
		key := xxhash.XXH3_64_default(transmute([]u8)key_input)
		artifact := fmt.tprintf("%s/%016x.bin", CACHE_DIR, key)
		if os.exists(artifact) do continue
		append(&jobs, Job{path = path, source = source, artifact = artifact})
	}

	if len(jobs) > 0 {
		Work :: struct {
			jobs: []Job,
			next: int,
		}
		work := Work{jobs = jobs[:]}
		worker :: proc(th: ^thread.Thread) {
			w := (^Work)(th.data)
			for {
				i := sync.atomic_add(&w.next, 1)
				if i >= len(w.jobs) do break
				free_all(context.temp_allocator)
				j := &w.jobs[i]
				j.ok = importers.shader_compile_source(j.source, j.path, j.artifact)
				if !j.ok do os.remove(j.artifact)
			}
			free_all(context.temp_allocator)
		}
		n_threads := min(len(jobs), 8)
		threads := make([]^thread.Thread, n_threads, context.temp_allocator)
		for i in 0 ..< n_threads {
			threads[i] = thread.create(worker)
			threads[i].data = &work
			thread.start(threads[i])
		}
		for th in threads {
			thread.join(th)
			thread.destroy(th)
		}
		for j in jobs {
			testing.expectf(t, j.ok, "%s compiles with the UI clip added", j.path)
		}
	}
}

@(private = "file")
_collect_glsl :: proc(dir: string, out: ^[dynamic]string) {
	entries, err := os.read_all_directory_by_path(dir, context.temp_allocator)
	if err != nil do return
	for e in entries {
		if e.type == .Directory {
			_collect_glsl(e.fullpath, out)
		} else if strings.has_suffix(e.name, ".glsl") {
			append(out, e.fullpath)
		}
	}
}


// A vec4 property whose name says colour, in either spelling and any case,
// is a colour. Anything else is not.
@(test)
test_material_property_is_color_by_name :: proc(t: ^testing.T) {
	for name in ([]string{"color", "Color", "border_color", "tintColour", "COLOUR", "shadow_color_2", "emission_colour"}) {
		testing.expectf(t, engine.material_property_is_color(name, 16), "%s is a colour", name)
	}
	for name in ([]string{"", "colo", "col", "shape_radii", "colou", "calor", "shape_params", "c_o_l_o_r"}) {
		testing.expectf(t, !engine.material_property_is_color(name, 16), "%s is no colour", name)
	}
	testing.expect(t, !engine.material_property_is_color("color", 4), "a float is no colour, whatever its name")
}
