package mh

// `mh web-libs [--force]`: the libraries a browser build links, built with
// Emscripten into the engine store (external/web, or the folder MH_WEB_LIBS
// names), once per machine. moonhug/editor/runconfig/web.odin links them.
//
//   libSDL3.a        SDL's main branch at a pinned commit, with the WebGPU
//                    backend and the engine's patch
//   libSDL3_mixer.a  SDL_mixer at a pinned commit, with its built-in decoders
//   box2d_wasm.o     Box2D, built by the makefile Odin's binding ships
//
// Sources are fetched into external/web/src and stay there. A library that is
// already built is left alone without --force.

import "core:fmt"
import "core:os"
import "../../moonhug/libs/runnable"
import "core:strings"

WEB_KIT :: "moonhug/editor/runconfig/web"

SDL_URL          :: "https://github.com/libsdl-org/SDL.git"
SDL_COMMIT       :: "15facbae3668b6feebac80589aaf4ba2460b8f92"
SDL_MIXER_URL    :: "https://github.com/libsdl-org/SDL_mixer.git"
SDL_MIXER_COMMIT :: "0f1d9eed412d99b23c13643833c9e81ffb9b7605"
// The version Odin's vendor:box2d binding is written for.
BOX2D_VERSION    :: "3.2.0"
BOX2D_URL        :: "https://github.com/erincatto/box2d/archive/refs/tags/v" + BOX2D_VERSION + ".tar.gz"

web_libs_dir :: proc() -> string {
	if env, found := os.lookup_env("MH_WEB_LIBS", context.temp_allocator); found && env != "" do return env
	return strings.concatenate({external_dir(), "/web"}, context.temp_allocator)
}

cmd_web_libs :: proc(args: []string) -> int {
	sdk, found := os.lookup_env("EMSDK", context.temp_allocator)
	if !found || sdk == "" {
		fmt.eprintln("mh: web-libs needs Emscripten: run emsdk's emsdk_env script first, which sets EMSDK (docs/general/InstallBuildAndRun.md)")
		return 1
	}
	sdk = strings.trim_right(sdk, "/\\")
	for tool in ([?]string{"git", "cmake", "make", "curl", "tar"}) {
		if have(tool) do continue
		fmt.eprintfln("mh: web-libs needs %s on PATH", tool)
		return 1
	}
	// Emscripten's settings file is in the emsdk folder.
	if _, set := os.lookup_env("EM_CONFIG", context.temp_allocator); !set do os.set_env("EM_CONFIG", fmt.tprintf("%s/.emscripten", sdk))
	em := fmt.tprintf("%s/upstream/emscripten", sdk)
	force := has_flag(args, "--force")
	engine, _ := os.get_working_directory(context.temp_allocator)
	dir := web_libs_dir()
	src := fmt.tprintf("%s/src", dir)
	if os.make_directory_all(src) != nil && !os.is_dir(src) {
		fmt.eprintfln("mh: cannot make %s", src)
		return 1
	}

	sdl := fmt.tprintf("%s/SDL", src)
	if force || !os.exists(fmt.tprintf("%s/libSDL3.a", dir)) {
		if !_web_fetch(sdl, SDL_URL, SDL_COMMIT) do return 1
		if !step("SDL patch", "git", "-C", sdl, "apply", fmt.tprintf("%s/%s/sdl_webgpu.patch", engine, WEB_KIT)) do return 1
		if !step("SDL configure", fmt.tprintf("%s/emcmake", em), "cmake", "-S", sdl, "-B", fmt.tprintf("%s/build-web", sdl), "-DCMAKE_BUILD_TYPE=Release", "-DSDL_WEBGPU=ON", "-DSDL_SHARED=OFF", "-DSDL_STATIC=ON", "-DSDL_TESTS=OFF", "-DSDL_EXAMPLES=OFF") do return 1
		if !step("SDL build", "cmake", "--build", fmt.tprintf("%s/build-web", sdl), "--parallel") do return 1
		if !_web_put(fmt.tprintf("%s/build-web/libSDL3.a", sdl), fmt.tprintf("%s/libSDL3.a", dir)) do return 1
	}

	if force || !os.exists(fmt.tprintf("%s/libSDL3_mixer.a", dir)) {
		mixer := fmt.tprintf("%s/SDL_mixer", src)
		if !os.exists(fmt.tprintf("%s/build-web/SDL3Config.cmake", sdl)) {
			fmt.eprintln("mh: SDL_mixer is configured against SDL's build folder, which is gone: run mh web-libs --force")
			return 1
		}
		if !_web_fetch(mixer, SDL_MIXER_URL, SDL_MIXER_COMMIT) do return 1
		// The decoders SDL_mixer has in its own source: WAV, MP3, Ogg Vorbis, FLAC.
		if !step("SDL_mixer configure", fmt.tprintf("%s/emcmake", em), "cmake", "-S", mixer, "-B", fmt.tprintf("%s/build-web", mixer), "-DCMAKE_BUILD_TYPE=Release", "-DBUILD_SHARED_LIBS=OFF", fmt.tprintf("-DSDL3_DIR=%s/build-web", sdl), "-DSDLMIXER_TESTS=OFF", "-DSDLMIXER_EXAMPLES=OFF", "-DSDLMIXER_VENDORED=OFF", "-DSDLMIXER_GME=OFF", "-DSDLMIXER_MOD=OFF", "-DSDLMIXER_MIDI=OFF", "-DSDLMIXER_OPUS=OFF", "-DSDLMIXER_VORBIS_VORBISFILE=OFF", "-DSDLMIXER_WAVPACK=OFF", "-DSDLMIXER_FLAC_LIBFLAC=OFF", "-DSDLMIXER_MP3_MPG123=OFF") do return 1
		if !step("SDL_mixer build", "cmake", "--build", fmt.tprintf("%s/build-web", mixer), "--parallel") do return 1
		if !_web_put(fmt.tprintf("%s/build-web/libSDL3_mixer.a", mixer), fmt.tprintf("%s/libSDL3_mixer.a", dir)) do return 1
	}

	if force || !os.exists(fmt.tprintf("%s/box2d_wasm.o", dir)) {
		box := fmt.tprintf("%s/box2d", src)
		_ = os.make_directory_all(fmt.tprintf("%s/lib", box))
		archive := fmt.tprintf("%s/box2d.tar.gz", box)
		if !step("Box2D download", "curl", "-sSfL", "-o", archive, BOX2D_URL) do return 1
		if run_in(box, "tar", "-xzf", archive) != 0 do return 1
		// The makefile names its headers by a path relative to where it runs.
		headers := fmt.tprintf("%s/wasm", box)
		if !os.exists(headers) && os.symlink(odin_vendor("box2d", "wasm"), headers) != nil {
			fmt.eprintfln("mh: cannot link %s", headers)
			return 1
		}
		if run_in(box, "make", "-f", odin_vendor("box2d", "wasm.Makefile"), fmt.tprintf("CC=%s/upstream/bin/clang", sdk), fmt.tprintf("LD=%s/upstream/bin/wasm-ld", sdk), fmt.tprintf("ODIN_ROOT=%s", strings.trim_right(ODIN_ROOT, "/\\")), "lib/box2d_wasm.o") != 0 {
			fmt.eprintln("mh: Box2D build failed")
			return 1
		}
		if !_web_put(fmt.tprintf("%s/lib/box2d_wasm.o", box), fmt.tprintf("%s/box2d_wasm.o", dir)) do return 1
	}
	fmt.printfln("mh: the browser libraries are in %s", dir)
	return 0
}

