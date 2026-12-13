package builder

// The game builder (docs/core/Plugins.md, "Build profiles"). The profile
// runner (tools/build_runner) reads a build profile and calls it: it compiles
// the game, exports its data, and runs it. The editor and mh compile the
// runner with the host toolchain and run it from the engine root, passing the
// live-scene snapshot path as an argument.
//
// It owns the shared odin flags, the platform executable suffix,
// output-directory creation, and stdio inheritance.
//
// Children inherit THIS process's stdout/stderr, which are the pipes the editor
// reads. So `odin build` diagnostics and the game's own tagged mh_log lines both
// reach the editor console with no extra wiring.

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "moonhug:libs/catalog"
import core "moonhug:libs/core"
import "moonhug:libs/runnable"
import "moonhug:prebuild/plugin_facts"

// Appended to every `out` path, so one config source names one binary on every
// platform and nothing depends on whether the compiler adds a suffix itself.
EXE_SUFFIX :: ".exe" when ODIN_OS == .Windows else ""

// A build of one package. `flags` is the escape hatch for anything this struct
// does not name — "-debug", "-o:speed", "-target:windows_amd64", "-define:X=Y".
// It is deliberately not a schema for those: a config is code, so a config that
// needs a matrix of targets writes a loop.
Config :: struct {
	// Repo-root relative, e.g. "moonhug/packages/<game>". Empty builds the
	// project's runnable package (host_package). A build profile sets it: the
	// package the profile sits in when that declares main, else MAIN_WRAPPER.
	package_path: string,
	// The package the profile sits in, when its build is main_wrapper's: a
	// root of the build, since main_wrapper holds no code that names it.
	own_package:  string,
	out:          string,   // project relative, e.g. "builds/app" (no suffix)
	flags:        []string,
	// Assets the build ships though no scene names them, by guid or project
	// relative path: what code alone loads (a build step's plugin that draws
	// with a texture it names by guid).
	assets:       []string,
	// A browser build's page template, project relative. Empty is the
	// engine's own (moonhug/editor/builder/web/shell.html), the file to
	// copy and change: Emscripten puts the game's script at {{{ SCRIPT }}}.
	web_page:     string,
	// The image a browser build's frame is compared with by --smoke, project
	// relative. --smoke-write writes it.
	web_frame:    string,
	// The scenes the build ships besides the start scene, by guid. The export
	// walks from them too, and the build holds the plugins they need.
	scenes:       []string,
	// Project settings this build overrides for itself alone. A target with
	// a weaker device names a pipeline with fewer steps here:
	// {name = "Rendering", values = `{"pipeline": "<guid>"}`}.
	settings:     []Settings_Override,
	// Plugins the build holds beyond what its code and its scene show, by
	// package name (a build profile's extra plugins).
	plugins:      []string,
	// The optimization level when the invoker passes no --opt=, "" for the
	// runner's own choice (a build profile's optimization).
	opt:          string,
	// The name the build report gives the build, "" for the program's name.
	name:         string,
}

