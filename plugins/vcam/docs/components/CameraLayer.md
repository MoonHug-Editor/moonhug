---
title: "CameraLayer"
description: "Data-driven tier and priority for automatic camera selection on a RenderFeed"
weight: 10
tags: ["vcam", "camera", "components"]
---

Optional component placed alongside an [engine.Camera](/plugins/engine/docs/components/Camera.md) so `CameraLayerManager` selects it automatically by `(layer, priority)` while enabled. Cameras without `CameraLayer` stay passive and are driven by `RenderFeed.camera`, `vcam_set`, or `TrackCamera`.

## Example

```
BaseFollowCam     Camera, CameraFollow, CameraLayer (Base, priority 0)
RoomZoneCam       Camera, CameraLayer (Zone, priority 0)   [disabled until entered]
AlcoveZoneCam     Camera, CameraLayer (Zone, priority 1)   [disabled until entered]
OverrideTopCam    Camera, CameraLayer (Override, priority 0)
```

Enabling `RoomZoneCam`'s `CameraLayer` blends `"Main"` to it; enabling `AlcoveZoneCam` while still in the room overrides `RoomZoneCam` because `priority 1 > 0`.

## Properties

| Field | Default | What it does |
|---|---|---|
| `render_feed` | empty (`"Main"`) | Which `RenderFeed` this camera competes for when enabled. |
| `layer` | `Base` | Selection tier: `Base < Zone < Action < Timeline < Override`. Higher always wins. |
| `priority` | `0` | Tie-breaker within the same `layer` (`i8`, higher wins). |

## Behavior

- Runs in `CameraLayerManager` (`LateUpdate` order `145`), right before `vcam_step` (`150`).
- Only participates while both `CameraLayer.enabled`, the sibling `Camera.enabled`, and the object hierarchy are active.
- If two active cameras on the same feed share `(layer, priority)`, the one activated most recently wins deterministically (`activated_seq`).
- `Override` beats `TrackCamera` (which runs on `Timeline`), allowing gameplay or debug overrides during cutscenes.
- When switching between `CameraLayer` winners, `vcam` blends using the feed's default blend (`vcam_set_channel_default_blend`, default `0.5s` `SmoothStep`).

## From code

To push a camera onto a feed's layer stack without mutating its `CameraLayer` component (for example, sharing one room camera between split-screen feeds `"P1"` and `"P2"`):

```odin
vcam.vcam_layer_set(room_cam, .Zone, 0, render_feed = "P1")
vcam.vcam_layer_clear(room_cam, render_feed = "P1")
```

## See also

- [Blending and modifiers](../concepts/BlendingAndModifiers.md)
- [RenderFeed](/plugins/engine/docs/components/RenderFeed.md)
