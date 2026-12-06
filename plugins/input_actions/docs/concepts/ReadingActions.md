---
title: "Reading actions"
description: "Resolving action names once, and reading the frame's and the tick's values: down, pressed, released and axis values"
weight: 10
tags: ["input", "concepts"]
---

How game code reads actions. The code is `input_actions.odin`.

## Resolve once, read every frame

```odin
import "moonhug:packages/input_actions"

jump, move: input_actions.Action_Id

@(phase={key=EngineInit, order=100})
my_init :: proc() {
	jump = input_actions.action_id("Player", "Jump")
	move = input_actions.action_id("Player", "Move")
	input_actions.context_push("Player")
}

@(comp_fixed_update={component=Hero})
comp_fixed_update_Hero :: proc(dt: f32, h: ^Hero) {
	if input_actions.pressed_fixed(jump) do hero_jump(h)
	dir := input_actions.value2_fixed(move)
}
```

`action_id` panics on a name the asset lacks, so a typo stops the game at launch instead of reading nothing.

## Generated names

An asset with Generate Names on gets a generated struct of its actions and a constant per context, in the plugin that holds it ([Generated names](../assets/InputActions.md#generated-names)). A typo is then a compile error, and a renamed action breaks the build where it is used.

```odin
_act: Input_Demo_Actions

@(phase={key=EngineInit, order=100})
my_init :: proc() {
	_act = input_demo_actions()
	input_actions.context_push(INPUT_DEMO_PLAYER)
}

@(comp_fixed_update={component=Hero})
comp_fixed_update_Hero :: proc(dt: f32, h: ^Hero) {
	if input_actions.pressed_fixed(_act.player.jump) do hero_jump(h)
}
```

## Frame and tick values

- `down`, `pressed`, `released`, `value` and `value2` are the frame's values, resolved before every `@(update)`.
- The `_fixed` twins are the tick's values, resolved before every `@(fixed_update)` from the input library's fixed view, so a tap between two ticks still reads as one press.
- `pressed` and `released` are edges of the action's own down state. A Digital action is down while any of its mappings is. An axis is down while its value is not zero.
- An action's trigger can make it down only after a hold or on a short tap, and `progress` reads how far a hold is ([Triggers](Triggers.md)).
- An action's dead zone zeroes small values: an Axis1D below it in size, an Axis2D below it in length. Above it the value grows from zero and still reaches 1, so a stick leaving the dead zone does not jump.

## Players

Every read takes a trailing `player`, player 0 by default: `pressed(jump, p)` and `value2_fixed(move, p)` read player `p`'s values, from that player's devices only ([Players](Players.md)). A game with one player leaves it out.