// The engine root, which every config path is relative to: the checkout this
// config was compiled against, three folders above this file.
find_repo_root :: proc() -> (root: string, ok: bool) {
	context.allocator = context.temp_allocator
	// #directory ends with a separator.
	return filepath.dir(filepath.dir(filepath.dir(strings.trim_right(#directory, "/\\")))), true
}

// Anchors the process at the engine root, so engine-relative paths mean the
// same thing however the config was launched. `build` does this for you.
chdir_repo_root :: proc() -> bool {
	root, _ := find_repo_root()
	if err := os.set_working_directory(root); err != nil {
		fmt.eprintf("build: cannot enter the engine root %s: %v\n", root, err)
		return false
	}
	return true
}

// A config's output path in the project, absolute: builds land in the
// project's builds/, not the engine's. Temp.
out_path :: proc(out: string) -> (path: string, ok: bool) {
	project := project_dir() or_return
	joined, _ := filepath.join({project, out}, context.temp_allocator)
	return joined, true
}

// The project the config builds and runs, absolute: MH_PROJECT, which mh and
// the editor set, else the engine's own moonhug/ folder when it is a project.
// Temp.
project_dir :: proc() -> (dir: string, ok: bool) {
	if env, found := os.lookup_env("MH_PROJECT", context.temp_allocator); found && env != "" do return env, true
	root, _ := find_repo_root()
	own, _ := filepath.join({root, "moonhug"}, context.temp_allocator)
	settings, _ := filepath.join({own, "ProjectSettings"}, context.temp_allocator)
	if os.is_directory(settings) do return own, true
	fmt.eprintf("build: no project: run it through mh or the editor, or set MH_PROJECT\n")
	return "", false
}

// The editor's toolbar modifiers arrive as flags, honored inside the rc procs
// so config files stay straight-line scripts. A plain toolbar click sends
// --dev, Alt sends none, Shift --run-only --dev, Alt+Shift --run-only:
//
//   (none)        build, export the data dir, run the export   (the shipping shape)
//   --dev         build, run against the editor's live library catalog, no export
//   --run-only    no compile: run what the last build produced (with --dev,
//                 against the live catalog, without it, against the staged data)
//   --build-only  build (and stage, without --dev), skip every run step. The
//                 Build Profiles window's Build sends it, as `mh play --build-only` does
//   --opt=<level> compile with Odin's -o:<level> (speed for a shipping
//                 build). No toolbar input sends it, `mh play --opt=speed` does.
//                 An optimized build compiles a module per package, which is
//                 ten times faster than Odin's one module for a few percent
//                 of speed. A config whose flags name -use-single-module
//                 keeps the one module.
// The program of a build whose profile's package declares no main: the
// standalone player and the plugins the build roots, no game code.
MAIN_WRAPPER :: "moonhug/main_wrapper"

// Set by a browser build: it takes no open scene (scene_arg).
@(private) _no_open_scene: bool

// The output folder of a desktop run of the open scene: the profile's
// output folder with this after it.
OPEN_SCENE_SUFFIX :: "_open_scene"

FLAGS :: [?]string{"--dev", "--run-only", "--build-only"}

build_only :: proc() -> bool { return _flag("--build-only") }
run_only   :: proc() -> bool { return _flag("--run-only") }
dev_run    :: proc() -> bool { return _flag("--dev") }
// A browser build's check in headless Chrome, and the run that writes the
// image the check compares with (web.odin).
smoke_run   :: proc() -> bool { return _flag("--smoke") }
smoke_write :: proc() -> bool { return _flag("--smoke-write") }

@(private = "file")
_flag :: proc(name: string) -> bool {
	for arg in os.args[1:] {
		if arg == name do return true
	}
	return false
}

@(private = "file")
_is_rc_flag :: proc(arg: string) -> bool {
	for f in FLAGS do if arg == f do return true
	if arg == "--smoke" || arg == "--smoke-write" do return true
	return strings.has_prefix(arg, "--opt=") || strings.has_prefix(arg, "--host=") || strings.has_prefix(arg, "--profile=")
}

// The runnable package a config with no package_path builds, repo-root relative.
// The editor passes the active Sim Host as --host=<path>. Without it, the one
// installed package whose root declares `main`, the same rule as the prebuild's
// runnable packages (docs/core/Plugins.md). None or several is an error that
// names them, since a guess would build the wrong game.
host_package :: proc() -> (path: string, ok: bool) {
	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--host=") do return arg[len("--host="):], true
	}
	if !chdir_repo_root() do return "", false
	PACKAGES :: "moonhug/packages"
	handle, err := os.open(PACKAGES)
	if err != nil {
		fmt.eprintf("build: cannot list %s: %v\n", PACKAGES, err)
		return "", false
	}
	defer os.close(handle)
	entries, rerr := os.read_dir(handle, -1, context.temp_allocator)
	if rerr != nil {
		fmt.eprintf("build: cannot list %s: %v\n", PACKAGES, rerr)
		return "", false
	}
	found := make([dynamic]string, context.temp_allocator)
	for e in entries {
		dir := strings.concatenate({PACKAGES, "/", e.name}, context.temp_allocator)
		if !strings.has_prefix(e.name, ".") && runnable.declares_main(dir) do append(&found, dir)
	}
	slice.sort(found[:])
	switch len(found) {
	case 1:
		return found[0], true
	case 0:
		fmt.eprintf("build: no installed package declares main, so there is no game to build\n")
	case:
		fmt.eprintf("build: several installed packages declare main (%s), run the config from the editor, which passes the Sim Host, or pass --host=<path>\n", strings.join(found[:], ", ", context.temp_allocator))
	}
	return "", false
}

// The level of --opt=<level>, "" without it.
opt_level :: proc() -> string {
	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--opt=") do return arg[len("--opt="):]
	}
	return ""
}

// The scene the invoker passed (the editor's Build button forwards its
// live-scene snapshot). "" when launched bare or from the Play button — the
// config's own pinned scene then applies. A browser build and --build-only
// take no open scene: they build the profile's scenes and nothing else, so its
// output and report never depend on what the editor had open.
scene_arg :: proc() -> string {
	if _no_open_scene || build_only() do return ""
	for arg in os.args[1:] {
		if !strings.has_prefix(arg, "--") do return arg
	}
	return ""
}

// THE one-call config: build, export the data dir, run the export. The
// modifiers (see FLAGS) turn the same call into a dev run, a run of the last
// build, or a build with no run, so one config file and one toolbar button
// cover every way of playing. `scene` is the pinned boot scene: its asset
// guid, or its moonhug-relative path. An invoker scene (the editor's live snapshot) is what the run
// boots, and its assets are staged beside the pinned scene's.
//
// With --build-only it returns the build's result. Every other mode runs the
// game and ends the process with the game's exit code, so it does not
// return, and a failed build ends the process with 1.
@(private)
play :: proc(cfg: Config, scene := "") -> Build_Result {
	// A run of the open scene builds into a folder of its own, beside the
	// profile's: its plugins and assets are the open scene's too, so the
	// profile's output and report stay what the profile alone builds.
	cfg := cfg
	if scene_arg() != "" do cfg.out = strings.concatenate({cfg.out, OPEN_SCENE_SUFFIX})
	result := build_result(cfg, scene)
	if !result.ok do exit_build_failed(cfg.package_path if cfg.package_path != "" else "the runnable package")
	if build_only() do return result
	if dev_run() {
		// No export: the game reads the project's files through
		// library/catalog.json, which build_result writes from them.
		// --catalog alone names that catalog: without it the game boots the
		// export beside its binary (<out>_data) when an earlier run left one,
		// however stale. The pinned scene applies when no invoker scene was
		// passed.
		if scene != "" && scene_arg() == "" do os.exit(run(result.out, "--catalog", scene))
		os.exit(run(result.out, "--catalog"))
	}
	run_build(cfg.out)
	return result // not reached: run_build ends the process
}

// The desktop build of play with no run and no exit: compiles, then exports
// the data dir (with --dev, writes library/catalog.json in place of the
// export), then writes the report. With --run-only it compiles nothing and
// hands back the last build. ok=false, with the reason printed, when any step
// fails.
@(private)
build_result :: proc(cfg: Config, scene := "") -> (result: Build_Result) {
	_note_start()
	result.target = .Desktop
	// The overrides are checked before the compile, which takes the longest.
	if _, ok := settings_overrides(cfg.settings); !ok do return
	if !build_from_scene(cfg.package_path, scene, cfg.plugins, cfg.scenes, cfg.own_package) do return
	dev := dev_run()
	if dev && !write_dev_catalog(cfg.settings) {
		fmt.eprintf("build: cannot write the catalog of %s\n", cfg.out)
		return
	}
	exe, ok := build(cfg)
	if !ok do return
	result.out = exe
	result.report, _ = report_path(cfg.out)
	if !dev {
		if !export_data(cfg, scene) {
			fmt.eprintf("build: the data export of %s failed\n", cfg.out)
			return
		}
		out_abs, _ := out_path(cfg.out)
		result.data = fmt.tprintf("%s_data", out_abs)
	}
	// A dev run ships nothing, so it writes no report.
	if !run_only() && !dev {
		opt := opt_level()
		if opt == "" do opt = cfg.opt
		if _, rok := report_write(cfg, .Desktop, opt); !rok do return
	}
	result.ok = true
	_steps_after(result)
	return
}

// Builds `cfg`, then runs the result and exits with ITS exit code, so the editor
// reports what the game reported. Does not return.
build_and_run :: proc(cfg: Config, extra: ..string) {
	exe, ok := build(cfg)
	if !ok {
		fmt.eprintf("build: build failed for %s\n", cfg.package_path if cfg.package_path != "" else "the runnable package")
		os.exit(1)
	}
	if build_only() do os.exit(0)
	os.exit(run(exe, ..extra))
}

// The project's catalog built from its files (catalog.build): every asset's
// guid, settings and sub-assets from its .meta, every artifact key from
// library/artifact_db.json, as the editor's last import left them.
project_catalog :: proc() -> (catalog.File, bool) {
	if !chdir_repo_root() do return {}, false
	project, pok := project_dir()
	if !pok do return {}, false
	cf, ok := catalog.build(project, catalog.project_asset_dirs(project), "library")
	if !ok do fmt.eprintf("build: cannot build the catalog from the project's files\n")
	return cf, ok
}

// The catalog a dev run reads, library/catalog.json, written from the
// project's files now, with the build's overrides of project settings.
write_dev_catalog :: proc(settings: []Settings_Override = nil) -> bool {
	overrides := settings_overrides(settings) or_return
	cf, ok := project_catalog()
	if !ok do return false
	cf.project_settings = overrides
	project := project_dir() or_return
	return catalog.save(&cf, filepath.join({project, "library/catalog.json"}, context.temp_allocator) or_else "")
}

// The names of the project settings the editor declares, sorted (temp): the
// tabs its generated project_settings_generated.odin loads. Read from the
// text, since a build runs with no editor.
project_settings_names :: proc() -> []string {
	out := make([dynamic]string, context.temp_allocator)
	root, _ := find_repo_root()
	data, err := os.read_entire_file(filepath.join({root, "moonhug/editor/project_settings_generated.odin"}, context.temp_allocator) or_else "", context.temp_allocator)
	if err != nil do return out[:]
	rest := string(data)
	KEY :: "project_settings_load(\""
	for {
		i := strings.index(rest, KEY)
		if i < 0 do break
		rest = rest[i + len(KEY):]
		end := strings.index_byte(rest, '"')
		if end < 0 do break
		if !slice.contains(out[:], rest[:end]) do append(&out, rest[:end])
	}
	slice.sort(out[:])
	return out[:]
}

// The build's overrides of project settings as the catalog carries them:
// settings slug -> the text of a JSON object. Stops with a message when an
// override's values are not a JSON object, when two name the same settings,
// or when its name matches no settings: no ProjectSettings/<slug>.json in the
// project and no tab of that name in the editor's generated list of settings
// (moonhug/editor/project_settings_generated.odin). Temp.
settings_overrides :: proc(settings: []Settings_Override) -> (overrides: map[string]string, ok: bool) {
	overrides = make(map[string]string, len(settings), context.temp_allocator)
	if len(settings) == 0 do return overrides, true
	project := project_dir() or_return
	names := project_settings_names()
	declared :: proc(names: []string, slug: string) -> bool {
		for name in names do if core.project_settings_slug(name) == slug do return true
		return false
	}
	for o in settings {
		slug := core.project_settings_slug(string(o.name))
		if slug == "" {
			fmt.eprintf("build: a settings override names no settings\n")
			return nil, false
		}
		value, err := json.parse_string(o.values, parse_integers = true, allocator = context.temp_allocator)
		if _, is_obj := value.(json.Object); err != nil || !is_obj {
			fmt.eprintf("build: the override of the settings %q is not a JSON object: %s\n", o.name, o.values)
			return nil, false
		}
		file := filepath.join({project, "ProjectSettings", strings.concatenate({slug, ".json"}, context.temp_allocator)}, context.temp_allocator) or_else ""
		if !os.is_file(file) && !declared(names, slug) {
			fmt.eprintf("build: the settings override %q names no project setting: no %s and no settings tab of that name in moonhug/editor/project_settings_generated.odin\n", o.name, file)
			return nil, false
		}
		if slug in overrides {
			fmt.eprintf("build: two settings overrides name the settings %q\n", o.name)
			return nil, false
		}
		overrides[slug] = o.values
	}
	return overrides, true
}

// Stage the build's data dir: <out>_data beside the binary (Unity's
// Game + Game_Data layout), copied from the project's files through a
// catalog built from them, with a relocatable catalog written beside it. `scene`
// is the config's pinned boot scene (asset guid or moonhug-relative path), stamped
// as the export's boot scene, so a bare launch boots it. The config's other
// scenes ship too, and its overrides of project settings are stamped into
// the catalog. An invoker scene
// (scene_arg, the editor's live snapshot, which the run procs forward)
// stages its assets too: it is not a catalog entry, so without that the run
// would boot a scene whose meshes and materials are not there.
export_data :: proc(cfg: Config, scene := "") -> bool {
	out, package_path := cfg.out, cfg.package_path
	overrides := settings_overrides(cfg.settings) or_return
	if !chdir_repo_root() do return false
	out_abs := out_path(out) or_return
	data_dir := fmt.tprintf("%s_data", out_abs)
	// Run-only (Shift): keep the last build's staged data.
	if run_only() {
		if !os.exists(fmt.tprintf("%s/catalog.json", data_dir)) {
			fmt.eprintf("build: no staged data at %s — build first (run without Shift)\n", data_dir)
			return false
		}
		return true
	}
	cf, cok := project_catalog()
	if !cok do return false
	_note_assets_total(len(cf.assets))
	// The export follows the game's build: the plugins it leaves out pack
	// nothing, and a packed asset that needs one stops here (build_check.odin).
	game := package_path
	if game == "" do game = host_package() or_return
	if !build_filter_catalog(&cf, host_name(game), scene) do return false
	project := project_dir() or_return
	// More roots than the boot scene: the config's other scenes, the
	// invoker's scene, and the assets the project's settings name (layers,
	// the render pipeline), which no scene names. player.json is left out: it
	// names the project's own boot scene, and this export boots the config's.
	// The assets the overrides name ship too (catalog.export).
	extra := make([dynamic]string, context.temp_allocator)
	append(&extra, ..cfg.scenes)
	append(&extra, ..cfg.assets)
	if live := scene_arg(); live != "" do append(&extra, live)
	settings, _ := filepath.glob(filepath.join({project, "ProjectSettings", "*.json"}, context.temp_allocator) or_else "", context.temp_allocator)
	for file in settings {
		name := filepath.base(file)
		if name != "player.json" do append(&extra, strings.concatenate({"ProjectSettings/", name}, context.temp_allocator))
	}
	library, _ := filepath.join({project, "library"}, context.temp_allocator)
	if !catalog.export(&cf, library, data_dir, scene, root = project, extra_roots = extra[:], project_settings = overrides, check = build_export_check) {
		fmt.eprintf("build: data export failed for %s\n", out)
		return false
	}
	return true
}

// A config's error exit with a uniform message. Does not return.
exit_build_failed :: proc(what: string) {
	fmt.eprintf("build: build failed for %s\n", what)
	os.exit(1)
}

// Runs a built binary under the catalog pipeline: --catalog against its own data dir. An invoker
// scene (the editor Build button's live-scene snapshot) forwards to the game
// and overrides the exported boot scene for THIS run only — assets still
// resolve through the catalog. Honors --build-only. Does not return.
run_build :: proc(out: string) {
	if build_only() do os.exit(0)
	if !chdir_repo_root() do os.exit(1)
	out_abs, ook := out_path(out)
	project, pok := project_dir()
	if !ook || !pok do os.exit(1)
	abs := strings.concatenate({out_abs, EXE_SUFFIX}, context.temp_allocator)
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, abs, fmt.tprintf("--project=%s", project), fmt.tprintf("--catalog=%s_data/catalog.json", out_abs))
	if scene := scene_arg(); scene != "" do append(&cmd, scene)
	os.exit(spawn(cmd[:]))
}

// Compiles `cfg` and returns the ABSOLUTE path to the binary. Creates the
// output directory first, the way `mkdir -p` did in the old scripts.
//
// Absolute matters: os.process_start resolves command[0] in the PARENT process,
// so a bare name goes through PATH but anything containing a '/' is opened
// relative to the CALLER's cwd rather than the child's working_dir. Returning
// an absolute path keeps `run` correct no matter where a config is invoked from.
build :: proc(cfg: Config) -> (exe: string, ok: bool) {
	// Anchor first: Config paths are repo-root relative, and the editor is not
	// the only caller — a config run from a terminal starts wherever you are.
	if !chdir_repo_root() do return "", false

	out_abs := out_path(cfg.out) or_return
	abs := strings.concatenate({out_abs, EXE_SUFFIX}, context.temp_allocator)

	// Run-only (Shift): skip the compile, hand back the last build's binary.
	if run_only() {
		if !os.exists(abs) {
			fmt.eprintf("build: no binary at %s — build first (run without Shift)\n", abs)
			return "", false
		}
		return abs, true
	}

	{
		context.allocator = context.temp_allocator
		os.make_directory_all(filepath.dir(out_abs))
	}

	cmd := make([dynamic]string, context.temp_allocator)
	package_path := cfg.package_path
	if package_path == "" do package_path = host_package() or_return
	append(&cmd, "odin", "build", package_path)
	// Every package in this repo needs these two, so no config repeats them.
	append(&cmd, attributes_flag(), "-collection:moonhug=moonhug")
	append(&cmd, ..cfg.flags)
	opt := opt_level()
	if opt == "" do opt = cfg.opt
	if opt != "" {
		append(&cmd, fmt.tprintf("-o:%s", opt))
		optimized := opt == "size" || opt == "speed" || opt == "aggressive"
		if optimized && !slice.contains(cfg.flags, "-use-single-module") do append(&cmd, "-use-separate-modules")
	}
	// The native libraries the plugins of the build name for the desktop or
	// for this OS in their manifests.
	libs := _desktop_plugin_libs(host_name(package_path)) or_return
	if len(libs) > 0 do append(&cmd, fmt.tprintf("-extra-linker-flags:%s", strings.join(libs, " ", context.temp_allocator)))
	append(&cmd, fmt.tprintf("-out:%s", abs))

	if spawn(cmd[:]) != 0 do return "", false
	return abs, true
}

// The files of the native libraries the plugins of `host`'s build name for
// "desktop" or for this OS ("darwin", "linux", "windows"), each relative to
// its plugin's folder (temp). ok=false, naming the plugin and the file, when
// one is not on disk.
@(private = "file")
_desktop_plugin_libs :: proc(host: string) -> (files: []string, ok: bool) {
	os_name := strings.to_lower(fmt.tprint(ODIN_OS), context.temp_allocator)
	named := plugin_facts.build_native_libraries(host, {"desktop", os_name}) or_return
	out := make([dynamic]string, context.temp_allocator)
	for l in named {
		file := strings.concatenate({PACKAGES, "/", l.plugin, "/", l.file}, context.temp_allocator)
		if !os.is_file(file) {
			fmt.eprintf("build: the plugin %s names the native library %s in its %s, and there is no %s\n", l.plugin, l.file, plugin_facts.PLUGIN_MANIFEST, file)
			return nil, false
		}
		append(&out, file)
		_note_library(l.file, l.plugin)
	}
	return out[:], true
}

// Runs a built binary with THIS process's arguments appended after `extra` —
// that is the live-scene snapshot path when Play launched us. The rc flags
// are the config's, not the game's, and are not forwarded. Returns its exit
// code. The old scripts spelled this `exec "$binary" "$@"`.
run :: proc(exe: string, extra: ..string) -> int {
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, exe)
	// The game runs in the project, like the editor.
	if project, ok := project_dir(); ok do append(&cmd, fmt.tprintf("--project=%s", project))
	// Prefs and saves of a development run stay in the project
	// (plugins/engine/user_data.odin).
	append(&cmd, "--user-data=UserSettings/user_data")
	append(&cmd, ..extra)
	for arg in os.args[1:] do if !_is_rc_flag(arg) do append(&cmd, arg)
	return spawn(cmd[:])
}

