---
title: "Install, Build and Run"
description: "How to install Odin and SDL3, set up a fresh clone, and build, run and test everything with make"
weight: 1
tags: ["build", "testing", "contributing"]
path: general
---

Everything the repo does from a terminal is a `make` command run from the repo root, such as `make setup` or `make run`.

## First run

Install [Odin](https://odin-lang.org/docs/install/) and SDL3 (`brew install sdl3`). On Windows, Odin's release ships SDL3. Install GNU make 4 or newer instead (`winget install ezwinports.make`), which runs from PowerShell or cmd, or skip make and run `odin run tools/mh -- <command>`, which does the same. Then, in a fresh clone:

```sh
git submodule update --init moonhug/external/odin-imgui
```
```sh
make setup
```
```sh
make run
```

The editor's UI is Dear ImGui through the `odin-imgui` submodule, and a plain `git clone` leaves its folder empty. The other submodules are optional and fetched when needed: CoACD and the documentation theme (Dependencies), and Tracy ([Profiling](../core/Profiling.md)). `setup` repairs the plugin links in `moonhug/packages/` when a clone produced plain files or dangling links instead (docs/core/Plugins.md, Folder structure), then builds the vendored C libraries Odin ships as source. `run` generates code, compiles the editor and launches it.

On Windows, creating the links needs Developer Mode (Settings, For developers) or an elevated shell. `setup` says so when a link stays broken. Rerun it after enabling.

## Relaunch

The toolbar's rightmost button, past the separator after the run configs, rebuilds and restarts the editor the way it was started. `make run` and `make debug` launch the editor with `MH_LAUNCH=<mode>`, and Relaunch runs the same mode through `tools/mh` again, so a `debug` editor comes back as a `debug` editor. `File/Relaunch` is the same action.

The editor keeps running while the build goes. On success `tools/mh` writes `builds/relaunch_ready`, the editor sees it, quits through the normal path with its settings saved, and `tools/mh` launches the new binary once the old one is gone. A failed build writes no marker: the editor stays up and the compiler output is in the terminal the build runs in.

An editor started as a bare binary has no `MH_LAUNCH`. Relaunch then picks the mode matching the binary's own build, `debug` for a `-debug` build and `run` otherwise, so it still rebuilds and runs the same way. The tooltip shows the exact command it runs. `odin` has to be on the editor's PATH.

## Reload

The editor is a library that a small loader runs, so Relaunch reloads it inside the running process, and the process never exits.

- **What runs.** `tools/mh` builds the whole editor as `builds/libMoonHug.dylib` (`libMoonHug.dll` on Windows, `libMoonHug.so` on Linux) and the loader as `builds/MoonHug` (`MoonHug.exe` on Windows, `moonhug/host`). `make run` and `make debug` start the loader. It copies the library into `builds/reload/`, loads the copy and runs one editor session in it, so a build can write the library while the editor runs.
- **Relaunch.** `tools/mh` builds the library again while the editor keeps running. On success the session ends through the normal quit, with unsaved files asked about and the settings saved, and the loader starts the next session from the new library. Relaunch builds mh itself into `builds/relaunch_mh`, so a running mh, such as the MCP server's, never blocks it.
- **The MCP tool `reload`.** Ends the session and starts the next one from the library on disk, with no build, for scenarios and agents after `make build` (`make build DEBUG=1` for a debug editor) in a terminal. `restart` picks a reload or a new process, and without it the Reload settings decide.
- **A new process instead.** The Reload user setting "restart process" makes a reload start a new process: the session ends the same way, and nothing of the old process reaches the new one. Use it when the editor misbehaves after a reload. A Relaunch button clicked with Alt held does the opposite of the setting, once. On macOS and Linux the new process takes the old one's place. Windows cannot replace a running process, so there the new one runs as a child of the first, which waits for it.
- **A new process every 40 reloads.** Each reload in the process keeps about 5 MB that only the end of the process gives back: the library copy's own data, and memory the system allocator holds after frees. The Reload setting "restart every" (default 40, 0 for never) makes the reload after that many sessions in one process start a new process. The Relaunch tooltip names what a click does, this one included.
- **What may change between two sessions.** Any code of the editor, the engine and the plugins: components and their fields, windows, inspectors, menu items, importers. A session shares no memory with the one before it, so every global starts from zero, as in a new process.
- **What stays.** The window and the GPU device pass from one session to the next, so the window stays on screen in its place and keeps the focus it has. A session releases everything else it made before the next one starts. At its end the session runs the `@(fini)` procs of its library copy, the ones an unload would run, since the copy stays loaded.
- **What you see.** The last frame of the old session stays on screen while the new one starts: through its startup work, with the progress window drawn over the old frame, and for its first 30 frames (`gfx.RELOAD_FRAME_FRAMES`) while its windows lay out. Then the live editor shows. A reload that starts a new process closes the window and keeps no frame.
- **Poison.** A copy of the library is never unloaded, so a callback or a pointer a session leaves into its copy would go on working without a sign. For a debug editor on macOS the loader makes the copy of a session that has ended inaccessible: its code, constants and globals. The first touch is then a fault, and the crash journal says that the address is in the copy of a session that has ended. The scenario `reload_poison_faults_on_a_touch_of_an_ended_sessions_copy` checks that poison still works: the loader reads a poisoned copy, and the read must fault. On Windows and Linux a copy stays as it is.
- **The report.** Once its first frame is on screen, a session logs one `[reload]` entry. The Console row shows its first line and the detail pane all of it: its number in the process and how many reloads are left before a new process, how long before the session the library was built, how long the previous session ran and what ended it (Relaunch with its build time, or the MCP tool), the down time split into the quit, the load and the start, what it kept of the session before, and on macOS the process memory with its change since the previous session.
- **What comes back.** What a quit saves and a start restores: the open scenes, the selection, the windows and their saved state.
- **When it starts.** A reload starts between two frames, at the first moment the saved state is the whole state. It waits while Play runs or a run configuration compiles or runs, while the scenes of the last run load, and while a mouse button is held or a text field is typed in. The Console names what it waits for. Play does not survive a reload, so a reload asked for in Play starts when Play stops.
- **Cost.** A reload takes about 1 s after the build. Each reload leaves the old copy of the library loaded, about 20 MB.
- **Limits.** An editor window dragged out of the main window closes and opens again on a reload. A change in `moonhug/host` needs a new start. The loader is not tested on Linux. On Windows a debugger attached to the editor locks `libMoonHug.pdb`, and a Relaunch build fails until it detaches.

## Commands

`make <command>` runs the repo's build tool, `tools/mh`, with that command. It is the same as `odin run tools/mh -- <command>`, except that make compiles `tools/mh` once into `builds/tools/mh` (`mh.exe` on Windows) and reuses the binary, where `odin run` compiles it on every call (about 0.5 s). The Makefile only forwards, it holds no build knowledge of its own.

| command | what it does |
|---------|--------------|
| `make setup` | build the vendored libraries (once per Odin installation) |
| `make run` | build and launch the editor |
| `make debug` | the same with `-debug` |
| `make build` | build the editor without launching it |
| `make check-noplugins` | build the editor with the packages folder ignored (`prebuild --no-packages`, nothing moved on disk), run it for a few seconds and close it, one row per stage, PASS or FAIL with the failed stage's output |
| `make play` | run a package's run configuration, the editor's Play button from the terminal (`make play PKG=app:run`, `make play` alone when one package ships them) |
| `make test` | run the test suite. A test whose optional tool is missing, such as CoACD before `setup --coacd` built it, skips, and `test` lists it under the summary, which counts it as passed |
| `make test-asan` | the same under AddressSanitizer: a read or write of freed heap memory or past an allocation's end aborts the run with the stacks of the access, the free and the allocation. About four times slower, so it is for after allocator, pool, cache or lifetime changes and before a batch of commits, not after every edit. Leak detection is off (macOS on arm64 has none) and the temp allocator is invisible to it |
| `make test-scenarios` | run the editor scenarios: tests that start the real editor with a hidden window on a project of their own and drive it through the MCP bridge (see [Scenarios](../core/Scenarios.md)) |
| `make prebuild` | run the code generators only |
| `make deps` | gather plugin dependencies into each `mh_plugin.json` |
| `make shaders` | recompile the built-in GLSL shaders |
| `make docs` | build the documentation site into `builds/docs` (see [Documentation](Documentation.md)) |
| `make mcp` | build and run the MCP stdio shim |
| `make clean` | empty `builds/` |
| `make distclean` | empty `builds/` and drop the library cache |
| `make help` | list the commands |

Options:

- `make test NAME=pkg.test_name` runs a single test, and `make test-asan NAME=...` the same under AddressSanitizer.
- `make test-scenarios NAME=<test>` runs one scenario, `JOBS=<n>` runs n at once (4 by default), and `SHOW=1` puts the editor's window on screen. `SOAK=1` runs the soak alone: one editor plays every demo scene and reloads after each, twice over, in about 3 minutes.
- `make build DEBUG=1` builds the editor with `-debug`, and `make build NOPLUGINS=1` proves the shell builds with no plugin installed.
- A debug editor tracks every allocation and prints what was not freed when it quits, one line per place (`leak 3 x 120 B  moonhug/editor/window.odin:97 ...`), nothing when all is freed. A place inside a library (a line of `core:encoding/json`) names that library's line: start the editor with `MH_LEAK_TRACE=1` and the report names the repo's line behind it, from a stack trace kept per allocation. That makes the editor slower while it runs, opening a scene several times over.
- `make play PKG=<pkg>:<config> FLAGS=--dev|--run-only|--build-only` are the Play button's modifier keys Alt, Shift and Alt+Shift.
- `OPT=speed` on `make build`, `make run`, `make debug` and `make play` compiles with Odin's `-o:speed`. Code runs faster (a scene of 900 meshes costs 4.3 ms a frame where the default build costs 5.6 ms), and the editor build takes about twice as long. The build compiles a module per package: Odin's own choice for `-o:speed`, one module for everything, takes ten times longer for a few percent of speed. A run config whose flags name `-use-single-module` keeps the one module. `OPT` takes Odin's levels: `none`, `minimal`, `size`, `speed`, `aggressive`. The editor's Relaunch rebuilds without it.
- `make setup FORCE=1` rebuilds vendored libraries that are already built.
- `make deps NAME=<plugin>` gathers one plugin's dependencies.
- `make docs OPEN=1` serves the site with search and opens the browser.

### Tool binaries are cached in `builds/tools/`

- Odin has no build cache, so compiling a tool on every call would cost about 0.5 s each.
- `tools/mh` builds prebuild, the generator pruner and the dependency gatherer once and rebuilds one when a source file is newer than its binary. Prebuild's sources include every installed package's `gen/`.
- `make clean` empties `builds/`. The next command rebuilds the tools.

## What a build does

`make run`, `make debug` and `make build` are the same chain:

1. **prune**: drop imports of removed package generators. A stale one fails the prebuild compile before prebuild can heal the file itself, so it runs as its own program first.
2. **prebuild**: run the code generators (docs/core/PrebuildGenerator.md). Skipping this does not error, it silently produces a stale binary.
3. **shaders**: only when `glslc` and `spirv-cross` are both on PATH, and only for shaders whose source is newer than their compiled output.
4. **compile**: `odin build moonhug/editor`, output `builds/MoonHug`. On Windows it is `builds/MoonHug.exe`, with the SDL3 and SDL3_mixer DLLs copied beside it.

The editor is built and then run as a child process rather than with `odin run`, which would keep the ~1GB compiler resident for the whole life of the editor just to wait on it.

## Dependencies

- **Odin** and **SDL3** (`brew install sdl3`): the only things you install by hand. On Windows, Odin ships SDL3 and `tools/mh` copies its DLLs beside the binaries.
- **SDL3_mixer** (`brew install sdl3_mixer`): the audio plugin's sound playback. On Windows, `tools/mh` copies it and the DLLs it needs from Odin's release.
- **Vendored C libraries**, built by `make setup`: stb (image decoding), cgltf (glTF mesh import), box2d (physics2d package, needs cmake, a WASM warning is harmless), box3d (physics3d package, clang only). Odin ships these as source and expects them built once per installation. `setup` skips ones already built, so it is safe to re-run. Odin's Windows release ships them built, so there `setup` finds them all already built.
- **CoACD** (MIT, the git submodule `plugins/physics3d/external/CoACD`), OPTIONAL, built by `make setup COACD=1` (`mh setup --coacd`) into `plugins/physics3d/external/bin` with cmake: the command line tool the editor runs to compute hull files from models. Plain `make setup` skips it. The first build downloads its dependencies (OpenVDB, TBB, Boost, zlib, spdlog) into `builds/coacd`, about 1 GB, and takes a few minutes. The editor builds and runs without it, a clone reads the committed hull files without it, and a game never needs it. A clone without the submodule fetches it with `git submodule update --init plugins/physics3d/external/CoACD`. On Windows the build also needs the MSVC C++ build tools.
- **glslc + spirv-cross** (`brew install shaderc spirv-cross`; on Windows the LunarG Vulkan SDK, with its `Bin` on PATH): OPTIONAL. Compiled shaders are committed, so this is needed only to CHANGE a shader. Builds skip the step when it is absent.
- **Hugo 0.166 or newer** (`brew install hugo`; on Windows `winget install Hugo.Hugo.Extended`, then a new terminal so `hugo` is on PATH): OPTIONAL, used only by `make docs`, which builds the documentation site into `builds/docs` for reading from the file system, and `make docs OPEN=1`, which serves it with search and opens the browser. The theme is the git submodule `tools/docs/themes/hextra`, which a fresh clone fetches first with `git submodule update --init tools/docs/themes/hextra`. Without it Hugo finds no layouts and the pages come out unstyled.

## Shaders

`make shaders` compiles the built-in GLSL to what SDL_GPU consumes: SPIR-V (Vulkan) via glslc, MSL (Metal) via spirv-cross. Windows renders through Vulkan with the same SPIR-V. DXIL would only be needed for a Direct3D 12 backend. Output under `compiled/` is committed.

Builds compile only shaders whose `.glsl` is newer than both of its outputs, so an unchanged shader costs nothing. `make shaders` always recompiles all of them. The check compares a shader against its own source only. If these ever gain `#include`s, it needs to learn about them.

The `.glsl` ASSET importer runs the same two tools with different flags (`plugins/engine/editor/importers/importer_shader.odin` adds `--reflect` for binding indices). They stay separate: same tools, different output contracts.

## Derived data

`builds/` is build output and `moonhug/library/` is the derived-data cache (README "library"). Both are gitignored and rebuild on the next run. `make clean` empties the first, `make distclean` both.

## MCP

`.mcp.json` spawns the stdio shim through the `mcp` command of `tools/mh` (docs/core/McpBridge.md). Build diagnostics go to stderr so stdout stays a clean JSON-RPC stream.

## Adding a command

A command is one entry in `COMMANDS` in `tools/mh/mh.odin` and one procedure. Set `in_repo` when it touches repo files. Add the matching one-line target to the `Makefile`, with a variable for each option: make has no usable catch-all rule (`make test foo` would invoke the tool twice with reversed arguments), so the two lists are explicit.
