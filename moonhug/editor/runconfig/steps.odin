package runconfig

// Build steps: code of the project that runs around a profile's build
// (docs/core/Plugins.md, "Build steps").
//
// A step is a proc marked @(build_step) in a package's build_steps/ folder. A
// profile lists the steps it runs as "<package>/<proc name>", in order. The stock runner cannot
// import a step it does not know, so for a profile with steps it writes a
// small program that imports their packages, compiles it and hands the build
// over to it (play_profile).
//
// Each step runs twice: before the build, where it changes the Config (adds a
// compiler flag), and after it, where it reads the result (the output paths
// and the report). A run of the last build (--run-only) runs no step.

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"

Build_Moment :: enum {
	// The profile is read, nothing is compiled. The step changes cfg.
	Before,
	// The build is on disk. The step reads result.
	After,
}

// What a step works on.
Build :: struct {
	moment:  Build_Moment,
	// The profile, project relative.
	profile: string,
	target:  Build_Target,
	// The build's settings. A step changes them in Before.
	cfg:     ^Config,
	// What the build made. Set in After.
	result:  Build_Result,
}

Build_Step :: #type proc(b: ^Build)

// The folder of a package that holds its steps.
BUILD_STEPS_DIR :: "build_steps"

// Adds a compiler flag to the build, such as -define:NAME=value. Before only.
step_add_flag :: proc(b: ^Build, flag: string) {
	flags := make([dynamic]string, context.temp_allocator)
	append(&flags, ..b.cfg.flags)
	append(&flags, strings.clone(flag, context.temp_allocator))
	b.cfg.flags = flags[:]
}

// Adds a plugin to the build, as a name in the profile's `plugins` does: the
// build then holds it though neither the game's code nor its scenes show it.
// A step that needs code in the game ships that code as a plugin and adds it
// here. Before only.
step_add_plugin :: proc(b: ^Build, name: string) {
	if slice.contains(b.cfg.plugins, name) do return
	plugins := make([dynamic]string, context.temp_allocator)
	append(&plugins, ..b.cfg.plugins)
	append(&plugins, strings.clone(name, context.temp_allocator))
	b.cfg.plugins = plugins[:]
}

// Adds an asset to the build's data, by guid or project relative path. An
// export ships what its scenes name, so an asset that only code loads by guid
// is left out: a step whose plugin draws with such an asset adds it here.
// Before only.
step_add_asset :: proc(b: ^Build, asset: string) {
	if slice.contains(b.cfg.assets, asset) do return
	assets := make([dynamic]string, context.temp_allocator)
	append(&assets, ..b.cfg.assets)
	append(&assets, strings.clone(asset, context.temp_allocator))
	b.cfg.assets = assets[:]
}

// The engine's version, the text of moonhug/version. "" when it does not read.
engine_version :: proc() -> string {
	root, ok := find_repo_root()
	if !ok do return ""
	data, err := os.read_entire_file(strings.concatenate({root, "/moonhug/version"}, context.temp_allocator), context.temp_allocator)
	if err != nil do return ""
	return strings.trim_space(string(data))
}

@(private) _steps:       []Build_Step
@(private) _steps_build: Build

// Runs the After moment of the steps. The two builders call it once the
// build and its report are on disk.
@(private)
_steps_after :: proc(result: Build_Result) {
	if len(_steps) == 0 || run_only() do return
	_steps_build.moment = .After
	_steps_build.result = result
	for step in _steps do step(&_steps_build)
}

// Marks a proc as a build step: a proc(b: ^Build) in a package's build_steps/
// folder. A build profile lists the steps it runs, and the inspector offers
// the marked procs for that list.
//
// play_profile for a profile with steps: the program the runner writes calls
// it with the steps the profile lists, in order.
@(reserved)
@(extension_point={attribute="build_step", target="proc", fields=""})
play_profile_steps :: proc(path: string, steps: []Build_Step) -> Build_Result {
	cfg, scene, target, ok := profile_config(path)
	if !ok do os.exit(1)
	_steps = steps
	_steps_build = Build{moment = .Before, profile = cfg.name, target = target, cfg = &cfg}
	if !run_only() {
		for step in steps do step(&_steps_build)
	}
	switch target {
	case .Desktop: return play(cfg, scene)
	case .Web:     return play_web(cfg, scene)
	}
	return {}
}

