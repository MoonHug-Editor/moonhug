---
title: "AreaEffector2D"
description: "Pushes every dynamic body in a box with one force: wind, a current, a conveyor area"
weight: 100
tags: ["physics2d", "components", "effectors"]
---

Pushes every dynamic Rigidbody2D body inside a box with one force, each fixed tick, before the physics step. Wind, a water current or a conveyor area are each one AreaEffector2D.

- It finds the bodies with `overlap_box` ([Queries](../concepts/Queries.md)), so it needs no collider of its own. A body is inside when one of its colliders touches the box.
- Only dynamic bodies move. Static and kinematic bodies are left alone.
- The box is in world axes, from the object's position: the object's rotation and scale do not turn or size it.
- Its own object and the objects under it are left out. Triggers are left out, as for every query.
- A body is pushed once per tick, however many of its colliders touch the box.

## Example

```
Ground         BoxCollider2D
Crate          Rigidbody2D, BoxCollider2D
Wind           AreaEffector2D size 1, 1, force 0, 10
```

The crate rises while it is in the wind's box and falls again above it.

## Properties

| Field | Default | What it does |
|---|---|---|
| `offset` | 0, 0 | The box's center, from the object's position, in world axes. |
| `size` | 1, 1 | The box's size, in world axes. |
| `force` | 0, 10 | Newtons on each body inside, in world axes. A heavier body speeds up less. |
| `drag` | 0 | Slows each body inside, per second, as a Rigidbody2D's linear damping does. 0 is none. A drag at or above the tick rate stops a body in one tick. |
| `layers` | all | The [layers](../concepts/CollisionLayers.md) whose bodies it pushes: a body is pushed when one of its colliders is on one of them. |

## In the editor

A selected AreaEffector2D draws its box and an arrow from its center along the force. In the running game, F3 draws every effector the same way.
