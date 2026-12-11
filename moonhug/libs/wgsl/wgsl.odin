// GLSL to WGSL, the shader form SDL's WebGPU backend loads. `mh shaders` uses
// it for the built-in shaders and the shader importer for shader assets.
//
// naga reads no combined sampler, so the conversion has three steps:
//   1. `glslc -E` flattens the includes, with MH_WGSL defined.
//   2. Each `layout(set = S, binding = N) uniform samplerX name;` becomes a
//      texture at binding 2N, a sampler at 2N + 1 and a macro that joins the
//      two under the old name. That is the order the backend binds a slot in.
//   3. `glslc -E` expands the macros and naga writes the WGSL. The entry
//      point stays `main`.
//
// Rules this puts on a shader:
//   - A function takes no sampler parameter: the macro has nothing to pass.
//   - A sampler is declared on one line, with set and binding, not as an array.
//   - A shadow sampler gets no macro. The backend binds a depth texture as
//     float data under a plain sampler, so the shader compares the depth
//     itself under MH_WGSL (SHADOW_TAP in gfx's surface.glsl).
package wgsl

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strconv"
import "core:strings"

// One texture kind of a combined sampler, and the sampler kind beside it.
@(private)
Sampler_Kind :: struct {
	combined, texture, sampler: string,
}

@(private)
SAMPLER_KINDS := []Sampler_Kind {
	{"sampler2D", "texture2D", "sampler"},
	{"samplerCube", "textureCube", "sampler"},
	{"sampler2DArray", "texture2DArray", "sampler"},
	{"sampler3D", "texture3D", "sampler"},
	{"sampler2DShadow", "texture2D", "sampler"},
	{"sampler2DArrayShadow", "texture2DArray", "sampler"},
	{"samplerCubeShadow", "textureCube", "sampler"},
}

// WGSL refuses a texture sample with implicit derivatives inside a branch on
// a per-pixel value, which GLSL allows and the engine's shaders do. This
// directive, first in every module, turns that check off.
DIRECTIVES :: "diagnostic(off, derivative_uniformity);\n"

// Whether the tools a conversion runs are on PATH.
available :: proc() -> bool {
	return _have("naga") && _have("glslc")
}

// The WGSL of the GLSL file `src` for `stage` (vert, frag or comp).
// `glslc_args` are extra arguments for the first preprocessor run, the
// include folders. `work` is a folder for the intermediate files and `name`
// their base name. They are removed afterwards unless `keep` is set, and the
// folder with them when that leaves it empty. On failure `text` is empty and
// `why` says what failed.
convert :: proc(src, stage: string, glslc_args: []string, work, name: string, allocator := context.allocator, keep := false) -> (text: string, why: string) {
	if err := os.make_directory_all(work); err != nil && !os.exists(work) do return "", fmt.tprintf("cannot make %s", work)
	split := fmt.tprintf("%s/%s.split.%s", work, name, stage)
	input := fmt.tprintf("%s/%s.%s", work, name, stage)
	output := fmt.tprintf("%s/%s.%s.wgsl", work, name, stage)
	defer if !keep {
		os.remove(split)
		os.remove(input)
		os.remove(output)
		os.remove(work)
	}
	first := make([dynamic]string, context.temp_allocator)
	append(&first, "-DMH_WGSL")
	append(&first, ..glslc_args)
	append(&first, src)
	flat: string
	if flat, why = _preprocess(stage, first[:]); why != "" do return "", why

	b := strings.builder_make(context.temp_allocator)
	for line in strings.split_lines(flat, context.temp_allocator) {
		out, _, ok := split_sampler(line)
		if !ok do return "", fmt.tprintf("this sampler declaration has no WGSL form: %s", strings.trim_space(line))
		strings.write_string(&b, out)
		strings.write_byte(&b, '\n')
	}
	if os.write_entire_file(split, transmute([]byte)strings.to_string(b)) != nil do return "", fmt.tprintf("cannot write %s", split)
	expanded: string
	if expanded, why = _preprocess(stage, {split}); why != "" do return "", why

	if os.write_entire_file(input, transmute([]byte)expanded) != nil do return "", fmt.tprintf("cannot write %s", input)
	if _, why = _run({"naga", "--input-kind", "glsl", "--shader-stage", stage, input, output}); why != "" do return "", why
	body, rerr := os.read_entire_file(output, context.temp_allocator)
	if rerr != nil do return "", fmt.tprintf("naga wrote no %s", output)
	return strings.concatenate({DIRECTIVES, string(body)}, allocator), ""
}

