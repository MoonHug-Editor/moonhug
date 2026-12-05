---
title: "PointEffector"
description: "Pushes every dynamic body in a sphere away from a point or pulls it in: a magnet, a gravity well, a repulsor"
weight: 110
tags: ["physics3d", "components", "effectors"]
---

Pushes every dynamic Rigidbody body inside a sphere away from the object's position, or pulls it in, each fixed tick, before the physics step. A magnet, a gravity well or a repulsor is one PointEffector.

- It finds the bodies with `overlap_sphere` ([Queries](../concepts/Queries.md)), so it needs no collider of its own. A body is inside when one of its colliders touches the sphere.
- The force points along the line from the object's position to the body's position. A body right on the center gets the drag only.
- Only dynamic bodies move. Static and kinematic bodies are left alone.
- Its own object and the objects under it are left out. Triggers are left out, as for every query.
- A body is pushed once per tick, however many of its colliders touch the sphere.

## Example

```
Planet         PointEffector radius 6, force -30, falloff Linear
Rock           Rigidbody use_gravity off, SphereCollider
```

The rock falls toward the planet, faster the closer it gets.

## Properties

| Field | Default | What it does |
|---|---|---|
| `radius` | 1 | The sphere's radius, around the object's position. |
| `force` | -10 | Newtons on each body inside. Positive pushes away from the center, negative pulls in. |
| `falloff` | Constant | `Constant` is the same force everywhere inside. `Linear` is the full force at the center, down to 0 at the radius. |
| `drag` | 0 | Slows each body inside, per second, as a Rigidbody's linear damping does. 0 is none. A drag at or above the tick rate stops a body in one tick. |
| `layers` | all | The [layers](../concepts/CollisionLayers.md) whose bodies it pushes: a body is pushed when one of its colliders is on one of them. |

## In the editor

A selected PointEffector draws its sphere and arrows that point out when it pushes and in when it pulls. In the running game, F3 draws every effector the same way.
