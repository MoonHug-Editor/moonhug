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
//   3. Emscripten links the object with SDL, SDL_mixer, Box2D and the wasm
//      objects Odin ships for its other vendor libraries.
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
//   Emscripten     EMSDK names the emsdk folder, or its tools are on PATH
//   the libraries  libSDL3.a, libSDL3_mixer.a and box2d_wasm.o in one folder:
//                  MH_WEB_LIBS, or external/web in the engine store, where
//                  `mh web-libs` builds them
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

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strconv"
import "core:strings"
import "moonhug:libs/catalog"

@(private = "file")
WEB_KIT :: "moonhug/editor/runconfig/web"

// The Odin vendor libraries a game links, as the wasm objects Odin ships.
// Box2D's is built by `mh web-libs`: some Odin installs ship a placeholder.
@(private = "file")
WEB_VENDOR_OBJECTS :: [?]string{"box3d/lib/box3d_wasm.o", "stb/lib/stb_image_wasm.o", "stb/lib/stb_truetype_wasm.o", "stb/lib/stb_rect_pack_wasm.o", "stb/lib/stb_sprintf_wasm.o"}

@(private = "file")
WEB_LIBS :: [?]string{"box2d_wasm.o", "libSDL3_mixer.a", "libSDL3.a"}

WEB_PORT :: "6931"

// The one-call config of a browser build: compile, export the data, link the
// page into the folder `cfg.out`, then serve it and open a browser.
// --build-only stops before serving, --run-only serves the last build. A
// browser build has no dev run: --dev is refused. Does not return.
//
// --smoke checks the page in place of serving it: headless Chrome opens it,
// and the run fails when the page logs a warning or an error, draws nothing,
// or its frame is far from the image `cfg.web_frame` names (web/smoke.mjs).
// --smoke-write writes that image from this run.
play_web :: proc(cfg: Config, scene := "") {
	if dev_run() {
		fmt.eprintf("run config: a browser build reads only exported data, run it without --dev (mh play <package>:<config>)\n")
		os.exit(1)
	}
	if !chdir_repo_root() do os.exit(1)
	out_abs, ok := out_path(cfg.out)
	if !ok do os.exit(1)
	if !run_only() {
		if !build_web(cfg, scene) do exit_build_failed(cfg.out)
	} else if !os.exists(fmt.tprintf("%s/index.html", out_abs)) {
		fmt.eprintf("run config: no page at %s, build first (run without Shift)\n", out_abs)
		os.exit(1)
	}
	if build_only() do os.exit(0)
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
	if sdk, found := os.lookup_env("EMSDK", context.temp_allocator); found && sdk != "" {
		found_nodes, _ := filepath.glob(fmt.tprintf("%s/node/*/bin/node*", strings.trim_right(sdk, "/\\")))
		if len(found_nodes) > 0 do return found_nodes[0]
	}
	return "node"
}

// Compiles, exports and links: the page folder at `cfg.out`, with the wasm
// object and the generated link files in <out>_obj.
build_web :: proc(cfg: Config, scene := "") -> bool {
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
	if !_web_link(out_abs, obj_dir, object, cfg.web_page) do return false
	_web_size_report(out_abs)
	return true
}

