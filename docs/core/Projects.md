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
- A game a run config builds and exports goes to the project's `builds/`. The editor and the run config programs go to the engine's `builds/`.
- An editor with no scene to reopen, as on a project's first open, opens the Player setting's boot scene.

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
| `mh projects-new <folder> [--template=<name>] [--engine=<checkout>]` | Copies the template, renames its game plugin after the folder with a new guid, and fills `engine`: a link to the checkout with `--engine`, else a git submodule at this engine's commit. Points the engine at the project and lists it. |
| `mh projects-add <folder>` | Lists an existing project folder. |
| `mh projects-remove <name or folder>` | Takes a project off the list. The folder is untouched. |
| `mh projects [--json]` | Lists the projects: name, state, folder, the engine's version tag (or its commit when it has none), a linked engine's target, and whether the engine has its imgui library. `--json` prints them as an array, the form mh-hub reads. |
| `mh projects-config <name or folder> [--command=<line>] [--terminal=on\|off]` | Changes how mh-hub runs a listed project: the shell line it runs in the project folder (an empty one is `make run`), and whether it runs in an external terminal. |
| `mh projects-open [<name or folder>]` | Builds the project's editor with the project's own engine and starts it. No argument opens the project of the current folder. |

- The list is `projects.json` in the per-machine settings folder, beside `shortcuts.json` (`~/Library/Application Support/MoonHug/` on macOS).
- Through make: `make projects-new DIR=<folder> TEMPLATE=<name> ENGINE=<checkout>`, `make projects-add DIR=<folder>`, `make projects-remove NAME=<name>`, `make projects-config NAME=<name> COMMAND=<line> TERMINAL=on|off`, `make projects`, `make projects-open NAME=<name>`.
- A submodule engine is cloned from the checkout that runs `mh projects-new`, so an unpushed commit works, and `.gitmodules` names the checkout's `origin`.
- With a submodule engine the project is a git repo whose first commit holds the template's files. Without git's `user.name` and `user.email` the files stay staged, and `mh projects-new` says so.
- odin-imgui's `build.py` writes its library into the submodule, untracked. `mh projects-new` copies them from the checkout that runs it, so the new engine builds without Python.

## mh-hub

`tools/mh-hub` is a window over mh: the project list, each project's command, New from a template (`mh projects-new`), Add existing (`mh projects-add`), Remove from list (`mh projects-remove`), and the output of every command. It builds mh first.

- The list is a table with Name, Folder, Engine and Command columns, then three buttons: the terminal toggle, Run (Stop while it runs) and the cog menu with Show in Finder (Show in Explorer on Windows, Open folder on Linux), Change command and Remove from list. A click on a line expands it to the full folder, the engine (its version tag or commit, and submodule or the link's target), the command, and the problem's explanation when there is one.
- A project's command is a shell line run in the project folder, `make run` until it is changed. The project's Makefile hands it to the engine's mh, so `make debug` or `make play` work too.
- Run shows the output in the project's own tab under the list. Several projects run at once, each in its tab, and a running project's line is tinted blue. Stop ends the command and every process it started. A command still running when the hub closes keeps running. Its output goes through a file, `builds/tools/hub-logs/<name>-<hash>.log` in the hub's engine, started again by each run, so it is there to read after the hub is closed. With the terminal toggle on, Run opens the system terminal in the project folder instead, and the hub does not watch it.
- Output text is selectable: drag over it, Cmd+C (Ctrl+C) copies, Cmd+A (Ctrl+A) selects the whole tab.
- A problem shows as an icon before the name, its explanation in a tooltip. An error stops Run: the folder is gone, or the project has no engine. A warning does not: the engine has no imgui library, so the editor build fails until it is built.
- New project and Add existing open a dialog with a folder box, and New also the template. A folder dropped on the window fills the box and opens Add when no dialog is open. A relative path is next to the engine checkout, and `~` is the home folder. Enter confirms and Esc cancels.
- Each project's command and terminal toggle are in its entry in `projects.json`. The hub changes them with `mh projects-config`.
- Its colors are the editor's Spectrum Dark palette.

```sh
make hub
```

- `mh hub` builds the hub when its sources changed and starts it. `mh hub-install` adds a MoonHug Hub app for this checkout: `~/Applications/MoonHug Hub.app` on macOS, a desktop entry on Linux, a Start menu shortcut on Windows. `mh hub-remove` takes it away.
- The app holds a launcher, not the hub. The launcher runs the user's login shell, which enters the checkout, brings mh up to date and runs `mh hub`, so the hub gets the PATH a terminal has and is never older than its sources. Each step replaces the one before, so the app's process ends as the hub. Its output goes to `builds/tools/mh-hub-launch.log`.
- The app belongs to the checkout that installed it. After moving the checkout, install again.
- Its icon is `HubIcon.png`, `readme_files/Logo3.png` on a rounded gray tile: an `.icns` made with `sips` and `iconutil` on macOS, the PNG itself on Linux. The Windows shortcut keeps the default icon, since the repo has no `.ico`.

- It uses raylib and raygui from Odin's `vendor:raylib`, so it builds with Odin alone on macOS and Windows. Linux needs raygui installed as a system library, since Odin ships none for Linux.
- `--screenshot=<png>` saves the window once mh is built and the list is loaded, then quits. `--dialog=new` or `--dialog=add` opens that dialog first, `--expand-all` expands every line, `--show-tip` shows the first problem's tooltip, and `--run=<name>` runs that project once the list is loaded.

## Templates

A template is a folder in `templates/` copied as the new project.

- `3d`, the default: the engine and essentials plugins linked, and a game plugin with `main`, a run configuration and `Main.scene`, a cube under a directional light before a perspective camera. `Main.scene` is the Player boot scene.
- `2d`: the same with the sprites plugin, and `Main.scene` holds a sprite before an orthographic camera.
- `dev`: the engine's development project: every plugin and sample linked, a game plugin with `main` so Play runs any sample scene, and its project settings. The demo game is a project of its own, `moonhug-demo`, made with `mh projects-new`, and a development project can link its game too. Engine work runs in a project made from it, `mh projects-new ../moonhug-dev --template=dev --engine=.`.

A template's game plugin is `packages/game`. `mh projects-new` renames the folder, its `package game`, `game_editor` and `game_tests` declarations, its `moonhug:packages/game` imports, the manifest's name and guid, and its run configs' `builds/game` output.
