---
title: "navigation"
description: "Pure-Odin 2D/3D pathfinding with Grid, tiled 3D Recast NavMesh, and Point graphs, dynamic obstacles, off-mesh links, and ORCA local avoidance"
tags: ["navigation", "pathfinding", "navmesh", "plugin"]
---

The `navigation` plugin provides pure-Odin 2D and 3D navigation built on three graph types (`Grid`, tiled 3D `Recast` NavMesh, and sparse `Point` graphs), real-time dynamic obstacle carving and 2D polygon navmesh cutting, off-mesh links, ORCA local avoidance, and stateless graph queries.

## What it adds

**Components**

- [NavSurface](components/NavSurface.md): defines a navigation volume, bakes a `Grid`, `Recast`, or `Point` graph, saves/loads `.navgraph` assets, and renders Scene overlays and edit-mode path testing.
- [NavAgent](components/NavAgent.md): path-following agent with a swappable `NavMover` union (`NavMover_Steer`, `NavMover_Exact`, `NavMover_Manual`), optional ORCA local avoidance, and 32-tag filters/penalties.
- [NavObstacle, NavLink, NavModifierVolume, and NavPoint](components/NavObstacleAndLinks.md): dynamic obstacles (real-time cutting/blocking or ORCA-only avoidance), off-mesh links (`Jump`, `Drop`, `Ladder`, `Teleport`), area/tag modifier volumes, and sparse waypoint nodes.

**Concepts**

- [Graphs and baking](concepts/GraphsAndBaking.md): choosing between `Grid`, `Recast`, and `Point`, `.navgraph` persistence, and the `Window -> Navigation` tool window.
- [Queries and modifiers](concepts/QueriesAndModifiers.md): 32-tag area filtering, stateless graph queries, tower-defense blocker checks, and custom path modifiers.

## Quick start

1. Add `Navigation/NavSurface` to a Transform, choose a `graph` (`NavGraph_Grid`, `NavGraph_Recast`, or `NavGraph_Point`), size the volume around your level geometry, and click **Bake** (or use **Window -> Navigation**).
2. Add `Navigation/NavAgent` to any character or unit. Choose a `mover` (`NavMover_Steer` for smooth acceleration + corner braking, `NavMover_Exact` for zero-drift polyline following, or `NavMover_Manual` to drive your own physics/character controller from `desired_velocity`).
3. Call `navigation.nav_agent_set_destination(agent, target_pos)` from your game code.
4. Optionally assign a `.navgraph` asset to `NavSurface.graph_asset` so baked graphs persist on disk and load automatically on awake.

## Extending

- **`@(nav_geometry_collector)`**: register a custom geometry collector proc to feed non-`MeshRenderer` geometry (such as colliders or procedural terrain) into `NavSurface` baking.
- **`@(nav_path_modifier)`**: register a custom post-processing pass on computed `Path_Result` waypoints (`order` controls execution sequence).

## Samples

Enable `navigation_sample` for three dedicated demo scenes:

- `nav_grid_demo.scene` — Square/Hex Grid graph, Mud penalty zone, `NavLink` jump/drop/ladder/teleport, 20-agent ORCA crowd, and toggleable/moving `NavObstacle`.
- `nav_recast_demo.scene` — Multi-level 3D tiled Recast NavMesh (ground + ramp + overpass bridge), 2D polygon navmesh cutting, Mud under-bridge zone, and Drop/Ladder links.
- `nav_point_demo.scene` — Sparse `NavPoint` waypoint graph with LOS wall culling, Mud shortcut, Jump link, and dynamic `NavObstacle` gate.