// What the page costs to download: each file as it is and gzipped, which is
// about what a web server sends, then the largest files of the data.
@(private = "file")
_web_size_report :: proc(out_abs: string) {
	context.allocator = context.temp_allocator
	mb :: proc(n: i64) -> f64 { return f64(n) / (1024 * 1024) }
	fmt.println("run config: the page")
	for name in ([]string{"index.wasm", "index.data", "index.js"}) {
		path := fmt.tprintf("%s/%s", out_abs, name)
		raw: i64
		if st, err := os.stat(path, context.temp_allocator); err == nil do raw = st.size
		zipped := "?"
		if text, ok := _capture({"sh", "-c", fmt.tprintf("gzip -9 -c %q | wc -c", path)}, quiet = true); ok {
			if n, nok := strconv.parse_i64(strings.trim_space(text)); nok do zipped = fmt.tprintf("%.1f", mb(n))
		}
		fmt.printfln("  %-11s %6.1f MB, %s MB gzipped", name, mb(raw), zipped)
	}

	data_dir := fmt.tprintf("%s_data", out_abs)
	names := make(map[string]string) // artifact key -> asset path
	if bytes, err := os.read_entire_file(fmt.tprintf("%s/catalog.json", data_dir), context.temp_allocator); err == nil {
		if cf, ok := catalog.parse(bytes); ok {
			for _, e in cf.assets do if e.artifact != "" do names[e.artifact] = e.path
		}
	}
	Sized :: struct { size: i64, name: string }
	files := make([dynamic]Sized)
	w := os.walker_create(data_dir)
	defer os.walker_destroy(&w)
	for info in os.walker_walk(&w) {
		if info.type != .Regular do continue
		name, _ := filepath.rel(data_dir, info.fullpath)
		// An artifact file is `<key>.bin` or `<key>_<part>.bin`: say whose.
		stem := filepath.stem(info.name)
		key := stem[:strings.index_byte(stem, '_')] if strings.contains_rune(stem, '_') else stem
		if asset, known := names[key]; known do name = fmt.tprintf("%s (%s)", asset, info.name)
		append(&files, Sized{info.size, strings.clone(name)})
	}
	slice.sort_by(files[:], proc(a, b: Sized) -> bool { return a.size > b.size })
	fmt.println("run config: the largest files of the data")
	for f, i in files {
		if i == 8 do break
		fmt.printfln("  %6.1f MB  %s", mb(f.size), f.name)
	}
}

@(private = "file")
_web_link :: proc(out_abs, obj_dir, object: string, page := "") -> bool {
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
	for l in WEB_LIBS do append(&cmd, fmt.tprintf("%s/%s", libs, l))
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

// An Emscripten tool: in the emsdk folder EMSDK names, else on PATH.
@(private = "file")
_em :: proc(tool: string) -> string {
	if sdk, found := os.lookup_env("EMSDK", context.temp_allocator); found && sdk != "" {
		// A relative EMSDK becomes a full path: Emscripten runs its own tools
		// from other folders, where a relative settings file is not found.
		if !filepath.is_abs(sdk) {
			if full, err := filepath.abs(sdk, context.temp_allocator); err == nil {
				sdk = full
				os.set_env("EMSDK", full)
			}
		}
		// Emscripten's settings file is in the emsdk folder.
		if _, set := os.lookup_env("EM_CONFIG", context.temp_allocator); !set do os.set_env("EM_CONFIG", fmt.tprintf("%s/.emscripten", strings.trim_right(sdk, "/\\")))
		return fmt.tprintf("%s/upstream/emscripten/%s", strings.trim_right(sdk, "/\\"), tool)
	}
	return tool
}

@(private = "file")
_web_tools_ready :: proc() -> bool {
	if _, ok := _capture({_em("emcc"), "--version"}, quiet = true); !ok {
		fmt.eprintf("run config: a browser build needs Emscripten: set EMSDK to the emsdk folder, or put emcc on PATH (docs/general/InstallBuildAndRun.md)\n")
		return false
	}
	_, ok := _web_libs_dir()
	return ok
}

// The folder with the libraries built for the browser: MH_WEB_LIBS, else
// external/web in the engine store (MH_ENGINES, else ~/.moonhug/engines, the
// same rule as tools/mh/engines.odin). Temp.
@(private = "file")
_web_libs_dir :: proc() -> (dir: string, ok: bool) {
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
		fmt.eprintf("run config: no %s in %s: build the browser libraries with `mh web-libs`\n", l, dir)
		return "", false
	}
	return dir, true
}

@(private = "file")
_capture :: proc(command: []string, quiet := false) -> (out: string, ok: bool) {
	state, stdout, stderr, err := os.process_exec({command = command}, context.temp_allocator)
	if err != nil || state.exit_code != 0 {
		if !quiet do fmt.eprintf("run config: %s failed: %s\n", command[0], string(stderr))
		return "", false
	}
	return string(stdout), true
}
