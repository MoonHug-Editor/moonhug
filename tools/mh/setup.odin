package mh

// One-time build of the vendored C libraries this repo links against. Odin
// ships their SOURCE and expects you to build them once per installation.
//
// Odin's own vendor folders carry a build_*.sh and a build.bat per library —
// which is exactly the split this tool exists to avoid, so setup picks the one
// that matches the host. stb and cgltf are plain makefiles; box2d needs cmake;
// box3d needs clang. The imgui library is built by odin-imgui's build.py
// and shared through the engine store. A plugin's own native library (CoACD for physics3d)
// builds into the plugin's folder instead, and only on request: its flag
// (--coacd) names it.
//
// Already-built libraries are skipped, so this is safe to re-run.

import "core:fmt"
import "core:slice"
import "core:os"
import "core:strings"

Vendor_Lib :: struct {
	name:     string,
	// Existing file that means "already built", in Odin's vendor folder, or
	// in the repository when `in_repo` is set.
	artifact: string,
	// The same under the name an earlier Odin gives it, "" for none.
	artifact_before: string,
	in_repo:  bool,
	// Directory the build runs in.
	dir:      string,
	// Command, host-specific.
	unix_cmd: []string,
	win_cmd:  []string,
	note:     string,
	// Built only when `--<name>` is given: a tool few need, which the
	// editor, the tests and a game do without.
	on_request: bool,
}

// A command for the table below. A `{"sh", "build.sh"}` slice literal in a
// struct literal lives on the stack of the proc that builds the table, which
// is gone by the time the command runs, so each command is copied out.
@(private = "file")
_cmd :: proc(parts: ..string) -> []string {
	return slice.clone(parts, context.temp_allocator)
}

vendor_libs :: proc() -> []Vendor_Lib {
	lib_dir := "darwin" when ODIN_OS == .Darwin else "linux"
	stb_artifact := fmt.tprintf("stb/lib/%s/stb_image.a", lib_dir) if ODIN_OS != .Windows else "stb/lib/stb_image.lib"
	cgltf_artifact := fmt.tprintf("cgltf/lib/%s/cgltf.a", lib_dir) if ODIN_OS != .Windows else "cgltf/lib/cgltf.lib"

	libs := make([dynamic]Vendor_Lib, context.temp_allocator)
	append(&libs,
		Vendor_Lib {
			name = "stb",
			artifact = stb_artifact,
			dir = odin_vendor("stb", "src"),
			unix_cmd = _cmd("make"),
			win_cmd = _cmd("cmd", "/C", "build.bat"),
			note = "image decoding",
		},
		Vendor_Lib {
			name = "cgltf",
			artifact = cgltf_artifact,
			dir = odin_vendor("cgltf", "src"),
			unix_cmd = _cmd("make"),
			win_cmd = _cmd("cmd", "/C", "build.bat"),
			note = "glTF mesh import",
		},
		Vendor_Lib {
			name = "box2d",
			// Box2D 3.2 has one library per platform, earlier ones one per architecture.
			artifact = "box2d/lib/box2d_windows_amd64.lib" when ODIN_OS == .Windows else "box2d/lib/box2d_darwin.a" when ODIN_OS == .Darwin else "box2d/lib/box2d_other_amd64.a" when ODIN_ARCH == .amd64 else "box2d/lib/box2d_other.a",
			artifact_before = fmt.tprintf("box2d/lib/box2d_%s_%s.a", lib_dir, "arm64" when ODIN_ARCH == .arm64 else "amd64") if ODIN_OS != .Windows else "",
			dir = odin_vendor("box2d"),
			unix_cmd = _cmd("sh", "build_box2d.sh"),
			win_cmd = _cmd("cmd", "/C", "build_box2d.bat"),
			note = "physics2d package, needs cmake (a WASM warning is harmless)",
		},
		Vendor_Lib {
			name = "box3d",
			// The library file, not its folder: Odin ships lib/darwin empty.
			artifact = fmt.tprintf("box3d/lib/%s/libbox3d.a", lib_dir) if ODIN_OS == .Darwin else (fmt.tprintf("box3d/lib/linux-%s/libbox3d.a", "arm64" when ODIN_ARCH == .arm64 else "amd64") if ODIN_OS == .Linux else "box3d/lib/box3d.lib"),
			dir = odin_vendor("box3d", "src"),
			unix_cmd = _cmd("sh", "build.sh"),
			win_cmd = _cmd("cmd", "/C", "build.bat"),
			note = "physics3d package, clang only",
		},
		Vendor_Lib {
			name = "coacd",
			artifact = COACD_TOOL,
			in_repo = true,
			on_request = true,
			dir = "plugins/physics3d/external",
			unix_cmd = _cmd("sh", "build_coacd.sh"),
			note = "physics3d hull files, computed in the editor, needs cmake, downloads about 1 GB while it builds, once per machine",
		},
	)
	return libs[:]
}

