---
title: "Players"
description: "Several players on one machine, each with their own devices: joining, a press-a-button-to-join screen, and the player parameter of the reads"
weight: 70
tags: ["input", "multiplayer", "concepts"]
---

Several players on one machine, each with their own devices: local multiplayer. The code is `player.odin`.

## One player by default

- Player 0 always exists. A game that never joins a player reads the keyboard, the mouse and gamepad slot 0 for it, and needs no code for players.
- The gamepad slots come from `moonhug:libs/input`: up to 4 pads, each in the lowest free slot when it connects.
- While only player 0 plays, the pad of the lowest other slot moves into slot 0 when slot 0's pad disconnects, so a one-player game keeps reading the pad left. Once a second player joins, every pad keeps its slot until it disconnects, so no player's pad moves to another player. The plugin sets this with `input.gamepad_slots_pinned`.
- Every read and every stack proc takes a trailing `player`, player 0 by default: `pressed(jump)` is `pressed(jump, 0)`.

## What each player has

- Its own [context stack](ContextStack.md): `context_push("Player", p)` pushes for player `p` only, and a Menu on one player's stack takes nothing from another's.
- Its own action values, in the frame and the tick, and its own [trigger](Triggers.md) timers.
- Its own active [control scheme](ControlSchemes.md), from the devices it holds, so `prompt(jump, allocator, p)` names the button of that player's device.
- Its own devices: a control read for a player comes only from them. A player with gamepad slot 1 reads `pad:SOUTH` from slot 1, and a key from nowhere.

## Joining and leaving

```odin
// The devices a player reads: the keyboard and mouse, and a gamepad slot or -1.
two := input_actions.player_join({gamepad = 1})
input_actions.context_push("Player", two)
if input_actions.pressed(jump, two) do hero_jump(heroes[two])
input_actions.player_leave(two)
```

- `player_join(devices)` joins the lowest player not joined and gives it the devices. It panics past `MAX_PLAYERS` (4).
- The first join takes the new player's devices from player 0, which keeps the others of its defaults: a gamepad player joining leaves player 0 the keyboard and mouse.
- `player_devices_set(p, devices)` gives a player other devices. For player 0 it ends the defaults: from then on player 0 reads only what it was given.
- `player_leave(p)` pops the player's contexts, its actions read as released and zero, and its place is free for the next join. Player 0 never leaves.
- `player_joined(p)`, `player_count()` and `player_devices(p)` read the players.
- A slot past the input library's 4, or below -1, panics. Two players may share a device: both then read it.
- When Play ends, every player but player 0 leaves and player 0 is back on its defaults.

## A press-a-button-to-join screen

```odin
@(comp_update={component=Lobby})
comp_update_Lobby :: proc(dt: f32, l: ^Lobby) {
	if devices, ok := input_actions.player_join_heard(); ok {
		p := input_actions.player_join(devices)
		input_actions.context_push("Player", p)
	}
}
```

- `player_join_heard()` reports a device on which a button went down in this frame and that no joined player holds: a key or a mouse button for the keyboard and mouse, a button for a gamepad slot. It reports a held button once, on the frame it goes down.
- Before any join, player 0 holds the one of its default devices it used first. A keyboard player and a gamepad player can play together whichever starts.
- Once a second player has joined, or `player_devices_set(0, ...)` was called, player 0 holds only its own devices.
- The press that asks to join is also a press for the player that read the device until then: with the defaults, the first south button on slot 0 is also player 0's Jump for that frame.

## Shared by all players

- The installed Input Actions asset: every player reads the same actions.
- The [rebinds](Rebinding.md) and the rebind listen. A listen hears every device and silences every player's actions.
- The [virtual controls](VirtualControls.md): they feed player 0 only, and only player 0's scheme becomes Touch.
