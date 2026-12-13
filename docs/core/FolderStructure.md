---
title: "Folder Structure"
description: "What each folder of the engine repo and of a project holds, and the derived-data cache in library/"
weight: 2
tags: ["build", "assets"]
path: general/architecture
---

## Folders

The engine repo:

```
moonhug/                    ← the editor and the libraries
  prebuild/                 ← generator folder: a separate program that runs even before anything compiles
  editor/                   ← the editor shell: the top-level package, composed with the installed plugins through generated files and moonhug:registration
  packages                  ← one link to the project's packages/ (Projects), made by mh, ignored by git:  import "moonhug:packages/<name>"
  libs/                     ← the packages the game and the editor both stand on, none imports the engine:  import "moonhug:libs/<name>"
  tests/                    ← the libs tests + tests runner:  mh test
  registration/             ← generated only: the registration bundle (packages, phases, type registration):  import "moonhug:registration"
  external/                 ← third-party code. MoonHug's own packages are in libs/
plugins/                    ← every plugin, enabled by its link in a project's packages/ (see Plugins)
  engine/                   ← the engine plugin: scenes, transforms, components, rendering:  package engine
  app/                      ← the demo game: a runnable plugin with no editor dependencies outside its own editor/
templates/                  ← the folders mh projects-new copies as a project (Projects)
builds/                     ← build results: the editor and the profile runner
tools/                      ← mh, the build tool, and the documentation site
```

A project (Projects):

```
my-game/
  engine/                   ← the engine repo, a submodule or a link
  packages/                 ← one link per installed plugin into engine/plugins/, and the game's own plugin folders
  assets/                   ← assets outside any plugin
  builds/                   ← the games its build profiles build and export, ignored by git
  library/                  ← derived-data cache (see Library below). Safe to delete, rebuilt on the next run
  ProjectSettings/          ← settings about the PROJECT, committed: mcp.json and one <slug>.json per @(project_settings) tab
  UserSettings/             ← per-developer editor state, never committed (the editor runs in the project folder, named with `--project=<dir>` or found from the working directory, so another project keeps its own): window layout, open scenes, the selection and the window locks, saved every few seconds while the editor runs and at quit. Safe to delete, the editor writes defaults on the next run
```

The editor also keeps settings outside the project, the same for every project on the machine: `MoonHug/` in the OS config folder, `~/Library/Application Support/MoonHug/` on macOS. It holds `shortcuts.json`, the shortcut overrides, `projects.json`, the project list, and one `<slug>.json` per `@(system_settings)`.

## Library

Everything under `library/` is derived data — never a source of truth, safe to delete, rebuilt from assets + metas on the next run.

- `library/artifacts/<xx>/<key>.bin` - import artifacts, **content-addressed**: the 128-bit key hashes every input that shapes the importer's output — source bytes, import settings, the importer's version constant, the artifact format version. Invalidation is automatic (any changed input is a different key), toggling a setting back is a cache hit on the old artifact instead of a re-import, and keys are machine-independent (a shared team cache stays possible). `<xx>` is the key's first two hex chars (fan-out layout)
- `library/artifact_db.json` - the index: guid → current artifact key + source file stamp + settings hash, so an unchanged file costs one stat per scan, never a rehash
- `library/thumbnails/<xx>/<guid>.thumb` - Project window thumbnails (raw RGBA + a stamp header), guid-keyed so a changed asset overwrites its entry in place. Written asynchronously after generation (fence-polled GPU readback, no sync stalls), loaded instead of re-rendering on the next session. Deleted assets' entries are pruned at editor startup
- `library/state_cache/` - editor session state (the scene button's live-scene snapshot)
- garbage collection runs with the import pass: artifact files no index entry references are deleted
- importers carry a version constant (`_importer_version`) — bump it when an importer's output changes and exactly its artifacts re-import, nothing else
