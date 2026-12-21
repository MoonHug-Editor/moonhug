---
title: "CameraSpringArm"
description: "Pulls a 3D camera toward its target when physics3d geometry blocks the line of sight"
weight: 10
tags: ["vcam", "physics3d", "camera", "components"]
---

Needs the `physics3d` plugin (`vcam/physics3d`). Casts a sphere or ray from the focus target toward the camera each frame and pulls the camera forward when geometry on `layers` blocks the line of sight, then eases back out once the obstruction clears.

## Example

```
OrbitCam    Camera, CameraOrbit (target: Hero, distance: 6), CameraSpringArm (probe_radius: 0.3, push_out_damping: 8)
```

`CameraSpringArm` automatically picks up `CameraOrbit.target` and `CameraOrbit.target_offset` when its own `target` is left empty.

## Properties

| Field | Default | What it does |
|---|---|---|
| `target` | none | Focus Transform to cast from. If empty, inherits from a sibling `CameraOrbit` or `CameraFollow`. |
| `target_offset` | `(0, 0, 0)` | World-space offset added to `target` (when `target` is explicitly set). |
| `layers` | all | `physics3d` collision layers that block the camera. |
| `probe_radius` | `0.3` | Sphere-cast radius in world units to keep near-plane corners out of walls (`0` = raycast). |
| `probe_padding` | `0.05` | Extra pullback margin in front of the hit surface. |
| `min_distance` | `0.5` | Closest allowed distance to the focus target. |
| `pull_in_damping` | `0` | Pull-in smoothing speed when hitting geometry (`0` = instant snap to prevent wall clipping). |
| `push_out_damping` | `8.0` | Push-out smoothing speed when geometry clears (`0` = instant). |

## Behavior

- Runs in `LateUpdate` at order `130` (after `CameraOrbit` / `CameraFollow` at `110` and `CameraLookAt` at `120`).
- Keeps `physics3d` out of 2D builds because it lives in the `vcam/physics3d` integration subpackage.

## In the editor

- Registers with `vcam_register_handler_snap` at order `130`, so the Inspector's **Snap Pose** button evaluates it after `CameraOrbit` / `CameraFollow`.

## See also

- [CameraOrbit](../../../components/CameraOrbit.md), [CameraFollow](../../../components/CameraFollow.md)
