---
title: "input_actions"
description: "Named actions over keys, mouse, gamepad and on-screen controls: an Input Actions asset of mapping contexts, a priority stack of contexts, and per-frame and per-tick values"
tags: ["input", "plugin"]
---

Game code reads actions, not keys: `pressed(jump)`, `value2(move)`. An Input Actions asset says which keys drive each action, so a game rebinds without a code change, and a gamepad is one more mapping, not another code path. Actions live in mapping contexts, which the game pushes on a stack: Player at start, Vehicle in a car, Menu while a menu is open.

## What it adds

**Assets**

- [Input Actions](assets/InputActions.md): mapping contexts of actions and their key mappings, edited in a table inspector.

**Windows**

- [Input Actions](windows/InputActionsWindow.md): the pushed contexts and every action's live state, with buttons to push and pop contexts.

**Concepts**

- [Reading actions](concepts/ReadingActions.md): resolving names, the frame's and the tick's values.
- [The context stack](concepts/ContextStack.md): which context answers for a key, and what it takes from the ones below.
- [Rebinding](concepts/Rebinding.md): the player changes which control drives an action, for a game's controls screen.
- [Control schemes](concepts/ControlSchemes.md): keyboard and mouse, gamepad or touch, by the device used last, and the prompt text of an action.
- [Triggers](concepts/Triggers.md): an action down while its control is, after a hold, or on a short tap, and a hold's progress.
- [Virtual controls](concepts/VirtualControls.md): code drives a device's control as if the device did, what on-screen controls are built on.
- [Players](concepts/Players.md): several players on one machine, each with their own devices, stack and values, and a press-a-button-to-join screen.

**Extends**

- engine: [The rebinds file](extends/engine/concepts/RebindsFile.md), the player's rebinds are kept in a user file.
- mhgui: [OnScreenButton](extends/mhgui/components/OnScreenButton.md) and [OnScreenStick](extends/mhgui/components/OnScreenStick.md), canvas controls a finger works, which drive a gamepad button and stick.

[Roadmap](Roadmap.md): what is planned.

## What it needs

- The engine plugin and its input library, `moonhug:libs/input`. It reads up to 4 gamepads, each in the lowest free slot when it connects. Player 0 reads slot 0 until devices are assigned ([Players](concepts/Players.md)).
- Optional, the mhgui plugin. It adds the on-screen controls, in the plugin's `mhgui` subpackage, which builds only when the mhgui plugin is enabled.

## Project settings

Edit, Project Settings, Input. Saved in `ProjectSettings/input.json`.

| Setting | Default | What it does |
|---|---|---|
| `actions` | none | The Input Actions asset the game uses. Its foldout draws the asset's inspector in place, so the mappings are editable from Project Settings. |

## Quick start

1. Assets, Create, Input Actions, and pick it in the Input project setting.
2. Add a context named Player, an action Jump with the key `key:SPACE`, and an Axis2D action Move with W, A, S and D on Up, Left, Down and Right.
3. In code, resolve the names at start, push Player, and read the actions ([Reading actions](concepts/ReadingActions.md)). With Generate Names on, the prebuild writes the names as Odin code ([Generated names](assets/InputActions.md#generated-names)).

## Sample

`input_actions_sample` (`plugins/input_actions/samples/input_actions_sample`) is a capsule on a floor. W, A, S and D or the left stick move it, and Space or the south button makes it jump. The text at the top names the controls of the device used last, so it changes when a gamepad is picked up. An on-screen stick at the bottom left and a Jump button at the bottom right drive the gamepad's left stick and south button, so a finger on a touch screen, or the mouse, moves the capsule and makes it jump. Once they are used, the text at the top says "Device: touch". The rebinds are kept from run to run.

A second capsule, in orange, waits for a second player under the line "Press a button on another device to join" at the top right. A button on a device the first player does not hold joins a player with it: the capsule shows, that device moves it, and the line names the device. The first player keeps the device it used first, so a keyboard player and a gamepad player play together. `InputDemoJoin` (`input_demo_join.odin`) calls `player_join_heard`, joins the player, pushes Player for it and activates the capsule, and each `InputDemoPlayer` reads the actions of its `player`. The controls screen, the prompts and the on-screen controls stay the first player's.

Tab or Start opens the controls screen, a panel drawn with UiShapes and Texts over a dim rect. The on-screen controls hide while it is open.

- Two tabs, Keyboard and Mouse and Gamepad, each list the Player mappings of their device. The tab of the device used last opens first. Q and E, the shoulder buttons or a click switch them.
- A row shows the action's name and its control in a box. Up and Down or the mouse pick a row, and the picked row has an accent border. Return, the south button or a click listens for the row's new control.
- While it listens, a box says "Press a control for Jump" and nothing else reacts. Escape cancels, and so does Start on the Gamepad tab. A control of the other device, or a button for the stick's row, is refused with a line in the panel.
- A control another mapping reads opens a box such as "W is used by Move Up". Swap gives that mapping the row's old control, Cancel keeps both as they are. Left and Right or the mouse pick the button, Return presses it.
- A rebound row shows its control in the accent colour and a Reset button. Backspace or the west button resets the picked row.
- Reset all is a hold of R or the north button for 0.8 seconds, with a bar that fills as it is held. A mouse press on it resets at once. Back, Tab or Start closes the screen.
- The line under the panel names the screen's keys on the device in use.

The sample has its own Input Actions asset with two contexts and Generate Names on, so the code names its actions by the generated `Input_Demo_Actions` struct. `InputDemoActions` installs it and pushes Player. The controls screen pushes Menu over it, which takes every control, so the capsule stands while the screen is open. Each part of the screen is a component on its own object: `InputDemoScreen` opens and closes it and reads the list's keys, `InputDemoTab`, `InputDemoRow` (a pool of 8 rows), `InputDemoButton`, `InputDemoListen`, `InputDemoConflict` and `InputDemoHint` draw themselves and take their own pointer events (`input_demo_controls.odin`). The canvas has a CanvasScaler for 1920 by 1080 that matches the height, so the layout keeps its place at any window size. The scene is generated by `Tools~/gen_demo_scene.py`. Run the sample with `make play PKG=input_actions_sample:run`.

## Extending

The plugin declares no attributes and has no registries. `debug_rows()` returns the data behind the debug window, for a game's own overlay.

## Limits

- Up to 4 players and 4 gamepads.
- Shared by all players: the installed asset, the rebinds and the rebind listen, and the virtual controls, which feed player 0 only.
- Three control schemes: keyboard and mouse, gamepad, and touch for the on-screen controls. A game cannot add one.
- Raw touch positions are not controls: there is no `touch:` name. The on-screen controls drive gamepad controls, and a game reads fingers with `input.touches()`.
- The on-screen controls set their value in the pointer pass, after the actions resolve, so the actions read a finger one frame late.
- Three triggers: Down, Hold and Tap. No double tap and no chords.

## Reference

- [API reference](/docs/reference/packages/input_actions/input_actions.md) of the `input_actions` package.
