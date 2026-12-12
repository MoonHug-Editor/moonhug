package runconfig

// A build profile (docs/core/Plugins.md, "Run configurations"): a build
// described by data, a `.buildprofile` file in a package's assets. The editor
// edits it as a typed asset through the type below. The runner
// (run_configs/profile.odin) is a plain program with no type registry, so it
// reads the same file with profile_read and builds it with play_profile, the
// same calls a run config program makes.

import "core:encoding/json"
import "core:encoding/uuid"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import core "moonhug:libs/core"

PROFILE_EXT :: ".buildprofile"

Build_Target :: enum u8 {
	Desktop,
	Web,
}

// Odin's -o: levels. Default keeps the runner's own choice: the compiler's
// default for a desktop build, speed for a web build.
Build_Optimization :: enum u8 {
	Default,
	None,
	Minimal,
	Size,
	Speed,
	Aggressive,
}

// One project setting a build overrides for itself alone (docs/core/Plugins.md,
// "Build profiles"). The game reads `values` over the project's file, so a
// field it leaves out keeps the project's value.
// Names a profile holds. Each is a name and not a reference, since a plugin,
// a proc and a settings tab are not assets: the type gives the field its
// picker in the inspector (editor/build_profile_drawers.odin).
Plugin_Name :: distinct string     // an installed plugin: its folder in packages/
Build_Step_Name :: distinct string // a build step: "<package>/<proc name>"
Settings_Name :: distinct string   // a Project Settings tab ("Physics 2D") or its file slug

Settings_Override :: struct {
	// The settings tab name ("Physics 2D") or its file slug ("physics_2d").
	name:   Settings_Name,
	// The text of a JSON object with only the fields to override, such as
	// {"gravity": [0, -20]}.
	values: string,
}

@(typ_guid={guid = "5265c5c7-f89d-41cd-9577-128c04618be8"})
@(asset={menu = "Build Profile", file = "New Build Profile.buildprofile"})
Build_Profile :: struct {
	target:       Build_Target,
	// The scenes the build ships. The first is the start scene. None boots
	// the project's own start scene.
	scenes:       [dynamic]core.PPtr `ext:"scene"`,
	// The output, project relative, with no suffix. Empty is
	// builds/<the profile's file name>.
	out:          string,
	optimization: Build_Optimization,
	// Extra compiler flags, such as -debug or -define:X=Y.
	flags:        [dynamic]string,
	// Plugins the build holds beyond what its code and its scenes show.
	plugins:      [dynamic]Plugin_Name,
	// Project settings this build overrides for itself alone.
	settings:     [dynamic]Settings_Override,
	// The build steps, in the order they run: "<package>/<proc name>", a
	// proc in that package's build_steps folder (steps.odin).
	steps:        [dynamic]Build_Step_Name,
	// A web build's page template, an .html file. None is the engine's.
	web_page:     core.PPtr `ext:"html"`,
	// The image a web build's frame is compared with by --smoke, a .png.
	web_frame:    core.PPtr `ext:"png"`,
}

type_cleanup_Build_Profile :: proc(p: ^Build_Profile) {
	delete(p.scenes)
	delete(p.out)
	for f in p.flags do delete(f)
	delete(p.flags)
	for name in p.plugins do delete(string(name))
	delete(p.plugins)
	for o in p.settings {
		delete(string(o.name))
		delete(o.values)
	}
	delete(p.settings)
	for step in p.steps do delete(string(step))
	delete(p.steps)
	p^ = {}
}

