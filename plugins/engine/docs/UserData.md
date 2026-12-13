---
title: "User Data"
description: "The folder a game keeps a player's files in, prefs, and files of named values written safely"
weight: 85
tags: ["engine", "serialization"]
path: engine/concepts
---

A game keeps what a player's runs leave behind, settings and progress, in a folder of its own for that player. The engine gives that folder, prefs for small settings, and files of named values that the [save plugin](/plugins/save/docs/_index.md) builds its slots on.

## The folder

`engine.user_data_dir()` is the folder, made when missing.

| Where the game runs | Folder |
|---|---|
| A shipped game on Windows | `%APPDATA%\<company>\<title>` |
| A shipped game on macOS | `~/Library/Application Support/<company>/<title>` |
| A shipped game on Linux | `~/.local/share/<company>/<title>` |
| The editor, and any run a build profile starts | `UserSettings/user_data` in the project |
| Tests | `builds/test-user-data` |

`company` and `title` are the Player project settings. An empty company is left out of the path, so set both: two games titled `App` with no company share one folder.

The folder can be any other one:

- A game started with `--user-data=<folder>` uses that folder. A build's run passes `--user-data=UserSettings/user_data`, so a development run never reads or writes a shipped game's files. The same argument gives a tester a clean start, or several profiles side by side.
- `engine.user_data_dir_set(dir)` sets it from code, as the test setup does.

A platform that gives no folder is an error in the log, said once. Every write then returns false and every read gives the default. No other folder is used in its place.

## Prefs

Prefs are the settings a player keeps from run to run: a volume, a language, key bindings. They live in `prefs.json` in the folder.

```odin
engine.prefs_set("volume", f32(0.7))

volume := engine.prefs_get("volume", f32(1))            // 1 when the key is missing
name, found := engine.prefs_get("name", "")             // found says which it was

engine.prefs_has("volume")
engine.prefs_delete("volume")
engine.prefs_save()
```

A value is anything the serializer writes: a number, a bool, a string, an enum, an array, a struct.

## User files

Prefs are one user file. Any other is named by its path in the folder, without `.json`: `engine.user_file_set("saves/slot1", "coins", 10)` writes `saves/slot1.json`. Each prefs proc has a user file proc that takes the file name first: `user_file_set`, `user_file_get`, `user_file_has`, `user_file_delete_key`, `user_file_save`. `user_file_exists`, `user_file_delete` and `user_files_list(dir)` work on whole files. The list holds every file `user_file_exists` is true for: one set and not written yet, and one with only its backup left, are in it.

- **In memory.** A file is read on its first use and kept. A change marks it, and `user_file_save` (or `prefs_save`) writes it. Every changed file is written when the engine shuts down. A phone can end an app without a shutdown, so a game saves at its own moments too.
- **Written safely.** The new text goes to `<name>.json.tmp` and is flushed to the disk. The previous file becomes `<name>.json.bak`, then the new file takes its name. A file that does not parse is read from its `.bak` with a warning, so a write cut off part way, a power cut included, loses at most the last save.
- **A read gives a new value.** It never writes into a value the caller holds. The default comes back when the key is missing, and when what the file holds is not of the asked type, which the log says.
- **Read over defaults.** A struct with a `typ_guid` is read over its type's reset defaults: a field the file does not have keeps its default, and a field the type no longer has is skipped. So a game update that adds or removes a field still reads its players' files.
- **Owned by the caller.** Strings and arrays in a found value are on `context.allocator`, the caller's to free. A default that comes back is still the caller's own, so `found` says whether a string is to be freed.
- **One value a line** in the file, keys in order.
- **Main thread only.**
- A file name from code is a path inside the folder with no extension: an absolute path, `..` or `.json` stops the program with a message. A name a player typed is data in a file, not a file name.
