---
title: "Plugins (Packages)"
description: "Plugin packages: folder layout, manifest, install model, and extension points for importers, windows and settings"
weight: 3
tags: ["plugins", "build", "editor", "engine"]
path: general/architecture
---

Plugin is a package folder in a project's `packages/` (docs/core/Projects.md), which the engine reaches as `moonhug/packages/`.
- Its code is a plain Odin package reached as `moonhug:packages/<name>`.
- Its `assets/` folder is scanned by the asset db — nothing else in the package is.
- Samples install as further packages.

The attribute system (`@component`, `@update`, `@phase`, `@menu_item`, `@property_drawer`, …) is the main plugin API — packages use the exact same markers app code already uses. It is one of four ways a package reaches the editor and the engine, see "Extension mechanisms".

## Extension mechanisms

A package extends the editor and the engine in four ways. The first is the one to reach for, the other three exist for what it cannot express.

- **Attributes** (47, see the Reference section of the docs). The prebuild scans every package for them and generates the registration: components, phases, menu items, windows, property drawers, render steps. An attribute carries names and literals only, and fires once at build time. Every use of one is listed on its reference page.
- **Registries** are procs a package calls at load time from a `@(provider_install)` proc or an `@(init)` proc: layer domains and shader fragments. A registry takes what an attribute cannot: a value that exists only at run time (a shader blob read from an artifact, a pointer to a live table) or a registration that is undone later.
- **Seams** are one slot per service the editor shell needs and does not implement itself, filled by one package: the selection source, the object and override providers, the pick and viewport providers, the undo selection hooks. The shell builds with zero plugins, so each seam has a fallback, and the engine plugin fills nearly all of them. A seam is one implementation of an interface, not a list of contributions, so an attribute does not replace it. A second filler replaces the first.
- **Conventions** decide the rest without code: the `editor/`, `tests/` and `gen/` folders, integration subpackages named after the plugin they extend, the plugin manifest, the symlink in the packages folder as the enable switch, `resources` folders that ship whole, and the `docs/` folder that joins the docs site.

### Hooks by subject

Every proc the generators call by name starts with the word for what it is about. Reading the name tells the subject, the attribute above it tells the group, and the reference page of the attribute lists every one.

| Prefix | Subject | Runs in | Procs |
|---|---|---|---|
| `comp_` | a component instance in a running world | editor and game | `comp_awake_<T>`, `comp_on_enable_<T>`, `comp_on_disable_<T>`, `comp_on_destroy_<T>`, `comp_update_<T>`, `comp_fixed_update_<T>`, `comp_late_update_<T>`, `comp_on_collision_enter_<T>` and the other contact procs ([Components](../../plugins/engine/docs/Components.md)) |
| `type_` | a value of a type in memory, no world and no file | editor and game | `type_reset_<T>` sets the defaults, `type_cleanup_<T>` frees what it owns, `type_on_validate_<T>` runs after a value is written into it, `type_before_serialize_<T>` and `type_after_deserialize_<T>` run around its JSON ([Components](../../plugins/engine/docs/Components.md) "Lifecycle procs") |
| `doc_` | an asset open as a document in the editor | editor | `doc_on_changed_<T>` once per change by any route, `doc_on_saved_<T>` after the file is written (`@(doc_on_changed)`, `@(doc_on_saved)`) |
| `asset_` | a file on disk and its artifact | editor | `asset_on_changed_<name>` with the change modified, removed or reimported (`@(asset_on_changed)`), `asset_on_drop_<name>` builds the object an asset dragged into the scene becomes (`@(asset_on_drop)`) |
| `drop_` | a drag's items landing on a place | editor | `drop_<name>` says and does what a drop of objects or assets does on the Scene view, the Hierarchy or a Project folder (`@(drop)`, [Drag and drop](DragAndDrop.md)) |
| `property_drawer_` | how a type draws in the inspector | editor | `property_drawer_<T>` the type's own drawing, `property_drawer_<T>_<what>` a step around it (`@(property_drawer)`, "Inspector funnel" below) |

`on_`, `before_`, `after_` prefixes mark a proc that answers an event.

Which one a new extension point gets:

- An attribute, whenever the registration is static: a name, a type, a proc, literals. The number of users today does not matter. The editor ships a feature with one or two uses, and plugin authors add theirs the same way, so the attribute and its reference page exist for them.
- A registry, only when the data exists at run time or is unregistered later: a shader compiled from an artifact, an entry per loaded asset. It is called from a `@(provider_install)` proc, never from an ad hoc place.
- A seam, when exactly one package implements a service the shell needs.

