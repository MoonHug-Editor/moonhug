---
title: "NavObstacle, NavLink, NavModifierVolume, and NavPoint"
description: "Dynamic obstacles, off-mesh links, area volumes, and PointGraph waypoints"
tags: ["navigation", "component", "NavObstacle", "NavLink", "NavModifierVolume", "NavPoint"]
---

## NavObstacle

Dynamically blocks or avoids movement at runtime without re-baking the scene.

- `shape`: `Box` (`size`) or `Cylinder` (`radius`, `height`).
- `mode`:
  - `Carve_Always`: always cuts/blocks the underlying graph (`Recast` uses fast 2D convex polygon navmesh cutting; `Grid` and `Point` use ref-counted node blockers).
  - `Carve_When_Stationary`: uses lightweight ORCA avoidance while moving, and carves once stationary for `stationary_time` seconds.
  - `Avoid_Only`: never mutates the graph; agents steer around it via ORCA avoidance (cheapest for fast-moving obstacles).
- `move_threshold` / `rotate_threshold_deg`: minimum movement or rotation before re-cutting.

## NavLink

Connects two points across gaps, ledges, or vertical drops that regular walkable geometry does not bridge.

- `kind`: `Jump` (parabolic arc using `arc_height`), `Drop`, `Ladder`, or `Teleport`.
- `start_offset` / `end_offset`: local endpoints (draggable with the **Handles** tool in the Scene window, with undo support).
- `bidirectional`, `cost_multiplier`, `tag`: traversal direction, pathfinding cost weight, and area tag.

## NavModifierVolume

Axis-aligned box applied during `NavSurface` baking:

- `Not_Walkable`: blocks cells/polygons/points inside the box.
- `Set_Tag`: assigns `tag` (`0..31`) to walkable regions inside the box (e.g. Mud or Hazard).

## NavPoint

Explicit waypoint node collected by `NavSurface` when `graph` is `NavGraph_Point`.

- `walkable`: whether agents can traverse this node.
- `tag`: area tag (`0..31`) applied to this node.
- `radius`: gizmo radius in the Scene window.

If a `Point` `NavSurface` contains no `NavPoint` components, it automatically falls back to using its direct child Transforms as walkable nodes.
