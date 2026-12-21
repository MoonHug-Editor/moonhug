---
title: "ClipCamera"
description: "Sequencer clip under TrackCamera naming the scene Camera to show during its span"
weight: 20
tags: ["vcam", "sequencer", "camera", "components"]
---

Needs the `sequencer` plugin (`vcam/sequencer`). Placed on a `TimelineClip` child under a [TrackCamera](TrackCamera.md) to select which scene `Camera` is active during that clip's time span.

## Example

```
Shot_1_Overview    TimelineClip (start: 0, duration: 3, ease_out: 0.8), ClipCamera (camera: OverviewCam)
```

## Properties

| Field | Default | What it does |
|---|---|---|
| `camera` | none | Reference to the `engine.Camera` shown during this clip. |

## Behavior

- Overlapping two `ClipCamera` spans on the same `TrackCamera` crossfades between them using their ease-in / ease-out weights.
- Clips with an unset `camera` are ignored.

## See also

- [TrackCamera](TrackCamera.md)
