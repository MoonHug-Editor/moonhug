package mh

// Building and running the editor, the game, the tests and the MCP shim.

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"

// The editor is two files (docs/general/InstallBuildAndRun.md, "Reload"): the
// loader (moonhug/host), which is the program that starts, and the editor as
// a library beside it. The loader is named MoonHug, which is what macOS shows
// in the App Switcher and menu bar, and it runs the library that carries its
// name with "lib" before it.
EDITOR_BIN :: "builds/MoonHug" + EXE
EDITOR_LIB :: "builds/libMoonHug" + LIB_EXT
LIB_EXT :: ".dylib" when ODIN_OS == .Darwin else (".dll" when ODIN_OS == .Windows else ".so")
// The library exports its session entry (moonhug/editor/main.odin) and nothing
// else. macOS merges exported globals of one name across the loader and every
// loaded copy of the library (Odin emits them as "weak" definitions), and the
// loader has the Odin runtime's too: each session then adds to the loader's
// 8-slot table of thread cleaners, and the eighth load stops with a panic.
// With no other export a copy shares nothing with the loader or another copy.
// A Windows DLL exports only what is marked @(export), so it needs no flag.
LIB_EXPORTS :: "-Wl,-exported_symbol,_moonhug_editor_run" when ODIN_OS == .Darwin else ""
TESTS_ASAN_BIN :: "builds/tests_asan" + EXE
TESTS_BIN :: "builds/tests" + EXE
SDL3_RUNTIME_BIN :: "builds/SDL3.dll"
// Where a test records that it skipped (moonhug/tests/common/skip.odin names
// the same path).
TEST_SKIPS_FILE :: "builds/test_skips.txt"
MCP_BIN :: "builds/mcp_shim" + EXE

// Stages the SDL3 runtime beside MoonHug's Windows executables.
// On other platforms, runtime deployment is handled by the system.

@(private = "file")
stage_runtime_dll :: proc(src: string) -> bool {
    if !os.is_file(src) {
        fmt.eprintfln("mh: runtime DLL not found: %s", src)
        return false
    }

    dst := fmt.tprintf("builds/%s", os.base(src))

    src_data, src_err := os.read_entire_file(src, context.temp_allocator)
    if src_err != nil {
        fmt.eprintfln("mh: cannot read runtime DLL %s: %v", src, src_err)
        return false
    }

    // Avoid overwriting a DLL that may currently be loaded.
    if dst_data, dst_err := os.read_entire_file(dst, context.temp_allocator); dst_err == nil {
        if string(dst_data) == string(src_data) {
            return true
        }
    }

    if err := os.copy_file(dst, src); err != nil {
        fmt.eprintfln("mh: cannot stage %s: %v", dst, err)
        fmt.eprintln("mh: close running MoonHug/game processes and retry")
        return false
    }

    fmt.printfln("mh: staged runtime DLL -> %s", dst)
    return true
}

stage_sdl_runtime :: proc(include_mixer := true) -> bool {
    when ODIN_OS == .Windows {
        os.make_directory_all("builds")

        if !stage_runtime_dll(odin_vendor("sdl3", "SDL3.dll")) {
            return false
        }

        if include_mixer {
            mixer_dir := odin_vendor("sdl3", "mixer")
            files, err := os.read_all_directory_by_path(mixer_dir, context.temp_allocator)
            if err != nil {
                fmt.eprintfln("mh: cannot read SDL3_mixer directory: %v", err)
                return false
            }
            defer os.file_info_slice_delete(files, context.temp_allocator)

            count := 0
            for file in files {
                if file.type != .Regular || os.ext(file.name) != ".dll" {
                    continue
                }

                if !stage_runtime_dll(file.fullpath) {
                    return false
                }
                count += 1
            }

            if count == 0 {
                fmt.eprintln("mh: no SDL3_mixer runtime DLLs found")
                return false
            }
        }
    }

    return true
}

