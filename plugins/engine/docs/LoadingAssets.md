---
title: "Loading Assets"
description: "How a game keeps assets loaded from code: what scenes count by themselves, asset_load and asset_release, and the assets code assigns by hand"
weight: 30
tags: ["engine", "assets"]
path: engine/concepts/scenes
---

Every loaded asset file has a count: the number of users that keep it loaded. Most of the counting happens by itself, and game code counts only what no file names.

## What counts by itself

- A level keeps one count of its scene file from the start of its load until the scene is destroyed. The file counts every asset it names, and each of those counts what its own file names: a prefab its meshes and materials, a material its textures.
- A prefab placed in a level is named by the level's file, so it stays loaded with the level.
- A prefab spawned with `scene_instantiate_guid` keeps one count of its prefab per instance. Destroying the instance's root gives it back. The last instance destroyed brings the prefab to 0, and what only the prefab names follows.
- A prefab a component field names (a spawner's enemy, a list of levels) is not loaded with the scene. It loads when it is spawned.

The details are in [Scenes](Scenes.md), "Loaded assets".

## Keeping an asset loaded from code

Code that wants an asset kept loaded, beyond what the loaded scenes name, loads it and releases it:

```odin
// A boss arena loads the boss before the fight starts, so the spawn does not stall.
engine.asset_load(arena.boss_prefab)
...
// The fight is over: the boss can go once its instances are gone.
engine.asset_release(arena.boss_prefab)
```

- `asset_load(ref)` loads the asset now and gives the caller one count. `asset_release(ref)` gives it back.
- Each load needs its own release: an asset loaded twice stays until it is released twice.
- A release with no count to give back panics. It is a bug in the caller, never something to skip.
- `asset_hold(ref)` takes a count without loading. The asset then loads on first use.
- Typical uses: a prefab kept between respawns, music that plays across levels, a level's assets loaded ahead behind a menu.

## Assets code assigns by hand

Only what files name is counted. A component field saved in a scene is named by the scene's file, so an asset a script reads from its own fields needs nothing extra. An asset that reaches a component some other way is named by no loaded file:

- a guid written in code
- an entry of a table the game reads itself with `asset_load_as`, such as an item list in a data asset
- an object kept alive after its scene is unloaded, which still uses the old scene's assets

```odin
// The shop sells skins: the item list is read from a data asset, and the
// chosen skin's material goes onto the player.
// The shop keeps the skin it put on, and gives the previous one back.
item := items.entries[choice]
engine.asset_load(item.material)
if shop.worn != {} do engine.asset_release(shop.worn)
shop.worn = item.material
renderer.materials[0] = item.material
```

The code that assigns such an asset loads it, and releases it when the component stops using it or is destroyed. Without that, the asset's count can reach 0 while the component still draws or plays it.

## When an asset is freed

At the end of each frame a game frees the files whose count reached 0 and stayed there, through the unload procs of their type:

- Textures, models with their meshes, skeletons, clips and hull sets, audio clips and mixers, materials, shaders, fonts, physics materials, and prefab files with the materials and noise maps they hold.
- A load of the file still running ends first.
- An asset counted again within the same frame stays: a prefab destroyed and spawned again in one frame reloads nothing.
- The log says what went and what stayed: `[Assets] freed 3 assets (glb 1, png 2)` and `[Assets] 2 assets have a count of 0 and stay loaded (asset 1, renderpipeline 1)`.

What stays loaded:

- Assets under a folder named `resources`, which code loads by path.
- The defaults plugins use by guid from code: the primitive meshes, the default material and pipeline, the default font, the UI white texture. Each plugin keeps one count of its own.
- Types with no unload proc: the render pipeline and the data assets read at startup.
- Everything in the editor outside Play mode.

Play mode counts and frees the way a game does. When Play starts, the editor keeps one count of every asset loaded at that moment, until Stop: the run frees none of them, so Stop reloads nothing, and the run frees what it loaded and dropped. The editor keeps its mixers in Play mode too, so saving a mixer while the game runs does not cut its sound.

## Watching it

The [Loaded Assets](windows/LoadedAssets.md) window lists every loaded file with its size and count, updated while the game plays. The loading sample (`plugins/engine/samples/loading_sample`) has two levels and an enemy prefab, each with a material and a texture of its own: in Play, Space switches levels, E spawns an enemy and K destroys the spawned ones, and the window shows each level's assets and the enemy's leave memory.
