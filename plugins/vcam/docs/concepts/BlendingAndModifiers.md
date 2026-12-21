---
title: "Blending and modifiers"
description: "How vcam resolves active cameras per RenderFeed, blends snapshots including Perspective to Orthographic, and applies post-snapshot modifiers"
weight: 10
tags: ["vcam", "camera", "concepts"]
---

`vcam` runs in `LateUpdate` after camera motion components have updated their own `Transform`s, resolves the active camera per `render_feed`, blends transitions, runs post-snapshot modifiers, and writes the final `Camera_Snapshot` via `engine.render_set_feed_snapshot`.

## LateUpdate order

All motion components (`@(comp_late_update)`) and plugin procs (`@(late_update)`) run in fixed `LateUpdate` order:

| Order | Kind | Name | Proc | Role |
|---|---|---|---|---|
| `100` | Component | [CameraTargetGroup](../components/CameraTargetGroup.md) | `comp_late_update_CameraTargetGroup` | Computes weighted centroid and optional 2D auto-zoom |
| `110` | Component | [CameraFollow](../components/CameraFollow.md) | `comp_late_update_CameraFollow` | Positions the camera with offset, damping, deadzone, and look-ahead |
| `110` | Component | [CameraOrbit](../components/CameraOrbit.md) | `comp_late_update_CameraOrbit` | Positions and orients the camera on a spherical boom |
| `120` | Component | [CameraLookAt](../components/CameraLookAt.md) | `comp_late_update_CameraLookAt` | Rotates the camera to face its target |
| `130` | Component | [CameraConfiner](../components/CameraConfiner.md) | `comp_late_update_CameraConfiner` | Clamps camera position inside 2D/3D bounds |
| `130` | Component | [CameraSpringArm](../extends/physics3d/components/CameraSpringArm.md) | `comp_late_update_CameraSpringArm` | Pulls camera forward when `physics3d` geometry blocks line of sight |
| `145` | Proc | `CameraLayerManager` | `vcam_layer_manager_step` | Collects enabled `CameraLayer`s and `vcam_layer_set` entries, picks winning `(layer, priority, activated_seq)` per feed |
| `150` | Proc | `vcam` director | `vcam_step` | Resolves final target, blends snapshots, runs post-snapshot modifiers, calls `engine.render_set_feed_snapshot` |

Because every motion component updates its camera's own `Transform`, it works identically in 1-camera games, offscreen `Render_Texture` feeds, and blended feeds.

## Hands-off on non-vcam feeds

`vcam_step` only drives a `render_feed` when at least one `vcam` feature is active on it: an enabled `CameraLayer` or `vcam_layer_set`, a `vcam_set` target, a `TrackCamera` snapshot, a post-snapshot modifier, or an in-progress blend. When none are active — or when a `vcam` scene unloads — `vcam` releases the feed and clears its cached blend state so plain `engine.Camera` switching and additive scene transitions cut immediately.

## Selection precedence

For a feed driven by `vcam`, `vcam_step` resolves the target in this order:

1. `CameraLayerManager` winner (highest `layer`, then `priority`, then most recently activated).
2. `TrackCamera` snapshot on `.Timeline` — beats anything below `.Timeline`, while `.Override` still beats `.Timeline`.
3. Explicit `vcam_set` target (while valid and enabled).
4. `RenderFeed.camera` default.
5. First enabled `Camera` in the scene (for implicit `"Main"`).

`RenderFeed.camera` and `Camera.enabled` are never overwritten at runtime.

## Blending

- **Imperative:** `vcam_set(cam_owner, duration, ease, render_feed)` switches to a camera with an explicit duration (`0` = instant cut, `< 0` = feed default) and ease (`Linear`, `SmoothStep`, `EaseIn`, `EaseOut`, `EaseInOut`). `vcam_clear(render_feed, duration, ease)` returns to `RenderFeed.camera` or the active `CameraLayer`.
- **Feed default:** `vcam_set_channel_default_blend(render_feed, duration, ease)` sets the fallback blend used by data-driven `CameraLayer` switches (default `0.5s`, `SmoothStep`).
- **Mid-blend interruption:** Changing target while a blend is in progress snapshots the current interpolated pose (`last_view`) as the new start point so reversals never pop.
- **Perspective to Orthographic:** `Camera_Snapshot` carries a continuous `ortho_blend` factor (`0` = perspective, `1` = orthographic). During a blend, `engine.camera_snapshot_to_render_view` interpolates the projection matrices with a perceptual curve based on the camera's focal distance so foreshortening dissolves evenly instead of snapping halfway.

## Post-snapshot modifiers

Modifiers run once per frame on the resolved `Camera_Snapshot` **after** blending and **before** `engine.render_set_feed_snapshot`, never mutating any `Camera`'s `Transform` or lens fields:

```odin
recoil_mod :: proc(snap: ^engine.Camera_Snapshot, dt: f32, user_data: rawptr) {
    snap.fov += 2.0
}

mod_id := vcam.vcam_add_modifier(engine.MAIN_LANE, 50, recoil_mod)
// later:
vcam.vcam_remove_modifier(mod_id)
```

Passing `""` as the feed name runs the modifier on all active feeds. Modifiers execute in ascending `order`.

### Built-in trauma shake

`Camera_Shake` is a standard modifier built on `vcam_add_modifier`:

```odin
shake: vcam.Camera_Shake
vcam.camera_shake_init(&shake, engine.MAIN_LANE, 100)
// on impact:
vcam.camera_shake_add_trauma(&shake, 0.75)
// on cleanup:
vcam.camera_shake_destroy(&shake)
```

Trauma decays linearly over time (`decay`, default `1.5`/s) and squares for punchy falloff. In 2D orthographic views it applies XY translation (`max_offset_2d`) and roll (`max_roll_deg`); in 3D perspective views it applies pitch, yaw, and roll (`max_angle_3d`).