// Code generation, always before a build. Two steps: prune imports of removed
// package generators first — a stale one fails the prebuild compile before
// prebuild can heal the file itself — then run the generators.
// Both are compiled once into builds/tools/ and reused while unchanged
// (tools_cache.odin). Prebuild also depends on the package generators it
// compiles in, so their gen/ folders count as its sources.
// `docs` makes the reference generators write their pages under
// docs/reference, with source locations linked through docs_source_url.
// Their checks run either way.
prebuild :: proc(docs := false, no_packages := false, game_roots := "") -> bool {
	prune, pok := tool_bin("prune_package_gens", "moonhug/prebuild/prune_package_gens", {})
	if !pok || !step("prune", prune) do return false
	// Exit 2: the set of package generators changed and the prebuild rewrote
	// the file that imports them, so it is built again and run once more.
	for attempt in 0 ..< 2 {
		gen, gok := tool_bin("prebuild", "moonhug/prebuild", package_gen_dirs(), COLLECTION)
		if !gok do return false
		code: int
		switch {
		case docs:        code = run(gen, "--docs", fmt.tprintf("--source-url=%s", docs_source_url()))
		case no_packages: code = run(gen, "--no-packages")
		case game_roots != "": code = run(gen, game_roots)
		case:             code = run(gen)
		}
		if code == 0 do return true
		if code == 2 && attempt == 0 do continue
		fmt.fprintfln(run_log if run_log != nil else os.stderr, "mh: prebuild failed (exit %d)", code)
		return false
	}
	return false
}

// Compiled shader blobs are committed, so this toolchain is optional and the
// step is skipped when it is absent (only authoring shaders needs it).
// Unchanged shaders are skipped too — see shaders_compile.
shaders_if_available :: proc() -> bool {
	if !have("glslc") || !have("spirv-cross") do return true
	return shaders_compile()
}

// The optimization levels `--opt=` takes, Odin's -o: values. Empty is
// Odin's default.
OPT_LEVELS :: [?]string{"none", "minimal", "size", "speed", "aggressive"}

// Whether Odin puts a build at `opt` in one module. One module takes ten times
// longer to compile than a module per package, for a few percent of speed, so
// an optimized editor build asks for separate modules.
opt_single_module :: proc(opt: string) -> bool {
	return opt == "size" || opt == "speed" || opt == "aggressive"
}

opt_valid :: proc(opt: string) -> bool {
	if opt == "" do return true
	for o in OPT_LEVELS do if o == opt do return true
	fmt.eprintfln("mh: --opt=%s is no optimization level, use one of %v", opt, OPT_LEVELS)
	return false
}

// build_editor: generate, shaders, compile the editor library, then the
// loader that runs it.
build_editor :: proc(debug: bool, prof := "", opt := "") -> bool {
	if !opt_valid(opt) do return false
	start := time.tick_now()
	if !prebuild() do return false
	if !shaders_if_available() do return false
	generated := time.tick_since(start)
	os.make_directory_all("builds")
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, "odin", "build", "moonhug/editor")
	// The debug editor's leak report walks each allocation's stack to the
	// repo's own line, and json's nested readers are deeper than the default
	// 16 frames (editor/leak_report.odin).
	if debug do append(&cmd, "-debug", "-define:ODIN_TRACE_SIZE=64")
	if opt != "" do append(&cmd, fmt.tprintf("-o:%s", opt))
	if opt_single_module(opt) do append(&cmd, "-use-separate-modules")
	if prof != "" && prof != "none" {
		if !tracy_client() do return false
		append(&cmd, fmt.tprintf("-define:PROF=%s", prof))
	}
	if !build_editor_library(&cmd, EDITOR_LIB) do return false
	if !build_loader(EDITOR_BIN) do return false
	total := time.tick_since(start)
	fmt.printfln("mh: built %s and its loader in %.1f s (prebuild and shaders %.1f s, compile %.1f s)", EDITOR_LIB, time.duration_seconds(total), time.duration_seconds(generated), time.duration_seconds(total - generated))
	return true
}

// Finishes and runs an `odin build moonhug/editor` command: the repo's flags,
// the library build mode and the output. The editor has no program build.
build_editor_library :: proc(cmd: ^[dynamic]string, out: string) -> bool {
	append_repo_flags(cmd, link = LIB_EXPORTS)
	append(cmd, "-build-mode:dll", fmt.tprintf("-out:%s", out))
	return step("editor build", ..cmd[:])
}

