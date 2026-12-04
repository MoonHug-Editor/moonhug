---

title: "Install, Build and Run"
description: "Platform-specific setup instructions and a reference for building, running, and testing MoonHug."
weight: 1
tags: ["build", "testing", "contributing"]
path: general
---

The `tools/mh` CLI is the canonical build interface. The Makefile is a convenience wrapper around it on macOS and Windows. Without make, invoke `tools/mh` directly through Odin: `odin run tools/mh -- <command>`.

## First run

Install [Odin](https://odin-lang.org/docs/install/) and prepare the platform dependencies:

- **macOS:** Install SDL3 with `brew install sdl3`.
- **Windows:** No separate SDL3 installation is required. `tools/mh` stages SDL3 and SDL3_mixer runtime DLLs beside the binaries.
- **Linux:** Not currently supported.

Native dependency builds also require CMake and Clang. On Windows, the CoACD build additionally requires the Visual Studio C++ Build Tools (MSVC).

```sh
make setup
make run
```

On Windows, GNU make 4 or newer works from PowerShell or cmd (`winget install ezwinports.make`). Without make, run the same commands through Odin:

```powershell
odin run tools/mh -- setup
odin run tools/mh -- run
```

`setup` repairs plugin links in `moonhug/packages/` when a clone produced plain files or dangling links, then builds the vendored C libraries Odin ships as source. `run` generates code, compiles the editor and launches it.

On Windows, creating package symlinks requires Developer Mode (Settings, For developers) or an elevated shell. If setup reports that it cannot create symlinks, enable Developer Mode and run setup again.

## Relaunch

The toolbar's rightmost button, past the separator after the run configs, rebuilds and restarts the editor the way it was started. `make run` and `make debug` (or `odin run tools/mh -- run` and `odin run tools/mh -- debug`) launch the editor with `MH_LAUNCH=<mode>`. Relaunch runs the same mode through `tools/mh` again, so a `debug` editor comes back as a `debug` editor. `File/Relaunch` is the same action.

The editor keeps running while the build goes. On success, `tools/mh` writes `builds/relaunch_ready`; the editor sees it, quits through the normal path with its settings saved, and `tools/mh` launches the new binary once the old one is gone. A failed build writes no marker: the editor stays up and the compiler output is in the terminal the build runs in.

An editor started as a bare binary has no `MH_LAUNCH`. Relaunch then picks the mode matching the binary's own build, `debug` for a `-debug` build and `run` otherwise, so it still rebuilds and runs the same way. The tooltip shows the exact command it runs. `odin` has to be on the editor's `PATH`.

## Commands

`make <command>` is a convenience wrapper around `tools/mh`. Without make, run the tool directly from the repository root:

```powershell
odin run tools/mh -- <command>
```

The Makefile compiles `tools/mh` once into `builds/tools/mh` (`mh.exe` on Windows) and reuses the binary; direct `odin run` recompiles it on each invocation (about 0.5 s). The Makefile only forwards commands and options; all build logic lives in `tools/mh`.

The command table below lists Makefile targets. Without make, invoke the corresponding `tools/mh` command directly. The `distclean` target corresponds to `clean --all`.

| Command | What it does |
| --- | --- |
| `make setup` | Build the vendored libraries (once per Odin installation). |
| `make run` | Build and launch the editor. |
| `make debug` | The same with `-debug`. |
| `make build` | Build the editor without launching it. |
| `make check-noplugins` | Build the editor with the packages folder ignored (`prebuild --no-packages`, nothing moved on disk), run it for a few seconds and close it. Reports one row per stage, with PASS or FAIL and the failed stage's output. |
| `make play` | Run a package's run configuration, the editor's Play button from the terminal (`make play PKG=app:run`, or `make play` alone when one package ships them). |
| `make test` | Run the test suite. A test whose optional tool is missing, such as CoACD before `setup` builds it, skips. `test` lists it under the summary, which counts it as passed. |
| `make test-asan` | Run the same suite under AddressSanitizer. Reads or writes of freed heap memory or past an allocation's end abort the run, with stacks for the access, free and allocation. About four times slower, so use it after allocator, pool, cache or lifetime changes and before a batch of commits, not after every edit. Leak detection is off (macOS on arm64 has none), and the temp allocator is invisible to it. |
| `make scenarios` | Run editor scenarios: tests that start the real editor with a hidden window on their own project and drive it through the MCP bridge (see [Scenarios](../core/Scenarios.md)). |
| `make prebuild` | Run the code generators only. |
| `make deps` | Gather plugin dependencies into each `mh_plugin.json`. |
| `make shaders` | Recompile the built-in GLSL shaders. |
| `make docs` | Build the documentation site into `builds/docs` (see [Documentation](Documentation.md)). |
| `make mcp` | Build and run the MCP stdio shim. |
| `make clean` | Empty `builds/`. |
| `make distclean` | Empty `builds/` and drop the library cache. |
| `make help` | List the commands. |

Options:

- `odin run tools/mh -- test --name=pkg.test_name` runs a single test. With make: `make test NAME=pkg.test_name`. `test-asan` accepts the same option.
- `odin run tools/mh -- scenarios --name=<test> --show` runs one scenario and displays the editor window. With make: `make scenarios NAME=<test> SHOW=1`.
- `odin run tools/mh -- build --debug` builds with `-debug`; `odin run tools/mh -- build --no-plugins` builds without installed plugins. With make: `make build DEBUG=1` and `make build NOPLUGINS=1`.
- A debug editor tracks allocations and reports anything not freed on exit. `MH_LEAK_TRACE=1` adds repository call-site information for allocations originating inside libraries, at the cost of slower runtime performance.
- The Play button's modifier modes can be passed individually:
  - `odin run tools/mh -- play app:run --dev`
  - `odin run tools/mh -- play app:run --run-only`
  - `odin run tools/mh -- play app:run --build-only`

  With make: `make play PKG=app:run FLAGS=--dev` (or `--run-only` or `--build-only`).
- `odin run tools/mh -- run --opt=speed` builds with Odin's speed optimization. The same `--opt=speed` option works with `build`, `debug` and `play`. With make, pass `OPT=speed` to the corresponding target. Optimization levels: `none`, `minimal`, `size`, `speed`, `aggressive`. The editor's Relaunch rebuilds without this option.
- `odin run tools/mh -- setup --force` rebuilds vendored libraries that are already built. With make: `make setup FORCE=1`.
- `odin run tools/mh -- deps <plugin>` gathers one plugin's dependencies. With make: `make deps NAME=<plugin>`.
- `odin run tools/mh -- docs --open` serves the documentation site and opens the browser. With make: `make docs OPEN=1`.
- `odin run tools/mh -- clean --all` removes both `builds/` and the library cache. This is the direct equivalent of `make distclean`.

### Tool binaries are cached in `builds/tools/`

- Odin has no build cache, so compiling a tool on every call would cost about 0.5 s each.
- `tools/mh` builds prebuild, the generator pruner and the dependency gatherer once, and rebuilds one when a source file is newer than its binary. Prebuild's sources include every installed package's `gen/`.
- `make clean` empties `builds/`. The next command rebuilds the tools.

## What a build does

The `run`, `debug` and `build` commands execute the same build chain, through `make` or `odin run tools/mh -- <command>`.

1. **Prune:** Drop imports of removed package generators. A stale one fails the prebuild compile before prebuild can heal the file itself, so it runs as its own program first.
2. **Prebuild:** Run the code generators ([Prebuild Generator](../core/PrebuildGenerator.md)). Skipping this does not error; it silently produces a stale binary.
3. **Shaders:** Run only when both `glslc` and `spirv-cross` are on `PATH`, and only when a shader source or tracked shared template is newer than its compiled output.
4. **Compile:** Run `odin build moonhug/editor`, producing `builds/MoonHug`.

The editor is built and then run as a child process rather than with `odin run`, which would keep the ~1 GB compiler resident for the whole life of the editor just to wait on it.

## Dependencies

### Required

- **Odin:** Required to build and run MoonHug. Install it separately and ensure `odin` is available on `PATH`.
- **SDL3 + SDL_GPU:** Required for windowing, input and GPU rendering.
  - macOS: `brew install sdl3`
  - Windows: `tools/mh` stages the SDL3 runtime DLL beside the executable.
- **Vendored C libraries:** stb, cgltf, box2d and box3d. Odin ships these as source; `tools/mh setup` builds them. No separate source downloads are needed.
  - Box2D requires CMake.
  - Box3D requires Clang.
  - The Box2D WASM warning during setup is harmless.

### Optional tools and plugin dependencies

- **SDL3_mixer:** Used by the audio plugin. macOS: `brew install sdl3_mixer`. Windows: `tools/mh` stages SDL3_mixer and its runtime DLL dependencies automatically.
- **CoACD:** MIT-licensed submodule at `plugins/physics3d/external/CoACD`, used by the Physics3D plugin for convex decomposition. `tools/mh setup` builds it into `plugins/physics3d/external/bin`. The first build downloads third-party dependencies (OpenVDB, TBB, Boost, zlib and spdlog) into `builds/coacd`, approximately 1 GB. On Windows, building it requires CMake and the MSVC C++ Build Tools. The editor can build and run without CoACD; games do not need it.
- **GLSL shader toolchain:** `glslc` and `spirv-cross` are optional for normal builds because compiled shader artifacts are committed. They are required to import, reimport or recompile GLSL shaders.
  - macOS: `brew install shaderc spirv-cross`
  - Windows: Install the [LunarG Vulkan SDK](https://vulkan.lunarg.com/sdk/home#windows) and ensure its `Bin` directory is on `PATH`.
- **Hugo 0.166 or newer:** Optional; used only by `tools/mh docs` to build the documentation site. macOS: `brew install hugo`. Windows: install Hugo separately and ensure `hugo` is on `PATH`. A fresh clone also needs `git submodule update --init` for the documentation theme.

## Shaders

`odin run tools/mh -- shaders` recompiles the built-in GLSL shaders. `make shaders` is the equivalent convenience command.

The shader pipeline currently produces:

- **SPIR-V** for Vulkan, compiled with `glslc`.
- **MSL** for Metal, generated with `spirv-cross`.

DXIL is not currently generated by this pipeline. It would be needed if a Direct3D 12 shader backend is introduced.

Compiled output under `compiled/` is committed to the repository.

Normal builds recompile shaders when their GLSL source or any tracked shared template is newer than the compiled outputs. The explicit `shaders` command recompiles all built-in shaders.

The freshness check tracks each shader's own source and the shared GLSL templates (`surface.glsl`, `surface_main.glsl` and `env_common.glsl`). If additional include dependencies are introduced, they must also be added to the freshness check.

The `.glsl` asset importer uses the same tools with different flags (`plugins/engine/editor/importers/importer_shader.odin` adds `--reflect` for binding indices). The importer and built-in shader pipeline remain separate because they have different output contracts.

## Derived data

`builds/` is build output and `moonhug/library/` is the derived-data cache (README "library"). Both are gitignored and rebuild on the next run. `make clean` empties the first; `make distclean` empties both. Without make, use `odin run tools/mh -- clean` and `odin run tools/mh -- clean --all`, respectively.

## MCP

`.mcp.json` spawns the stdio shim through the `mcp` command of `tools/mh` ([MCP Bridge](../core/McpBridge.md)). Build diagnostics go to stderr so stdout stays a clean JSON-RPC stream.

## Adding a command

A command is one entry in `COMMANDS` in `tools/mh/mh.odin` and one procedure. Set `in_repo` when it touches repo files. Add the matching one-line target to the Makefile, with a variable for each option: Make has no usable catch-all rule (`make test foo` would invoke the tool twice with reversed arguments), so the two lists are explicit.
