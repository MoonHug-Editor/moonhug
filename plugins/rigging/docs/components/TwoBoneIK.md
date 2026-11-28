---
title: "TwoBoneIK"
description: "Turns the two bones of a limb so its end reaches a target: a hand on a handle, a foot on a step"
weight: 10
tags: ["rigging", "components"]
---

Turns the two bones of a limb so the limb's end reaches a target. The limb is three joints: the root (a shoulder, a hip), the middle (an elbow, a knee) and the tip (a hand, a foot).

## Example

```
Character          Animation, Skeleton (... upperarm_r, lowerarm_r, hand_r ...),
                   TwoBoneIK limb Right Arm, target Handle, hint Elbow Hint
Handle
Elbow Hint
```

While the game runs the right hand stays on Handle, wherever the animation would put it. The elbow points toward Elbow Hint. The arm's three bones are found from their names ([Humanoid roles](../Humanoid.md)).

A limb of plain objects has `tip` set instead:

```
Crane              TwoBoneIK tip Hook, target Crate
└── Boom
    └── Jib
        └── Hook
Crate
```

## Properties

| Field | Default | What it does |
|---|---|---|
| `skeleton` | none | The Skeleton the limb's bones are in. None takes the one on this object, else the nearest one above it. |
| `limb` | Custom | Which limb of the skeleton: Left Arm, Right Arm, Left Leg or Right Leg, found by role. Custom takes `tip_bone`. |
| `tip_bone` | empty | With `limb` Custom: the name of the bone at the limb's end. The two bones above it are the limb. A dropdown of the bones of `skeleton` when it is set, else of the Skeleton on this object or the nearest one above it. |
| `tip` | none | For a limb of objects: its end. Set, the limb is objects and the three fields above are not used. |
| `mid` | none | For a limb of objects: the middle joint. None is the tip's parent. |
| `root` | none | For a limb of objects: the first joint. None is the middle joint's parent. |
| `target` | none | The object the tip goes to. None leaves the pose alone. |
| `hint` | none | The object the middle joint bends toward. None keeps the side the limb is already bent to. |
| `weight` | 1 | 0 is the pose as it was, 1 the solved pose, between is a blend. |
| `match_rotation` | off | On, the tip also takes the target's rotation. |

## Behavior

- The two bones keep their lengths. Only the root's and the middle joint's rotations change, and the tip's with `match_rotation`.
- A target further away than the limb is long leaves the limb straight toward it.
- The solve runs in the late update while the game runs, after animation. The animation writes the pose again next frame, so `weight` 0 gives the animated pose back at once.
- The component can sit on any object. On or under the object that carries the Skeleton it finds the skeleton itself. Anywhere else, set `skeleton`.
- A limb the skeleton has no bones for, or a `tip_bone` it does not have, leaves the pose alone.
- On a Skeleton the solve writes the skeleton's pose. An object that follows a bone through a BoneAttachment, and the skinned mesh, get the solved pose in the same frame.
- Selected, it draws the two bones, a line from the tip to the target and a dashed line from the middle joint to the hint.

## From code

```odin
import "moonhug:packages/rigging"

// Let go of the handle over a quarter of a second.
_, ik := engine.transform_get_comp(character, rigging.TwoBoneIK)
ik.weight = max(ik.weight - dt * 4, 0)

// Solve now, for a target moved after the late update.
rigging.two_bone_apply(ik)
```

`rigging.two_bone_solve` is the solve on bare points, for code with its own joints. `rigging.two_bone_points(ik)` gives the limb's three joints in the world, for a limb of bones or of objects.