// The loader that runs the library named after it: `out` runs lib<out>. It
// imports nothing of the repo, so it takes no repo flags. Built beside its
// place and moved in: a Reload Editor builds while the loader runs, and a program
// that is running is replaced whole, never written into.
build_loader :: proc(out: string) -> bool {
	if binary_is_fresh(out, "moonhug/host") do return true
	next := fmt.tprintf("%s.next", out)
	if !step("loader build", "odin", "build", "moonhug/host", fmt.tprintf("-out:%s", next)) do return false
	when ODIN_OS == .Windows {
		// Windows refuses to replace a running program but lets it be renamed:
		// the running loader moves aside first. Each aside copy has a name of
		// its own, since a second Reload Editor finds the first one still running,
		// and a later build removes the ones that have exited.
		_remove_aside_loaders(out)
		if os.exists(out) {
			aside := fmt.tprintf("%s%s%d", out, LOADER_ASIDE, time.now()._nsec)
			if err := os.rename(out, aside); err != nil {
				fmt.eprintfln("mh: cannot move the running %s aside: %v", out, err)
				return false
			}
		}
	}
	if err := os.rename(next, out); err != nil {
		fmt.eprintfln("mh: cannot move %s to %s: %v", next, out, err)
		return false
	}
	return true
}

// What follows a loader's name when build_loader moves a running one aside.
LOADER_ASIDE :: ".old_"

// Removes the loaders build_loader moved aside, but not one that still runs:
// Windows refuses to remove it, and a later build tries again.
@(private = "file")
_remove_aside_loaders :: proc(out: string) {
	dir, base := os.split_path(out)
	entries, err := os.read_all_directory_by_path(dir, context.temp_allocator)
	if err != nil do return
	for e in entries {
		if strings.has_prefix(e.name, fmt.tprintf("%s%s", base, LOADER_ASIDE)) do _ = os.remove(e.fullpath)
	}
}

// The Tracy client library moonhug/libs/prof links in a profiling build
// (--prof=zones or --prof=all). Built from the tracy submodule, once, and
// again when the script that builds it is newer: its flags decide what the
// client offers.
TRACY_LIB :: "builds/tracy/libtracy.a"
TRACY_SCRIPT :: "moonhug/libs/prof/build_tracy.sh"


// Build then run as a CHILD process, not `odin run`: `odin run` keeps the
// ~1GB compiler resident for the whole life of the editor just to wait on it.
cmd_run :: proc(args: []string) -> int {
	if has_flag(args, "--no-plugins") do return launch_without_plugins("run", args)
	return launch_editor("run", flag_value(args, "--prof"), flag_value(args, "--opt"))
}

cmd_debug :: proc(args: []string) -> int {
	if has_flag(args, "--no-plugins") do return launch_without_plugins("debug", args)
	return launch_editor("debug", flag_value(args, "--prof"), flag_value(args, "--opt"))
}

// Build and launch the editor for `mode` ("run" or "debug"). The editor gets
// MH_LAUNCH=<mode>, so its Reload Editor button builds the same way: it runs
// `mh build`, with `--debug` for a debug editor, and reloads the library
// that leaves on disk (editor/reload_editor.odin).
launch_editor :: proc(mode: string, prof := "", opt := "") -> int {
	if !build_editor(mode == "debug", prof, opt) do return 1
	env := make([dynamic]string, context.temp_allocator)
    if !stage_sdl_runtime() do return 1
	if cur, err := os.environ(context.temp_allocator); err == nil {
		for kv in cur {
			if strings.has_prefix(kv, "MH_LAUNCH=") do continue
			append(&env, kv)
		}
	}
	append(&env, fmt.tprintf("MH_LAUNCH=%s", mode))
	return run_env(env[:], EDITOR_BIN, fmt.tprintf("--project=%s", PROJECT))
}

cmd_build :: proc(args: []string) -> int {
	if has_flag(args, "--no-plugins") do return 0 if build_without_plugins(has_flag(args, "--debug")) else 1
	if !build_editor(has_flag(args, "--debug"), flag_value(args, "--prof"), flag_value(args, "--opt")) do return 1
	return 0 if stage_sdl_runtime() else 1
}

// `--game-roots=<game>:<plugin>,<plugin>` writes that game's generated files
// for a build that starts from a scene: the profile runner passes it.
cmd_prebuild :: proc(args: []string) -> int {
	roots := ""
	for a in args do if strings.has_prefix(a, "--game-roots=") do roots = a
	return 0 if prebuild(game_roots = roots) else 1
}