// Every build step of the installed packages, "<package>/<proc name>", sorted:
// the procs marked @(build_step) in packages/<package>/build_steps/*.odin.
// Read from the text, since the folder is outside every other compile.
// `packages` is the packages folder as the caller sees it.
build_steps_scan :: proc(packages: string, allocator := context.allocator) -> []string {
	out := make([dynamic]string, allocator)
	dir, err := os.open(packages)
	if err != nil do return out[:]
	defer os.close(dir)
	pkgs, _ := os.read_dir(dir, -1, context.temp_allocator)
	for pkg in pkgs {
		folder := strings.concatenate({packages, "/", pkg.name, "/", BUILD_STEPS_DIR}, context.temp_allocator)
		fd, ferr := os.open(folder)
		if ferr != nil do continue
		files, _ := os.read_dir(fd, -1, context.temp_allocator)
		os.close(fd)
		for f in files {
			if !strings.has_suffix(f.name, ".odin") do continue
			data, rerr := os.read_entire_file(strings.concatenate({folder, "/", f.name}, context.temp_allocator), context.temp_allocator)
			if rerr != nil do continue
			marked := false
			text := string(data)
			for line in strings.split_lines_iterator(&text) {
				l := strings.trim_space(line)
				if strings.has_prefix(l, "@(build_step") {
					marked = true
					continue
				}
				if !marked || l == "" || strings.has_prefix(l, "//") || strings.has_prefix(l, "@(") do continue
				marked = false
				if i := strings.index(l, "::"); i > 0 && strings.contains(l[i:], "proc") {
					append(&out, strings.concatenate({pkg.name, "/", strings.trim_space(l[:i])}, allocator))
				}
			}
		}
	}
	slice.sort(out[:])
	return out[:]
}

// Writes, compiles and runs the program that builds the profile at `path`
// with its `steps`, each "<package>/<proc name>". It gets this process's own
// arguments. Returns its exit code.
@(private)
_steps_run :: proc(path: string, steps: []string) -> int {
	if !chdir_repo_root() do return 1
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "package main\n\n// Written by the profile runner for a profile with build steps. Do not edit.\n\nimport rc \"moonhug:editor/runconfig\"\n")
	packages := make([dynamic]string, context.temp_allocator)
	calls := make([dynamic]string, context.temp_allocator)
	known := build_steps_scan(PACKAGES, context.temp_allocator)
	for step in steps {
		pkg, _, name := strings.partition(step, "/")
		if pkg == "" || name == "" || strings.contains(name, "/") {
			fmt.eprintf("run config: the build profile %s: the step %q is not <package>/<proc name>\n", path, step)
			return 1
		}
		if !slice.contains(known, step) {
			fmt.eprintf("run config: the build profile %s: no build step %s, a proc %s marked @(build_step) in %s/%s/%s\n", path, step, name, PACKAGES, pkg, BUILD_STEPS_DIR)
			return 1
		}
		i, found := slice.linear_search(packages[:], pkg)
		if !found {
			i = len(packages)
			append(&packages, pkg)
			fmt.sbprintf(&b, "import s%d \"moonhug:packages/%s/%s\"\n", i, pkg, BUILD_STEPS_DIR)
		}
		append(&calls, fmt.tprintf("s%d.%s", i, name))
	}
	fmt.sbprintf(&b, "\nmain :: proc() {{\n\trc.play_profile_steps(%q, {{%s}})\n}}\n", path, strings.join(calls[:], ", ", context.temp_allocator))

	// One program per profile: the package and the file name, since two
	// packages may each hold a run.buildprofile.
	slug := strings.trim_suffix(filepath.base(path), filepath.ext(path))
	if owner := _asset_plugin(path); owner != "" do slug = strings.concatenate({owner, "_", slug}, context.temp_allocator)
	slug, _ = strings.replace_all(slug, " ", "_", context.temp_allocator)
	source := fmt.tprintf("builds/build_steps_%s.odin", slug)
	exe := fmt.tprintf("builds/build_steps_%s%s", slug, EXE_SUFFIX)
	os.make_directory("builds")
	if os.write_entire_file(source, transmute([]byte)strings.to_string(b)) != nil {
		fmt.eprintf("run config: cannot write %s\n", source)
		return 1
	}
	if spawn({"odin", "build", source, "-file", attributes_flag(), "-collection:moonhug=moonhug", fmt.tprintf("-out:%s", exe)}) != 0 {
		fmt.eprintf("run config: the build steps of %s do not compile\n", path)
		return 1
	}
	root, _ := find_repo_root()
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, strings.concatenate({root, "/", exe}, context.temp_allocator))
	append(&cmd, ..os.args[1:])
	return spawn(cmd[:])
}
