---
title: "Graphs and baking"
description: "Choosing between Grid, Recast, and Point graphs, .navgraph assets, and the Navigation editor window"
tags: ["navigation", "recast", "grid", "pointgraph"]
---

`NavSurface` supports three graph representations behind one unified pathfinding and query API.

## Choosing a graph type

| Graph | Best for | Strengths | Dynamic obstacles |
|---|---|---|---|
| **Grid** (`Square` / `Hex`) | 2D top-down, tile/tactics games, RTS/tower defense | Instant bake, exact cell tags, 2D `XY_2D` and 3D `XZ_3D` | Ref-counted cell blockers (zero rebake) |
| **Recast** (3D Tiled NavMesh) | 3D levels, ramps, bridges, multi-story buildings | True multi-level 3D surfaces, smooth funnel paths, compact memory | Fast 2D polygon navmesh cutting (no tile re-voxelization) |
| **Point** (`NavPoint` graph) | Waypoint networks, patrol lanes, space/3D flight nodes | Minimal memory, designer-placed routes, LOS wall culling | Ref-counted node blockers (zero rebake) |

## Baking and `.navgraph` assets

- Clicking **Bake** on `NavSurface` (or in **Window -> Navigation**) collects all triangles from `@(nav_geometry_collector)` providers inside the surface's bounding volume, applies `NavModifierVolume` and `NavLink` components, and applies active carving `NavObstacle` footprints.
- Assigning a `Nav_Graph_Asset` (`.navgraph`) to `NavSurface.graph_asset` writes the baked graph to disk on Bake and loads it automatically on awake so runtime scenes do not need to re-bake.

## Navigation editor window

Open **Window -> Navigation** to access:

- **Surfaces & Bake**: lists every `NavSurface` in the active scene with node/polygon counts, per-surface **Bake** / **Clear** buttons, and **Bake All** / **Clear All** with bake timing.
- **Areas / Tags**: configure names and Scene overlay colors for all 32 navigation tags (`0..31`), persisted in project settings.
- **Pipeline**: inspect all registered `@(nav_geometry_collector)` and `@(nav_path_modifier)` extensions.
