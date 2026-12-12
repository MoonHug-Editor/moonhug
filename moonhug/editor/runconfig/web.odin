package runconfig

// The browser export of a run config (docs/core/ExportRoadmap.md).
//
// play_web builds a folder a web server can serve: index.html, index.js,
// index.wasm and index.data. The steps:
//
//   1. Odin compiles the game to one wasm object for wasi_wasm32. That target
//      keeps core:os, so the game's code is the desktop code.
//   2. The exported data folder and the project's settings are packed into
//      index.data, which the page loads into Emscripten's file system at
//      /data and /ProjectSettings.
//   3. Emscripten links the object with SDL, SDL_mixer, the stb objects Odin
//      ships and the native libraries the plugins of the build name for the
//      web in their manifests (`native_libraries`, Box2D for physics2d).
//
// The files of the link are in web/ beside this file:
//
//   shim.c         main and the frame loop
//   libc_first.c   makes Emscripten's C library win over Odin's libc shim
//   pre.js         the WASI file calls Emscripten lacks, the SDL_mixer imports
//                  and the memory view refresh
//   shell.html     the page
//
// What the link needs on the machine:
//
//   Emscripten     the External Tools user setting or EMSDK names the emsdk
//                  folder, or its tools are on PATH
//   the libraries  libSDL3.a, libSDL3_mixer.a and the plugins' libraries
//                  (box2d_wasm.o) in one folder: MH_WEB_LIBS, or external/web
//                  in the engine store, where `mh web-libs` builds them. A
//                  plugin's library named `vendor:<path>` is Odin's
//                  vendor/<path> (box3d_wasm.o for physics3d)
//
// Rules of the link, each one found the hard way:
//
//   - JSPI, not Asyncify: Asyncify's pass over a game takes minutes. A frame
//     therefore never blocks (gfx takes the swapchain texture without
//     waiting on wasm).
//   - One heap: Emscripten has no allocator of its own (MALLOC=none). malloc
//     comes from Odin's libc shim and the other names from
//     plugins/engine/standalone_web_alloc.odin.
//   - libc_first.o and -lc come before the game object, or the shim's `sin`
//     calls itself.
//   - The page runs in a browser with WebGPU and JSPI.

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "moonhug:prebuild/plugin_facts"

@(private = "file")
WEB_KIT :: "moonhug/editor/runconfig/web"

// The Odin vendor libraries the engine shell links, as the wasm objects Odin
// ships. A plugin's own library is named in its manifest (_web_plugin_libs).
@(private = "file")
WEB_VENDOR_OBJECTS :: [?]string{"stb/lib/stb_image_wasm.o", "stb/lib/stb_truetype_wasm.o", "stb/lib/stb_rect_pack_wasm.o", "stb/lib/stb_sprintf_wasm.o"}

// The engine shell's libraries, in the web libraries folder.
@(private = "file")
WEB_LIBS :: [?]string{"libSDL3_mixer.a", "libSDL3.a"}

// A plugin's library under Odin's vendor folder: `vendor:<path>`.
WEB_VENDOR_PREFIX :: "vendor:"

WEB_PORT :: "6931"

// The one-call config of a browser build: compile, export the data, link the
// page into the folder `cfg.out`, then serve it and open a browser.
// --build-only stops before serving and returns the build's result, --run-only
// serves the last build. A browser build has no dev run: --dev is refused. A
// failed build ends the process with 1. Every mode but --build-only ends the
// process with the code of what it ran and does not return: a program that
// wants the result of a build and goes on calls build_web_result.
//
// --smoke checks the page in place of serving it: headless Chrome opens it,
// and the run fails when the page logs a warning or an error, draws nothing,
// or its frame is far from the image `cfg.web_frame` names (web/smoke.mjs).
// --smoke-write writes that image from this run.
play_web :: proc(cfg: Config, scene := "") -> Build_Result {
	if dev_run() {
		fmt.eprintf("run config: a browser build reads only exported data, run it without --dev (mh play <package>:<config>)\n")
		os.exit(1)
	}
	result := build_web_result(cfg, scene)
	if !result.ok do exit_build_failed(cfg.out)
	if build_only() do return result
	out_abs := result.out
	if smoke, write := smoke_run(), smoke_write(); smoke || write {
		os.exit(_web_smoke(cfg, out_abs, write))
	}
	fmt.printf("run config: serving %s on http://localhost:%s/index.html\n", out_abs, WEB_PORT)
	// emrun opens Safari on macOS whatever the default browser is, so it
	// only serves. The system's opener shows the page a moment later, once
	// the server listens, in the default browser.
	url := fmt.tprintf("http://localhost:%s/index.html", WEB_PORT)
	when ODIN_OS == .Windows {
		opener := []string{"cmd", "/c", fmt.tprintf("timeout /t 1 >nul & start %s", url)}
	} else {
		opener := []string{"sh", "-c", fmt.tprintf("sleep 1; %s %s", "open" when ODIN_OS == .Darwin else "xdg-open", url)}
	}
	if _, err := os.process_start({command = opener}); err != nil do fmt.eprintf("run config: cannot open the browser (%v), open %s by hand\n", err, url)
	os.exit(spawn({_em("emrun"), "--no_browser", "--port", WEB_PORT, fmt.tprintf("%s/index.html", out_abs)}))
}