cmd_setup :: proc(args: []string) -> int {
	force := has_flag(args, "--force")
	failed := 0
	built := 0

	// Plugin links first: a clone with broken links cannot build anything.
	// A fresh engine clone has no project yet, and no links to repair.
	// Asked before the engine is entered, as chdir_repo_root asks.
	links_ok := true
	root := engine_root()
	_, found := find_project(root)
	if err := os.set_working_directory(root); err != nil {
		fmt.eprintfln("mh: cannot enter the engine at %s: %v", root, err)
		return 1
	}
	if found {
		links_ok = chdir_repo_root() && repair_package_links()
	} else {
		fmt.println("mh: no project yet, so no plugin links to repair (mh projects-new makes one)")
	}
	fmt.println()

	// What another engine on this machine built already is linked in first.
	external_sync(root)
	// CoACD builds in the store: its tree of downloads is about 1 GB, and it
	// goes away once the tool is built.
	coacd_tree := ""
	if built := external_built(root, COACD_PATH); built != "" {
		coacd_tree = strings.concatenate({built, "/build"}, context.temp_allocator)
		os.set_env("COACD_BUILD", coacd_tree)
	}

	fmt.printfln("mh: vendored libraries under %s", odin_vendor())
	for lib in vendor_libs() {
		artifact := lib.artifact if lib.in_repo else odin_vendor(lib.artifact)
		if lib.artifact_before != "" && !os.exists(artifact) && os.exists(odin_vendor(lib.artifact_before)) do artifact = odin_vendor(lib.artifact_before)
		if lib.on_request && !has_flag(args, fmt.tprintf("--%s", lib.name)) {
			if os.exists(artifact) {
				fmt.printfln("  %-7s already built", lib.name)
			} else {
				fmt.printfln("  %-7s not built, mh setup --%s builds it (%s)", lib.name, lib.name, lib.note)
			}
			continue
		}
		if !force && os.exists(artifact) {
			fmt.printfln("  %-7s already built", lib.name)
			continue
		}
		if !os.is_dir(lib.dir) {
			fmt.eprintfln("  %-7s SKIPPED — %s does not exist in this Odin installation", lib.name, lib.dir)
			continue
		}
		fmt.printfln("  %-7s building (%s)", lib.name, lib.note)
		// Its source, from the store's copy of its history when it has one.
		if lib.name == "coacd" && !os.exists(strings.concatenate({COACD_PATH, "/CMakeLists.txt"}, context.temp_allocator)) {
			_ = external_submodule(root, COACD_PATH, "")
		}
        when ODIN_OS == .Windows {
            if lib.name == "coacd" {
                if build_coacd_windows(artifact, coacd_tree if coacd_tree != "" else "builds/coacd") {
                    coacd_built(root, coacd_tree)
                    built += 1
                } else {
                    failed += 1
                }
                continue
            }
        }
		cmd := lib.unix_cmd
		when ODIN_OS == .Windows do cmd = lib.win_cmd
		if len(cmd) == 0 {
			fmt.eprintfln("  %-7s SKIPPED — no build for this platform yet", lib.name)
			continue
		}
		if code := run_in(lib.dir, ..cmd); code != 0 {
			// Odin's scripts also build a WASM variant last, under `set -e`, and
			// Apple's clang has no WASM target. The native library is what the
			// editor links, so it counts once its file exists.
			if os.exists(artifact) {
				fmt.printfln("  %-7s built (the script exited %d after the native library, a WASM step MoonHug does not use)", lib.name, code)
				built += 1
				continue
			}
			fmt.eprintfln("  %-7s FAILED (exit %d)", lib.name, code)
			failed += 1
			continue
		}
		if lib.name == "coacd" do coacd_built(root, coacd_tree)
		built += 1
	}

	// The imgui library, which the editor links. Built in the odin-imgui
	// submodule by its own script, then shared through the store, so the
	// next engine on this machine links it. Windows needs none: the
	// submodule ships its own.
	when ODIN_OS != .Windows {
		if !has_imgui_library(root) || (force && has_flag(args, "--imgui")) {
			fmt.println("  imgui   building (the editor's UI library, needs Python 3, git, clang and network, a few minutes, once per machine)")
			if !os.exists(IMGUI_PATH + "/build.py") do _ = external_submodule(root, IMGUI_PATH, "")
			if code := run_in(IMGUI_PATH, "python3", "build.py"); code != 0 || !has_imgui_library(root) {
				fmt.eprintfln("  imgui   FAILED (exit %d)", code)
				failed += 1
			} else {
				external_sync(root)
				// What build.py downloaded to build from, about 750 MB. Git ignores these.
				for work in ([4]string{"backend_deps", "imgui", "dear_bindings", "temp"}) {
					path := strings.concatenate({IMGUI_PATH, "/", work}, context.temp_allocator)
					if info, err := os.lstat(path, context.temp_allocator); err == nil && info.type == .Directory do _ = os.remove_all(path)
				}
				built += 1
			}
		} else {
			fmt.println("  imgui   already built")
		}
	}

	fmt.println()
	if !have("glslc") || !have("spirv-cross") {
        fmt.println(
            "mh: optional shader toolchain incomplete — compiled shaders are committed; these tools are needed only to modify shaders.",
        )

        if !have("glslc") do fmt.println("  missing: glslc")
        if !have("spirv-cross") do fmt.println("  missing: spirv-cross")

        when ODIN_OS == .Darwin {
            fmt.println("  install: brew install shaderc spirv-cross")
        } else when ODIN_OS == .Windows {
            fmt.println("  install: LunarG Vulkan SDK; ensure %VULKAN_SDK%\\Bin is on PATH")
        } else when ODIN_OS == .Linux {
            fmt.println(
                "  install shaderc (glslc) and spirv-cross from your distribution, or use the LunarG Vulkan SDK",
            )
        }
    }
	if failed > 0 {
		fmt.eprintfln("mh: %d vendored librar%s failed to build", failed, "y" if failed == 1 else "ies")
		return 1
	}
	if !links_ok {
		fmt.eprintln("mh: plugin links are broken, see above")
		return 1
	}
	fmt.printfln("mh: setup complete (%d built). Next: odin run tools/mh -- run", built)
	return 0
}

