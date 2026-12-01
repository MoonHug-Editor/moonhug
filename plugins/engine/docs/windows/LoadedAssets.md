---
title: "Loaded Assets"
description: "Every loaded asset file with its type, size, count and cache entries, updated while the game plays, so a level switch or a destroyed prefab shows what leaves memory"
weight: 40
tags: ["engine", "editor", "windows", "assets"]
path: engine/windows
---

Every asset file the caches hold, one row each, from the asset manager's table ([Loading Assets](../LoadingAssets.md)). Window, General, Loaded Assets opens it.

## Rows

- **Name**: the file. A click pings it in the Project window, a double click selects it.
- **Type**: the file's extension.
- **Size**: what it costs in memory, an estimate: GPU memory for textures, meshes and font atlases, the samples of a decoded audio clip, the bytes of a scene file kept in memory. A dash for a cache that does not know.
- **Count**: the users that keep it loaded. Its tooltip lists the files that name the asset, and the rest are holds: a level's load, a spawned instance, code.
- **Entries**: the cache entries of the file. A model with two mesh parts, a skeleton and three clips has six.

The line above the table says how many files are loaded and their total size, and "counting and freeing" while a game runs. The search matches the name and the type. The headers sort, by size first.

## While a game plays

The table updates every frame. An asset whose count reaches 0 stays in the list with a count of 0 for the Assets setting's `unload_delay`, then leaves it when the game frees it. Outside Play mode the editor frees nothing, so the counts drop and the rows stay.

The loading sample (`plugins/engine/samples/loading_sample`, `demo_loading.scene` in Play) shows it: two levels and an enemy prefab, each with a material and a texture of its own. A level starts with one enemy, E spawns another and K destroys the spawned ones. Space switches levels.

## For tools

The `loaded_assets` MCP tool returns the same table as text: each file's path, type, bytes, count and entries, the totals, and whether loads are counted now.
