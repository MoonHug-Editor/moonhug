---
title: "save"
description: "Game saves: named slots of values a player keeps, in the user data folder"
tags: ["save", "serialization", "plugin"]
---

The save plugin keeps a game's saves: named slots, each holding values by key. A slot is a file of its own in the `saves` folder of the [user data folder](../../engine/docs/UserData.md), written safely with a backup and read over its types' defaults, like prefs.

```odin
import save "moonhug:packages/save"

save.set("slot1", "progress", progress)    // any value the serializer writes
save.set("slot1", "played_seconds", seconds)
save.write("slot1")

p, found := save.get("slot1", "progress", Progress{})   // the default, and found false, when the slot has no such key
seconds := save.get("slot1", "played_seconds", 0.0)
```

| Proc | What it does |
|---|---|
| `set(slot, key, value)` | Stores a value in the slot. The slot is written by `write`, or when the engine shuts down |
| `get(slot, key, default) -> (value, found)` | The value, or the default with found false when the key is missing or holds another type |
| `has(slot, key)` | Whether the slot holds the key |
| `delete_key(slot, key)` | Takes a key out of the slot |
| `write(slot) -> bool` | Writes the slot now. False when the write failed, with the previous slot kept on disk |
| `exists(slot)` | Whether the slot holds anything, written or not |
| `delete_slot(slot)` | Deletes the slot and its backup |
| `list() -> []Info` | Every slot that exists, by file name, with when each was written and its size. One not written yet has neither |

A slot is named by code, `slot1` or `autosave`: letters, digits, `_` and `-`, the slot's file name on every platform. Any other name stops the program with a message. A name a player gives a save is a value in the slot: `save.set("slot1", "name", typed_name)`, and a load menu reads it back from each slot `list` gives.

## In the editor

The editor's runs keep their saves in `UserSettings/user_data/saves` in the project, apart from any shipped game's. Edit, Delete Game Saves deletes them after asking.

## Sample

`save_sample` (`plugins/save/samples/save_sample`) is a capsule on a five by five grid. Arrows or WASD move it a cell at a time, and a cell turns orange or back to grey each time the capsule steps onto it. F5 saves, F9 loads, F8 deletes the save, and R puts the capsule and the cells back as the scene starts, keeping the save. The keys are listed at the top of the screen, a line under them says what the last key did, and the lamp beside the grid flashes green, blue or red. The save is kept from run to run.

Each actor saves and loads its own state, and no manager lists them. The capsule stores its cell, each cell whether it is lit, and the lamp's `SaveDemoSlot` writes the slot in the late update, after every actor has set its value, and writes the status line through its `status` reference. A cell changes only when the capsule steps onto it, so a load that moves the capsule changes no cell. Run it with `make play PKG=save_sample:run`.