@(private = "file")
_web_smoke :: proc(cfg: Config, out_abs: string, write: bool) -> int {
	project, ok := project_dir()
	if !ok do return 1
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, _web_node(), WEB_KIT + "/smoke.mjs", out_abs, fmt.tprintf("--shot=%s_obj/smoke.png", out_abs))
	frame := fmt.tprintf("%s/%s", project, cfg.web_frame)
	switch {
	case write && cfg.web_frame == "":
		fmt.eprintf("run config: --smoke-write needs web_frame in the config, the image to write\n")
		return 1
	case write:
		cmd[3] = fmt.tprintf("--shot=%s", frame)
	case cfg.web_frame != "" && !os.exists(frame):
		fmt.eprintf("run config: no image at %s, write it with --smoke-write\n", cfg.web_frame)
		return 1
	case cfg.web_frame != "":
		append(&cmd, fmt.tprintf("--expect=%s", frame))
	}
	return spawn(cmd[:])
}

// Node, which Emscripten's SDK ships: the one in the emsdk folder, else the
// one on PATH.
@(private = "file")
_web_node :: proc() -> string {
	context.allocator = context.temp_allocator
	if sdk := emsdk_folder(); sdk != "" {
		found_nodes, _ := filepath.glob(fmt.tprintf("%s/node/*/bin/node*", strings.trim_right(sdk, "/\\")))
		if len(found_nodes) > 0 do return found_nodes[0]
	}
	return "node"
}

// The browser build of play_web with no serve and no exit: compiles, exports,
// links and writes the report, or with --run-only finds the last build's
// page. ok=false, with the reason printed, when any step fails.
build_web_result :: proc(cfg: Config, scene := "") -> (result: Build_Result) {
	result.target = .Web
	if !chdir_repo_root() do return
	out_abs, ok := out_path(cfg.out)
	if !ok do return
	result.out = out_abs
	result.data = out_abs
	result.report, _ = report_path(cfg.out)
	if run_only() {
		if !os.exists(fmt.tprintf("%s/index.html", out_abs)) {
			fmt.eprintf("run config: no page at %s, build first (run without Shift)\n", out_abs)
			return
		}
		result.ok = true
		return
	}
	result.ok = build_web(cfg, scene)
	if result.ok do _steps_after(result)
	return
}

// Compiles, exports and links: the page folder at `cfg.out`, with the wasm
// object and the generated link files in <out>_obj, and the report beside the
// page folder (report_write).
build_web :: proc(cfg: Config, scene := "") -> bool {
	_note_start()
	if !chdir_repo_root() do return false
	if !_web_tools_ready() do return false
	if _, ok := settings_overrides(cfg.settings); !ok do return false
	if !build_from_scene(cfg.package_path, scene, cfg.plugins, cfg.scenes) do return false
	out_abs := out_path(cfg.out) or_return
	obj_dir := fmt.tprintf("%s_obj", out_abs)
	{
		context.allocator = context.temp_allocator
		os.make_directory_all(out_abs)
		os.make_directory_all(obj_dir)
	}

	// The game, one object. An optimized build by default: the browser runs
	// what this writes, with no native code generator behind it.
	object := fmt.tprintf("%s/game.wasm.o", obj_dir)
	package_path := cfg.package_path
	if package_path == "" do package_path = host_package() or_return
	opt := opt_level()
	if opt == "" do opt = cfg.opt
	if opt == "" do opt = "speed"
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, "odin", "build", package_path, "-target:wasi_wasm32", "-build-mode:obj", "-define:SDL3_WASM_LIB=env.o")
	append(&cmd, attributes_flag(), "-collection:moonhug=moonhug")
	append(&cmd, ..cfg.flags)
	append(&cmd, fmt.tprintf("-o:%s", opt), fmt.tprintf("-out:%s", object))
	if spawn(cmd[:]) != 0 do return false

	if !export_data(cfg, scene) do return false
	if !_web_link(out_abs, obj_dir, object, host_name(package_path), cfg.web_page) do return false
	_, rok := report_write(cfg, .Web, opt)
	return rok
}

