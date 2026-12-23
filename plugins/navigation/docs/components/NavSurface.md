---
title: "NavSurface"
description: "Defines a navigation volume, bakes Grid, Recast, or Point graphs, and renders Scene overlays"
tags: ["navigation", "component", "NavSurface"]
---

`NavSurface` defines the world-space volume that bakes and owns a navigation graph.

## Inspector fields

**Graph**

- `graph_kind`: `Grid`, `Recast`, or `Point`.
- `plane` (`Grid` only): `XZ_3D` for 3D ground levels, `XY_2D` for 2D levels.
- `layout` (`Grid` only): `Square` (8-neighbor) or `Hex` (6-neighbor pointy-top).
- `graph_asset`: optional `.navgraph` asset saved on Bake and loaded automatically on awake.

**Volume & Baking**

- `render_layer_mask`: which render layers contribute scene geometry to the bake.
- `size`: world-space box extents centered on the Transform.
- `cell_size` (`Grid`): cell width in world units.
- `voxel_size`, `voxel_height`, `tile_size`, `cut_update_interval` (`Recast`): voxel resolution, tile size in voxels (`0` = single tile), and dynamic obstacle cut flush interval (`0` = every frame, `-1` = manual via `nav_surface_force_update`).
- `point_max_distance`, `point_check_los` (`Point`): auto-connection distance (`0` = unlimited) and triangle line-of-sight wall check.
- `agent_radius`, `agent_height`, `max_slope_deg`, `step_height`: agent clearance and climb limits.

**Overlay & Path Test**

- `show_overlay`: `Always`, `Selected`, or `None`.
- `show_blocked` (`Grid`): also draw blocked cells in red.
- `test_path`: displays draggable Start/End handles in the Scene window (with the **Handles** tool) to preview live A* pathfinding, modifiers, and tag penalties in edit mode.
