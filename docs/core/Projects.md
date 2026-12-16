---
title: "Projects"
description: "A game is a project folder that names an engine version: the layout, the engine installed per project, how mh finds the project and the engine, the project commands and the templates"
weight: 4
tags: ["build", "plugins", "editor"]
path: general/architecture
---

A game is a project folder. It holds the game's plugins, its assets and settings, and the name of an engine version. The engine itself is not in the project: `engine` is a link to it on this machine. The engine repo holds no project of its own: every editor works on a project.

## Layout

```
my-game/
  engine -> ...            ← a link git ignores: the project's own install of its engine version, or an engine checkout
  packages/
    engine -> ../engine/plugins/engine
    essentials -> ../engine/plugins/essentials
    my_game/               ← the game's own plugin, a real folder: mh_plugin.json, code, assets/, editor/, build_steps/, tests/
  ProjectSettings/         ← committed
    engine.json            ← the engine version the project uses
    project.json           ← project window settings (top_packages defaults to ["my_game"])
  UserSettings/            ← per developer, ignored by git
  library/                 ← derived data, ignored by git
  Makefile                 ← forwards every make command to the engine's mh, for this project, and installs the engine when `engine` is missing
```

- A plugin is installed by its link in `packages/`, as before: presence is the switch.
- A sample is copied into a project, never linked, so a game edits its own copy.
- The engine compiles a project's plugins through one link in the engine, `moonhug/packages`, to the project's `packages/`. Imports stay `moonhug:packages/<name>`. The link is ignored by git, and mh makes it.
- A game a build profile builds and exports goes to the project's `builds/`. The editor and the profile runner go to the engine's `builds/`.
- An editor with no scene to reopen, as on a project's first open, opens the Player setting's boot scene.

## The engine of a project

`ProjectSettings/engine.json` names the engine a project uses:

```json
{
	"version": "v0.190.0",
	"url": "https://github.com/MoonHug-Editor/moonhug.git"
}
```

- `version` is a release tag or a commit. `url` is the engine repo it comes from. `mh projects-new` writes the engine checkout's `origin`, a GitHub SSH remote in its https form, so a clone of the project installs the engine without an SSH key.
- The machine keeps one clone of the engine repo, the store, in `~/.moonhug/engines/moonhug.git` (`MH_ENGINES` names another folder). It is a bare repo: history only.
- Each project gets its own git worktree of the store at its version, in `~/.moonhug/engines/worktrees/`. The history is stored once, and every project has its own engine files, generated code and builds. Two projects on one version are two worktrees, so both can be open at once.
- `engine` in the project is a link to that worktree. Git ignores it, so a clone of a project has none: the first `make` command installs the version and makes the link, as does Run in mh-hub and `mh projects-config <project> --engine=pinned`. On a machine with no engine yet, `make setup` in the project then builds what the engine needs.
- For engine work the link points at an engine checkout instead: `mh projects-config <project> --engine=<checkout>`, or Use engine checkout in mh-hub. `--engine=pinned` goes back to the project's own install. The version file does not change either way.
- `mh projects-config <project> --version=<tag or commit>` changes the version and brings the project's install to it.
- A version must be in the repo `url` names before another machine can install it. On the machine that made it, mh also fetches from the checkout that runs it, so a commit not pushed yet works there.
- `mh engines` lists the installs with their versions and projects, and `mh engines --prune` removes those no project uses.
- A project folder can move or be renamed. The engine's path is fixed, so the `engine` link stays right, and the plugin links in `packages/` are relative to it. Two things name the project's folder from outside: the engine's `moonhug/packages` link and the install's record of its project. The next mh command run in the project sets both, and the project's entry in the list follows.

## External dependencies

The engine's dependencies are git submodules, and some build a library or a tool. Each is downloaded once and built once per machine, in the store's `external/` folder, and every engine folder uses that copy: the installs and an engine checkout alike.

```
~/.moonhug/engines/
  moonhug.git/                              ← the engine's history
  worktrees/                                ← one engine folder per project
  external/
    git/odin-imgui.git, tracy.git, ...      ← one repo per dependency
    odin-imgui-<commit>-<os>-<arch>/        ← the built imgui library
    tracy-<commit>-<os>-<arch>/             ← the built Tracy client
    coacd-<commit>-<os>-<arch>/             ← the built CoACD tool
```

