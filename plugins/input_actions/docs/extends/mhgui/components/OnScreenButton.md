---
title: "OnScreenButton"
description: "A canvas node that holds a control down, a gamepad button or a key, while a finger or the mouse presses it"
weight: 10
tags: ["input", "mhgui", "touch", "components"]
---

A canvas node that holds a control down while a finger or the mouse presses it, through the plugin's [virtual controls](../../../concepts/VirtualControls.md). The game's actions mapped to that control answer with no mapping of their own. Needs the mhgui plugin. The code is `mhgui/on_screen_controls.odin`. Add it with Add Component, Input Actions, On-Screen Button.

## Example

```
Canvas            Canvas + GraphicRaycaster
└── Jump Button   RectTransform 130 x 130 at the bottom right
                  CanvasRenderer + UiShape, kind Ellipse
                  OnScreenButton: key pad:SOUTH
```

A thumb on the circle holds the gamepad's south button down, so the Jump action, mapped to Space and to `pad:SOUTH`, jumps.

## Properties

| Field | Default | What it does |
|---|---|---|
| `key` | `pad:SOUTH` | The control the button drives, by its name: a gamepad button, a key, a mouse button. |

## Behavior

- The node needs something the pointer hits: a graphic with `raycast_target` on (Image, UiShape) or a HitArea, inside a canvas with a GraphicRaycaster ([The pointer on UI](/plugins/mhgui/docs/concepts/Pointer.md)).
- A press with a finger or the left mouse button sets the control to 1. It is 0 when the press ends.
- The button follows the one pointer that pressed it. Each finger of a touch screen is a pointer of its own, so another finger on an [OnScreenStick](OnScreenStick.md) works at the same time.
- A press dragged off the node lets the control go, and coming back over it holds it again.
- A list around it that takes the drag cancels the press, and the control goes to 0.
- Disabled or destroyed, it lets its control go.
- A press makes `Touch` the active [control scheme](../../../concepts/ControlSchemes.md).

## Limits

- The actions read the press one frame after the finger: the pointer pass runs after the actions resolve.
- Two on-screen controls on one `key` overwrite each other: the last one set wins.

## See also

- [OnScreenStick](OnScreenStick.md), the stick beside it.
- [OnScreenButton in the API reference](/docs/reference/packages/input_actions/mhgui.md#onscreenbutton), its declaration with a link to the code.
