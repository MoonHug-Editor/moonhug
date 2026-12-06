---
title: "Triggers"
description: "When an action counts as down: while its control is actuated, after a hold, or on a short tap, and the progress of a hold for a fill ring"
weight: 50
tags: ["input", "concepts"]
---

When an action counts as down. The code is `_trigger_apply` in `input_actions.odin`.

## The three triggers

Each action has a `trigger` and a `trigger_time` in seconds. A trigger applies to the action's down state after its mappings are combined. A Digital action is actuated while any of its mappings is down, an axis while its value is past the dead zone.

| Trigger | Down | Pressed | Released | Value |
|---|---|---|---|---|
| Down (default) | while actuated | the first frame actuated | the first frame not | the combined value |
| Hold | once actuated for `trigger_time` without a break | the frame the hold completes | the frame the control goes up after it | zero until the hold completes |
| Tap | the one frame the control goes up within `trigger_time` of going down | that frame | the next frame | the last value while actuated, on that frame |

- `trigger_time` 0 reads as 0.4 seconds for Hold and 0.2 seconds for Tap.
- A Hold released early gives nothing. A Tap held longer than its time gives nothing.
- `progress(id)` reads 0..1 of the way to a Hold while its control is actuated, 1 once the hold is done, and 0 otherwise and for the other triggers. It is meant for a fill ring. `progress_fixed(id)` is its tick twin.

```odin
if input_actions.pressed(reset_all) do reset_everything()
ring_fill(input_actions.progress(reset_all))
```

## Time and views

- Time comes from the `dt` of `actions_resolve_frame` and `actions_resolve_fixed`. The frame view and the fixed view keep separate timers, as they keep separate values.
- A trigger counts from the first resolve that sees the control actuated: there the time held is 0, and each later resolve adds its `dt`.
- A context popped while a hold is in progress resets the timer. A context pushed over it that takes every mapping of the action resets it too, and a press it covers is no tap.
