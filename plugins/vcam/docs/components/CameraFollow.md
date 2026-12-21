---
title: "CameraFollow"
description: "Follows a target Transform in 2D or 3D with offset, exponential damping, deadzone, and velocity look-ahead"
weight: 20
tags: ["vcam", "camera", "components"]
---

Moves its object's `Transform` to track a target in 2D or 3D with a fixed offset, frame-rate-independent exponential damping, an optional XY deadzone, and velocity-based look-ahead.

## Example

```
FollowCam    Camera, CameraFollow (target: Hero, offset: [0, 3, 8], damping: [8, 8, 8]), CameraLookAt (target: Hero)
```

The camera trails 3 units above and 8 units behind `Hero` with smooth damping, while `CameraLookAt` keeps it aimed at `Hero`.

## Properties

| Field | Default | What it does |
|---|---|---|
| `target` | none | Transform to follow. |
| `offset` | `(0, 0, 10)` | World-space offset added to the target's position. |
| `damping` | `(8, 8, 8)` | Per-axis exponential follow speed (`0` = instant snap, higher = tighter). |
| `deadzone_size` | `(0, 0)` | Optional XY half-extents around the current camera position where small target moves do not move the camera (`0` = disabled). |
| `look_ahead_time` | `0` | Seconds to lead ahead along the target's velocity (`0` = disabled). |
| `look_ahead_max` | `3.0` | Maximum world-space distance of the look-ahead offset (`0` = unclamped). |
| `look_ahead_damping` | `6.0` | Exponential smoothing speed for the look-ahead offset (`0` = instant). |

## Behavior

- Runs in `LateUpdate` at order `110` (after `CameraTargetGroup` at `100`, before `CameraLookAt` at `120` and `CameraConfiner` / `CameraSpringArm` at `130`).
- Look-ahead is computed from target position deltas each frame, so it requires no physics component.
- Uses `1 - exp(-dt * damping)` for frame-rate-independent smoothing.

## In the editor

- When selected, draws the deadzone rectangle gizmo in the Scene window when `deadzone_size` is non-zero.
- The **Snap Pose** button in the Inspector evaluates all enabled camera handlers on the object immediately (`dt = 0`) with Undo support.

## See also

- [CameraLookAt](CameraLookAt.md), [CameraConfiner](CameraConfiner.md), [CameraTargetGroup](CameraTargetGroup.md)
