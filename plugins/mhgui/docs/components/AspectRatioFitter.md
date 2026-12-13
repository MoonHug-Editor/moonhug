---
title: "AspectRatioFitter"
description: "Keeps its node at a width to height ratio: from its width, from its height, or fitted into or over its parent"
weight: 34
tags: ["mhgui", "components", "layout"]
---

Keeps its node at a width to height ratio.

## Example

```
Screen      RectTransform stretched over its parent
└── Video   RectTransform, CanvasRenderer, Image, AspectRatioFitter aspect_mode Fit_In_Parent, aspect_ratio 1.778
```

The video is the largest 16 to 9 rect that fits the screen, centred by its default centred anchors and pivot, with bars where the screen's shape differs.

## Properties

| Field | Default | What it does |
|---|---|---|
| `aspect_mode` | None | How the ratio is kept, below. |
| `aspect_ratio` | 1 | Width over height: 2 is twice as wide as tall. |

| Mode | The node's rect |
|---|---|
| None | its own |
| Width_Controls_Height | its own width, the height from the ratio |
| Height_Controls_Width | its own height, the width from the ratio |
| Fit_In_Parent | the size of the largest rect of the ratio inside the parent |
| Envelope_Parent | the size of the smallest rect of the ratio that covers the parent |

## Behavior

- The fitter sets the size only. Every mode resizes around the node's pivot, so the anchors, the pivot and `anchored_position` place the node as without a fitter.
- The last two take their size from the parent's and ignore the node's own size.
- A pivot and anchors on an edge keep the rect against that edge: anchors and pivot at (1, 0.5) hold a Fit_In_Parent rect at the parent's right.
- A node a LayoutGroup places is sized by the group: the fitter does nothing there.
