---
title: "CameraOrbit"
description: "3D third-person spherical orbit boom around a target with pitch clamping and damping"
weight: 30
tags: ["vcam", "camera", "components"]
---

Positions and orients its object on a 3D spherical boom around `target + target_offset`, always looking back at the focus point. Input-agnostic: gameplay code updates `yaw_deg`, `pitch_deg`, or `distance`.

## Example

```
OrbitCam    Camera, CameraOrbit (target: Hero, distance: 6, pitch_deg: 15), CameraSpringArm
```

The camera orbits 6 metres behind `Hero` at a 15-degree pitch, and `CameraSpringArm` pulls it inward if a wall blocks the line of sight.

## Properties

| Field | Default | What it does |
|---|---|---|
| `target` | none | Transform to orbit around. |
| `target_offset` | `(0, 1.5, 0)` | World-space offset added to the target's position to form the focus point. |
| `distance` | `6.0` | Boom length in world units (minimum `0.1`). |
| `yaw_deg` | `0` | Horizontal orbit angle in degrees. |
| `pitch_deg` | `15` | Vertical orbit angle in degrees, clamped to `[pitch_min_deg, pitch_max_deg]`. |
| `pitch_min_deg`, `pitch_max_deg` | `-60`, `80` | Pitch clamp range in degrees. |
| `damping` | `12.0` | Exponential smoothing speed for focus, yaw, pitch, and distance (`0` = instant). |

## Behavior

- Runs in `LateUpdate` at order `110` (before `CameraSpringArm` / `CameraConfiner` at `130`).
- Updates both `Transform.position` and `Transform.rotation` (looking along `-Z` toward the focus point).
- Snaps immediately on the first active frame so it does not swing in from the origin.

## In the editor

- The **Snap Pose** button in the Inspector evaluates all enabled camera handlers on the object immediately (`dt = 0`) with Undo support.

## From code

```odin
vcam.camera_orbit_rotate(orb, dyaw_deg, dpitch_deg)
```

Adds deltas to `yaw_deg` and `pitch_deg` with pitch clamping applied.

## See also

- [CameraSpringArm](../extends/physics3d/components/CameraSpringArm.md), [CameraFollow](CameraFollow.md)