// Reads the profile at `path` (absolute, or project relative) from its JSON,
// field by field: a guid is a string, a reference an object with a guid and
// a local id, an enum an integer, a list an array. A field the file
// leaves out keeps its zero value. Everything is temp. ok=false, with a
// message, when the file is missing or a field has the wrong kind.
profile_read :: proc(path: string) -> (p: Build_Profile, ok: bool) {
	context.allocator = context.temp_allocator
	file := path
	if !filepath.is_abs(path) {
		project := project_dir() or_return
		file, _ = filepath.join({project, path})
	}
	data, err := os.read_entire_file(file, context.temp_allocator)
	if err != nil {
		fmt.eprintf("run config: cannot read the build profile %s: %v\n", file, err)
		return {}, false
	}
	value, perr := json.parse(data, parse_integers = true)
	if perr != nil {
		fmt.eprintf("run config: the build profile %s is not JSON: %v\n", file, perr)
		return {}, false
	}
	obj, is_obj := value.(json.Object)
	if !is_obj {
		fmt.eprintf("run config: the build profile %s is not a JSON object\n", file)
		return {}, false
	}

	bad :: proc(file, key, want: string) -> bool {
		fmt.eprintf("run config: the build profile %s: %q is not %s\n", file, key, want)
		return false
	}
	text :: proc(obj: json.Object, file, key: string, out: ^string) -> bool {
		v, has := obj[key]
		if !has || v == nil do return true
		s, is_s := v.(json.String)
		if !is_s do return bad(file, key, "a string")
		out^ = s
		return true
	}
	guid :: proc(obj: json.Object, file, key: string, out: ^core.Asset_GUID) -> bool {
		s: string
		text(obj, file, key, &s) or_return
		if s == "" do return true
		id, err := uuid.read(s)
		if err != nil do return bad(file, key, "a guid")
		out^ = core.Asset_GUID(id)
		return true
	}
	ref :: proc(v: json.Value, file, key: string, out: ^core.PPtr) -> bool {
		if v == nil do return true
		// A reference to a whole asset is also written as its guid alone:
		// the editor saves it that way.
		if s, is_text := v.(json.String); is_text {
			if s == "" do return true
			id, err := uuid.read(string(s))
			if err != nil do return bad(file, key, "a reference, a guid or {\"guid\": ..., \"local_id\": 0}")
			out.guid = core.Asset_GUID(id)
			return true
		}
		inner, is_obj := v.(json.Object)
		if !is_obj do return bad(file, key, "a reference, a guid or {\"guid\": ..., \"local_id\": 0}")
		guid(inner, file, "guid", &out.guid) or_return
		if id, has_id := inner["local_id"]; has_id {
			n, is_n := id.(json.Integer)
			if !is_n do return bad(file, key, "a reference with a whole number local_id")
			if n != 0 do return bad(file, key, "a whole asset (local_id 0)")
		}
		return true
	}
	number :: proc(obj: json.Object, file, key: string, count: int, out: ^int) -> bool {
		v, has := obj[key]
		if !has || v == nil do return true
		n: int
		#partial switch x in v {
		case json.Integer: n = int(x)
		case json.Float:   n = int(x)
		case:              return bad(file, key, "a number")
		}
		if n < 0 || n >= count do return bad(file, key, fmt.tprintf("from 0 to %d", count - 1))
		out^ = n
		return true
	}
	refs :: proc(obj: json.Object, file, key: string, out: ^[dynamic]core.PPtr) -> bool {
		v, has := obj[key]
		if !has || v == nil do return true
		arr, is_arr := v.(json.Array)
		if !is_arr do return bad(file, key, "a list of references")
		for item in arr {
			r: core.PPtr
			ref(item, file, key, &r) or_return
			append(out, r)
		}
		return true
	}
	overrides :: proc(obj: json.Object, file, key: string, out: ^[dynamic]Settings_Override) -> bool {
		v, has := obj[key]
		if !has || v == nil do return true
		arr, is_arr := v.(json.Array)
		if !is_arr do return bad(file, key, "a list of settings overrides")
		for item in arr {
			inner, is_obj := item.(json.Object)
			if !is_obj do return bad(file, key, "a list of {\"name\": ..., \"values\": ...}")
			o: Settings_Override
			text(inner, file, "name", cast(^string)&o.name) or_return
			text(inner, file, "values", &o.values) or_return
			append(out, o)
		}
		return true
	}
	list :: proc(obj: json.Object, file, key: string, out: ^[dynamic]string) -> bool {
		v, has := obj[key]
		if !has || v == nil do return true
		arr, is_arr := v.(json.Array)
		if !is_arr do return bad(file, key, "a list of strings")
		for item in arr {
			s, is_s := item.(json.String)
			if !is_s do return bad(file, key, "a list of strings")
			append(out, s)
		}
		return true
	}

	target, optimization: int
	number(obj, file, "target", len(Build_Target), &target) or_return
	number(obj, file, "optimization", len(Build_Optimization), &optimization) or_return
	p.target = Build_Target(target)
	p.optimization = Build_Optimization(optimization)
	p.scenes = make([dynamic]core.PPtr)
	p.settings = make([dynamic]Settings_Override)
	refs(obj, file, "scenes", &p.scenes) or_return
	overrides(obj, file, "settings", &p.settings) or_return
	text(obj, file, "out", &p.out) or_return
	ref(obj["web_page"], file, "web_page", &p.web_page) or_return
	ref(obj["web_frame"], file, "web_frame", &p.web_frame) or_return
	p.flags = make([dynamic]string)
	p.plugins = make([dynamic]Plugin_Name)
	list(obj, file, "flags", &p.flags) or_return
	list(obj, file, "plugins", cast(^[dynamic]string)&p.plugins) or_return
	p.steps = make([dynamic]Build_Step_Name)
	list(obj, file, "steps", cast(^[dynamic]string)&p.steps) or_return
	if p.out == "" {
		name := filepath.stem(filepath.base(file))
		p.out = strings.concatenate({"builds/", name})
	}
	return p, true
}

