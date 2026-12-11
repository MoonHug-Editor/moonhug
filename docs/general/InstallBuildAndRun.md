---
title: "Install, Build and Run"
description: "How to install Odin and SDL3, set up a fresh clone, and build, run and test everything with make"
weight: 1
tags: ["build", "testing", "contributing"]
path: general
---

Everything the repo does from a terminal is a `make` command, such as `make setup` or `make run`, run from the engine checkout or from a project folder. The editor always works on a project (docs/core/Projects.md).

## First run

Install [Odin](https://odin-lang.org/docs/install/)

#### Install SDL3
MacOS:  and SDL3 (`brew install sdl3`).  
Windows: Odin's release ships SDL3.

#### Update IMGUI submodule
Then, in a fresh clone:

```sh
git submodule update --init moonhug/external/odin-imgui
```

> The editor's UI is Dear ImGui through the `odin-imgui` submodule, and a plain `git clone` leaves its folder empty.

#### Build IMGUI
macOS and Linux build the Dear ImGui library once, which takes a few minutes and needs Python 3, git, clang and network access:

```sh
cd moonhug/external/odin-imgui
python3 build.py
cd ../../..
```

> `build.py` downloads Dear ImGui and the backend headers, then writes `imgui_darwin_arm64.a` (or the Linux library) into the submodule folder. Windows needs no build: the submodule ships `imgui_windows_x64.lib`. `make projects-new` copies the library into a new project's engine, so a project made from this checkout needs no second build.

#### Use setup command via make or directly
All commands can be run using `make <command>`, see `make help` for complete list.
Windows: `winget install ezwinports.make`.

If you don't want to install make use `odin run tools/mh -- <command>` instead.

```sh
make setup
```

> `make setup` builds the vendored C libraries Odin ships as source, and repairs the plugin links of the current project when there is one.  
On Windows, creating the links needs Developer Mode (Settings, For developers) or an elevated shell. `setup` says so when a link stays broken. Rerun it after enabling.

#### Make a project
The engine repo holds no project, and every editor works on one. A game starts from a template, `3d` by default (`TEMPLATE=2d` for 2D):
```sh
make projects-new DIR=../my-game
```

> The project names this engine's version in `ProjectSettings/engine.json` and gets its own install of it, so later `make` commands run in the project folder. See [Projects](../core/Projects.md).

Engine work runs in a project too, most often the demo game, with the project pointed at this checkout:
```sh
make projects-engine NAME=../moonhug-demo ENGINE=.
```

> Every later command in the checkout then builds that project, through the engine's `moonhug/packages` link.

#### Run editor
`run` generates code, compiles the editor and launches it.
```sh
# for regular run
make run
```

```sh
# for debug run
make debug
```

> A debug editor tracks every allocation and prints what was not freed when it quits, one line per place, nothing when all is freed.

#### Optional submodules
 The other submodules are optional and fetched when needed:
- the documentation theme (Dependencies)
- Tracy ([Profiling](../core/Profiling.md))
- any plugin's tools, which its docs describe.

## Reload

The editor is a library that a small loader runs, so Relaunch button reloads it inside the running process, and the process never exits.

The toolbar's rightmost button, past the separator after the run configs, rebuilds and restarts the editor the way it was started. `make run` and `make debug` launch the editor with `MH_LAUNCH=<mode>`, and Relaunch runs the same mode through `tools/mh` again, so a `debug` editor comes back as a `debug` editor. `File/Relaunch` is the same action.

## Commands

`make <command>` runs the repo's build tool, `tools/mh`, with that command. It is the same as `odin run tools/mh -- <command>`, except that make compiles `tools/mh` once into `builds/tools/mh` (`mh.exe` on Windows) and reuses the binary, where `odin run` compiles it on every call (about 0.5 s). The Makefile only forwards, it holds no build knowledge of its own.

| command | what it does | options |
|---------|--------------|---------|
| `make setup` | build the vendored libraries (once per Odin installation) | `FORCE=1` rebuilds libraries that are already built |
| `make run` | build and launch the editor | `OPT=<level>`, `NOPLUGINS=1` builds the editor with no plugin and opens it in its scratch project `builds/noplugins-project` |
| `make debug` | the same with `-debug` | `OPT=<level>`, `NOPLUGINS=1` as for `run` |
| `make build` | build the editor without launching it | `OPT=<level>`, `DEBUG=1` builds with `-debug`, `NOPLUGINS=1` builds the editor with no plugin (`builds/MoonHug-noplugins`) |
| `make check-noplugins` | build the editor with the packages folder ignored (`prebuild --no-packages`, nothing moved on disk), run it for a few seconds and close it, one row per stage, PASS or FAIL with the failed stage's output | |
| `make play` | run a package's run configuration, the editor's Play button from the terminal (`make play` alone when one package ships them, or else picks the package that declares `main`) | `PKG=<pkg>:<config>` picks the configuration, `FLAGS=--dev\|--run-only\|--build-only` are the Play button's Alt, Shift and Alt+Shift, `OPT=<level>` |
| `make test` | run the test suite. A test whose optional tool is missing, such as a plugin tool that is not built, skips, and `test` lists it under the summary, which counts it as passed | `NAME=pkg.test_name` runs one test |
| `make test-asan` | the same under AddressSanitizer: a read or write of freed heap memory or past an allocation's end aborts the run with the stacks of the access, the free and the allocation. About four times slower, so it is for after allocator, pool, cache or lifetime changes and before a batch of commits, not after every edit. Leak detection is off (macOS on arm64 has none) and the temp allocator is invisible to it | `NAME=pkg.test_name` runs one test |
| `make test-scenarios` | run the editor scenarios: tests that start the real editor with a hidden window on a project of their own and drive it through the MCP bridge (see [Scenarios](../core/Scenarios.md)) | `NAME=<test>` runs one scenario, `JOBS=<n>` runs n at once (4 by default), `SHOW=1` puts the editor's window on screen, `SOAK=1` runs the soak alone: one editor plays every demo scene and reloads after each, twice over, in about 3 minutes |
| `make prebuild` | run the code generators only | |
| `make deps` | gather plugin dependencies into each `mh_plugin.json` | `NAME=<plugin>` gathers one plugin's dependencies |
| `make shaders` | recompile the built-in GLSL shaders | |
| `make docs` | build the documentation site into `builds/docs` (see [Documentation](Documentation.md)) | `OPEN=1` serves the site with search and opens the browser |
| `make mcp` | build and run the MCP stdio shim | |
| `make clean` | empty the engine's `builds/` and remove the project's | |
| `make distclean` | empty `builds/` and drop the project's library cache | |
| `make projects-new` | make a project from a template and list it (see [Projects](../core/Projects.md)) | `DIR=<folder>`, `TEMPLATE=3d\|2d` (`3d` by default), `ENGINE=<checkout>` uses an engine checkout, not an install of the version |
| `make projects-add` | list an existing project folder | `DIR=<folder>` |
| `make projects-remove` | take a project off the list, the folder stays | `NAME=<name or folder>` |
| `make projects-config` | change how mh-hub runs a project | `NAME=<name or folder>`, `COMMAND=<line>`, `TERMINAL=on\|off` |
| `make projects` | list the projects: name, state, folder, engine version | |
| `make projects-engine` | point a project at an engine checkout, or at its own install of the version it names | `NAME=<name or folder>`, `ENGINE=<checkout>`, `VERSION=<tag or commit>` |
| `make engines` | list the engines installed for projects and the cached external dependencies | `PRUNE=1` removes the unused engines, `PRUNE_EXTERNAL=1` the built dependencies no engine uses |
| `make projects-open` | build and start a project's editor with its own engine | `NAME=<name or folder>`, none opens the project of the current folder |
| `make hub` | build mh-hub when its sources changed and start it | none |
| `make hub-install` | add a MoonHug Hub app that runs `mh hub` in this checkout (`~/Applications` on macOS) | none |
| `make hub-remove` | take the MoonHug Hub app away | none |
| `make help` | list the commands | |

`OPT=<level>` compiles with Odin's `-o:<level>`: `none`, `minimal`, `size`, `speed`, `aggressive`. With `OPT=speed` code runs faster (a scene of 900 meshes costs 4.3 ms a frame where the default build costs 5.6 ms), and the editor build takes about twice as long. The build compiles a module per package: Odin's own choice for `-o:speed`, one module for everything, takes ten times longer for a few percent of speed. A run config whose flags name `-use-single-module` keeps the one module. The editor's Relaunch rebuilds without it.

The no-plugins editor's Relaunch rebuilds the same editor. `PROF` and `OPT` do not apply to it.

### Tool binaries are cached in `builds/tools/`

- Odin has no build cache, so compiling a tool on every call would cost about 0.5 s each.
- `tools/mh` builds prebuild, the generator pruner and the dependency gatherer once and rebuilds one when a source file is newer than its binary. Prebuild's sources include every installed package's `gen/`.
- `make clean` empties the engine's `builds/` and removes the project's `builds/`. The next command rebuilds the tools.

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
- **Plugin tools**, OPTIONAL: a plugin that needs a tool of its own says how to build it in its docs, such as CoACD for the physics3d plugin's [hull files](/plugins/physics3d/docs/assets/HullFiles.md#coacd).
- **glslc + spirv-cross** (`brew install shaderc spirv-cross`; on Windows the LunarG Vulkan SDK, with its `Bin` on PATH): OPTIONAL. Compiled shaders are committed, so this is needed only to CHANGE a shader. Builds skip the step when it is absent.
- **Hugo 0.166 or newer** (`brew install hugo`; on Windows `winget install Hugo.Hugo.Extended`, then a new terminal so `hugo` is on PATH): OPTIONAL, used only by `make docs`, which builds the documentation site into `builds/docs` for reading from the file system, and `make docs OPEN=1`, which serves it with search and opens the browser. The theme is the git submodule `tools/docs/themes/hextra`, which a fresh clone fetches first with `git submodule update --init tools/docs/themes/hextra`. Without it Hugo finds no layouts and the pages come out unstyled.

## Shaders

`make shaders` compiles the built-in GLSL to what SDL_GPU consumes: SPIR-V (Vulkan) via glslc, MSL (Metal) via spirv-cross. Windows renders through Vulkan with the same SPIR-V. DXIL would only be needed for a Direct3D 12 backend. Output under `compiled/` is committed.

Builds compile only shaders whose `.glsl` is newer than both of its outputs, so an unchanged shader costs nothing. `make shaders` always recompiles all of them. The check compares a shader against its own source only. If these ever gain `#include`s, it needs to learn about them.

The `.glsl` ASSET importer runs the same two tools with different flags (`plugins/engine/editor/importers/importer_shader.odin` adds `--reflect` for binding indices). They stay separate: same tools, different output contracts.

## Derived data

`builds/` in the engine is build output and the project's `library/` is the derived-data cache (README "library"). Both are gitignored and rebuild on the next run. `make clean` empties the first and the project's `builds/`, `make distclean` those and the cache.

## MCP

`.mcp.json` spawns the stdio shim through the `mcp` command of `tools/mh` (docs/core/McpBridge.md). Build diagnostics go to stderr so stdout stays a clean JSON-RPC stream.

## Adding a command

A command is one entry in `COMMANDS` in `tools/mh/mh.odin` and one procedure. Set `in_repo` when it touches repo files. Add the matching one-line target to the `Makefile`, with a variable for each option: make has no usable catch-all rule (`make test foo` would invoke the tool twice with reversed arguments), so the two lists are explicit.