// The files of the native libraries the plugins of `host`'s build name for
// the web, in the order of the link (temp). A name is a file in `libs`, the
// web libraries folder, or `vendor:<path>`, a file in Odin's vendor folder.
// ok=false, naming the plugin and the file, when one is not on disk.
@(private = "file")
_web_plugin_libs :: proc(host, libs: string) -> (files: []string, ok: bool) {
	named := plugin_facts.build_native_libraries(host, {"web"}) or_return
	out := make([dynamic]string, context.temp_allocator)
	for l in named {
		file := fmt.tprintf("%s/%s", libs, l.file)
		if strings.has_prefix(l.file, WEB_VENDOR_PREFIX) {
			file = fmt.tprintf("%s/vendor/%s", strings.trim_right(ODIN_ROOT, "/\\"), l.file[len(WEB_VENDOR_PREFIX):])
		}
		if !os.is_file(file) {
			fmt.eprintf("run config: the plugin %s names the native library %s for the web in its %s, and there is no %s. Build the browser libraries with `mh web-libs`, or fix the name.\n", l.plugin, l.file, plugin_facts.PLUGIN_MANIFEST, file)
			return nil, false
		}
		append(&out, file)
		_note_library(l.file, l.plugin)
	}
	return out[:], true
}

@(private = "file")
_web_link :: proc(out_abs, obj_dir, object, host: string, page := "") -> bool {
	project := project_dir() or_return
	shell := WEB_KIT + "/shell.html"
	if page != "" {
		shell = fmt.tprintf("%s/%s", project, page)
		if !os.exists(shell) {
			fmt.eprintfln("the page template %s is not in the project", page)
			return false
		}
	}
	libs := _web_libs_dir() or_return
	plugin_libs := _web_plugin_libs(host, libs) or_return

	// What the object imports by module, written `<module>..<name>`. The
	// linker needs every one named, and SDL_mixer's become exports the page
	// forwards to.
	names, nok := _capture({_em("emnm"), object})
	if !nok do return false
	imports := make([dynamic]string, context.temp_allocator)
	mixer := make([dynamic]string, context.temp_allocator)
	wasi := make([dynamic]string, context.temp_allocator)
	for line in strings.split_lines(names, context.temp_allocator) {
		fields := strings.fields(line, context.temp_allocator)
		if len(fields) != 2 || fields[0] != "U" do continue
		split := strings.index(fields[1], "..")
		if split < 0 do continue
		append(&imports, fields[1])
		module, name := fields[1][:split], fields[1][split + 2:]
		switch module {
		case "system:SDL3_mixer":       append(&mixer, name)
		case "wasi_snapshot_preview1": append(&wasi, name)
		case:
			fmt.eprintf("run config: the game imports %s from %q, which a browser build does not supply\n", name, module)
			return false
		}
	}
	lib_js := fmt.tprintf("%s/imports_lib.js", obj_dir)
	names_js := fmt.tprintf("%s/mixer_names.js", obj_dir)
	{
		b := strings.builder_make(context.temp_allocator)
		strings.write_string(&b, "// Names only, so the linker accepts them. pre.js supplies the functions.\nconst lib = {};\nfor (const n of [")
		for n in imports do fmt.sbprintf(&b, "%q, ", n)
		strings.write_string(&b, "]) lib[n] = function () {};\naddToLibrary(lib);\n")
		if os.write_entire_file(lib_js, transmute([]u8)strings.to_string(b)) != nil do return false
		m := strings.builder_make(context.temp_allocator)
		strings.write_string(&m, "var MH_MIXER_NAMES = [")
		for n in mixer do fmt.sbprintf(&m, "%q, ", n)
		strings.write_string(&m, "];\n")
		if os.write_entire_file(names_js, transmute([]u8)strings.to_string(m)) != nil do return false
	}

	shim := fmt.tprintf("%s/shim.o", obj_dir)
	first := fmt.tprintf("%s/libc_first.o", obj_dir)
	if spawn({_em("emcc"), "-c", WEB_KIT + "/shim.c", "-O2", "-o", shim}) != 0 do return false
	// No optimization and no builtins: the references must stay.
	if spawn({_em("emcc"), "-c", WEB_KIT + "/libc_first.c", "-O0", "-fno-builtin", "-o", first}) != 0 do return false

	exported := strings.builder_make(context.temp_allocator)
	strings.write_string(&exported, "-sEXPORTED_FUNCTIONS=_main,_malloc,_free,_mh_web_heap_bytes,_mh_web_live_bytes")
	for n in mixer do fmt.sbprintf(&exported, ",_%s", n)

	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, _em("em++"), first, shim, "-lc", object)
	for o in WEB_VENDOR_OBJECTS do append(&cmd, fmt.tprintf("%s/vendor/%s", strings.trim_right(ODIN_ROOT, "/\\"), o))
	for l in plugin_libs do append(&cmd, l)
	for l in WEB_LIBS {
		append(&cmd, fmt.tprintf("%s/%s", libs, l))
		_note_library(l, "")
	}
	append(&cmd, "--use-port=emdawnwebgpu", "--js-library", lib_js, "--pre-js", names_js, "--pre-js", WEB_KIT + "/pre.js", "--shell-file", shell)
	append(&cmd, "-lidbfs.js", "-sJSPI", "-sALLOW_MEMORY_GROWTH", "-sMALLOC=none", "-sFORCE_FILESYSTEM", "-sINITIAL_MEMORY=32MB", "-sSTACK_SIZE=4MB")
	// The WASI calls are undefined at link time: pre.js adds them when the
	// module starts. Every other undefined name fails the build below.
	append(&cmd, "-sERROR_ON_UNDEFINED_SYMBOLS=0", "-Wl,--allow-multiple-definition")
	append(&cmd, strings.to_string(exported), "-sEXPORTED_RUNTIME_METHODS=HEAPU8,FS", "-O2", "--profiling-funcs")
	append(&cmd, "--preload-file", fmt.tprintf("%s_data@/data", out_abs), "--preload-file", fmt.tprintf("%s/ProjectSettings@/ProjectSettings", project))
	append(&cmd, "-o", fmt.tprintf("%s/index.html", out_abs))

	state, stdout, stderr, err := os.process_exec({command = cmd[:]}, context.temp_allocator)
	if err != nil {
		fmt.eprintf("run config: cannot start %s: %v\n", cmd[0], err)
		return false
	}
	failed := state.exit_code != 0
	UNDEFINED :: "undefined symbol: "
	for line in strings.split_lines(strings.concatenate({string(stdout), string(stderr)}, context.temp_allocator), context.temp_allocator) {
		at := strings.index(line, UNDEFINED)
		if at < 0 {
			if strings.trim_space(line) != "" do fmt.eprintln(line)
			continue
		}
		name := line[at + len(UNDEFINED):]
		if end := strings.index_byte(name, ' '); end >= 0 do name = name[:end]
		known := false
		for w in wasi do if w == name { known = true; break }
		if known do continue
		fmt.eprintln(line)
		failed = true
	}
	if failed do fmt.eprintf("run config: the browser link failed\n")
	return !failed
}

