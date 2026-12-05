---
title: "Control schemes"
description: "Which kind of device the player uses now, keyboard and mouse or a gamepad, so a game shows the prompt of that device and lists an action's mappings by device"
weight: 40
tags: ["input", "concepts"]
---

How a game knows which device the player uses, and what text to show for a control. The code is `scheme.odin`.

## The model

- There are two schemes: `Keyboard_Mouse` and `Gamepad`.
- A control's scheme is its device. A key, a mouse button, the wheel and the mouse delta are `Keyboard_Mouse`. A gamepad button, axis and stick are `Gamepad`.
- The Input Actions asset names no schemes. An action that works on both devices has a mapping for each.
- The active scheme follows the device used last: a key, a mouse button, the wheel, a gamepad button, or a gamepad axis past half its travel.
- Mouse movement does not change the scheme, so a nudge of the desk changes no prompt.
- The scheme is `Keyboard_Mouse` when Play starts.

## Reading the scheme

```odin
if input_actions.scheme_changed() {
	// redraw the prompts
}
pad := input_actions.scheme_active() == .Gamepad
```

- `scheme_active` gives the scheme of the device used last.
- `scheme_changed` is true in the frame the scheme changes.
- `scheme_set` makes a scheme the active one, for a game that picks it in its own settings. The next device used changes it again.

## Prompts

```odin
hint := fmt.tprintf("%s to jump", input_actions.prompt(jump)) // "Space to jump", "Pad South to jump"
```

- `prompt` gives the text of the action's first mapping in the active scheme, and of its first mapping when the scheme has none.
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
