---
title: "CameraLookAt"
description: "Rotates its Transform to look at a target plus offset with optional exponential damping"
weight: 40
tags: ["vcam", "camera", "components"]
---

Rotates its object's `Transform` so its forward (`-Z`) points at `target + offset`, with optional frame-rate-independent spherical damping.

## Example

```
FollowCam    Camera, CameraFollow (target: Hero, offset: [0, 3, 8]), CameraLookAt (target: Hero, offset: [0, 1, 0])
```

Pairs with `CameraFollow` (which only updates position) so the camera stays aimed at `Hero`'s chest height.

## Properties

| Field | Default | What it does |
|---|---|---|
| `target` | none | Transform to aim at. |
| `offset` | `(0, 0, 0)` | World-space offset added to the target's position. |
| `up` | `(0, 1, 0)` | World up vector used to build the look rotation. |
| `damping` | `10.0` | Exponential slerp speed (`0` = instant aim). |

## Behavior

- Runs in `LateUpdate` at order `120` (after `CameraFollow` / `CameraOrbit` at `110`).
- Only modifies `Transform.rotation`.

## In the editor

- The **Snap Pose** button in the Inspector evaluates all enabled camera handlers on the object immediately (`dt = 0`) with Undo support.

## See also

- [CameraFollow](CameraFollow.md), [CameraTargetGroup](CameraTargetGroup.md)
