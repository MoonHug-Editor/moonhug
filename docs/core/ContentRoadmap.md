---
title: "Content Roadmap"
description: "The plan for asset unloading, content loaded on demand, content packs and data-only updates: every step, its order, what it needs and its status"
weight: 900
tags: ["assets", "engine", "roadmap"]
path: editor
---

The plan for how a game's content loads, unloads, splits into packs and updates after install, in build order. Each step leaves the engine working and ships on its own unless the Needs column names another. Each milestone ends with a scenario that proves it.

Status is one of: Done, In progress, Next, Open, Parked.

Sizes: S is a day or less, M a few days, L about a week.

## Principles

- The editor and the game address assets by guid and sub-asset id. Only downloading uses content hashes.
- The asset manager owns the runtime state of every asset. It lives in `moonhug/libs/assets`, beside the asset database, so a plugin that does not use the engine can load and release assets too.
- The manager keeps the table of loaded assets with the type, size and count of each, the references between them, each type's load and unload procs, and the unloads that wait for the end of the frame. Each type's cache keeps its own data.
- Loading an asset adds one to its count, and whoever loaded it gives that one back. An asset is freed when its count reaches 0. Nothing searches the game for unused assets.
- A loaded asset loads the assets its file names, so it adds one to each: a prefab to its mesh and materials, a material to its textures. When it is freed it gives those back, which can free them in turn.
- A level keeps one count of its scene file, and its file counts what it names, the prefabs placed in it included. A prefab spawned by code keeps one count per instance. Destroying the level or the instance gives the count back.
- Code that wants an asset kept loads it and releases it later: a prefab between respawns, music across levels. A mounted pack loads its content the same way.
- Only what files name is counted. An asset that code assigns to a component by hand is loaded by that code.
- An asset whose count reaches 0 waits the Assets project setting's `unload_delay` (5 seconds by default) before it is freed, so an instance destroyed and made again within it reloads nothing.
- The files name their references, and each type's load proc follows them. No stored list of references exists beside the files.
- Unloading runs in game builds and in Play mode. Outside Play mode the editor keeps everything loaded.
- An asset file unloads as a whole: a model with all its parts, clips, skeleton, materials and images.
- An asset type declares how it loads and how it unloads, side by side. Only the type's own package knows who uses its cache.
- The catalog of an export is its manifest. There is no second file that lists the content.
- Data updates are for the same app build, or one that keeps the serialized format. A catalog names the format it was built for, and an app never reads another format's content.
- Packs and the tools around them add no settings: with no pack defined everything ships in the base, and the content views are read only. The one exception is the address a game asks for updates.

## Milestone 1: a game frees what it stops using

Steps 1 to 6 free nothing: step 4 reports each asset whose count reaches 0, so the counts are trusted before anything is freed.

| # | Step | What it is | Needs | Size | Status |
|---|---|---|---|---|---|
| 1 | Holds and references | A scene's load counts its scene file from its start, so nothing it needs reaches 0 while the scene it replaces unloads. When a type's load proc asks for another asset (a material for its textures), that reference is recorded | | S | Done |
| 2 | Asset manager | The manager in `moonhug/libs/assets` with its table of loaded assets. Every cache reports an asset when it enters and when it leaves, with its type and, where known, its bytes. The recorded references of step 1 are kept in the table | | S | Done |
| 3 | Load and unload attributes | `@(asset_load={ext=...})` declares the proc that loads one asset into its type's cache, and `@(asset_unload={ext=...})` the proc that drops one. The manager owns both lists. An unload proc handles the cache's users first: a playing audio track stops. An asset changed in the editor is dropped through the same proc | 2 | M | Done |
| 4 | Counts | `asset_load(ref)` adds one to an asset's count, `asset_release(ref)` takes one away, `asset_hold(ref)` counts without loading. A file counts the files it names, once each, and gives them back at 0. A level keeps one count of its scene file until the scene is destroyed, and a spawned prefab one per instance until its root is destroyed. Nothing is freed: at the end of each frame a game logs the files whose count reached 0, by type | 2, 3 | M | Done |
| 5 | Loads from code | Game code calls `asset_load` and `asset_release` for an asset it wants kept. An asset loaded twice needs two releases. Docs, with the rule for an asset that code assigns by hand | 4 | S | Done |
| 6 | Load procs for every type | The asset types that load on first use (physics materials, hull sets, audio mixers) get a load proc, so the manager loads and counts them with the asset that names them | 3 | S | Done |
| 7 | Free the large caches | Textures, meshes and audio clips whose count is 0 are freed at the end of the frame, through their unload procs. A background load still running finishes first. An audio clip's unload stops only the one-shots of that clip, as it does for sources | 4, 5, 6 | M | Done |
| 8 | Free the remaining caches | Materials, shaders, animation clips, skeletons, fonts, physics materials and hull sets, audio mixers, scene file bytes and unpacked prefabs. Each gets an unload proc where it has none, and an animation binding lets go of a clip before it goes. Built-in shaders, the render pipeline, plugin defaults, assets under `resources` folders and data assets read once at startup are never freed | 7 | M | Done |
| 9 | Play mode | Play mode in the editor counts and frees the way a build does. Everything loaded when Play starts has a count the editor holds, so stopping reloads nothing | 8 | M | Done |
| 10 | Loaded Assets window | The manager's table in a window: every loaded asset with its type, its size, its count and who counts on it, updated while the game plays. An asset that is freed leaves the list | 9 | S | Done |
| 11 | Proof | A scenario plays the loading sample's two levels in Play mode, which frees the way a build does. It checks that the assets of an enemy prefab leave when its last instance is destroyed, that each level's own assets leave with it, and that the number of loaded files and their bytes come back to the same value every time a level comes back | 8 | S | Done |

