---
title: "OnScreenStick"
description: "A canvas node a finger or the mouse drags like a gamepad stick: the drag from the press drives a stick control and moves a knob"
weight: 20
tags: ["input", "mhgui", "touch", "components"]
---

A canvas node a finger or the mouse drags like a gamepad stick. The drag from the press point drives a stick control through the plugin's [virtual controls](../../../concepts/VirtualControls.md), and a knob child moves with it. Needs the mhgui plugin. The code is `mhgui/on_screen_controls.odin`. Add it with Add Component, Input Actions, On-Screen Stick.

## Example

```
Canvas        Canvas + GraphicRaycaster
└── Stick     RectTransform 200 x 200 at the bottom left
    │         CanvasRenderer + UiShape, kind Ellipse
    │         OnScreenStick: key pad:LEFT_STICK, range 60, knob Knob
    └── Knob  RectTransform 90 x 90 at the centre
              CanvasRenderer + UiShape, kind Ellipse, raycast_target off
```

A thumb pressed on the circle and dragged 60 units up pushes the gamepad's left stick fully up, so the Move action, mapped to W, A, S, D and to `pad:LEFT_STICK`, walks forward.

## Properties

| Field | Default | What it does |
|---|---|---|
| `key` | `pad:LEFT_STICK` | The control the stick drives, by its name: `pad:LEFT_STICK`, `pad:RIGHT_STICK`, or one axis such as `pad:LEFTX`. |
| `range` | 60 | How far the knob travels from the press, in canvas units: a drag this long is a full push. On a canvas with no scaler a unit is a point. |
| `knob` | none | The child that moves with the drag. Where its RectTransform sits when the press starts is where it rests. |

## Behavior

- The node needs something the pointer hits, as an [OnScreenButton](OnScreenButton.md) does. The knob may have `raycast_target` off, or on: a press on it reaches the stick too.
- A press with a finger or the left mouse button starts the drag at once, with no threshold, and keeps it: a list around the stick does not scroll.
- The control is the drag from the press point over `range`, cut to length 1, with y up. The knob sits at its rest position plus the control times `range`.
- On release the control is 0 and the knob is back at its rest position.
- The stick follows the one pointer that pressed it, so a finger on a button works at the same time.
- Disabled or destroyed, it lets its control go and puts the knob back.
- A drag past half the range makes `Touch` the active [control scheme](../../../concepts/ControlSchemes.md).

## Limits

- The stick stays where it is: a press away from its centre starts from that point, and the stick does not move under the thumb.
- The actions read the drag one frame after the finger: the pointer pass runs after the actions resolve.

## See also

- [OnScreenButton](OnScreenButton.md), the button beside it.
- [OnScreenStick in the API reference](/docs/reference/packages/input_actions/mhgui.md#onscreenstick), its declaration with a link to the code.