- An engine's submodule is cloned from the store's repo of that dependency, a copy between two folders. The store's repo holds the one commit an engine names, not the dependency's history. It gets a commit from the checkout that runs mh when that has it, else from the dependency's own url.
- A built file is named by the dependency's commit and the platform, so two engine versions on one commit of a dependency share it, and a new commit gets its own.
- An engine that has a built file gives the store a copy when the store has none. An engine that has none gets a link to the store's. Every mh command that builds does both, so a library built in a checkout reaches every install, and the other way.
- `mh setup` builds the imgui library when no engine on the machine has it, with odin-imgui's `build.py`, and removes what the script downloaded to build from, about 750 MB. Windows needs no build.
- The Tracy client is built on the first profiling build (`PROF=zones`), into the store. The tracy submodule is fetched only then, so an engine that never builds the client holds no copy of it.
- `mh setup --coacd` builds CoACD in the store. Its build tree, about 1 GB of downloads, is removed once the tool is built.
- `mh engines` lists the cached dependencies with their sizes and whether an engine on this machine uses them. `mh engines --prune-external` removes the built ones none uses. `--prune` never touches them, since getting one back costs a download or a long build. The repos in `external/git` stay.
- The libraries Odin ships as source (stb, cgltf, box2d, box3d) are built in the Odin install by `mh setup`, once for every engine.

## The engine and the project

Every tool reads two paths, the engine root and the project root.

- The engine root is the checkout the program was compiled from: mh, the editor and the profile runner each know their own.
- mh finds the project by the first rule that names one: `MH_PROJECT`, then the project folder it runs in (a folder with `packages/` and `ProjectSettings/`), then the project folder the engine sits in, then the project the engine's `moonhug/packages` link points into, then the demo inside the engine. Inside the engine only a project whose `engine` link points at that engine counts, so a template folder is never one.
- mh enters the engine, points `moonhug/packages` at the project when it points elsewhere, and passes the project on as `MH_PROJECT` and `--project=<folder>`.
- The editor and a game run in the project folder (`--project=<folder>`). The editor sets `MH_PROJECT` at startup, so the game builds and the Reload Editor build it starts work on its project.
- One engine folder builds one project at a time, which is why each project has its own install. Two projects that use the same engine checkout take turns: the next mh command in the other project relinks the checkout and rebuilds.
- Engine work runs in the demo, `demo/` in the engine repo. Any other game can point its `engine` at the checkout too. The demo links every plugin and sample, so its tests cover them all.

## Commands

The project commands run from anywhere. The others run on the project of the current folder, as before.

| command | what it does |
|---------|--------------|
| `mh projects-new <folder> [--template=<name>] [--engine=<checkout>] [--version=<tag or commit>]` | Copies the template, renames its game plugin after the folder with a new guid, and writes `ProjectSettings/engine.json` with this engine's version: its release tag, else its commit. Installs that version for the project and links `engine` to it, or to the checkout with `--engine`. Makes the folder a git repo with one commit, and lists it. `--version` writes another version than this engine's. |
| `mh projects-add <folder>` | Lists an existing project folder. |
| `mh projects-remove <name or folder>` | Takes a project off the list. The folder is untouched. |
| `mh projects [--json]` | Lists the projects: name, state, folder, the version of the engine in use (its tag, or its commit when it has none), the version the project names, an engine checkout in use, and whether the engine has its imgui library. `--json` prints them as an array, the form mh-hub reads. |
| `mh engines [--prune] [--prune-external] [--remove=<install>] [--remove-external=<name>] [--json]` | Lists the store with sizes: the engines installed for projects (version, in use or not, folder, project), the engine checkouts projects use, and the cached external dependencies. `--prune` removes the unused engines, `--prune-external` the built dependencies no engine uses. `--remove` and `--remove-external` remove one, by the name the list shows, and refuse one in use. `--json` prints the report, the form mh-hub reads. |
| `mh projects-config <name or folder> [--command=<line>] [--terminal=on\|off] [--engine=<checkout>\|pinned] [--version=<tag or commit>]` | A project's settings. `--command` is the shell line mh-hub runs in the project folder (an empty one is `make run`), `--terminal` whether it runs in an external terminal. Both need a listed project. `--engine=<checkout>` points `engine` at an engine checkout, for engine work. `--engine=pinned` installs the version the project names and points `engine` at that. `--version` changes the named version first. With no option it says what the project runs, what it names and what it uses. |
| `mh projects-open [<name or folder>]` | Builds the project's editor with the project's own engine and starts it. No argument opens the project of the current folder. |