// The emsdk folder: the `emsdk` field of the External Tools user setting
// (UserSettings/external_tools.json in the project), else the EMSDK
// environment variable, "" for neither. The setting wins: it is the
// developer's choice for this project, the variable is machine wide. Temp.
emsdk_folder :: proc() -> string {
	if project, ok := project_dir(); ok {
		if data, err := os.read_entire_file(strings.concatenate({project, "/UserSettings/external_tools.json"}, context.temp_allocator), context.temp_allocator); err == nil {
			if value, perr := json.parse(data, allocator = context.temp_allocator); perr == nil {
				if obj, is_obj := value.(json.Object); is_obj {
					text, _ := obj["emsdk"].(json.String)
					if folder := strings.trim_space(string(text)); folder != "" do return folder
				}
			}
		}
	}
	if sdk, found := os.lookup_env("EMSDK", context.temp_allocator); found && sdk != "" do return sdk
	return ""
}

// EM_CONFIG was set by _em, not by the user.
@(private = "file") _em_config_ours: bool

// An Emscripten tool: in the emsdk folder (emsdk_folder), else on PATH.
@(private)
_em :: proc(tool: string) -> string {
	if sdk := emsdk_folder(); sdk != "" {
		// A relative EMSDK becomes a full path: Emscripten runs its own tools
		// from other folders, where a relative settings file is not found.
		if !filepath.is_abs(sdk) {
			if full, err := filepath.abs(sdk, context.temp_allocator); err == nil do sdk = full
		}
		// The tools the build starts read EMSDK too, also when the folder
		// comes from the user setting.
		os.set_env("EMSDK", sdk)
		// Emscripten's settings file is in the emsdk folder. One this process
		// set follows the folder, since the editor asks again after the
		// setting changes. One the user set stays.
		if _, set := os.lookup_env("EM_CONFIG", context.temp_allocator); !set || _em_config_ours {
			os.set_env("EM_CONFIG", fmt.tprintf("%s/.emscripten", strings.trim_right(sdk, "/\\")))
			_em_config_ours = true
		}
		return fmt.tprintf("%s/upstream/emscripten/%s", strings.trim_right(sdk, "/\\"), tool)
	}
	return tool
}