// A declaration `layout(set = S, binding = N) uniform samplerX name;` as a
// texture at binding 2N, a sampler at 2N + 1 and a macro that joins them
// under the old name. `is_sampler` is false for any other line, and `ok`
// false for a sampler declaration in a form not handled here.
split_sampler :: proc(line: string) -> (out: string, is_sampler: bool, ok: bool) {
	t := strings.trim_space(line)
	if !strings.has_prefix(t, "layout") || !strings.contains(t, "uniform sampler") do return line, false, true
	open := strings.index_byte(t, '(')
	close := strings.index_byte(t, ')')
	if open < 0 || close < open do return line, true, false
	set, binding := -1, -1
	for part in strings.split(t[open + 1:close], ",", context.temp_allocator) {
		eq := strings.index_byte(part, '=')
		if eq < 0 do continue
		value, vok := strconv.parse_int(strings.trim_space(part[eq + 1:]))
		if !vok do return line, true, false
		switch strings.trim_space(part[:eq]) {
		case "set": set = value
		case "binding": binding = value
		}
	}
	words := strings.fields(t[close + 1:], context.temp_allocator)
	if set < 0 || binding < 0 || len(words) != 3 || words[0] != "uniform" || !strings.has_suffix(words[2], ";") do return line, true, false
	name := strings.trim_suffix(words[2], ";")
	for kind in SAMPLER_KINDS {
		if kind.combined != words[1] do continue
		parts := fmt.tprintf(
			"layout(set = %d, binding = %d) uniform %s %s_texture;\nlayout(set = %d, binding = %d) uniform %s %s_sampler;",
			set, 2 * binding, kind.texture, name, set, 2 * binding + 1, kind.sampler, name,
		)
		if strings.has_suffix(kind.combined, "Shadow") do return parts, true, true
		return fmt.tprintf("%s\n#define %s %s(%s_texture, %s_sampler)", parts, name, kind.combined, name, name), true, true
	}
	return line, true, false
}

// glslc's preprocessor output without the lines naga does not read.
@(private)
_preprocess :: proc(stage: string, args: []string) -> (text: string, why: string) {
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, "glslc", "-E", fmt.tprintf("-fshader-stage=%s", stage))
	append(&cmd, ..args)
	out: string
	if out, why = _run(cmd[:]); why != "" do return "", why
	b := strings.builder_make(context.temp_allocator)
	for line in strings.split_lines(out, context.temp_allocator) {
		if strings.has_prefix(line, "#line") || strings.has_prefix(line, "#extension") do continue
		strings.write_string(&b, line)
		strings.write_byte(&b, '\n')
	}
	return strings.to_string(b), ""
}

@(private)
_run :: proc(command: []string) -> (stdout: string, why: string) {
	state, out, stderr, err := os.process_exec({command = command}, context.temp_allocator)
	if err != nil do return "", fmt.tprintf("could not run %s (%v)", command[0], err)
	if !state.exited || state.exit_code != 0 do return "", fmt.tprintf("%s failed:\n%s", command[0], strings.trim_space(string(stderr)))
	return string(out), ""
}

@(private)
_have :: proc(tool: string) -> bool {
	path, found := os.lookup_env("PATH", context.temp_allocator)
	if !found do return false
	sep := ";" when ODIN_OS == .Windows else ":"
	name := strings.concatenate({tool, ".exe" when ODIN_OS == .Windows else ""}, context.temp_allocator)
	for dir in strings.split(path, sep, context.temp_allocator) {
		if dir == "" do continue
		p, err := filepath.join({dir, name}, context.temp_allocator)
		if err == nil && os.exists(p) do return true
	}
	return false
}
