---
title: "Input Actions"
description: "An asset of mapping contexts, each with actions and the key mappings that drive them"
weight: 10
tags: ["input", "assets"]
---

An asset of mapping contexts. Assets, Create, Input Actions makes one, and the Input project setting picks the one the game uses.

## Structure

- **Generate Names**, a flag of the asset, makes the prebuild write Odin names for its actions ([Generated names](#generated-names)).
- **A mapping context** has a name, a priority, a Consume Input mode and a list of actions. Player, Vehicle, Gun and Menu are contexts ([The context stack](../concepts/ContextStack.md)).
- **An action** has a name, a value type, a Consume flag, a dead zone, a trigger with its time, and key mappings. The value types are Digital, a button, Axis1D and Axis2D. The triggers are Down, Hold and Tap, and the time is in seconds, 0 for the trigger's default ([Triggers](../concepts/Triggers.md)).
- **A key mapping** names a key and a modifier, and has a `scalar` that multiplies its value. The modifier is Whole, or Positive and Negative for an Axis1D, or Up, Down, Left and Right for an Axis2D, so four keys compose into a stick.

## Key names

Keys are named `device:name`:

| Device | Keys |
|---|---|
| `key:` | SDL scancode names, physical positions: `key:W`, `key:SPACE`, `key:LEFT_SHIFT`. |
| `mouse:` | `mouse:Left`, `mouse:Right`, `mouse:Middle`, `mouse:Back` and `mouse:Forward` (the side buttons), `mouse:Delta`, an Axis2D in pixels this frame, and `mouse:Wheel`, an Axis1D. |
| `pad:` | SDL gamepad button names: `pad:SOUTH`, `pad:NORTH`, `pad:DPAD_UP`, `pad:LEFT_SHOULDER`. `pad:LEFT_STICK` and `pad:RIGHT_STICK` are Axis2D, up positive. `pad:LEFTX`, `pad:RIGHTY`, `pad:LEFT_TRIGGER` and `pad:RIGHT_TRIGGER` are Axis1D. |

## In the editor

- The inspector has the Generate Names checkbox at the top, then one section per context, with its name, priority and Consume Input mode, and a table with one row per key mapping: the action's name, value type, Consume flag, dead zone, trigger and trigger time on its first row, then the mapping's key, modifier and scalar.
- A row under each action adds a mapping, moves the action up or down, and removes it. Each mapping row removes itself, and buttons add actions and contexts.
- The key cell opens a picker: a search over every key by device, and Listen, which takes the next key, mouse button or gamepad button pressed.
- A cell edit is one undo step of that value. An add or a remove is one step of the asset.
- The open asset reaches the running game every frame, saved or not: an edit shows in the debug window at once, and pushed contexts stay pushed. A save, or a change of the file on disk, rebuilds the runtime the same way.

## Generated names

With `generate` on, the prebuild writes Odin names for the asset, so game code names its actions by identifiers the compiler checks instead of strings. The generator is `gen/input_actions_gen.odin`.

- The file is `<asset_name_snake>_actions_generated.odin`, in the plugin that holds the asset: the nearest folder above it with `mh_plugin.json`. `InputDemo.asset` gives `input_demo_actions_generated.odin`.
- It holds a struct `<Asset_Name>_Actions` with one field per context and an `Action_Id` field per action, a constant `<ASSET_NAME>_<CONTEXT>` per context name, and a proc `<asset_name>_actions()` that resolves every action with `action_id`.
- Names are snake-cased: `ResetAll` gives `reset_all`, `Look Up` gives `look_up`. A name that is no Odin identifier after that, or two names that give the same field, stop the build with a message naming the asset.
- The file is written only when its text changes, and is removed when the asset loses `generate`. Like every `*_generated.odin` file it is not committed: the prebuild writes it on every build.
- The proc resolves by name, so it runs after the asset is installed, as `action_id` does.

```odin
_act: Input_Demo_Actions

_act = input_demo_actions()
actions.context_push(INPUT_DEMO_PLAYER)
if actions.pressed(_act.player.jump) do jump()
```