@(private = "file")
_web_tools_ready :: proc() -> bool {
	if problem := web_tools_problem(); problem != "" {
		fmt.eprintf("run config: %s\n", problem)
		return false
	}
	return true
}

// What stops a browser build on this machine before it starts, "" when
// nothing does: Emscripten does not run, or a browser library is missing.
// The editor asks before it starts a web build. Temp.
web_tools_problem :: proc() -> string {
	if _, ok := _capture({_em("emcc"), "--version"}, quiet = true); !ok {
		if sdk := emsdk_folder(); sdk != "" {
			return fmt.tprintf("a browser build needs Emscripten: the emsdk folder is %s, which has no working emcc. It comes from Project Settings, External Tools, else from EMSDK (docs/general/InstallBuildAndRun.md)", sdk)
		}
		return "a browser build needs Emscripten: name the emsdk folder in Project Settings, External Tools, or set EMSDK, or put emcc on PATH (docs/general/InstallBuildAndRun.md)"
	}
	_, problem := _web_libs_find()
	return problem
}

// The folder with the libraries built for the browser: MH_WEB_LIBS, else
// external/web in the engine store (MH_ENGINES, else ~/.moonhug/engines, the
// same rule as tools/mh/engines.odin). Temp.
@(private = "file")
_web_libs_dir :: proc() -> (dir: string, ok: bool) {
	problem: string
	dir, problem = _web_libs_find()
	if problem != "" {
		fmt.eprintf("run config: %s\n", problem)
		return "", false
	}
	return dir, true
}

// The folder of _web_libs_dir, or what is missing in it. Temp.
@(private = "file")
_web_libs_find :: proc() -> (dir: string, problem: string) {
	if env, found := os.lookup_env("MH_WEB_LIBS", context.temp_allocator); found && env != "" {
		dir = env
	} else {
		store, sfound := os.lookup_env("MH_ENGINES", context.temp_allocator)
		if !sfound || store == "" {
			home := os.get_env("HOME", context.temp_allocator)
			if home == "" do home = os.get_env("USERPROFILE", context.temp_allocator)
			store = strings.concatenate({home, "/.moonhug/engines"}, context.temp_allocator)
		}
		dir, _ = filepath.join({store, "external", "web"}, context.temp_allocator)
	}
	for l in WEB_LIBS {
		if os.exists(fmt.tprintf("%s/%s", dir, l)) do continue
		return "", fmt.tprintf("no %s in %s: build the browser libraries with `mh web-libs`", l, dir)
	}
	return dir, ""
}

@(private)
_capture :: proc(command: []string, quiet := false) -> (out: string, ok: bool) {
	state, stdout, stderr, err := os.process_exec({command = command}, context.temp_allocator)
	if err != nil || state.exit_code != 0 {
		if !quiet do fmt.eprintf("run config: %s failed: %s\n", command[0], string(stderr))
		return "", false
	}
	return string(stdout), true
}