## game plugin
**The game is a plugin too** (a project's `packages/<name>`) — an ordinary package with a `main :: proc()` that calls the generated `__standalone_run`: the engine's phases around the game's, the boot scene, and the frame loop (`plugins/engine/standalone.odin`). The window, its size and the fallback boot scene are the Player project setting.

**Runnable packages** Any package root declaring `main` is "runnable" and receives its OWN generated dispatcher set (`__update`, `phase_run`, `register_type_guids`, `register_packages`).

Each dispatcher is emitted per runnable package under a fixed name, which is unambiguous inside a game binary — it contains one host. The EDITOR has a table of the games it can tick: `registration/sim_hosts_generated.odin`, one row per runnable package with the editor's own tick of that game, `__frame_tick_<game>` in `registration/update_generated.odin`. sim_world converts the rows and hands them to `editor/simulate`. That is how the editor's Simulate (docs/core/Simulate.md) knows which game to tick, and what its Sim Host dropdown lists.

### What a build holds

A game build holds the game package and the plugins it uses, and no other. Odin compiles only what something names, so a plugin the generated lists leave out costs the binary nothing: no code, no linked library.

- The set is the game's `mh_plugin.json`: `dependencies` and `dependencies_custom`, followed through every plugin they reach. One rule answers it for every generator, `plugin_facts.build_includes`.
- A build that starts from a scene is narrower. A run config's start scene, and each of its other scenes, names the plugins it needs: the owner of every type and asset guid in the scene's text, and the plugin the scene file is in. The set is then those plugins, what the game's own code imports and the game's `dependencies_custom`, each followed through its own lists. The game's `dependencies` are not used here, since they also hold what the game's other scenes need. A scene of the game package itself, or one that names an asset of the game, takes the game's whole list: such scenes name each other.
- An integration subpackage is in a build when its own plugin and every plugin it imports are in the set.
- Another runnable package is in a build only when the set names it. It is then a library there: its `main` and its web entry points are not used.
- The editor and the tests are not filtered. The editor ticks a game through its own tick, which holds the game's procs and every package that is no game of its own, so a scene of any installed plugin plays in the editor.
- The export follows the set. Assets of a plugin left out are not packed, a `resources` folder included. A packed asset that names a type or an asset of such a plugin stops the export with the file, the name and the plugin. A project setting is not checked: the settings of a plugin left out are read by nobody.
- A game that meets a component type it does not know stops, with the object, the scene and the type guid. The editor keeps such a record and goes on.
- To add a plugin that neither code nor data shows (a scene loaded by a path built at run time), name it in the game's `dependencies_custom`.
- One build at a time. A build from a scene rewrites the game's generated files for that scene (`mh prebuild --game-roots=<game>:<plugin>,<plugin>`, which the run config calls), and the next prebuild writes them for the whole list again. Two builds of one game do not run side by side.

## Editor window seams

A package editor window needs three things the editor root used to own; each is a subpackage a package `editor/` may import:

- **The selection** — `engine.inspector_active_selection()` returns the scene selection's active transform. The editor root publishes it once per frame (`inspector_set_active_selection`); it is the read side of the `UserContext` inspector channel that already carried `pending_select_tH` the other way. Readers pool-validate, so a handle that dies mid-frame is harmless.
- **Frame hooks** (`editor/preview`) — `register_frame` for work a window does once per frame before the windows draw, whatever its copies show (the Animation window's transport), and `register` for a SCRUB PREVIEW pair: `apply` poses the world right before the scene/game render, `restore` puts it back right after, so saves, undo and the inspector always see authored values. Restores run in reverse registration order. A scrub preview must also END ITSELF when play mode starts — subscribe `@(phase={key=engine.Phase.ExitingEditMode, mode=Editor})` and guard `apply` with `engine.application_is_playing()`: play owns the world, and a preview posing it every frame fights the simulation.
- **Shared widgets** — `editor/node_canvas` (pan/zoom node graph), `editor/inspector`, `editor/undo`, `editor/window`, `editor/menu`, `editor/widgets` (icon buttons, search field, tooltips, and `dialog_open`: a modal question built from a config with a title, a description, an optional icon and any number of buttons, drawn by the editor, so any code can open it. While open it owns the keyboard: Tab and the arrows move focus between its buttons, Enter presses the focused one, and no other shortcut sees a key).

With those, a window lives entirely in its package: the animation, playable graph and sequencer windows all moved out of the editor root this way, and `editor/main.odin` imports no feature package.

## Folder structure

Plugins live in the engine's `plugins/`. A project enables a plugin with a symlink to it in its `packages/` folder, and presence in `packages/` is the whole switch: the generators scan `packages/` through the engine's `moonhug/packages` link (docs/core/Projects.md), Odin imports through `moonhug:packages/<name>`, and a plugin with no link there is not compiled, scanned or mounted. The link avoids a copy, so editing the plugin in `plugins/` is editing the enabled one. Samples install the same way, as a link in `packages/` to a folder under a plugin's `samples/`, or as a copy that the game edits.

```
engine/plugins/
  physics2d/                ← the plugin itself, edited here
packages/                   ← in the project folder
  physics2d -> ../engine/plugins/physics2d   ← enabled: a relative link, committed with the project
  platformer -> physics2d/samples/platformer   ← an installed sample
```

Project Settings has a Plugins section listing the folders in `engine/plugins/`, each with a checkbox: on creates the link in `packages/`, off removes it. A real directory in `packages/` (a copy) shows disabled, since only links are toggled. Assets mount right away, code applies after Relaunch, which the section offers once something changed. In the Project window a linked folder draws with a folder-and-arrow icon, so plugin links and linked samples read as links wherever they appear.

Git stores the links in the project's repo. `mh setup` checks every link the project tracks and repairs a clone that produced a plain file or a dangling link instead, which Git for Windows does with `core.symlinks` off (its default without Developer Mode). It sets `core.symlinks` for that clone only, recreates the link from the index after the whole tree exists, and reports a real directory sitting where a link belongs without touching it. Removing a link is never setup's job.

Inside a plugin:

```
plugins/
  physics2d/                ← runtime package:  import "moonhug:packages/physics2d"
    physics.odin
    component_Rigidbody2D.odin
    components_ext_generated.odin  ← emitted by prebuild: component registration
    mh_plugin.json          ← identity + dependencies (see Plugin manifest), `mh deps` gathers them
    editor/                 ← OPTIONAL editor-only package:  import "moonhug:packages/physics2d/editor"
      gizmos.odin
    assets/                 ← the ONLY subtree the asset db scans. Visible in Project window (auto-created)
      debug.mat
      debug.mat.meta        ← metas authored & committed WITH the package
    samples/                ← OPTIONAL samples, inert until installed as packages
      platformer/
        *.odin
        assets/
    tests/                  ← OPTIONAL test suite: `package physics2d_tests`
    gen/                    ← OPTIONAL prebuild generator: `package physics2d_gen`
    run_configs/            ← OPTIONAL runnable-package programs (see Run configurations)
      run.odin
      run_debug.odin
    docs/                   ← OPTIONAL documentation pages, shown on the site under Plugins/physics2d
      Physics2D.md
```

- **Package root = the runtime Odin package.** Compiled into BOTH binaries (editor imports app). The folder name is the package identity and the declared `package` name, and the link in `packages/` carries the same name. Imports always go through `moonhug:packages/<name>`, never `plugins/`, so the link is the one path a plugin is reached by.
- **`editor/`** — editor-only code (gizmos, custom inspectors, menu items). Compiled into the editor binary only, never the app. Declares `package <name>_editor` — every plugin's folder is named `editor/`, so the declaration carries uniqueness (prebuild lints it). `editor/` may also hold subpackages, one folder each, which are editor-only like `editor/` itself and declare any program-wide unique name (the engine's `editor/scene_windows` declares `scene_windows`).
- **Library subpackages** — any other subfolder with Odin code is scanned like the root and declares `package <name>_<sub>` (`foo/util` declares `foo_util`, prebuild lints it). The root reaches it via `import "moonhug:packages/<name>/<sub>"`. Generated imports never target subpackages directly except where a generator's output needs their types (type registration, component registration, dispatchers).
- **Integration subpackages** — a subfolder that imports ANOTHER plugin, named after it (`audio/sequencer`, declaring `audio_sequencer`). It holds what the plugin adds to the other one through attributes: the audio track, the sprites fade tween, the TimelineAnimator. Prebuild scans it only while every plugin its files import is installed, and prints `prebuild: <dir> skipped, needs the <x> plugin` otherwise. Its own `editor/` and `tests/` go with it, and its `tests/` are also left out while a plugin they import is missing. Nothing in the plugin's root imports it, so the plugin builds without the other one. The plugin's own `editor/` is part of the plugin like its root and is never skipped. Components, phases, `@(update)` procs and union variants in it register like the root's.
- **Dependency rule** — a plugin's root never imports a plugin that extends it through attributes (the sequencer imports none of animation, audio, particles or sprites). The extending plugin puts that code in an integration subpackage. An import of another plugin from a root, its `editor/` or `tests/`, or a subpackage those import is a hard dependency: games and samples (`app`, `timeline_sample`) are the cases. Prebuild checks hard dependencies before anything compiles. A missing one stops it with the plugin that needs it and the imports that do, for example `animation_sample needs animation` over the sample file that imports it. That includes a dependency reached through another plugin's integration subpackage: `timeline_sample` imports `animation/sequencer`, so it needs the sequencer. The editor shell imports no plugin, and the engine imports no other plugin. The core tests (`moonhug/tests`) test the shell and the engine: they need the engine plugin and no other.
- **`gen/`** — a prebuild generator shipped by the package (`package <name>_gen`, `packages/tween/gen` is the reference). ANY installed package can ship one: prebuild discovers `packages/*/gen` itself, no prebuild edits. A gen has the full generator toolkit — it imports `moonhug:prebuild/gen_db` / `gen_facts` / `gen_core` (and other generators, tween_gen uses type_guid_gen), registers providers and generators in `@(init)`, queries the shared decl scan and emits files anywhere in the tree. Mechanics: gens compile into the PREBUILD program, not the binaries — prebuild maintains `prebuild/package_gens_generated.odin` with one blank import per installed gen. When a gen appears, prebuild rewrites the import file and exits asking for a re-run (the next compile includes it). When one disappears, the run scripts prune the stale import before compiling (`odin run moonhug/prebuild/prune_package_gens` — a standalone program, so it works on every platform). gen/ is excluded from the attribute scan — it is prebuild-side code. The engine's own generators ship this way: `plugins/engine/gen` holds components, gizmos and update generation, and `moonhug/prebuild` holds only the libs and shell generators.
- **`assets/`** — live content: mounted, browsable, editable, referenced by guid like any project asset. Content outside `assets/` doesn't exist to the editor — the rule is structural, no filters needed. The editor ENSURES this folder exists for every installed package (creates it on refresh if missing), so package roots always resolve — no corner cases.
- **`samples/`** — one subfolder per sample, each shaped like a plugin. Inert by construction: the asset db only reads `assets/`, and prebuild skips `samples/`, `tests/`, `assets/` and `run_configs/` in its package walk, so nothing ever looks inside `samples/` until a sample is installed.
- **`tests/`** — the package's test suite (`package <name>_tests`), sharing the bootstrap in `moonhug/tests/common`. Prebuild imports every installed suite into `moonhug/tests/packages_tests_generated.odin`, so `mh test` covers everything in one `odin test -all-packages` run. Tests ship with the package and die with it on uninstall — the central suite only reaches `moonhug:packages/` through that generated file. A test that needs a tool the plugin builds and a machine may lack calls `common.skip` and returns: Odin's runner counts it as passed, so the skip is recorded and `mh test` lists it under the summary.
- **`build_steps/`** — procs a build profile runs around its build (see [Build steps](#build-steps)). One Odin package, outside the game's compile.
- **`run_configs/`** — Odin programs that build+run the package as a program (see Run configurations)
- **`docs/`** — the plugin's documentation pages, collected into the documentation site under `plugins/<name>` (see [Documentation](../general/Documentation.md)).
- Other subfolders are just folders with no special meaning.

## Run configurations

Any package can ship configurations in `run_configs/`: the game, a future headless server, a sample. A config builds the project's runnable package, the package that declares `main`, and boots a scene of its own:

- One `.odin` file per configuration; the FILENAME is the config's name — no metadata inside, no manifest. Each file declares its own `package` name (matching the filename by convention) and a `main`, so several configs coexist in the folder: the editor compiles each with `-file`, one at a time.
- A config is an Odin PROGRAM, not a script. `moonhug:editor/runconfig` — an editor-only subpackage, like `moonhug:editor/undo` — supplies the shared odin flags, the platform executable suffix, output-directory creation, and argument forwarding, so the common case is one call:

  ```odin
  package run_debug

  import rc "moonhug:editor/runconfig"

  main :: proc() {
      rc.play({
          out   = "builds/app_debug",
          flags = {"-debug"},
      }, "b794d34b-3067-4b7e-ac2d-5cd46c16c5c1") // demo_menu.scene, by asset guid
  }
  ```

- A config names no game. With `package_path` left out it builds the runnable package: the active Sim Host, which the editor passes as `--host=<path>`, or from a terminal the one installed package whose root declares `main`. None or several is an error that names them. A config that must build one package sets `package_path`.
- The pinned scene decides what the build holds ([What a build holds](#what-a-build-holds)): a sample's config builds the project's game with the sample's plugins and without the other samples.
- `rc.play` builds, exports the data dir for the pinned scene and runs the export. A plain toolbar click makes the same config a dev run against the editor's live catalog with no export, Alt runs the export, Shift runs the last build, Alt+Shift runs the last export (docs/core/AssetPipeline.md "Asset catalog and builds").
- `rc.play_web` is the same call for a browser: it compiles the game for wasm, exports the data, links a web page into the folder `out` names and serves it ([Browser builds](/docs/general/InstallBuildAndRun.md#browser-builds)).
- Configs run from the engine root, find the project in `MH_PROJECT` (docs/core/Projects.md), and receive the editor's args — the live-scene snapshot path when launched via Play. The rc procs forward them to the game and exit with the game's exit code. The same config runs from a terminal: `make play PKG=physics2d_sample:run` in the project folder
- The editor's toolbar Play is a split button: the play half compiles and runs the selected configuration, the dropdown half lists every `packages/*/run_configs/*.odin` and every build profile as `<package>: <name>`. The selection persists in `UserSettings/editor_settings.json`; with no selection the editor prefers a `run_debug` config (call-stack capture for console logs).
- Configs are ALWAYS recompiled before running, into `builds/run_config_<package>_<name>`. No cache, so nothing goes stale. A config that fails to compile never launches, and its diagnostics reach the console the same way build output does.

### Build profiles

A build profile is a run configuration written as data: a `.buildprofile` file anywhere under a package's `assets/` (Assets > Create > Build Profile), edited in the Project Inspector. Its file name is the config's name. The physics 2D sample's `assets/build/run.buildprofile` and `web.buildprofile` are the reference.

- Fields: `target` (Desktop or Web), `scenes` (the scenes the build ships, the first is the start scene), `out` (project relative, empty is `builds/<file name>`), `optimization` (Default keeps the runner's choice: the compiler's default for Desktop, speed for Web), `flags` (extra compiler flags), `plugins` (plugins the build holds beyond what its code and its scenes show), `settings` (overrides of project settings, below), `steps` ([Build steps](#build-steps)), `web_page` (the page template of a web build, an `.html` asset, none is the engine's) and `web_frame` (the image `--smoke` compares the page's frame with, a `.png` asset).
- A file of the project is a reference: `scenes`, `web_page` and `web_frame` hold the asset's guid, so a rename or a move keeps them. A plugin, a build step and a settings tab are not assets, so `plugins`, `steps` and a settings override's `name` hold names, and the inspector gives each a dropdown of what exists: the installed plugins, the procs marked `@(build_step)`, the project settings. A saved name that matches nothing shows as missing. `out` and `flags` are plain text.
- Every scene is a root of the build: the build holds the plugins each one needs ([What a build holds](#what-a-build-holds)), and the export ships each one with what it names. A program passes the scenes after the start scene in `Config.scenes`, by guid.
- `settings` overrides project settings for this build alone. Each entry is a `name`, the settings tab name or its file slug ("Physics 2D" or "physics_2d"), and `values`, the text of a JSON object with only the fields to override: `{"gravity": [0, -20]}`. A field the override leaves out keeps the project's value. The Project Inspector shows `values` as plain text.
- The export stamps the overrides into the exported catalog, and a dev run into `library/catalog.json`. A game that opens a catalog registers them (`core.project_settings_overlay_set`), and `core.project_settings_load` reads each over the setting's file, or over the var's initializer when the project has no file. The editor opens no catalog, so it never applies them. The assets an override names ship with the export.
- A build stops before the compile when an override's `values` is not a JSON object, two overrides name one setting, or a `name` matches neither a `ProjectSettings/<slug>.json` file of the project nor a tab in `moonhug/editor/project_settings_generated.odin`.
- A build that draws through another pipeline overrides the Rendering setting: `{name = "Rendering", values = "{\"pipeline\": \"<guid>\"}"}` in a program's `Config.settings`, or the same entry in a profile.
- One runner builds every profile: `moonhug/editor/runconfig/run_configs/profile.odin`, which reads the file with `rc.profile_read` and calls `rc.play` or `rc.play_web`. The flags a program gets apply the same way, and a `--opt=` passed in wins over the profile's optimization.
- `mh play <package>:<name>` and the toolbar's list find profiles beside programs, as `<package>: <name>`. A program with the same package and name wins. Two profiles with one name in a package are an error that names both files.
- The Build Profiles window (Window/General/Build Profiles, `moonhug/editor/build_profiles.odin`) lists the profiles and programs of one package: name, target, output, and the size of its last build. A dropdown picks the package, the project's game package at first, and the choice is saved per developer in `UserSettings/build_profiles.json`. The list and the sizes are read when the window opens, on Refresh and when a build it started ends. The size is the total of the build's report, or with no report the size on disk (the binary and `<out>_data` for Desktop, the `<out>` folder for Web). Build builds and stages a config without running it (`--build-only`), Run runs it as a click on the Play button does, a Web profile as Alt+click does, since a page reads only exported data. A click on a profile's name selects its file and shows its last build's report below the table: the plugins with why each is there and the library each links, the ten largest files and the ten largest functions. Its output goes to the Output window, as the toolbar's does.
- The toolbar's list and the window read one listing, `run_configs_scan`, and start a build through one proc, `run_config_launch`. One build runs at a time: while it runs, the window names it and disables its buttons.
- The type is `runconfig.Build_Profile`, part of the editor shell, so it exists with zero plugins and no game build holds it. The runner reads the JSON by key, without the type registry.
- A program stays the full override: a build that needs more than these fields writes its own `run_configs/<name>.odin`.

### Build reports

Every build that `rc.play`, `rc.play_web` or a profile makes writes a report, `<out>_report.json` beside its output: beside the binary for Desktop, beside the page folder for Web, never inside a folder that ships. `--build-only`, `--smoke` and `--dev` builds write one too, `--run-only` builds nothing and writes none. Every path in it is project relative.

- `name` (the profile's file, or the program's name), `target`, `optimization`, `time` (RFC 3339, UTC) and `seconds`, how long the build took.
- `plugins`: every package of the build with one reason: `the game`, `a guid of it in scene <path>`, `the scene's own plugin, scene <path>`, `an import in the game's code, <file>:<line>`, `the game's dependencies_custom`, `the game's manifest list` (a build that takes the whole list), `the profile's extra plugins`, or `dependency of <plugin>`. `plugin_facts.build_reasons` gives them from the walk that makes the set (`build_plugins`), so the two hold the same names.
- `native_libraries`: every library the link took and the plugin whose manifest names it, `""` for the runner's own (SDL and SDL_mixer for the web).
- `files`: every file that ships with its size, largest first. A web build lists the page's files (with their gzipped size for `index.wasm`, `index.data` and `index.js`) and the data files packed into `index.data` (`packed` names it). `asset` names the asset an artifact file belongs to.
- `totals`: `binary` (the executable or `index.wasm`), `data` (the data folder or `index.data`), `total` (every file that ships) and `wasm_gzip`. `assets_left_out` counts the assets of the project the export did not pack.
- `functions`: the 30 largest, with sizes. Web reads the game object `<out>_obj/game.wasm.o` with Emscripten's `emnm`. Desktop reads the binary with the system `nm`, a function's size taken as the distance to the next symbol, since a Mach-O binary holds no sizes. `functions_note` says which, or why the list is empty (no `nm` on Windows).
- After a build the console shows the page's sizes for a web build, the largest data files, and one line: total, wasm gzipped for the web, plugin count and the report's path. These lines are printed from the report.
- `rc.report_read(path)` reads a report, the window and the tests use it.

### Where code steps into a build

A build has three places for code of its own:

- Before the compile: a plugin's `gen/` folder. It compiles into prebuild and writes generated files for the build (`gen/` under [Folder structure](#folder-structure)).
- At the link: a plugin's library goes in its manifest, `native_libraries` ([Plugin manifest](#plugin-manifest)). The runner links the libraries of the plugins in the build and no others.
- Around the build: a build step, a proc the profile lists ([Build steps](#build-steps)).

### Build steps

A build step is a proc of the project that runs around a profile's build. It is marked `@(build_step)` and lives in a package's `build_steps/` folder, one Odin package the game does not compile:

```odin
package build_steps

import "core:fmt"
import rc "moonhug:editor/runconfig"

// Stamps the engine's version into the game as the constant MH_ENGINE_VERSION.
@(build_step)
version_stamp :: proc(b: ^rc.Build) {
	version := rc.engine_version()
	switch b.moment {
	case .Before:
		rc.step_add_flag(b, fmt.tprintf("-define:MH_ENGINE_VERSION=%s", version))
	case .After:
		fmt.printf("version_stamp: MoonHug %s in %s\n", version, b.result.out)
	}
}
```

A profile lists the steps it runs in its `steps` field, in order, each as `<package>/<proc name>`. The inspector offers the marked procs of every installed package, and a build stops on a name that is no marked proc:

```json
"steps": ["app/version_stamp"]
```

Each step runs twice:

- `.Before`: the profile is read and nothing is compiled. The step changes `b.cfg`, the build's settings. `rc.step_add_flag` adds a compiler flag. `rc.step_add_plugin` adds a plugin to the build. `rc.step_add_asset` adds an asset to the build's data, by guid or project relative path.
- `.After`: the build and its report are on disk. `b.result` is a `Build_Result`: `ok`, `target`, `out` (the binary or the page folder), `data` and `report`. `rc.report_read(b.result.report)` reads the report. A failed build runs no `.After`.

The game reads a define with `#config`, so the step above gives it a string to show:

```odin
ENGINE_VERSION :: #config(MH_ENGINE_VERSION, "")
```

A step runs in the build, not in the game, so it cannot make an object itself. A step that needs code in the game ships that code as a plugin and adds it with `rc.step_add_plugin`: the build then holds the plugin only when the profile runs the step. A plugin can hold both halves, the step in its `build_steps/` folder and the game code beside it. A step that shows the version in a corner of the screen adds a plugin whose update makes a canvas and a text in the active scene:

```odin
case .Before:
	rc.step_add_flag(b, fmt.tprintf("-define:MH_ENGINE_VERSION=%s", version))
	rc.step_add_plugin(b, "version_stamp")
```

A build's data holds the assets its scenes name and what those name in turn. An asset that only code loads by guid, such as the default font of a text made in code, is in the data only when some scene of the build also names it. A step whose plugin draws with such assets adds each with `rc.step_add_asset`.

The constant is empty in a build with no step and in the editor's own Play, which compiles no game.

A run of the last build (Run Only) runs no step. For a profile with steps the runner writes a small program that imports the steps' packages, `builds/build_steps_<profile>.odin`, compiles it and hands the build to it, so a step that does not compile stops the build before the game compiles.

A run config program (`packages/<package>/run_configs/<name>.odin`) is the older form of the same idea: a whole program in place of a profile. `rc.build_profile(path)` builds a profile from one and returns the same `Build_Result`. A profile with steps is preferred, since the Build Profiles window reads a profile's target, output and report and cannot read a program's.

## Install model

Presence in `packages/` = installed. Management is manual and mechanism-free: copy a folder in, delete it to uninstall, use a symlink or git submodule if you personally prefer — the editor doesn't know or care, it only ever sees a directory. Packages committed with the project are shared with the team automatically.

Install/remove changes what gets compiled, so it takes a prebuild + rebuild (`mh run`). Static compilation is deliberate: Odin has no useful dylib story (no stable ABI, `typeid` identity breaks across boundaries), and static keeps plugin code debuggable and optimizable like first-party code.

## Plugin manifest

Every plugin and every sample has an `mh_plugin.json` at its root:

```json
{
  "name": "prefabs_example",
  "guid": "5f0c…",
  "description": "",
  "dependencies": ["sprites"],
  "dependencies_custom": []
}
```

- `name` is the folder name, the same name the link in `packages/` carries. Prebuild stops on a mismatch.
- `guid` is the plugin's identity, minted when the manifest is made. Nothing reads it yet.
- `dependencies` are the plugins the scan finds this one needs, integrations left out (an integration subpackage is optional by design). The tools rewrite the list in full, an entry nothing needs any more goes.
- `dependencies_custom` are yours. The tools never touch the list. A plugin needs both lists.
- `native_libraries` is optional and yours too: a map from a target to the native library files the plugin links there, such as `"native_libraries": {"web": ["box2d_wasm.o"]}`. A web build links the libraries the plugins in its build name for `web` and no others. A name is a file in the web libraries folder (`MH_WEB_LIBS`, or `external/web` in the engine store, which `mh web-libs` fills), or `vendor:<path>` for a file in Odin's `vendor/` folder (physics3d names `vendor:box3d/lib/box3d_wasm.o`). A desktop build reads `desktop` and the name of the OS (`darwin`, `linux`, `windows`), each a path in the plugin's folder, and passes them to the linker. A library missing on disk stops the build with the plugin and the file. The tools keep the field when they rewrite the manifest. SDL and SDL_mixer belong to the engine shell, and the web runner links them itself.

Prebuild syncs `dependencies` on every build, from the same scan that builds the package inspector's table, and prints one line per manifest it changed. `mh deps` (or `make deps`) does the same on demand for every plugin and sample in `plugins/`, installed or not, and prints why each entry is there. `mh deps <name> ...` does only those. The scan finds a dependency two ways:

- Code: an import of another plugin from the root, `editor/` (and the folders below it) or `tests/`, or from a subpackage those import. The engine is a plugin like any other, so a plugin importing `moonhug:packages/engine` lists `engine`. Imports of the shell (`moonhug:editor/...`) and the libs (`moonhug:libs/...`) are not plugins and never count.
- Content: a guid in the plugin's `assets/` or non-test code that another plugin owns. A type guid (`@(typ_guid)`) belongs to the plugin declaring the type, an asset guid to the plugin whose `.meta` holds it. A type from an integration subpackage also needs what that folder imports: a scene with an audio track needs audio and the sequencer. The plugin's own samples live in its folder and never count.

`mh deps` prints each dependency it adds with the first file that needs it, and each one it removes. A plugin without a manifest gets one.

Prebuild reads the manifests on every build:

- A code dependency that is not installed stops the build (Dependency rule above).
- A declared dependency that is not installed and that no import needs is a warning: content that uses it will not load, the build goes on.
- A plugin without a manifest is a warning that names the `mh deps` command that makes it.

## Code
Prebuild scans `packages/*` and `packages/*/editor` (the app included — it carries no special scan status), then generates:

- `components_ext_generated.odin` inside each package — the same runtime component registration app components use (`register_<name>_components()`, ext pools, guid blob records) plus typed pool accessors and `get_comp`.
- `@update` ticks and `@typ_guid` types are baked package-qualified into the existing central dispatchers (`__update`, `register_type_guids`), fully interleaved with app entries by order. `@menu_item` in `editor/` packages lands in the editor's menu registration the same way. `@phase` subscribers work from packages too (editor-side ones must declare `mode=Editor`) — the `Phase` enum plus a subscriber table live in `libs/core/phases_generated.odin`. In the editor dispatcher (`phase_editor_run`), entries owned by a runnable package run only when that package is the active sim host — subscribers from several hosts interleave by `order`, and the guard skips the inactive ones.
- The import lines, so presence = compiled + registered in both binaries:

  ```
  moonhug/packages/<game>/packages_generated.odin  imports + register_packages()
  moonhug/editor/packages_generated.odin         import _ "moonhug:packages/<name>/editor"
                                                 (and <name>/<integration>/editor)
  ```

  A runnable package's generated `phase_run` calls `register_<host>_components()`, `register_packages()` and `register_type_guids()` at the top of `Init`, then the registration phases, before any subscriber. `editor_init` does the same for the editor.

An editor package may import its own runtime package, the engine plugin (`moonhug:packages/engine` and its `editor/` subpackages, declared as a dependency), imgui and the editor's subpackages (`menu`, `inspector`, `undo`, `window`). Never the editor root — that's a cycle, the root imports plugin editor packages. Editor integration goes through attributes.

`moonhug:libs/core` holds the dependency-free vocabulary — `Handle`, `TypeKey`, `Pool`, `Ref`/`PPtr`, `CompData`, the type registries — and any package may import it without importing the engine. The engine aliases the core names it uses in `plugins/engine/core_exports.odin`, so `engine.Handle` and `core.Handle` are the same type. Prebuild discovers scan targets by walking `moonhug/editor`, `moonhug/libs`, `moonhug/registration` and the installed packages, the engine among them (symlinks followed, `tests/` skipped), so a new subpackage joins the attribute scan with no prebuild edit.

## Asset importers

A package ships an asset importer with `@(importer)` on a proc that returns its `asset_pipeline.Importer_Desc` (`moonhug/packages/audio` is the reference — settings type, defaults and logic all in the package). The generated `register_importers` (importer_gen, `registration/importers_generated.odin`) registers every one before the `ImportersInit` phase, in the editor and in the tests bootstrap. The reference page of `@(importer)` lists them all.

```odin
@(typ_guid={guid="..."})
AudioSettings :: struct { volume: f32 }

reset_AudioSettings :: proc(s: ^AudioSettings) { s.volume = 1 } // the defaults

@(importer)
audio_importer :: proc() -> asset_pipeline.Importer_Desc {
    return {
        name = "audio", version = 2, extensions = _AUDIO_EXTS,
        settings_tid = typeid_of(AudioSettings), run = _import_audio,
    }
}

_import_audio :: proc(source_path, artifact_path: string, settings: rawptr) -> bool {
    s := cast(^AudioSettings)settings // instance of settings_tid, nil-check it
    ...
}
```

- The proc returns the description instead of a var holding it, so `version` can call a proc (the shader importers read the template's text) and a var initializer cannot.
- `extensions` names a package-level slice. An inline slice literal in the returned struct is stack memory, and the compiler refuses it.
- Hooks around an importer (a reimport hook, an evict hook, the glTF clip seams) stay in the package's own `@(phase={key=ImportersInit, mode=Editor})` proc.
- `name` is stored in .meta files and seeds artifact keys — keep it stable.
- Bump `version` when the importer's output changes.
- Settings defaults come from the type's `type_reset_<Type>` (plugins/engine/docs/Components.md, "Lifecycle procs"). The pipeline creates a defaulted instance and overlays the meta's settings object, so fields absent from old metas keep their defaults, as described in [Missing fields and reset defaults](../../plugins/engine/docs/Components.md#missing-fields-and-reset-defaults).

## Asset types

A package can own an asset type end to end — the audio package is the reference ([Audio clip](/plugins/audio/docs/assets/AudioClip.md)):

- The importer above produces the artifact (audio bakes its settings into float32 WAV PCM).
- A guid-keyed runtime cache in the package loads the artifact (`clip_load`), mirroring the engine's texture cache. Its `asset_on_changed_<name>` proc, declared with `@(asset_on_changed)`, drops the entry when the artifact changes — the same hook the texture cache uses, so settings edits apply live.
- An editor subpackage can register `inspector.mapAssetPreview[".ext"]` from an `@(provider_install)` proc — the drawer renders in the Preview section pinned to the bottom of the Project Inspector when a matching asset is selected.
- A package that caches something derived from an asset file or its artifact declares `@(asset_on_changed={ext="mat"})` on `asset_on_changed_<name>`, which gets the guid, the path and the change: modified, removed or reimported. The generated registration adds it before the first scan. Hooks on one change run by `order`, lower first, default 0: a hook that imports declares a positive order, so every unload of the file runs before it. Two importers claiming one extension log a warning, and the later registration takes it. Two document procs for one type and hook get a prebuild warning, and the first by package and name is registered. A cache of a file reacts to modified and removed, a cache of an artifact to reimported, and the body is the unload. See "Hooks by subject" below.
- A package with a runtime cache of its asset type declares `@(asset_load={ext="mp3,wav,ogg"})` on `asset_load_<name>`, which gets the reference and starts the load: a job on a worker thread (`engine.asset_job_start`), or the loader itself for a small file. A scene load then loads the assets of that type before the scene's first frame (see Scenes, "Loading over frames" and "Asset jobs"). Beside it, `@(asset_unload={ext="mp3,wav,ogg"})` on `asset_unload_<name>` drops one asset from the cache, and an asset changed in the editor goes through it. A game frees an asset through it when its count reaches 0, so the proc first makes the cache's users let go of it. A default asset the package uses by guid from code is kept for the whole run (`engine.asset_keep` in an init phase), with the files it names, so no scene unload frees it.
- An asset type edited as a document in the Project Inspector (a `@(typ_guid)` struct saved as a `.asset` file) attaches procs to its document with `@(doc_on_changed={type=T})` and `@(doc_on_saved={type=T})`. The name is the contract, as with `type_reset_<Type>`: `doc_on_changed_<Type>` runs once each time the document changed by any route, an inspector edit, an undo, a revert (`proc(guid: core.Asset_GUID, doc: any)`), and pushes its values wherever they are used live. `doc_on_saved_<Type>` runs after a save (`proc(guid: core.Asset_GUID, path: string)`). `<Type>` is the type's own name without its package, and the prebuild refuses any other name. Rows above or below the document's fields, or context the field drawers read, are a step around the type's drawing (`@(property_drawer={type=T, order="middle"})`, "Inspector funnel" below) that calls `inspector.draw(ctx)` in the middle: the render pipeline's Open button and the material's shader context are such steps. The generated `register_doc_hooks` (doc_hooks_gen, `registration/doc_hooks_generated.odin`) registers them after `inspector.init`, in the editor and the tests bootstrap. The reference page of `@(doc_on_changed)` lists them all. Materials, the layer tables, the physics materials, the Input Actions asset and the Shader Graph use it.
- A component references the asset through a plain `engine.Asset_GUID` field. An `ext:"mp3,wav,ogg"` field tag gives it the standard inspector picker and drag-drop, filtered to those extensions — no editor code.
- Playback state stays in runtime-only fields (`json:"-" inspect:"-"`), released in the component's `type_cleanup_<Type>` proc.

The engine contributes only generated glue (type registration, pool accessors, update dispatch). No engine or editor source knows the asset type exists.

## Inspector funnel

Every value the inspector draws goes through one chain of steps for its type: a component, a nested struct, a field, an array element, an asset document, an asset's import settings. The chain runs outermost to innermost and ends at the default drawing. A type without steps runs an empty chain, straight to the default drawing:

```
inspector ──▶ step A ──▶ step B ──▶ default drawing
              draw(ctx)  draw(ctx)
```

A step is a proc declared with `@(property_drawer={type=T, order=...})` that takes `^inspector.Ctx`. `inspector.draw(ctx)` draws everything beneath the step: the rest of the chain, then the default drawing. One rule: rows drawn before the call appear above, rows drawn after appear below, and skipping the call replaces the drawing. `packages/plugin_example/editor` is the reference (a hint row under Spinner's fields).

```odin
@(property_drawer={type=MyComp, order="middle"})
property_drawer_MyComp_rows :: proc(ctx: ^inspector.Ctx) {
    inspector.draw(ctx)          // the default fields
    im.TextDisabled("extra row") // appended below them
}

@(property_drawer={type=My_Range})            // a struct drawn as ONE widget: the inspector records it
property_drawer_My_Range :: proc(ctx: ^inspector.Ctx) {
    r := cast(^My_Range)ctx.ptr                  // a driven row draws on a buffer: ctx.ptr points at it
    im.DragFloatRange2("##r", &r.min, &r.max)    // one undo step, applied to every selected object
}

@(property_drawer={type=My_Id})                 // a leaf: the inspector opens the edit, nothing to write
property_drawer_My_Id :: proc(ctx: ^inspector.Ctx) {
    im.InputText("##id", cast(^My_Id)ctx.ptr)
}
```

- The name is the contract, as with `type_reset_<T>`: the type's own drawing is `property_drawer_<T>`, a step around it `property_drawer_<T>_<what>`, `<T>` the type's own name without its package. An array or builtin type has no name to repeat, so its drawer is `property_drawer_<anything>`.
- `type` is any type expression the declaring file can name, a container type included (`[dynamic]engine.Material_Property`).
- `order` places the step, lower outside: `"outer"` for frames and banners, `"middle"` for ordinary rows around the drawing, `"inner"` for the type's own drawing, or a number. No `order` means `"inner"`.
- Steps of one type at one order run by proc name.
- The default drawing of a struct is the reflected field loop, each field a row of its own.
- The default drawing of an asset's import settings is Apply / Revert, the file row and the fields.
- The default drawing of any other value is the kind's own row: an enum's combo, an array's list, a union's variant picker, a pointer's target, or the value's text. A step around any of them keeps that row.
- On a row of the inspector, a field or an array element, the inspector records the edit for every row and a drawer calls nothing. The value is snapshotted before the chain, compared after, the change is one undo step applied to every selected object, and the prefab override is recorded.
- A value widget that opens a popup, the gradient and curve editors, needs nothing for it: the row clicked when the popup opened owns the popup, and the writes from inside it record while it stays open.
- The same edit raises the inspector's changed flag when the row's value moved, which the component's `type_on_validate` and the document's `doc_on_changed` follow. A pick of the value already there moves nothing and raises nothing. `inspector.mark_inspector_changed()` is only for a change outside the row's value: a structural edit, a write to another field or object, a custom panel that writes through its own undo session.
- A leaf value (`inspector.is_row_kind`: a number, a string, an enum, a bit set) gets that edit around its chain.
- A container with steps, a struct, an array, a union, a pointer, gets a provisional edit. When its chain draws rows of their own (the default drawing, `field_edit_row`), each row records its own step and the provisional edit is dropped. When an undo step lands during the chain (an array's add button), it is dropped too. Otherwise the chain drew the value as one widget, a vector, the curve editor, a reference picker, and the provisional edit records it.
- A container without steps is rows of its own, each with its edit.
- `inspector.edit_as_one_begin(ctx)` with a deferred `inspector.edit_as_one_end(ctx, &row)` is only for a drawer that draws sub-rows and wants all of it recorded as one step: the sub-rows nest into it. A drawer that writes the value with a widget of its own next to sub-rows needs it, or that write records no undo.
- Off a row, when custom code draws a value with `inspector.draw_value`, nothing opens: that code runs its own edits or none.
- Edits nest into the outer one: a custom row that wraps a registered drawer with `field_edit_row`, or a drawer that draws another drawer, records once.
- `ctx` carries the value (`ptr`, `tid`), its `label` and `path_prefix`, and for a field the multi-edit `offset`, the field `name` and `path` the edit uses, plus `nested` and `inline`, which the default drawing of a struct field reads to fold it under its name.
- Import settings steps are keyed by the importer's settings type: `engine.MeshSettings`, `engine.TextureSettings`, `audio.AudioSettings`, `shadergraph.Shader_Graph_Settings`. While the value is an asset's import settings, `ctx.asset.settings` is true and `ctx.asset` carries the file's `path`, its `guid` and the selected sub-asset `sub`. The value is the asset's import settings document (docs/core/Undo.md, "Import settings"): a step edits it in place and undo records the change, no undo code needed. `packages/audio/editor` is the reference (clip stats under AudioSettings).
- The generated `register_property_drawers` (property_drawer_gen, `registration/property_drawers_generated.odin`) adds every step after `inspector.init`, in the editor and the tests bootstrap.
- A custom row that passes a drawer to `inspector.field_edit_row` or `inspector.property_row` passes `inspector.resolve_property_drawer(tid)` or `inspector.draw_value`, which run the value's chain from the top.

Rules:

- A step author names the proc by the contract, draws from `ctx.ptr`, and calls `inspector.draw(ctx)` when the step is around the type's drawing. Undo, multiedit, prefab overrides and the changed flag come from the row.
- Call `draw(ctx)` at most once. Never call `draw_inspector` on the same value from inside a step: that re-enters the funnel.
- A step that calls `draw` inherits undo, multiedit and prefab-override behavior: the default drawing owns that machinery. Skipping `draw` (replace) on a row keeps it, the row's edit records the value. On a component or a document, which is no row, a step that skips `draw` takes over that responsibility.
- Declarative tags stay the front door for common cases (`inspect:`, `ext:`, `decor:button()`, `@(inspector_button)`). Steps are for structural changes those cannot express.

Project window sub-assets are a registry (`moonhug:editor/subassets`), filled at startup: the asset row folds open to the provider's list, rows drag as `PPtr{guid, id}` (ASSET_PPTR payload), double click calls `open`. The sprites package is the reference (a sliced texture unfolds to its sprites).

```odin
@(provider_install)
my_install :: proc() {
    subassets.register(".myext", subassets.Provider{list = _my_subs, open = _my_open})
}
```

A provider's other procs say what the file's sub-assets are:

- `text`, `load`, `store`, `save`: the sub-assets are authored. The file holds their data, and the inspector edits each one as a document, the way it edits a file of that type. While the file is open in the editor (`editable`), every change is stored into it with `store`, and the file holds the unsaved edit. While it is not open, the document holds the edit like a file's document, and Save writes it into the file with `save`
- `create`, `rename`, `remove`: the user manages the sub-assets as they manage files, whether or not the file that holds them is open. In an open file each call is an undo step the provider records. In a file that is not open each call goes into the file on disk, a file operation with no undo. Delete and Rename of the Assets menu act on a selected sub-asset (Delete asks first, as for a file). Duplicate copies it inside its file. Duplicate as Asset, shown only for such a sub-asset, copies it into a file of its own beside its file: a plain copy, which keeps its references to the file's other sub-assets. Assets > Create makes the new asset inside the file of a selected sub-asset. A reference field's picker has "New <Type> (sub-asset)" for each asset type (`@(asset)`) its `ext:` tag names, and "Copy (sub-asset)" for a copy of the asset the field holds, a file or a sub-asset
- `editable`: whether the file is open in the editor now, which is what decides between the two. A scene is while it is loaded

Any file's field can hold any sub-asset, as it can hold any file. A picker lists the sub-assets of the field's own file first.

What sub-assets and embedded assets are for the user, how they are written and loaded, and their limits: [Sub-assets and Embedded Assets](SubAssets.md).

A file type with sub-assets also publishes their names to the asset database, so a search finds them without loading the file: an indexer registered with `assets.asset_db_add_indexer(ext, proc, reads_file = false)` calls `assets.asset_db_sub_assets_set` when the file or its `.meta` changes. The model provider reads them from the model's import settings (`_index_model_sub_assets`), the sprites package from the texture's.

A provider's `list` runs for every file of its kind each time a picker opens, so it must not read a file. The asset database keeps a list per file for this (`assets.asset_db_sub_assets_set`, `assets.asset_db_sub_assets`): the file's indexer sets it from the bytes it already parses, the editor of an open file sets it again on every change, and `list` reads it.

The scene file's provider (`plugins/engine/editor/drawers/scene_sub_assets.odin`) is the reference for all of them.

## Windows

A plugin's windows and what it adds to other windows are attributes, all in [Windows](Windows.md): `@(editor_window)` for a window, `@(window_menu)` and `@(window_tab_bar)` for a window's menu and tab bar, `@(window_document)` for the asset a window edits, `@(scene_overlay)` for the Scene window's overlays and `@(toolbar)` for the editor toolbar.

A plugin's shortcuts are `@(command)` and `@(keymap)`, in [Keymaps](Keymaps.md): commands are named procs, keymaps bind chords to them for one window or the whole editor, and the resolver runs them once per frame. A window reads no keys itself. A plugin adds a mode to the command palette with `@(command_palette_mode)`, as the engine adds scene objects.

## Editor startup hook

An editor half installs its providers and registry entries from a no-argument proc marked `@(provider_install)`. It runs once, after the inspector registries exist (`editor_init` calls it right after `inspector.init`), in the editor and in the test binary alike, so tests see the same registry entries and providers as the editor. An install proc may only set provider fields or add registry entries: it runs before the asset scan and before any world or scene exists. `provider_install_gen` collects every marked proc into the generated `install_providers` (docs/core/PrebuildGenerator.md). The proc lives in an editor half or a shell subpackage, never in the editor root package (`moonhug/editor`): the tests' shared package does not import the editor root.

The model sub-assets are a working example: `mesh_editor_install` in `plugins/engine/editor/mesh_editor/mesh_editor.odin` registers the provider that lists a model's parts and clips.

Startup work that is not an install (state that depends on the asset scan or a world) uses `@(phase={key=Phase.EditorInit, order=N, mode=Editor})` on a no-argument proc instead. The editor's own init is the order=0 subscriber of that phase, so any order above 0 runs after the asset scan and the editor's windows exist. The dispatch is generated into the editor root (`editor/phases_generated.odin`).

## Project settings

A plugin adds a section to the editor's Project Settings window (Edit ▸ Project Settings…) by marking a package-level struct var — the data IS the registration:

```odin
@(project_settings={name="Physics 2D"})
physics2d_settings := Physics2D_Settings{gravity = GRAVITY_DEFAULT}

Physics2D_Settings :: struct {
    gravity: [2]f32,
}
```

- The window draws the struct through the inspector, so `decor:` tags and `@(property_drawer)` steps apply: a step on the settings type with no `draw(ctx)` call draws a fully custom pane. Edits land in the global undo history.
- Values persist to `ProjectSettings/<slug>.json` ("Physics 2D" → `physics_2d.json`) whenever they change while the window is open, and again at editor shutdown.
- The OWNING system loads its own file (`engine.project_settings_load`) and consumes the var by polling, so an edit — typed, undone or redone — reaches the runtime with no editor coupling, and the game binary reads the same files. `packages/physics2d/settings.odin` is the shipped example: the fixed step syncs the var into the live box2d world.
- Declarations land in `editor/project_settings_generated.odin` (project_settings_gen). Built-in tabs use the same attribute — Time (`engine.time_settings`, the fixed tick rate) is one.
- A build overrides settings for itself alone ([Build profiles](#build-profiles)): `project_settings_load` reads the build's override over the file, so the owner needs no code for it.

A setting about the person instead of the project is one of two more levels, declared the same way on a package-level var:

| Attribute | Saved in | Shared with |
|---|---|---|
| `@(project_settings={name})` | `ProjectSettings/<slug>.json`, committed | everyone on the project, and the game |
| `@(user_settings={name, tab})` | `UserSettings/<slug>.json` in the project, never committed | nobody: this developer in this project |
| `@(system_settings={name, tab})` | `<slug>.json` in `MoonHug/` under the OS config folder | nobody: this developer in every project on the machine |

- A user or system setting loads at editor start, writes its file with the defaults when there is none, and saves at exit. The editor only: the game never reads them.
- `tab` makes it a section of the same settings window, saved to its own level's file whenever it changes. Without `tab`, a window or a page edits it and saves it itself, with `core.user_settings_save` or `core.system_settings_save`.
- An edit of any field records an undo step, whatever the field's type: the pointer types undo needs are generated from every settings struct, as from every `@(typ_guid)` type.
- A settings struct with `decor:` tags is imported by the inspector's generated decorators, so its package cannot import the inspector: a `@(property_drawer)` for one of its types goes in another package. `keymap.quick_help_settings`, the Quick Help tab, has its tool list's drawer in `editor/quick_help`.
- Declarations land in `editor/user_settings_generated.odin` (user_settings_gen), one load and one save proc per level.

A user setting kept for each asset is a `core.Per_Asset(T)` (`libs/core/per_asset.odin`): an entry per asset, by its guid, saved as an object of the setting's file. The Hierarchy's open rows per scene and the Scene window's camera per scene are two.

```odin
@(user_settings={name="Scene Cameras"})
scene_cameras: core.Per_Asset(Scene_Camera)

if saved := core.per_asset_get(&scene_cameras, scene_guid); saved != nil {
    // the camera kept for this scene
}
core.per_asset_entry(&scene_cameras, scene_guid)^ = now
```

- An entry lives while its asset does. When an asset leaves the project the editor drops its entries from every `Per_Asset`, and at exit, before the save, it drops those of assets that went while it was closed.
- `T` is a plain value or a dynamic array of plain values. Entries are on the default allocator.
- `per_asset_get` answers nil for an asset with no entry, `per_asset_entry` makes a zero one. An asset with no guid (a scene never saved) gets no entry.

## Assets

The asset db walks `assets/` plus `packages/<name>/assets` per package.
- Metas are committed with the package, so its guids are the same in every project.
- References are guid-based, so removing a package just leaves unresolved refs.
- Duplicate guids error loudly on refresh.

Each package's `assets/` folder is an **additional root**, the same concept as the existing Assets root: label = package name, path = the root directory (`packages/<name>/assets`). Project window shows these roots under a top-level **Packages** node, one row per installed package — the root directory always exists because refresh auto-creates a missing `assets/` folder. The Packages node and its direct children (the package rows) are special the way the Assets root already is: non-renameable, non-deletable, no file ops on the rows themselves. Selecting a package — the left-pane node or the right-pane row — opens the package inspector:

- A header: the package's name, its folder and asset count, and a warning when a dependency is not installed. A package without a manifest says which `mh deps` command makes it.
- A **Description** tab: the description from the package's `mh_plugin.json`.
- A **Dependencies** tab with two foldouts, open at first. Needs lists each dependency, the ones not installed marked, with a dot under Compile (an import, the build stops without it), Tests (an import from `tests/` only, the test build stops) or Content (a guid in `assets/` or code, what uses it does not load) for what needs it, none for an entry written by hand. Used by is the same table for the installed packages whose manifest lists this one. Both sort by a header click. Clicking a row pings that package in the Project window, a double click selects it.
- A **Samples** tab, for a package that has samples: install or remove each one.

## Samples
- `samples/` itself is never scanned by AssetDb, so the originals' guids don't exist until installed.
- Install/Remove happens via the package inspector's Samples tab (manual folder ops work too — presence = installed).
- Install = copy `packages/<pkg>/samples/<sample>/` → `packages/<sample>/`, `.meta` files included (sample guids are committed with the package). Or Symlink — a relative link `packages/<sample>` → the sample source, for live-editing sample files.
  - From that moment it's an ordinary package: code compiles, assets mount, user-owned (copy) or source-backed (symlink).
- Remove asks confirmation: a copied install goes to the OS Trash (it may carry user edits), a symlink is just unlinked — the source stays.
- Assets mount immediately on install; code takes a prebuild + rebuild (`mh run`), like any package install.
- The package scans follow directory symlinks (prebuild discovery, asset-db package roots, Project window listings), so a linked sample behaves exactly like a copied one.

## Considered Later
- Package Manager window — list packages/samples, install-sample button, "rebuild required" notice.
- Readonly packages — `asset_readonly(path)` predicate + gates at editor write sites.
- Archive/pak mounts — shipping form of package content.
