---
title: "Control schemes"
description: "Which kind of device the player uses now, keyboard and mouse, a gamepad or the on-screen controls, so a game shows the prompt of that device and lists an action's mappings by device"
weight: 40
tags: ["input", "concepts"]
---

How a game knows which device the player uses, and what text to show for a control. The code is `scheme.odin`.

## The model

- There are three schemes: `Keyboard_Mouse`, `Gamepad` and `Touch`.
- A control's scheme is its device. A key, a mouse button, the wheel and the mouse delta are `Keyboard_Mouse`. A gamepad button, axis and stick are `Gamepad`.
- `Touch` is the on-screen controls ([Virtual controls](VirtualControls.md)). No mapping is of this scheme: an on-screen button drives a device's control, such as `pad:SOUTH`, and that mapping's scheme stays `Gamepad`.
- The Input Actions asset names no schemes. An action that works on both devices has a mapping for each.
- The active scheme follows the device used last: a key, a mouse button, the wheel, a gamepad button, a gamepad axis past half its travel, or a virtual control going down.
- Mouse movement does not change the scheme, so a nudge of the desk changes no prompt. Neither does the mouse press the system makes from a finger on a touch screen.
- The scheme is `Keyboard_Mouse` when Play starts.

## Reading the scheme

```odin
if input_actions.scheme_changed() {
	// redraw the prompts
}
pad := input_actions.scheme_active() == .Gamepad
show_prompts := input_actions.scheme_active() != .Touch
```

- `scheme_active` gives the scheme of the device used last.
- `scheme_changed` is true in the frame the scheme changes.
- `scheme_set` makes a scheme the active one, for a game that picks it in its own settings. The next device used changes it again.

## Prompts

```odin
hint := fmt.tprintf("%s to jump", input_actions.prompt(jump)) // "Space to jump", "Pad South to jump"
```

- `prompt` gives the text of the action's first mapping in the active scheme, and of its first mapping when the scheme has none. On `Touch` that is always the first mapping: a game hides its prompts there, since the on-screen controls are the prompts.
- `key_label` turns a control's name into text: `key:LEFT_SHIFT` is "Left Shift", `mouse:Left` is "Mouse Left", `pad:SOUTH` is "Pad South".
- A prompt follows a rebind, since it reads the control the mapping reads now.
- The plugin has text only. A game with button pictures picks them by the control's name from `mapping_key`.

## Mappings by scheme

```odin
for i in 0 ..< input_actions.mapping_count(move) {
	if input_actions.mapping_scheme(move, i) != input_actions.scheme_active() do continue
	// a row of the controls screen
}
```

- `mapping_scheme` gives the scheme of the control a mapping reads now.
- `mapping_of_scheme` gives the action's first mapping in a scheme.
- `mapping_modifier` gives the part of the action a mapping drives (Up, Down, Left, Right, or the whole value), for a row's label.
- `key_scheme` gives the scheme of a control by its name, for a controls screen that keeps a keyboard row on the keyboard.
