---
title: "TrackCamera"
description: "Sequencer track that cuts and crossfades between scene Cameras on a RenderFeed"
weight: 10
tags: ["vcam", "sequencer", "camera", "components"]
---

Needs the `sequencer` plugin (`vcam/sequencer`). Drives a `RenderFeed` on `Camera_Layer.Timeline` using child [ClipCamera](ClipCamera.md) spans. Overlapping clips crossfade smoothly in both play mode and editor scrubbing.

## Example

```
CutsceneTimeline    PlayableDirector
  CameraTrack       TimelineTrack, TrackCamera (render_feed: "Main")
    Shot_1          TimelineClip (0..3s), ClipCamera (camera: OverviewCam)
    Shot_2          TimelineClip (2.2..6s), ClipCamera (camera: CloseupCam)
```

`Shot_1` holds `OverviewCam`, crossfades into `CloseupCam` across `2.2..3.0s`, and returns control to gameplay cameras after `6s`.

## Properties

| Field | Default | What it does |
|---|---|---|
| `render_feed` | empty (`"Main"`) | `RenderFeed` to drive (matched by `RenderFeed.render_feed`). |
| `order` | `0` | Tie-breaker within `Camera_Layer.Timeline` when multiple `TrackCamera`s overlap (`i8`). |

## Behavior

- Submits its resolved `Camera_Snapshot` via `vcam.vcam_set_timeline_snapshot` on `Camera_Layer.Timeline`, so `CameraLayer.Override` cameras can still take over during a cutscene.
- When two `ClipCamera` spans overlap, blends from the earlier-starting clip to the later-starting clip using `sequencer`'s clip weights (`camera_snapshot_lerp`, including smooth Perspective-to-Orthographic blending).
- Clears the timeline snapshot automatically when the playhead leaves all clips or when Sequencer preview ends.
- In Sequencer edit-mode preview, also publishes the scrubbed snapshot directly so the Game window updates live while scrubbing.

## See also

- [ClipCamera](ClipCamera.md)
- [Blending and modifiers](../../../concepts/BlendingAndModifiers.md)