// Gathers dependencies into each plugin's mh_plugin.json (docs/core/Plugins.md,
// "Plugin manifest"). The work lives beside prebuild, which reads the same
// imports: this tool imports nothing from the moonhug collection.
cmd_deps :: proc(args: []string) -> int {
	bin, ok := tool_bin("gather_plugin_deps", "moonhug/prebuild/gather_plugin_deps", {"moonhug/prebuild/plugin_facts"}, COLLECTION)
	if !ok do return 1
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, bin)
	append(&cmd, ..args)
	return 0 if step("deps", ..cmd[:]) else 1
}

// -define:ODIN_TEST_THREADS=1 keeps tests serial: they share the asset db and
// fixture files on disk. Codegen runs first: the test binary compiles the
// generated registrations, and a stale one fails the compile against renamed
// types.
cmd_test :: proc(args: []string) -> int {
	if !prebuild() do return 1
	// Under a second, and the test suite itself never compiles for the browser.
	if !check_web() do return 1
    when ODIN_OS == .Windows {
        if !stage_sdl_runtime() do return 1
    }
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, "odin", "test", "moonhug/tests", "-all-packages", "-define:ODIN_TEST_THREADS=1")
    when ODIN_OS == .Windows {
        // Keep the test executable beside SDL so Windows can locate its runtime DLLs.
        append(&cmd, fmt.tprintf("-out:%s", TESTS_BIN), "-keep-executable")
    }
	append_repo_flags(&cmd)
	if name := flag_value(args, "--name"); name != "" {
		append(&cmd, fmt.tprintf("-define:ODIN_TEST_NAMES=%s", name))
	}
	_ = os.remove(TEST_SKIPS_FILE)
	code := run(..cmd[:])
	_report_skips()
	return code
}

// The tests that skipped because an optional tool is missing. The runner's
// summary counts them as passed, so they are listed under it.
_report_skips :: proc() {
	data, err := os.read_entire_file(TEST_SKIPS_FILE, context.temp_allocator)
	if err != nil do return
	text := strings.trim_space(string(data))
	if text == "" do return
	lines := strings.split_lines(text, context.temp_allocator)
	fmt.printfln("mh: %d test%s skipped, the summary above counts %s as passed:", len(lines), "" if len(lines) == 1 else "s", "it" if len(lines) == 1 else "them")
	for line in lines {
		name, _, reason := strings.partition(line, "\t")
		fmt.printfln("  %s: %s", name, reason)
	}
}

// The suite under AddressSanitizer: a read or write of freed heap memory or
// past an allocation's end aborts the run at the first one, with the stack
// of the access, the free and the allocation. It is about four times slower
// than `test`, so it is for after a change to allocators, pools, caches or
// object lifetimes and before a batch of commits, not the edit-and-run loop. Two gaps: leak detection is off, macOS on arm64 has
// none, and the temp allocator is invisible to it, Odin keeps the arena's
// sanitizer hooks off, so memory kept past a frame goes unnoticed.
cmd_test_asan :: proc(args: []string) -> int {
	if !prebuild() do return 1
	os.make_directory_all("builds")
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, "odin", "build", "moonhug/tests", "-build-mode:test", "-all-packages", "-define:ODIN_TEST_THREADS=1", "-debug", "-sanitize:address", fmt.tprintf("-out:%s", TESTS_ASAN_BIN))
	append_repo_flags(&cmd)
	if name := flag_value(args, "--name"); name != "" {
		append(&cmd, fmt.tprintf("-define:ODIN_TEST_NAMES=%s", name))
	}
	if !step("sanitizer test build", ..cmd[:]) do return 1

	// The caller's ASAN_OPTIONS win over the defaults.
	env := make([dynamic]string, context.temp_allocator)
	has_options := false
	if cur, err := os.environ(context.temp_allocator); err == nil {
		for kv in cur {
			if strings.has_prefix(kv, "ASAN_OPTIONS=") do has_options = true
			append(&env, kv)
		}
	}
	if !has_options do append(&env, "ASAN_OPTIONS=detect_leaks=0:halt_on_error=1")
	_ = os.remove(TEST_SKIPS_FILE)
	code := run_env(env[:], TESTS_ASAN_BIN)
	_report_skips()
	return code
}