// Separate builder for Windows as CoACD needs proper builds based on their instructions on Windows.
// After a CoACD build: the store gets the tool, and the build tree in the
// store, about 1 GB of downloads and objects, is removed.
coacd_built :: proc(engine, tree: string) {
	external_sync(engine)
	if tree == "" do return
	if info, err := os.lstat(tree, context.temp_allocator); err == nil && info.type == .Directory {
		_ = os.remove_all(tree)
	}
}

build_coacd_windows :: proc(artifact, tree: string) -> bool {
	fmt.println("  coacd: configuring CMake")

	if code := run(
		"cmake",
		"-S",
		"plugins/physics3d/external/CoACD",
		"-B",
		tree,
		"-DCMAKE_POLICY_VERSION_MINIMUM:STRING=3.5",
		"-DCMAKE_BUILD_TYPE=Release",
		"-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded",
		"-DOPENVDB_CORE_SHARED=OFF",
		"-DTBB_TEST=OFF",
		"-DCMAKE_CXX_FLAGS=/MT /EHsc",
	); code != 0 {
		fmt.eprintfln("  coacd FAILED during CMake configure (exit %d)", code)
		return false
	}

	fmt.println("  coacd: building")

	if code := run(
		"cmake",
		"--build",
		tree,
		"--target",
		"main",
		"--config",
		"Release",
		"--parallel",
		"8",
	); code != 0 {
		fmt.eprintfln("  coacd FAILED during compilation (exit %d)", code)
		return false
	}

	source := strings.concatenate({tree, "/Release/main.exe"}, context.temp_allocator)
	if !os.is_file(source) {
		source = strings.concatenate({tree, "/main.exe"}, context.temp_allocator)
	}

	if !os.is_file(source) {
		fmt.eprintln("  coacd FAILED — CMake succeeded but main.exe was not found")
		return false
	}

	arch := "arm64" when ODIN_ARCH == .arm64 else "x86_64"
	artifact_dir := fmt.tprintf("plugins/physics3d/external/bin/%s-%s", ODIN_OS_STRING, arch)
	os.make_directory_all(artifact_dir)

	if err := os.copy_file(artifact, source); err != nil {
		fmt.eprintfln("  coacd FAILED — cannot stage executable: %v", err)
		return false
	}

	fmt.printfln("  coacd: staged -> %s", artifact)
	return true
}
