---
title: "vcam"
description: "Virtual camera blending, data-driven camera layers, composable 2D/3D camera motion, and generic post-snapshot modifiers"
tags: ["vcam", "camera", "plugin"]
---

The vcam plugin adds smooth camera transitions, layered camera selection, composable 2D/3D camera motion behaviors, and non-destructive post-snapshot modifiers on top of the engine's [Camera](/plugins/engine/docs/components/Camera.md) and [RenderFeed](/plugins/engine/docs/components/RenderFeed.md).

Core `engine` stays free of blending and camera motion logic. Feeds that do not use any `vcam` feature remain untouched by the plugin, so plain cameras and additive scene switches cut immediately.

## What it adds

**Components**

- [CameraLayer](components/CameraLayer.md): optional data-driven tier (`Base < Zone < Action < Timeline < Override`) and priority for automatic camera selection on a `RenderFeed`.
- [CameraFollow](components/CameraFollow.md): 2D and 3D target follow with offset, exponential damping, deadzone, and velocity look-ahead.
- [CameraOrbit](components/CameraOrbit.md): 3D spherical orbit boom around a target with pitch clamping and damping.
- [CameraLookAt](components/CameraLookAt.md): damped aim toward a target plus offset.
- [CameraConfiner](components/CameraConfiner.md): clamps a camera inside a viewport-aware 2D rectangle or a 3D box.
- [CameraTargetGroup](components/CameraTargetGroup.md): weighted centroid of multiple targets with optional 2D orthographic auto-zoom.

**Concepts**

- [Blending and modifiers](concepts/BlendingAndModifiers.md): imperative `vcam_set` vs. data-driven `CameraLayerManager`, Perspective-to-Orthographic blending, update order, and post-snapshot modifiers (`Camera_Shake`).

**Extends**

- `physics3d`: [CameraSpringArm](extends/physics3d/components/CameraSpringArm.md) pulls a 3D camera forward when physics geometry blocks line of sight.
- `sequencer`: [TrackCamera](extends/sequencer/components/TrackCamera.md) and [ClipCamera](extends/sequencer/components/ClipCamera.md) cut and crossfade cameras on a timeline.

[TODO](TODO.md): what is open and what is not planned.

## What it needs

- The `engine` plugin.
- Optional: `physics3d` for `vcam/physics3d` (`CameraSpringArm`).
- Optional: `sequencer` for `vcam/sequencer` (`TrackCamera` / `ClipCamera`).

## Quick start

1. Place two or more objects with `Rendering/Camera` in the scene. Leave all of them enabled — `vcam` never toggles `Camera.enabled`.
2. Add `Rendering/RenderFeed` to set the default `camera` for `"Main"` (or let `"Main"` pick the first enabled camera).
3. Add motion components such as `Camera/CameraFollow` or `Camera/CameraOrbit` directly to the cameras that need them, and click **Snap Pose** in the Inspector to preview their settled position in edit mode.
4. Switch cameras either from code with `vcam.vcam_set(cam_tH, 0.5, .SmoothStep)` or data-driven by adding `Camera/CameraLayer` and toggling `CameraLayer.enabled` / `priority`.

## Extending

The plugin declares no attributes. Code extends it in three ways:

- **Post-snapshot modifiers.** Register a `Camera_Snapshot_Modifier` callback with `vcam_add_modifier(render_feed, order, cb, user_data)` to apply non-destructive offsets (shake, recoil, FOV punch, lean) after blending ([Blending and modifiers](concepts/BlendingAndModifiers.md)).
- **Dynamic layer claims.** Call `vcam_layer_set(cam_owner, layer, priority, render_feed)` and `vcam_layer_clear` to push a camera onto a feed's layer stack from code without mutating `CameraLayer` (for example, sharing one room camera across split-screen feeds).
- **Custom handler snapping.** A camera motion component in another plugin registers a snap proc with `vcam_register_handler_snap(order, proc)` at `ImportersInit` so the Inspector's **Snap Pose** button evaluates it in runtime order (`CameraSpringArm` uses this at order `130`).

## Limits

- Post-snapshot modifiers run only on feeds driven by `vcam` (or feeds targeted by a modifier).
- No built-in dolly/spline track component yet.

## Reference

- [API reference](/docs/reference/packages/vcam/_index.md) for the `vcam` packages.
- Samples: `vcam_sample` (`vcam_demo.scene` for imperative switching, handlers, spring arm, shake, and timeline; `vcam_layers_demo.scene` for data-driven `CameraLayer` selection).
