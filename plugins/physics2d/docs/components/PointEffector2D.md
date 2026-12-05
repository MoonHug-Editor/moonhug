---
title: "PointEffector2D"
description: "Pushes every dynamic body in a circle away from a point or pulls it in: a magnet, a gravity well, a repulsor"
weight: 110
tags: ["physics2d", "components", "effectors"]
---

Pushes every dynamic Rigidbody2D body inside a circle away from the object's position, or pulls it in, each fixed tick, before the physics step. A magnet, a gravity well or a repulsor is one PointEffector2D.

- It finds the bodies with `overlap_circle` ([Queries](../concepts/Queries.md)), so it needs no collider of its own. A body is inside when one of its colliders touches the circle.
- The force points along the line from the object's position to the body's position. A body right on the center gets the drag only.
- Only dynamic bodies move. Static and kinematic bodies are left alone.
- Its own object and the objects under it are left out. Triggers are left out, as for every query.
- A body is pushed once per tick, however many of its colliders touch the circle.

## Example

```
Planet         PointEffector2D radius 6, force -30, falloff Linear
Rock           Rigidbody2D gravity_scale 0, CircleCollider2D
```

The rock falls toward the planet, faster the closer it gets.

## Properties

| Field | Default | What it does |
|---|---|---|
| `radius` | 1 | The circle's radius, around the object's position. |
| `force` | -10 | Newtons on each body inside. Positive pushes away from the center, negative pulls in. |
| `falloff` | Constant | `Constant` is the same force everywhere inside. `Linear` is the full force at the center, down to 0 at the radius. |
| `drag` | 0 | Slows each body inside, per second, as a Rigidbody2D's linear damping does. 0 is none. A drag at or above the tick rate stops a body in one tick. |
| `layers` | all | The [layers](../concepts/CollisionLayers.md) whose bodies it pushes: a body is pushed when one of its colliders is on one of them. |

## In the editor

A selected PointEffector2D draws its circle and arrows that point out when it pushes and in when it pulls. In the running game, F3 draws every effector the same way.