// One commit of a repository, checked out clean at `dir`.
@(private = "file")
_web_fetch :: proc(dir, url, commit: string) -> bool {
	if !os.is_dir(fmt.tprintf("%s/.git", dir)) {
		if !step("git init", "git", "init", "-q", dir) do return false
	}
	if out, code := run_capture("git", "-C", dir, "rev-parse", "-q", "--verify", "HEAD"); code != 0 || strings.trim_space(out) != commit {
		if !step("git fetch", "git", "-C", dir, "fetch", "-q", "--depth", "1", url, commit) do return false
	}
	return step("git checkout", "git", "-C", dir, "checkout", "-q", "-f", commit)
}

@(private = "file")
_web_put :: proc(from, to: string) -> bool {
	part := strings.concatenate({to, ".part"}, context.temp_allocator)
	if os.copy_file(part, from) != nil || os.rename(part, to) != nil {
		fmt.eprintfln("mh: cannot copy %s to %s", from, to)
		return false
	}
	return true
}

// Type-checks every runnable package for the browser target, with the flags
// a browser build compiles with (moonhug/editor/runconfig/web.odin). Code
// that uses the system outside what the web target has fails here in under a
// second, with no Emscripten installed. `mh test` runs it first.
cmd_check_web :: proc(args: []string) -> int {
	if !prebuild() do return 1
	return 0 if check_web() else 1
}

check_web :: proc() -> bool {
	handle, err := os.open(PACKAGES_DIR)
	if err != nil do return true // no project: nothing to check
	defer os.close(handle)
	entries, _ := os.read_dir(handle, -1, context.temp_allocator)
	ok := true
	for e in entries {
		path := strings.concatenate({PACKAGES_DIR, "/", e.name}, context.temp_allocator)
		if !runnable.declares_main(path) do continue
		if !step(fmt.tprintf("web check of %s", e.name), "odin", "check", path, "-target:wasi_wasm32", "-define:SDL3_WASM_LIB=env.o", attributes_flag(), COLLECTION) do ok = false
	}
	return ok
}