## Milestone 2: content loaded on demand

| # | Step | What it is | Needs | Size | Status |
|---|---|---|---|---|---|
| 12 | On-demand reference | A field type, `Lazy`, that names an asset the export ships but a scene does not load. It takes the `ext` tag, and the inspector draws it like any asset field | | M | Done |
| 13 | Loading it from code | `asset_load(lazy.ref)` loads in the background and `asset_load_now` before it returns, each counted until `asset_release` | 12, 5 | S | Done |
| 14 | Proof | The loading sample's wardrobe names three skins with `Lazy` fields: a scenario checks that none loads with the level, that 1 to 3 load only the skin worn, and that the one taken off is freed. Its autoplay run loads them from an exported build | 13, 8 | S | Done |

## Milestone 3: the build split into a base and packs, on local disk

| # | Step | What it is | Needs | Size | Status |
|---|---|---|---|---|---|
| 15 | Content hashes | The export hashes each shipped file's bytes and stores the files by hash. Each catalog entry gains the hash and size of its files, and the game reads through the catalog | | M | Parked |
| 16 | Format identity | A hash of every serialized type's guid, field names and field types, every importer's version and the target platform, computed at build time, in the catalog. A game refuses content of another format with a message that names both | 15 | S | Parked |
| 17 | Packs | A pack asset lists root assets. The export walks the references from each pack's roots, puts what only a pack needs into that pack and prints each pack's size. A file two packs need and the base does not is listed in both and stored once | 15 | M | Parked |
| 18 | Mounting | The game lists packs, mounts one, and reports a clear error when it loads from a pack that is not mounted | 17 | S | Parked |
| 19 | Content window | Read only: the packs, their root assets and sizes | 17 | S | Parked |
| 20 | Proof | A scenario exports a build with one pack: the game starts on the base alone, a load from the pack fails with the error, and works after the mount | 18 | S | Parked |

## Milestone 4: data-only updates over the network

| # | Step | What it is | Needs | Size | Status |
|---|---|---|---|---|---|
| 21 | User data folder | A writable folder per user and platform, shared with save and load: `user_data_dir` | | S | Done |
| 22 | HTTPS client, macOS | The platform's own client or a bundled one, decided here | | M | Parked |
| 23 | Finding an update | The game asks its update address for the newest catalog of its format and reports the download size | 18, 22 | M | Parked |
| 24 | Download and switch | The missing hashes download into the user data folder with progress, and each file is checked against its hash. The switch to the new catalog is one step that cannot stop half way, at a moment the game picks, so loaded content never mixes two versions | 23, 21 | M | Parked |
| 25 | Cancel, resume and cleanup | A download stops and continues where it stopped. Files no catalog names any more are deleted | 24 | M | Parked |
| 26 | Simulated download | A dev run serves packs from a local server with added latency | 24 | S | Parked |
| 27 | Proof | A scenario serves a second version of the content from a local server: the game finds it, downloads only the changed files and loads the new content | 26 | S | Parked |
| 28 | HTTPS on the other platforms | Windows, Linux, Android, iOS, web | 22 | M each | Parked |

## Not planned

- Unloading in the editor outside Play mode.
- A stored list of each asset's references in the catalog. The export's walk gives a pack its contents.
- A reverse "used by" view, encrypted packs, signed manifests, archives that group files for download, and binary deltas inside a changed file.
- Delivery through the app stores' own asset systems.
- Unloading part of an asset file.
