---
title: "CameraTargetGroup"
description: "Computes the weighted centroid and bounds of multiple targets, with optional 2D orthographic auto-zoom"
weight: 60
tags: ["vcam", "camera", "components"]
---

Places its own `Transform` at the weighted centroid of a list of targets so `CameraFollow`, `CameraOrbit`, or `CameraLookAt` can frame multiple objects as a single target. When placed on an orthographic camera with `auto_zoom_2d` enabled, it also adjusts `Camera.orthographic_size` to keep all targets inside the frame.

## Example

```
FightGroup    CameraTargetGroup (targets: [Player1, Player2], padding: 1.5)
ArenaCam      Camera, CameraOrbit (target: FightGroup, distance: 10)
```

`FightGroup` stays at the midpoint between `Player1` and `Player2`, and `ArenaCam` orbits around `FightGroup`.

## Properties

| Field | Default | What it does |
|---|---|---|
| `targets` | empty | List of `{ target, weight, radius }` entries. Inactive or missing targets are skipped. |
| `padding` | `1.5` | Extra world-space margin added around the computed bounding half-extents. |
| `auto_zoom_2d` | `false` | When `true` and attached to an orthographic `Camera`, adjusts `orthographic_size` to fit all targets. |
| `min_ortho_size` | `3.0` | Minimum `orthographic_size` when `auto_zoom_2d` is enabled. |
| `max_ortho_size` | `20.0` | Maximum `orthographic_size` when `auto_zoom_2d` is enabled. |
| `zoom_damping` | `5.0` | Exponential smoothing speed for `orthographic_size` (`0` = instant). |

## Behavior

- Runs in `LateUpdate` at order `100` (before all other camera handlers so `CameraFollow` / `CameraOrbit` / `CameraLookAt` read the updated centroid on the same frame).
- Populates runtime `extent` (`[3]f32`) with the half-extent of the targets' bounding box plus `padding`.

## In the editor

- Included in the Inspector's **Snap Pose** button (`dt = 0`) with Undo support.

## See also

- [CameraFollow](CameraFollow.md), [CameraOrbit](CameraOrbit.md), [CameraLookAt](CameraLookAt.md)
