---
title: "Virtual controls"
description: "Code drives a device's control, a gamepad button or stick, as if the device did: what on-screen buttons and sticks on a touch screen are built on"
weight: 60
tags: ["input", "touch", "concepts"]
---

Code drives a control of a device as if the device did, so every action mapped to that control answers with no mapping of its own. On-screen buttons and sticks for a touch screen are built on it. The code is `virtual.odin`. With the mhgui plugin installed, [OnScreenButton](../extends/mhgui/components/OnScreenButton.md) and [OnScreenStick](../extends/mhgui/components/OnScreenStick.md) are ready-made canvas controls that call it.

## Driving a control

```odin
input_actions.virtual_set("pad:SOUTH", {1, 0})        // the south button is down
input_actions.virtual_set("pad:LEFT_STICK", {0.6, 0.8}) // the stick is pushed up and right
input_actions.virtual_clear("pad:SOUTH")              // it rests again
```

- `virtual_set(key, value)` drives the control named `key`, any name a mapping uses ([Input Actions](../assets/InputActions.md)). The value stays until it is set again or cleared.
- A button is down while `value.x` is over 0.5. An axis or a stick counts as down past half its travel, as the device's own does.
- A stick's y is up, as the actions read it.
- `virtual_clear(key)` lets one control rest, `virtual_clear_all()` every one.
- `virtual_value(key)` gives the value set now, `{}` when none.
- A name of no control panics with the name.

## How actions read it

- A control reads the device and the virtual value together. The larger magnitude wins, and the control is down when either is. A gamepad in the hand and an on-screen stick work side by side.
- The frame's and the tick's values both see it ([Reading actions](ReadingActions.md)). A virtual value is a level, not an edge: a set and a clear between two fixed ticks is not seen by the tick.
- The [context stack](ContextStack.md) treats it as the device's control: a context that consumes `pad:SOUTH` consumes the virtual one too.
- A [rebind's listen](Rebinding.md) hears only the devices. A virtual press is never the control a listen picks.
- When the game stops, every virtual control rests.

## The Touch scheme

- A virtual control that goes from rest to down makes `Touch` the active [control scheme](ControlSchemes.md).
- No mapping is of the Touch scheme: an on-screen control drives a device's control, and the mapping's scheme stays that device. A game hides its prompts on Touch, since the on-screen controls are the prompts.

## Limits

- Raw touch positions are not controls: there is no `touch:` name. A game reads fingers with `input.touches()`.
- An on-screen control sets its value in the pointer pass, which runs after the actions resolve, so the actions read it one frame after the finger.
