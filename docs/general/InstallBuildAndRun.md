---
title: "Install, Build and Run"
description: "How to install Odin and SDL3, set up a fresh clone, make a project in the hub, and build, run and test everything with make"
weight: 1
tags: ["build", "testing", "contributing"]
path: general
---

The short way in is the MoonHug Hub: a small window that lists your projects, makes new ones and starts the editor on them. Everything it does is also a `make` command, so the terminal works just as well. The editor always works on a project ([Projects](../core/Projects.md)).

## First run

### 1. Install Odin and SDL3

Install [Odin](https://odin-lang.org/docs/install/).

- macOS: `brew install sdl3 sdl3_mixer`.
- Windows: nothing more, Odin's release ships SDL3. For `make` itself: `winget install ezwinports.make`.

No make? Every `make <command>` below is also `odin run tools/mh -- <command>`.

### 2. Set up the clone

```sh
make setup
```

This fetches the `odin-imgui` submodule, which is the editor's UI, and builds the C libraries Odin ships as source. On macOS and Linux it also builds the imgui library. That part takes a few minutes and needs Python 3, git, clang and a network connection.

> The imgui library is built once per machine. It is kept in the machine's engine store and every engine links it, so a project's own engine needs no second build ([Projects](../core/Projects.md), External dependencies). Windows needs no build: the submodule ships `imgui_windows_x64.lib`. By hand it is `python3 build.py` in `moonhug/external/odin-imgui`.

> On Windows, links need Developer Mode (Settings, For developers) or an elevated shell. `setup` says so when a link stays broken. Run it again after turning Developer Mode on.

### 3. Open the hub

```sh
make hub
```

![The hub's Projects page](../../readme_files/hub_projects.png)

`make hub-install` adds a MoonHug Hub app, so next time it starts like any other app with no terminal.

### 4. Make a project and run it

The engine repo holds one project, the demo game in `demo/`: `make run` in the engine opens it. A game of your own is a project of its own.

1. Press **New project**, pick a folder and a template (`3d` or `2d`).
2. Press the Run button on the project's line.

The first run takes a while: the hub installs the engine version the project names, builds the editor and opens it. The output shows in a tab under the list. Later runs only rebuild what changed.

A project you already have, a clone of a game for example, goes on the list with **Add existing**.

> A project names its engine version in `ProjectSettings/engine.json` and gets its own install of it. The Engines page shows these installs under Hub Managed, with their sizes.

### The same from a terminal

```sh
make projects-new DIR=../my-game
```

`TEMPLATE=2d` picks the 2D template. Then, in the project folder:

```sh
# for regular run
make run
```

```sh
# for debug run
make debug
```

> A debug editor tracks every allocation and prints what was not freed when it quits, one line per place, nothing when all is freed.

### Modifying the engine

A project normally runs on its own copy of the engine, at the version it names. That copy is not the place to change engine code: it sits in the engine store, the hub replaces it when the version changes, and nothing you edit there reaches your clone.

To change the engine, fix a bug in it or try a pull request, point a project at your clone instead. The project then builds and runs the code in the clone, so an edit shows up on the next Run, and you commit it from the clone as usual. The demo game in `demo/` always runs on the clone it sits in, so it needs none of this.

- For a new project: `make projects-new DIR=../my-game ENGINE=.` uses this clone from the start.
- For a project you already have: open its cog menu in the hub and pick **Use engine checkout**. **Use pinned engine** in the same menu goes back to the project's own copy. From a terminal the same two are `make projects-config NAME=../my-game ENGINE=.` and `ENGINE=pinned`.

You can switch back and forth at any moment, and nothing in the project changes besides its `engine` link. The Engines page lists a clone used this way under Manually Managed.

> While a project uses the clone, every `make` command run in the clone builds that project, through the engine's `moonhug/packages` link.

#### Optional submodules
 The other submodules are optional and fetched when needed:
- the documentation theme (Dependencies)
- Tracy ([Profiling](../core/Profiling.md))
- any plugin's tools, which its docs describe.

## Reload

The editor is a library that a small loader runs, so the Reload Editor button rebuilds it and reloads it inside the running process, and the process never exits.

The toolbar's rightmost button, past a separator, is Reload Editor: it rebuilds the editor the way it was started and reloads it. `make run` and `make debug` launch the editor with `MH_LAUNCH=<mode>`, and Reload Editor runs the same mode through `tools/mh` again, so a `debug` editor comes back as a `debug` editor. `File/Reload Editor` is the same action.

## Commands

`make <command>` runs the repo's build tool, `tools/mh`, with that command. It is the same as `odin run tools/mh -- <command>`, except that make compiles `tools/mh` once into `builds/tools/mh` (`mh.exe` on Windows) and reuses the binary, where `odin run` compiles it on every call (about 0.5 s). The Makefile only forwards, it holds no build knowledge of its own.

| command | what it does | options |
|---------|--------------|---------|
| `make setup` | build the vendored libraries (once per Odin installation) | `FORCE=1` rebuilds libraries that are already built |
| `make run` | build and launch the editor | `OPT=<level>`, `NOPLUGINS=1` builds the editor with no plugin and opens it in its scratch project `builds/noplugins-project` |
| `make debug` | the same with `-debug` | `OPT=<level>`, `NOPLUGINS=1` as for `run` |
| `make build` | build the editor without launching it | `OPT=<level>`, `DEBUG=1` builds with `-debug`, `NOPLUGINS=1` builds the editor with no plugin (`builds/MoonHug-noplugins`) |
| `make check-noplugins` | build the editor with the packages folder ignored (`prebuild --no-packages`, nothing moved on disk), run it for a few seconds and close it, one row per stage, PASS or FAIL with the failed stage's output | |
| `make play` | build a package's build profile from the terminal, as the Build Profiles window does (`make play` alone when one package ships them, or else picks the package that declares `main`) | `PKG=<pkg>:<config>` picks the configuration, `FLAGS=--dev\|--run-only\|--build-only` are the Play button's Alt, Shift and Alt+Shift, `OPT=<level>` |
| `mh web-libs` | build the libraries a browser build links (SDL with its WebGPU backend, SDL_mixer, Box2D) with Emscripten into the engine store, once per machine | `--force` rebuilds libraries that are already built |
| `mh check-web` | type-check the game for the browser target, as a browser build compiles it |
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
| `make projects-new` | make a project from a template and list it (see [Projects](../core/Projects.md)) | `DIR=<folder>`, `TEMPLATE=3d\|2d` (`3d` by default), `ENGINE=<checkout>` uses an engine checkout, not an install of the version, `VERSION=<tag or commit>` names another version than this engine's |
| `make projects-add` | list an existing project folder | `DIR=<folder>` |
| `make projects-remove` | take a project off the list, the folder stays | `NAME=<name or folder>` |
| `make projects-config` | change a project's settings: the command mh-hub runs, and its engine | `NAME=<name or folder>`, `COMMAND=<line>`, `TERMINAL=on\|off`, `ENGINE=<checkout>` uses an engine checkout, `ENGINE=pinned` the project's own install, `VERSION=<tag or commit>` changes the version it names |
| `make projects` | list the projects: name, state, folder, engine version | |
| `make engines` | list the engines installed for projects and the cached external dependencies | `PRUNE=1` removes the unused engines, `PRUNE_EXTERNAL=1` the built dependencies no engine uses |
| `make projects-open` | build and start a project's editor with its own engine | `NAME=<name or folder>`, none opens the project of the current folder |
| `make hub` | build mh-hub when its sources changed and start it | none |
| `make hub-install` | add a MoonHug Hub app that runs `mh hub` in this checkout (`~/Applications` on macOS) | none |
| `make hub-remove` | take the MoonHug Hub app away | none |
| `make help` | list the commands | |

`OPT=<level>` compiles with Odin's `-o:<level>`: `none`, `minimal`, `size`, `speed`, `aggressive`. With `OPT=speed` code runs faster (a scene of 900 meshes costs 4.3 ms a frame where the default build costs 5.6 ms), and the editor build takes about twice as long. The build compiles a module per package: Odin's own choice for `-o:speed`, one module for everything, takes ten times longer for a few percent of speed. A build profile whose flags name `-use-single-module` keeps the one module. The editor's Reload Editor rebuilds without it.

The no-plugins editor's Reload Editor rebuilds the same editor. `PROF` and `OPT` do not apply to it.

### Tool binaries are cached in `builds/tools/`

- Odin has no build cache, so compiling a tool on every call would cost about 0.5 s each.
- `tools/mh` builds prebuild, the generator pruner and the dependency gatherer once and rebuilds one when a source file is newer than its binary. Prebuild's sources include every installed package's `gen/`.
- `make clean` empties the engine's `builds/` and removes the project's `builds/`. The next command rebuilds the tools.

## What a build does

`make run`, `make debug` and `make build` are the same chain:

1. **prune**: drop imports of removed package generators. A stale one fails the prebuild compile before prebuild can heal the file itself, so it runs as its own program first.
2. **prebuild**: run the code generators (docs/core/PrebuildGenerator.md). Skipping this does not error, it silently produces a stale binary.
3. **shaders**: only when `glslc` and `spirv-cross` are both on PATH, and only for shaders whose source is newer than their compiled output. The WGSL output is written when `naga` is on PATH too.
4. **compile**: `odin build moonhug/editor`, output `builds/MoonHug`. On Windows it is `builds/MoonHug.exe`, with the SDL3 and SDL3_mixer DLLs copied beside it.

The editor is built and then run as a child process rather than with `odin run`, which would keep the ~1GB compiler resident for the whole life of the editor just to wait on it.

## Dependencies

- **Odin** and **SDL3** (`brew install sdl3`): the only things you install by hand. On Windows, Odin ships SDL3 and `tools/mh` copies its DLLs beside the binaries.
- **SDL3_mixer** (`brew install sdl3_mixer`): the audio plugin's sound playback. On Windows, `tools/mh` copies it and the DLLs it needs from Odin's release.
- **Vendored C libraries**, built by `make setup`: stb (image decoding), cgltf (glTF mesh import), box2d (physics2d package, needs cmake, a WASM warning is harmless), box3d (physics3d package, clang only). Odin ships these as source and expects them built once per installation. `setup` skips ones already built, so it is safe to re-run. Odin's Windows release ships them built, so there `setup` finds them all already built.
- **Plugin tools**, OPTIONAL: a plugin that needs a tool of its own says how to build it in its docs, such as CoACD for the physics3d plugin's [hull files](/plugins/physics3d/docs/assets/HullFiles.md#coacd).
- **glslc + spirv-cross** (`brew install shaderc spirv-cross`; on Windows the LunarG Vulkan SDK, with its `Bin` on PATH): OPTIONAL. Compiled shaders are committed, so this is needed only to CHANGE a shader. Builds skip the step when it is absent.
- **naga** (`brew install naga-cli`, elsewhere `cargo install naga-cli`): OPTIONAL, with the two above. It writes the WGSL form of a shader, which the web target loads. Without it a changed shader gets its SPIR-V and MSL and keeps its old WGSL, and `make shaders` says so.
- **Emscripten** (the emsdk, any install): OPTIONAL, for a browser build only. Its `emsdk_env` script sets `EMSDK`, which `mh web-libs` and a browser build read. A browser build reads the emsdk folder from the External Tools user setting first (Project Settings, External Tools, `emsdk`, saved per developer in `UserSettings/`), and from `EMSDK` when the field is empty. `mh web-libs` also needs git, cmake, make, curl and tar.
- **Hugo 0.166 or newer** (`brew install hugo`; on Windows `winget install Hugo.Hugo.Extended`, then a new terminal so `hugo` is on PATH): OPTIONAL, used only by `make docs`, which builds the documentation site into `builds/docs` for reading from the file system, and `make docs OPEN=1`, which serves it with search and opens the browser. The theme is the git submodule `tools/docs/themes/hextra`, which a fresh clone fetches first with `git submodule update --init tools/docs/themes/hextra`. Without it Hugo finds no layouts and the pages come out unstyled.

## Shaders

`make shaders` compiles the built-in GLSL to what SDL_GPU consumes: SPIR-V (Vulkan) via glslc, MSL (Metal) via spirv-cross and WGSL (WebGPU) via naga. Windows renders through Vulkan with the same SPIR-V. DXIL would only be needed for a Direct3D 12 backend. Output under `compiled/` is committed.

Builds compile only shaders whose `.glsl` is newer than its outputs, so an unchanged shader costs nothing. `make shaders` always recompiles all of them. A change to one of the included files (`surface.glsl`, `surface_main.glsl`, `env_common.glsl`, `ui_clip.glsl`) recompiles every shader.

### WGSL

naga reads no combined sampler, so the WGSL form of a shader is made from its GLSL in three steps:

1. `glslc -E` flattens the includes.
2. Each `layout(set = S, binding = N) uniform samplerX name;` becomes a texture at binding `2N`, a sampler at `2N + 1` and a macro that joins the two under the old name. That is the order SDL's WebGPU backend binds a sampler slot in.
3. `glslc -E` expands the macros and naga writes the WGSL. The entry point stays `main`.

Rules this puts on a shader:

- A function takes no sampler parameter, since the macro has nothing to pass. `SHADOW_PCF` in `surface.glsl` makes one function per shadow map from one body for this reason.
- A sampler is declared on one line, with `set` and `binding`, and not as an array.
- naga's GLSL reader accepts less than glslc. A shader it refuses fails the shader step with naga's message.

The `.glsl` ASSET importer runs the same two tools with different flags (`plugins/engine/editor/importers/importer_shader.odin` adds `--reflect` for binding indices). They stay separate: same tools, different output contracts.

## Browser builds

A build profile with the Web target exports the game as a web page. The rendering, animation, physics2d, physics3d and save samples each ship one, named `web`:

```bash
mh web-libs
```

```bash
mh play rendering_sample:web
```

- The first command runs once per machine. It fetches SDL, SDL_mixer and Box2D at pinned versions into `external/web/src` in the engine store and builds them there. `MH_WEB_LIBS` names another folder.
- The second compiles the game for wasm, exports the data, links the page into `builds/rendering_sample_web` in the project, serves it on port 6931 with Emscripten's `emrun` and opens the default browser. `--build-only` stops before serving.
- The folder holds `index.html`, `index.js`, `index.wasm` and `index.data`. Any web server can serve it.
- The export ends with a size report: each file as it is and gzipped, which is about what a web server sends, then the largest files of the data with the asset each comes from. `--opt=size` makes the wasm about 6% smaller gzipped and slower.
- The page needs a browser with WebGPU and JSPI, which Chrome has.
- The canvas fills the page, follows its size and draws at the screen's pixel density. A bar at the bottom shows the download.
- `web_page` in the build profile references the project's own page template, an `.html` file in a package's `assets`. It starts as a copy of `moonhug/editor/builder/web/shell.html`.
- Prefs and saves are kept in the browser's storage (IndexedDB), per site address. They are written after a file closes and read back before the game starts.
- A build profile draws through another pipeline asset by overriding the Rendering setting in its `settings` ([Render pipeline](/plugins/engine/docs/RenderPipeline.md), [Build profiles](/docs/core/Plugins.md#build-profiles)).
- `mhMemory()` in the page's console gives the game's memory in megabytes: `heap`, which only grows, and `live`, which falls when the game frees. Read it before and after an unload.
- A browser build has no dev run: it reads only exported data.
- Shader assets need their WGSL form, which the importer writes when naga is installed.
- SDL is patched in five places. Its WebGPU backend drops the depth test of a pipeline that does not write depth, makes no mipmaps for cube and array textures, hands out no swapchain texture once two command buffers are pending, which a frame with skinning always has, never frees the property set of a released texture, which leaks on every mipmap generation, and keeps the CPU copy of a released transfer buffer until the next frame, so loading many textures in one frame holds all their pixels at once. The patch is `moonhug/editor/builder/web/sdl_webgpu.patch`.
- `mh check-web` type-checks the game for the browser target in about a second, with no Emscripten installed. `mh test` runs it first, so code that uses the system outside what a browser build has fails there.
- `mh play rendering_sample:web --smoke` checks the page in place of serving it. Headless Chrome opens it, and the run fails when the page logs a warning or an error, draws nothing, or its frame is far from the image `web_frame` references in the build profile. `--smoke-write` writes that image. It uses the Node that Emscripten ships and Chrome, whose executable `CHROME` can name. Add `--run-only` to check the last build.
- `node moonhug/editor/builder/web/measure.mjs <page folder> [<step>=mute|on ...]` times the page's frame in headless Chrome with render steps turned off or on, to read what one step costs in a browser. Its header says how to read the numbers.
- How the link works, and why, is in the header of `moonhug/editor/builder/web.odin`.

## Derived data

`builds/` in the engine is build output and the project's `library/` is the derived-data cache (README "library"). Both are gitignored and rebuild on the next run. `make clean` empties the first and the project's `builds/`, `make distclean` those and the cache.

## MCP

`.mcp.json` spawns the stdio shim through the `mcp` command of `tools/mh` (docs/core/McpBridge.md). Build diagnostics go to stderr so stdout stays a clean JSON-RPC stream.

## Adding a command

A command is one entry in `COMMANDS` in `tools/mh/mh.odin` and one procedure. Set `in_repo` when it touches repo files. Add the matching one-line target to the `Makefile`, with a variable for each option: make has no usable catch-all rule (`make test foo` would invoke the tool twice with reversed arguments), so the two lists are explicit.
