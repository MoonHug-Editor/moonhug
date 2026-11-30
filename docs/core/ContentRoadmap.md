---
title: "Content Roadmap"
description: "The plan for asset unloading, content loaded on demand, content packs and data-only updates: every step, its order, what it needs and its status"
weight: 900
tags: ["assets", "engine", "roadmap"]
path: editor
---

The plan for how a game's content loads, unloads, splits into packs and updates after install, in build order. Each step leaves the engine working and ships on its own unless the Needs column names another.

Status is one of: Done, In progress, Next, Open, Parked.

Sizes: S is a day or less, M a few days, L about a week.

## Principles

- The editor and the game address assets by guid and sub-asset id. Only downloading uses content hashes.
- Unloading runs in game builds. The editor keeps everything loaded: it is one holder that never releases.
- An asset is held by holders: a loaded scene, a scene still loading, a pack, or code that holds it. Each holder keeps the set of assets it holds, so every loaded asset can say who keeps it.
- A scene holds what it references and everything those reference. Asset fields are plain struct fields with no setter, so a field changed while the game runs moves no count. Before an asset is freed, the live components are checked for a reference to it, and one still in use is kept and held by the scene that uses it.
- An asset file unloads as a whole: a model with all its parts, clips, skeleton, materials and images.
- Data updates are for the same app build, or one that keeps the serialized format. A manifest names the format it was built for, and an app never reads another format's content.
- Packs and the tools around them add no settings: with no pack defined everything ships in the base, and the content views are read only.

## Milestone 1: a game that moves between levels keeps flat memory

Builds only. Steps 1 to 3 free nothing: they report what unloading would do, so its numbers are trusted before anything is freed.

| # | Step | What it is | Needs | Size | Status |
|---|---|---|---|---|---|
| 1 | References in the catalog | Each catalog entry lists the guids and sub-asset ids its asset references, each marked as loading with it or on demand (a reference to a scene is on demand). Kept from the guid harvest the export already does, and written for the dev catalog Build & Run reads, cached per artifact key | | S | Open |
| 2 | Holder sets | A scene load holds its references and theirs, read from the catalog. A scene unload releases its set. A scene loading in the background holds from its start, so assets shared with the scene it replaces never drop. The build logs what a scene change would free, as a count and a size | 1 | M | Open |
| 3 | Live-reference check | Before an asset would be freed, the live components' asset references are walked through their type info. One still in use is kept and held by its user's scene. Still nothing is freed, kept assets are logged | 2 | M | Open |
| 4 | Free the large caches | Textures, meshes and audio clips are freed at the end of the frame. Each cache's users are checked first (a playing audio track stops, a background load still running finishes first) | 3 | M | Open |
| 5 | Free the remaining caches | Materials, shaders, animation clips, skeletons, fonts, scene file bytes and unpacked prefabs. Built-in shaders, the render pipeline, plugin defaults, assets under `resources` folders and data assets read once at startup are never freed | 4 | M | Open |
| 6 | Loads while the game runs | A prefab spawned into a scene is held by that scene. Code holds and releases an asset with `asset_hold` and `asset_release`, and a load from code with no hold is held by the active scene. Docs | 5 | S | Open |
| 7 | Proof | A scenario runs a two-level build and checks that memory returns to the same level after every switch | 6 | S | Open |

## Milestone 2: content loaded on demand

| # | Step | What it is | Needs | Size | Status |
|---|---|---|---|---|---|
| 8 | On-demand reference | A field type, `Lazy(T)`, that names an asset the export ships but a scene does not load. The inspector draws it like any reference | 1 | M | Open |
| 9 | Loading it from code | A blocking load and a background load, each holding the asset until released | 8, 6 | S | Open |

## Milestone 3: the build split into a base and packs, on local disk

| # | Step | What it is | Needs | Size | Status |
|---|---|---|---|---|---|
| 10 | Content hashes | The export hashes each shipped file's bytes and writes a manifest: guid and sub-asset id to hash and size. Files are stored by hash, the game reads through the manifest | | M | Open |
| 11 | Format identity | A hash of every serialized type's guid, field names and field types, computed at build time, in the manifest. A game refuses content of another format with a message that names both | 10 | S | Open |
| 12 | Packs | A pack asset lists root assets. The export puts what only a pack needs into that pack and prints each pack's size | 10 | M | Open |
| 13 | Mounting | The game lists packs, mounts one, and reports a clear error when it loads from a pack that is not mounted | 12 | S | Open |
| 14 | Content window | Read only: the packs, their root assets and sizes | 12 | S | Open |

## Milestone 4: data-only updates over the network

| # | Step | What it is | Needs | Size | Status |
|---|---|---|---|---|---|
| 15 | User data folder | A writable folder per user and platform, shared with save and load | | S | Open |
| 16 | HTTPS client, macOS | The platform's own client or a bundled one, decided here | | M | Open |
| 17 | Updates | Find the newest manifest of the game's format, report the download size, download the missing hashes with progress, cancel and resume, check each file against its hash, switch to the new manifest at once, delete files no manifest names any more | 13, 15, 16 | L | Open |
| 18 | Simulated download | A dev run serves packs from a local server with added latency | 17 | S | Open |
| 19 | HTTPS on the other platforms | Windows, Linux, Android, iOS, web | 16 | M each | Open |

## Not planned

- Unloading in the editor.
- A reverse "used by" view, encrypted packs, signed manifests, archives that group files for download, and binary deltas inside a changed file.
- Delivery through the app stores' own asset systems.
- Unloading part of an asset file.