// What a build made, for a program that goes on after it. Paths are
// absolute and temp.
Build_Result :: struct {
	ok:     bool,
	target: Build_Target,
	// The binary of a desktop build, the page folder of a web build.
	out:    string,
	// The data folder of a desktop build ("" for a dev build), the page
	// folder of a web build.
	data:   string,
	// The build report, <out>_report.json (report_read reads it).
	report: string,
}

// The Config and the start scene of the profile at `path` (absolute, or
// project relative). Temp. ok=false, with the reason printed, when the file
// does not read or a scene is empty.
profile_config :: proc(path: string) -> (cfg: Config, scene: string, target: Build_Target, ok: bool) {
	p := profile_read(path) or_return
	cfg = Config {
		out       = p.out,
		flags     = p.flags[:],
		plugins   = transmute([]string)p.plugins[:],
		settings  = p.settings[:],
		name      = path,
	}
	// A reference is the asset's guid: the build reads its file by path.
	asset :: proc(profile, field: string, r: core.PPtr) -> (path: string, ok: bool) {
		if r.guid == {} do return "", true
		g := uuid.to_string(uuid.Identifier(r.guid), context.temp_allocator)
		owner, owned := _owners()[g]
		if !owned || owner.type {
			fmt.eprintf("run config: the build profile %s: %s names the asset %s, which no installed package holds\n", profile, field, g)
			return "", false
		}
		return strings.concatenate({"packages/", owner.pkg, "/", owner.what}, context.temp_allocator), true
	}
	if page, pok := asset(path, "web_page", p.web_page); pok do cfg.web_page = page
	else do return {}, "", {}, false
	if frame, fok := asset(path, "web_frame", p.web_frame); fok do cfg.web_frame = frame
	else do return {}, "", {}, false
	if filepath.is_abs(path) {
		if project, pok := project_dir(); pok {
			if rel, err := filepath.rel(project, path, context.temp_allocator); err == nil do cfg.name = rel
		}
	}
	if p.optimization != .Default do cfg.opt = strings.to_lower(fmt.tprint(p.optimization), context.temp_allocator)
	others := make([dynamic]string, context.temp_allocator)
	for s, i in p.scenes {
		if s.guid == {} {
			fmt.eprintf("run config: the build profile %s: scene %d is empty\n", path, i + 1)
			return {}, "", {}, false
		}
		g := uuid.to_string(uuid.Identifier(s.guid), context.temp_allocator)
		if i == 0 {
			scene = g
		} else {
			append(&others, g)
		}
	}
	cfg.scenes = others[:]
	return cfg, scene, p.target, true
}

// Builds and runs the profile at `path` (absolute, or project relative) with
// the calls a run config program makes: play for a desktop target, play_web
// for a web target. The flags the invoker passes apply as they do to a
// program, and a --opt= among them wins over the profile's optimization.
//
// With --build-only it returns the build's result. A failed build ends the
// process with 1. Every other mode runs what it built (the game, the page's
// server, the --smoke check) and ends the process with that exit code, so it
// does not return: a program that wants the result and goes on calls
// build_profile.
play_profile :: proc(path: string) -> Build_Result {
	// A profile with steps builds through the program that imports them.
	if p, pok := profile_read(path); pok && len(p.steps) > 0 do os.exit(_steps_run(path, transmute([]string)p.steps[:]))
	cfg, scene, target, ok := profile_config(path)
	if !ok do os.exit(1)
	switch target {
	case .Desktop: return play(cfg, scene)
	case .Web:     return play_web(cfg, scene)
	}
	return {}
}

// Builds the profile at `path` (absolute, or project relative) the way
// play_profile does, without running it and without ending the process: the
// call for a program that wraps a profile and goes on after the build (zips
// the page, uploads it). The invoker's flags apply, --build-only is implied.
// ok=false, with the reason printed, when the build fails.
build_profile :: proc(path: string) -> Build_Result {
	cfg, scene, target, ok := profile_config(path)
	if !ok do return {target = target}
	switch target {
	case .Desktop: return build_result(cfg, scene)
	case .Web:     return build_web_result(cfg, scene)
	}
	return {}
}

// The profile the runner was given, --profile=<path>, "" without one.
profile_arg :: proc() -> string {
	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--profile=") do return arg[len("--profile="):]
	}
	return ""
}