// The editor scenarios (moonhug/scenarios, docs/core/Scenarios.md): tests that
// start the built editor, so the editor builds first. It is the debug build:
// its tracking allocator stops the editor on a free through the wrong
// allocator, which a scenario then reports as a crash. They run up to
// four at a time: each has its own project and its own editor, which takes
// the first free bridge port. `--jobs=<n>` sets how many run at once.
// `--name=<test>` runs one (the package name is added when it is left out),
// `--show` puts the editor's window on screen.
cmd_test_scenarios :: proc(args: []string) -> int {
	if !build_editor(true) do return 1
    if !stage_sdl_runtime() do return 1
	cmd := make([dynamic]string, context.temp_allocator)
	jobs := flag_value(args, "--jobs")
	if jobs == "" do jobs = "4"
	// The soak runs alone, so it keeps the machine to itself.
	if has_flag(args, "--soak") do jobs = "1"
	append(&cmd, "odin", "test", "moonhug/scenarios", fmt.tprintf("-define:ODIN_TEST_THREADS=%s", jobs))
	append_repo_flags(&cmd)
	if name := flag_value(args, "--name"); name != "" {
		if !strings.contains(name, ".") do name = fmt.tprintf("scenarios.%s", name)
		append(&cmd, fmt.tprintf("-define:ODIN_TEST_NAMES=%s", name))
	}
	if has_flag(args, "--show") do append(&cmd, "-define:SCENARIOS_SHOW=true")
	// The soak is compiled in only here, and runs alone (soak_scenarios.odin).
	if has_flag(args, "--soak") do append(&cmd, "-define:SCENARIOS_SOAK=true", "-define:ODIN_TEST_NAMES=scenarios.soak_demo_scenes_play_and_reload")
	// A scenario whose plugin is not installed skips (tests/common skip), and
	// is listed under the summary, as `test` lists its skips.
	_ = os.remove(TEST_SKIPS_FILE)
	code := run(..cmd[:])
	_report_skips()
	return code
}

// The MCP stdio server the client spawns (.mcp.json, docs/core/McpBridge.md).
// Build diagnostics go to stderr so stdout stays a clean JSON-RPC stream.
cmd_mcp :: proc(args: []string) -> int {
	os.make_directory_all("builds")
	when ODIN_OS == .Windows {
		// Windows locks a running executable against writing, so the build
		// below failed while another session's shim ran. It allows a rename:
		// that shim is moved aside and keeps running from the renamed file.
		// The ones moved aside earlier are removed once they have exited.
		for i in 0 ..< 16 do os.remove(fmt.tprintf("builds/mcp_shim.old%d.exe", i))
		if os.exists(MCP_BIN) && os.remove(MCP_BIN) != nil {
			for i in 0 ..< 16 {
				aside := fmt.tprintf("builds/mcp_shim.old%d.exe", i)
				if !os.exists(aside) && os.rename(MCP_BIN, aside) == nil do break
			}
		}
	}
	if code := run("odin", "build", "moonhug/mcp_shim", attributes_flag(), COLLECTION, fmt.tprintf("-out:%s", MCP_BIN), "-o:minimal"); code != 0 {
		return code
	}
	return run(MCP_BIN, project_path("library/state_cache/mcp_bridge.json"))
}

// builds/ is build output and library/ is derived data — both are gitignored
// and rebuild on the next run. builds/ itself is committed (a .gitkeep), so
// the directory is emptied rather than removed.
cmd_clean :: proc(args: []string) -> int {
	os.remove_all("builds")
	os.make_directory_all("builds")
	_ = os.write_entire_file("builds/.gitkeep", []u8{})
	fmt.println("mh: emptied builds/")
	// The project's builds: games its build profiles built and exported. Only a
	// real folder is emptied, never what a link there points at.
	games := project_path("builds")
	if info, err := os.lstat(games, context.temp_allocator); err == nil && info.type == .Directory {
		os.remove_all(games)
		fmt.printfln("mh: removed %s", games)
	}
	if has_flag(args, "--all") {
		os.remove_all(project_path("library"))
		fmt.printfln("mh: removed %s", project_path("library"))
	}
	return 0
}
