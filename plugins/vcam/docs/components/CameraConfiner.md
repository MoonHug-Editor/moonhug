---
title: "CameraConfiner"
description: "Clamps a camera Transform inside a viewport-aware 2D rectangle or a 3D bounding box"
weight: 50
tags: ["vcam", "camera", "components"]
---

Clamps its object's `Transform.position` inside a 2D rectangle or a 3D axis-aligned box. In `Rect_2D` mode on an orthographic camera, the bounds are automatically inset by the camera's visible half-extents so the viewport never shows past the level edges.

## Example

```
Cam2D    Camera (Orthographic, orthographic_size 5), CameraFollow (target: Player), CameraConfiner (Rect_2D, bounds_min [-20, -10, -50], bounds_max [20, 10, 50])
```

At a 16:9 or 2:1 aspect ratio, `Cam2D` follows `Player` without ever revealing space outside `[-20..20, -10..10]`.

## Properties

| Field | Default | What it does |
|---|---|---|
| `mode` | `Rect_2D` | `Rect_2D` clamps XY (inset by orthographic half-extents when attached to an orthographic `Camera`); `Box_3D` clamps XYZ directly. |
| `bounds_min` | `(-20, -12, -50)` | Minimum corner of the confinement bounds. |
| `bounds_max` | `(20, 12, 50)` | Maximum corner of the confinement bounds. |

## Behavior

- Runs in `LateUpdate` at order `130` (after `CameraFollow` / `CameraOrbit` at `110` and `CameraLookAt` at `120`).
- Swaps any inverted min/max axes automatically.
- In `Rect_2D` mode, if the viewport is wider or taller than the confinement rectangle, the camera centers along that axis.

## In the editor

- Draws a wireframe rectangle (`Rect_2D`) or wireframe box (`Box_3D`) gizmo in the Scene window when selected.
- Included in the Inspector's **Snap Pose** button (`dt = 0`) with Undo support.

## See also

- [CameraFollow](CameraFollow.md), [CameraTargetGroup](CameraTargetGroup.md)
