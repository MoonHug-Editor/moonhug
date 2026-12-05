---
title: "The rebinds file"
description: "With the engine plugin installed, the player's rebinds are read from a user file when the game starts and written when one changes"
weight: 10
tags: ["input", "concepts"]
---

The player's [rebinds](../../../concepts/Rebinding.md) survive a restart of the game with no code in the game. The code is `engine/rebinds_file.odin`, which compiles only with the engine plugin installed.

- The file is `input` in the user data folder, and its key `rebinds` holds the list. In the editor the user data folder is `UserSettings/user_data` in the project.
- The first update of a run reads the file, before the actions resolve.
- A later update writes the file when a rebind changed, at once, so a crash loses nothing.
- `rebinds_load()` and `rebinds_save()` do the same on request.
