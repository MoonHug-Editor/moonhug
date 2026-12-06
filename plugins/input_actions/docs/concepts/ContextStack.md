---
title: "The context stack"
description: "How pushed mapping contexts stack by priority, which context answers for a key, and what a context consumes from the ones below"
weight: 20
tags: ["input", "concepts"]
---

Which mapping context answers for a key.

## Pushing and popping

- Nothing resolves until a context is pushed.
- `context_push(name)` and `context_pop(name)` keep a stack ordered by priority, and a later push sits above an earlier one of the same priority.
- The game pushes Player at start, Vehicle when the player enters a car, Menu when a menu opens, and pops them on the way out. Nothing re-enables the context below, because it was never disabled.
- A popped context's actions read as released and zero.

## Held controls at a push or pop

- A control held at a push drives none of the pushed context's Digital actions until it is up. The key that opens a menu does not also press the menu's action on the same key, so one key opens and closes it.
- A control held at a pop drives none of the Digital actions below until it is up, when the popped context took it from them. The key that closes the menu does not also press the gameplay action on that key.
- Axis1D and Axis2D actions read a held control at once. A stick held while a Vehicle context is pushed keeps steering.
- `context_push(name, ignore_held = false)` and `context_pop(name, ignore_held = false)` turn this off, so a held control answers at once.
- Each player has its own stack. `context_push`, `context_pop`, `context_pushed` and `contexts_pushed` take a trailing `player`, player 0 by default, and a context pushed for one player changes nothing for another ([Players](Players.md)).

## Who answers

For each key the highest pushed context that maps it answers. What a context takes from the contexts below is its Consume Input mode:

- **All** takes every key. A Menu context on top blocks all gameplay input.
- **Listed** takes only the keys of its actions marked Consume. A Gun context pushed over Player takes Fire's key and leaves movement to Player.