// Runs any command to completion with this process's stdio and working
// directory, returning its exit code (negative when it could not start).
spawn :: proc(command: []string) -> int {
	p, err := os.process_start({
		command = command,
		stdout  = os.stdout,
		stderr  = os.stderr,
		stdin   = os.stdin,
	})
	if err != nil {
		fmt.eprintf("build: cannot start %v: %v\n", command, err)
		return -1
	}
	// A stop sent to this config ends the child too.
	_stop_child_set(p.pid)
	_stop_install()
	defer _stop_child_set(0)
	state, werr := os.process_wait(p)
	if werr != nil {
		fmt.eprintf("build: wait failed for %v: %v\n", command, werr)
		return -1
	}
	return state.exit_code
}

// -custom-attribute with the prebuild's list of declared attributes
// (builds/custom_attributes.txt under `repo_root`, "" for the working
// directory): the compiler accepts the engine's attributes and reports any
// other unknown one. With no list yet, every unknown attribute is ignored.
attributes_flag :: proc(repo_root := "") -> string {
	path := "builds/custom_attributes.txt"
	if repo_root != "" do path, _ = filepath.join({repo_root, path}, context.temp_allocator)
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil || len(data) == 0 do return "-ignore-unknown-attributes"
	return fmt.tprintf("-custom-attribute:%s", string(data))
}
