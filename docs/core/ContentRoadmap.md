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
- Every loaded asset has a count, and an asset is freed when its count reaches 0. Nothing searches the game for unused assets.
- An instance of a scene file adds one to that file's count: a loaded level, a prefab placed in a level, a prefab spawned by code. Destroying the instance takes one away.
- A loaded asset adds one to each asset its file names: a prefab to its mesh and materials, a material to its textures. When it is freed it gives those back, which can free them in turn.
- Holds are optional and counted the same way. Code holds an asset it wants kept, such as a prefab between respawns, and a mounted pack holds its content.
- Only what files name is counted. An asset that code assigns to a component by hand is held by that code.
- An asset is freed at the end of the frame its count reaches 0, so an instance destroyed and made again in one frame reloads nothing.
- The files name their references, and each type's load proc follows them. No stored list of references exists beside the files.
- Unloading runs in game builds and in Play mode. Outside Play mode the editor keeps everything loaded.
- An asset file unloads as a whole: a model with all its parts, clips, skeleton, materials and images.
- An asset type declares how it loads and how it unloads, side by side. Only the type's own package knows who uses its cache.
- The catalog of an export is its manifest. There is no second file that lists the content.
- Data updates are for the same app build, or one that keeps the serialized format. A catalog names the format it was built for, and an app never reads another format's content.
- Packs and the tools around them add no settings: with no pack defined everything ships in the base, and the content views are read only. The one exception is the address a game asks for updates.

## Milestone 1: a game frees what it stops using

Steps 1 to 5 free nothing: step 3 reports each asset whose count reaches 0, so the counts are trusted before anything is freed.

| # | Step | What it is | Needs | Size | Status |
|---|---|---|---|---|---|
| 1 | Holds and references | A hold is a counted set of asset files. A scene still loading holds what its load asks for until its objects exist, so nothing it needs is freed under it. When a type's load proc asks for another asset (a material for its textures), that reference is recorded | | S | Done |
| 2 | Loaded-asset table | Every cache reports an asset when it enters and when it leaves, with its type and, where known, its bytes. One table lists what is loaded | | S | Open |
| 3 | Counts | Every scene instance counts on its scene file: a loaded level, a placed prefab, a spawned prefab. A scene file with instances counts on the assets its file names, and each of those on the assets it references. Destroying the last instance of a prefab brings its count to 0, and the counts of what only it used follow. Nothing is freed: the build logs each asset whose count reaches 0, by type | 1, 2 | M | Open |
| 4 | Load procs for every type | The asset types that load on first use (physics materials, hull sets, audio mixers) get a load proc, so a scene load loads them and their references are recorded | 1 | S | Open |
| 5 | Holds from code | Code holds and releases an asset with `asset_hold` and `asset_release`: a prefab kept between respawns, music kept across levels. An asset held twice needs two releases. Docs, with the rule for an asset that code assigns by hand | 3 | S | Open |
| 6 | Load and unload attributes | `@(asset_preload)` takes the name `@(asset_load)`, and `@(asset_unload={ext=...})` declares the proc that drops one asset from its type's cache. The proc handles the cache's users first: a playing audio track stops, an animation binding lets go of its clip. An asset changed in the editor is dropped through the same proc | | M | Open |
| 7 | Free the large caches | Textures, meshes and audio clips whose count is 0 are freed at the end of the frame. A background load still running finishes first | 3, 4, 5, 6 | M | Open |
| 8 | Free the remaining caches | Materials, shaders, animation clips, skeletons, fonts, physics materials and hull sets, audio mixers, scene file bytes and unpacked prefabs. Built-in shaders, the render pipeline, plugin defaults, assets under `resources` folders and data assets read once at startup are never freed | 7 | M | Open |
| 9 | Play mode | Play mode in the editor counts and frees the way a build does. Everything loaded when Play starts is held by the editor, so stopping reloads nothing | 8 | M | Open |
| 10 | Loaded Assets window | Every loaded asset with its type, its size, its count and who counts on it, updated while the game plays. An asset that is freed leaves the list | 9 | S | Open |
| 11 | Proof | A scenario runs a two-level build. It checks that the assets of an enemy prefab leave when its last instance is destroyed, and that the number of loaded assets of every type, and the bytes of the large caches, return to the same value after every level switch | 8 | S | Open |

## Milestone 2: content loaded on demand

| # | Step | What it is | Needs | Size | Status |
|---|---|---|---|---|---|
| 12 | On-demand reference | A field type, `Lazy(T)`, that names an asset the export ships but a scene does not load. The inspector draws it like any reference | | M | Open |
| 13 | Loading it from code | A blocking load and a background load, each holding the asset until released | 12, 5 | S | Open |
| 14 | Proof | A scenario runs a build whose scene names an asset on demand: the asset is not loaded at start, loads from code, and is freed after its release | 13, 8 | S | Open |

## Milestone 3: the build split into a base and packs, on local disk

| # | Step | What it is | Needs | Size | Status |
|---|---|---|---|---|---|
| 15 | Content hashes | The export hashes each shipped file's bytes and stores the files by hash. Each catalog entry gains the hash and size of its files, and the game reads through the catalog | | M | Open |
| 16 | Format identity | A hash of every serialized type's guid, field names and field types, every importer's version and the target platform, computed at build time, in the catalog. A game refuses content of another format with a message that names both | 15 | S | Open |
| 17 | Packs | A pack asset lists root assets. The export walks the references from each pack's roots, puts what only a pack needs into that pack and prints each pack's size. A file two packs need and the base does not is listed in both and stored once | 15 | M | Open |
| 18 | Mounting | The game lists packs, mounts one, and reports a clear error when it loads from a pack that is not mounted | 17 | S | Open |
| 19 | Content window | Read only: the packs, their root assets and sizes | 17 | S | Open |
| 20 | Proof | A scenario exports a build with one pack: the game starts on the base alone, a load from the pack fails with the error, and works after the mount | 18 | S | Open |

## Milestone 4: data-only updates over the network

| # | Step | What it is | Needs | Size | Status |
|---|---|---|---|---|---|
| 21 | User data folder | A writable folder per user and platform, shared with save and load: `user_data_dir` | | S | Done |
| 22 | HTTPS client, macOS | The platform's own client or a bundled one, decided here | | M | Open |
| 23 | Finding an update | The game asks its update address for the newest catalog of its format and reports the download size | 18, 22 | M | Open |
| 24 | Download and switch | The missing hashes download into the user data folder with progress, and each file is checked against its hash. The switch to the new catalog is one step that cannot stop half way, at a moment the game picks, so loaded content never mixes two versions | 23, 21 | M | Open |
| 25 | Cancel, resume and cleanup | A download stops and continues where it stopped. Files no catalog names any more are deleted | 24 | M | Open |
| 26 | Simulated download | A dev run serves packs from a local server with added latency | 24 | S | Open |
| 27 | Proof | A scenario serves a second version of the content from a local server: the game finds it, downloads only the changed files and loads the new content | 26 | S | Open |
| 28 | HTTPS on the other platforms | Windows, Linux, Android, iOS, web | 22 | M each | Open |

## Not planned

- Unloading in the editor outside Play mode.
- A stored list of each asset's references in the catalog. The export's walk gives a pack its contents.
- A reverse "used by" view, encrypted packs, signed manifests, archives that group files for download, and binary deltas inside a changed file.
- Delivery through the app stores' own asset systems.
- Unloading part of an asset file.
