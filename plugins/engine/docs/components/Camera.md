---
title: "Camera"
description: "Viewpoint and lens data (perspective or orthographic, FOV/size, clip planes) drawn by a RenderFeed"
weight: 10
tags: ["engine", "rendering", "components"]
path: engine/components
---

Defines a viewpoint and lens at its object's position and rotation, looking along `-Z`. A `Camera` does not trigger a render pass on its own — [RenderFeed](RenderFeed.md) components own render passes, output targets, clear modes, and render layers.

## Example

```
Main Camera    Camera (fov: 60, far_clip: 500)
```

In a scene with no `RenderFeed` component, the engine runs one implicit Screen feed (`"Main"`) using the first enabled `Camera`, so simple scenes render out of the box with a single pass.

```
Map Camera    Camera (projection: Orthographic, orthographic_size: 20, rotation looking straight down)
```

A top-down map: the view is 40 metres high at every distance, and objects keep their size regardless of distance.

## Properties

| Field | Default | What it does |
|---|---|---|
| `projection` | `Perspective` | `Perspective` draws distant objects smaller; `Orthographic` keeps uniform size at every distance (2D, top-down, isometric). |
| `fov` | `60` | Perspective: vertical field of view in degrees (`1` to `179`). |
| `orthographic_size` | `5` | Orthographic: half the visible height in world units. Width scales with the viewport aspect ratio. |
| `near_clip`, `far_clip` | `0.3`, `1000` | Nearest and farthest distances drawn. |

## Behavior

- Any number of `Camera` components can stay enabled across scenes and prefabs with zero extra render passes.
- Which camera a feed draws is determined by `RenderFeed.camera`, a per-frame `Camera_Snapshot` written via `engine.render_set_feed_snapshot` (for example by [vcam](/plugins/vcam/docs/_index.md)), or the first enabled `Camera` in the scene.
- Cameras cull meshes outside their view frustum.

## In the editor

- A selected camera draws its frustum in the Scene window (a box for an orthographic camera).
- The Inspector's **Solo Preview** button temporarily previews that camera live in the Game window (in both Edit and Play mode) without changing `RenderFeed` or `Camera.enabled`.

## Limits

- Lit shading takes its view direction from the camera's position in both projections, so an orthographic camera close to a shiny surface places highlights as a perspective one would.

## See also

- [RenderFeed](RenderFeed.md)
- [vcam plugin](/plugins/vcam/docs/_index.md)