- The list is `projects.json` in the per-machine settings folder, beside `shortcuts.json` (`~/Library/Application Support/MoonHug/` on macOS).
- Through make: `make projects-new DIR=<folder> TEMPLATE=<name> ENGINE=<checkout> VERSION=<tag or commit>`, `make projects-add DIR=<folder>`, `make projects-remove NAME=<name>`, `make projects-config NAME=<name> COMMAND=<line> TERMINAL=on|off ENGINE=<checkout>|pinned VERSION=<tag or commit>`, `make projects`, `make projects-open NAME=<name>`, `make engines PRUNE=1 PRUNE_EXTERNAL=1`.
- A new project is a git repo whose first commit holds the template's files and the version file. Without git's `user.name` and `user.email` the files stay staged, and `mh projects-new` says so.
- A new project's engine gets its submodules and its imgui library from the store (External dependencies), so it builds without a download and without Python once one engine on the machine has them.
- A project that fails half way is removed, when `mh projects-new` made its folder.
- `projects.json` is changed by one mh at a time: a `projects.json.lock` file beside it is held for the length of a change.

## mh-hub

`tools/mh-hub` is a window over mh: the project list, each project's command, New from a template (`mh projects-new`), Add existing (`mh projects-add`), Remove from list (`mh projects-remove`), and the output of every command. It builds mh first.

- The window has two pages, picked at its left edge: Projects and Engines.
- The Engines page shows the machine's engine store: its folder and total size, the engines installed for projects (Hub Managed), the engine checkouts projects use (Manually Managed), and the external dependencies, each with its size. An engine row shows its folder, and its tooltip the project that uses it. An install or a built dependency nothing uses is marked unused and has a Remove button, which asks first. One in use has none to press, and the downloads never do. Sizes are read when the page opens, with its refresh button, and after a removal.
- The Projects list is a table with Name, Folder, Engine and Command columns, then three buttons: the terminal toggle, Run (Stop while it runs) and the cog menu with Show in Finder (Show in Explorer on Windows, Open folder on Linux), Change command, Use engine checkout, Use pinned engine and Remove from list. A click on a line expands it to the full folder, the engine (its version tag or commit, and its own install or the checkout's folder), the command, and the problem's explanation when there is one.
- The Engine column shows the version in use. A link icon after it marks an engine checkout. Use engine checkout asks for the checkout's folder, the hub's own engine first. Use pinned engine goes back to the project's own install of the version it names, and installs it when missing.
- A project's command is a shell line run in the project folder, `make run` until it is changed. The project's Makefile hands it to the engine's mh, so `make debug` or `make play` work too.
- Run shows the output in the project's own tab under the list. Several projects run at once, each in its tab, and a running project's line is tinted blue. Stop ends the command and every process it started. A command still running when the hub closes keeps running. Its output goes through a file, `builds/tools/hub-logs/<name>-<hash>.log` in the hub's engine, started again by each run, so it is there to read after the hub is closed. With the terminal toggle on, Run opens the system terminal in the project folder instead, and the hub does not watch it.
- Output text is selectable: drag over it, Cmd+C (Ctrl+C) copies, Cmd+A (Ctrl+A) selects the whole tab.
- A problem shows as an icon before the name, its explanation in a tooltip. An error stops Run: the folder is gone, or the project has no engine and names no version. A warning does not: the named version is not installed yet, and Run installs it first. Or the project's install is at another version than the one it names. Or the engine has no imgui library, so the editor build fails until it is built.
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
- `--screenshot=<png>` saves the window once mh is built and the list is loaded, then quits. `--dialog=new` or `--dialog=add` opens that dialog first, `--page=engines` opens the Engines page, `--dialog=remove` its Remove dialog on the first unused dependency, `--expand-all` expands every line, `--show-tip` shows the first problem's tooltip, and `--run=<name>` runs that project once the list is loaded.

## Templates

A template is a folder in `templates/` copied as the new project.

- `3d`, the default: the engine and essentials plugins linked, and a game plugin with `main`, a build profile (`assets/build/run.buildprofile`) and `Main.scene`, a cube under a directional light before a perspective camera. `Main.scene` is the Player boot scene.
- `2d`: the same with the sprites plugin, and `Main.scene` holds a sprite before an orthographic camera.

## The demo

The demo game is the project in `demo/` of the engine repo. It links every plugin and sample, and engine work runs in it.

- A demo change and the engine change it needs are one commit, so the demo never names an engine version that is missing or different.
- Its `engine` is a committed link, `engine -> ..`, to the checkout it sits in. It has no `ProjectSettings/engine.json` and never uses the engine store.
- `mh projects-config` refuses to change its engine.
- After a clone of the engine, `make setup` and `make run` from the engine root open the demo, since `moonhug/packages` points nowhere yet.

A template's game plugin is `packages/game`. `mh projects-new` renames the folder, its `package game`, `game_editor` and `game_tests` declarations, its `moonhug:packages/game` imports, the manifest's name and guid, and its build profiles' `builds/game` output.
