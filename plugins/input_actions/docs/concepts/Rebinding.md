---
title: "Rebinding"
description: "Letting the player change which control drives an action at run time: reading the mappings, listening for a control, conflicts, resets, and the list of rebinds a game saves"
weight: 30
tags: ["input", "concepts"]
---

How a game's controls screen lets the player change a control. The code is `rebind.odin`.

## The model

- The Input Actions asset holds the defaults and is never written at run time.
- A rebind replaces the control of one mapping of one action. The mapping keeps its modifier and scalar, so a rebound Up of a Move action is still Up.
- A rebind is a record over the asset: the context's name, the action's name, the mapping's index and the new control's name. An update of the game that adds or removes other actions leaves the player's rebinds in place.
- A mapping takes only a control of the same shape as its own: a key, mouse button or gamepad button for a button, an axis for an axis, a stick or the mouse delta for a stick. `rebind_set` answers `Wrong_Shape` otherwise.

## Showing the mappings

```odin
for i in 0 ..< input_actions.mapping_count(jump) {
	label := input_actions.mapping_key(jump, i) // "key:SPACE"
	changed := input_actions.mapping_rebound(jump, i)
}
```

`mapping_key` gives the control a mapping reads now, the rebound one or the asset's.

## Listening for a control

```odin
// The player clicks the row of Jump's first mapping.
input_actions.rebind_listen(jump, 0)

// Every frame while the screen is open.
if key, slot, ok := input_actions.rebind_heard(); ok {
	if key == "key:ESCAPE" do return // this game's cancel
	if len(input_actions.rebind_conflicts(slot.id, slot.mapping, key)) > 0 {
		show_conflict(slot, key)
		return
	}
	input_actions.rebind_set(slot.id, slot.mapping, key)
}
```

- `rebind_listen` waits for the next key, mouse button or gamepad button the player presses. `rebind_listen_cancel` stops it.
- While a listen waits, and until the control it heard is up again, no action answers. The press that picks a key is not also a Jump or a menu Confirm.
- `rebind_heard` gives the control once, with the mapping the listen was for. The plugin changes no mapping by itself: the game calls `rebind_set` when it accepts the control.
- A click on the game's own Cancel button is heard as `mouse:Left`. The game decides which controls mean cancel.

## Conflicts

`rebind_conflicts` lists the other mappings of the same context that read the control now. The plugin does not choose what happens: the game refuses, lets both stand, or swaps the two with a second `rebind_set`.

## Resets

- `rebind_reset(action, mapping)` gives one mapping the asset's control back.
- `rebind_reset_all()` does it for every mapping.
- `rebind_set` with the asset's own control is a reset of that mapping.

## Saving

The plugin keeps the rebinds in memory and reads and writes no file.

- With the engine plugin installed, they are kept in a user file with no code in the game ([The rebinds file](../extends/engine/concepts/RebindsFile.md)).
- A game that keeps its own save data uses the list: `rebinds()` gives the records, `rebinds_apply(list)` takes them back, and `rebinds_version()` goes up with every change, so the game knows when to write.
- A record that fits no mapping of the asset (the action is gone, the control is unknown) is kept and changes nothing.
- In the editor the rebinds end with Play, as the pushed contexts do.
