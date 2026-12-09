---
title: "Projects"
description: "A game is a project folder with the engine inside it: the layout, how mh finds the project and the engine, the project commands and the templates"
weight: 4
tags: ["build", "plugins", "editor"]
path: general/architecture
---

A game is a project folder. It holds the game's plugins, its assets and settings, and the engine in a folder named `engine`. The engine repo holds no project of its own: every editor works on a project.

## Layout

```
my-game/
  engine/                  ← the engine repo: a git submodule at a pinned commit, or a link to a checkout
  packages/
    engine -> ../engine/plugins/engine
    essentials -> ../engine/plugins/essentials
    my_game/               ← the game's own plugin, a real folder: mh_plugin.json, code, assets/, editor/, run_configs/, tests/
  assets/                  ← assets outside any plugin
  ProjectSettings/         ← committed
  UserSettings/            ← per developer, ignored by git
  library/                 ← derived data, ignored by git
  Makefile                 ← forwards every make command to the engine's mh, for this project
```

- A plugin is installed by its link in `packages/`, as before: presence is the switch.
- A sample is copied into a project, never linked, so a game edits its own copy.
- The engine compiles a project's plugins through one relative link, `engine/moonhug/packages -> ../../packages` for a submodule engine. Imports stay `moonhug:packages/<name>`. The link is ignored by git, and mh makes it.
- Builds go to the engine's `builds/`: the editor, run config programs and exported games.

## The engine and the project

Every tool reads two paths, the engine root and the project root.

- The engine root is the checkout the program was compiled from: mh, the editor and run config programs each know their own.
- mh finds the project by the first rule that names one: `MH_PROJECT`, then the project folder it runs in (a folder with `packages/` and `ProjectSettings/`), then the project the engine's `moonhug/packages` link points into.
- mh enters the engine, points `moonhug/packages` at the project when it points elsewhere, and passes the project on as `MH_PROJECT` and `--project=<folder>`.
- The editor and a game run in the project folder (`--project=<folder>`). The editor sets `MH_PROJECT` at startup, so the run configs and the Relaunch build it starts work on its project.
- One engine checkout builds one project at a time. Two projects that share a checkout through `--engine` take turns: the next mh command in the other project relinks the engine and rebuilds.

## Commands

The project commands run from anywhere. The others run on the project of the current folder, as before.

| command | what it does |
|---------|--------------|
| `mh new <folder> [--template=<name>] [--engine=<checkout>]` | Copies the template, renames its game plugin after the folder with a new guid, and fills `engine`: a link to the checkout with `--engine`, else a git submodule at this engine's commit. Points the engine at the project and lists it. |
| `mh add <folder>` | Lists an existing project folder. |
| `mh remove <name or folder>` | Takes a project off the list. The folder is untouched. |
| `mh projects` | Lists the projects: name, state, folder, engine commit. |
| `mh open [<name or folder>]` | Builds the project's editor with the project's own engine and starts it. No argument opens the project of the current folder. |

- The list is `projects.json` in the per-machine settings folder, beside `shortcuts.json` (`~/Library/Application Support/MoonHug/` on macOS).
- Through make: `make new DIR=<folder> TEMPLATE=<name> ENGINE=<checkout>`, `make add DIR=<folder>`, `make remove NAME=<name>`, `make projects`, `make open NAME=<name>`.
- A submodule engine is cloned from the checkout that runs `mh new`, so an unpushed commit works, and `.gitmodules` names the checkout's `origin`.

## Templates

A template is a folder in `templates/` copied as the new project.

- `empty`: the engine and essentials plugins linked, and a game plugin `game` with `main` and a run configuration.
- `dev`: the engine's development project: every plugin and sample linked, the demo game (`plugins/app`) included, and its project settings. Engine work runs in a project made from it, `mh new ../moonhug-dev --template=dev --engine=.`.

A template's game plugin is `packages/game`. `mh new` renames the folder, its `package game`, `game_editor` and `game_tests` declarations, its `moonhug:packages/game` imports, the manifest's name and guid, and its run configs' `builds/game` output.
