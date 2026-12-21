---
title: "RenderFeed"
description: "Triggers a render pass for a named feed, drawing a Camera or blended Camera_Snapshot to the Screen or an offscreen RenderTexture"
weight: 11
tags: ["engine", "rendering", "components"]
path: engine/components
---

Defines a render pass output. Each enabled `RenderFeed` draws the active [Camera](Camera.md) (or per-frame blended `Camera_Snapshot`) of its named `render_feed`, either stacked to the `Screen` by `order` or into an offscreen `Render_Texture` (for 3D-in-UI, minimaps, portals, or security monitors).

## Example

```
MainFeed       RenderFeed (render_feed: "Main", camera: MainCam, clear: Skybox, order: 0)
OverlayFeed    RenderFeed (render_feed: "Overlay", camera: MainCam, render_layer_mask: Overlay, clear: Depth, order: 10)
HudFeed        RenderFeed (render_feed: "HUD", camera: HudCam, render_layer_mask: HUD, clear: Depth, order: 100)
```

`MainFeed` clears with the skybox and draws the world. `OverlayFeed` keeps the color buffer, clears depth, and draws only objects on the `Overlay` layer on top. `HudFeed` draws a dedicated `HUD` layer last so UI stays visible regardless of `MainFeed`'s clear mode.

## Properties

| Field | Default | What it does |
|---|---|---|
| `render_feed` | empty (`"Main"`) | Feed name targeted by `engine.render_set_feed_snapshot`, `vcam_set`, `CameraLayer`, and `TrackCamera`. |
| `camera` | none | Default `Camera` for this feed. Never overwritten at runtime. When empty on `"Main"`, falls back to the first enabled `Camera` not claimed by a non-Main or offscreen `RenderFeed`. |
| `render_lane` | empty (`"Main"`) | Render pipeline lane to execute from the active `.renderpipeline` asset ([Render pipeline](../RenderPipeline.md)). |
| `render_layer_mask` | all (`0xFFFFFFFF`) | Which object and UI `Canvas` render layers this feed draws ([Layers](../Layers.md)). |
| `clear` | `Skybox` | `Skybox` clears color + depth and draws the active [Environment](Environment.md) sky (falling back to `clear_color`); `Color` clears to `clear_color` + depth with no skybox; `Depth` keeps color from earlier stacked feeds and clears depth; `None` keeps both color and depth. |
| `clear_color` | `(0.19, 0.30, 0.47, 1)` | Background color when `clear` is `Color`, or fallback when `clear` is `Skybox` with no active `Environment`. |
| `output` | `Screen` | `Screen` draws to the Game window / screen (stacked by `order`); `Render_Texture` draws to an offscreen target sized by `rt_width` × `rt_height`. |
| `order` | `0` | Draw order when stacking multiple `Screen` feeds (lower draws first). |
| `rt_width`, `rt_height` | `512`, `512` | Offscreen render target dimensions in pixels when `output` is `Render_Texture`. |

## Behavior

- When a scene has no enabled `Screen` `RenderFeed`, the engine runs one implicit `Screen` pass on `"Main"` with `clear = Skybox` and the first enabled `Camera`.
- On each frame, a feed resolves its `Camera_Snapshot` in order: per-frame override from `engine.render_set_feed_snapshot`, then `RenderFeed.camera`, then `camera_active_in_feed`.
- Per-frame snapshot overrides are cleared automatically after rendering.
- Game code's mouse rays use the highest-order enabled `Screen` feed.

## In the editor

- The Inspector displays the live camera currently driving the feed (useful when `vcam` or `TrackCamera` blends away from `RenderFeed.camera`).

## From code

```odin
if tex, ok := engine.render_feed_texture(rf); ok {
    // bind `tex` to a UI image or material
}
```

## Limits

- No sub-viewport rectangle yet: every `Screen` feed fills the full game viewport.

## See also

- [Camera](Camera.md)
- [Render pipeline](../RenderPipeline.md)
- [vcam plugin](/plugins/vcam/docs/_index.md)
- Sample: `rendering_sample` (`assets/demo_render_feed/render_feed_demo.scene`).
