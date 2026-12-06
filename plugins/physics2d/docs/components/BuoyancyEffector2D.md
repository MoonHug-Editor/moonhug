---
title: "BuoyancyEffector2D"
description: "Floats every dynamic body in a box of fluid: water, lava, a pool"
weight: 100
tags: ["physics2d", "components", "effectors"]
---

Floats every dynamic Rigidbody2D body inside a box of fluid, each fixed tick, before the physics step. Water, lava or a pool are each one BuoyancyEffector2D. The fluid's surface is the top of the box.

- It finds the bodies with `overlap_box` ([Queries](../concepts/Queries.md)), so it needs no collider of its own. A body is inside when one of its colliders touches the box.
- Each collider gets a lift: the fluid's `density` times the collider's area under the surface, times gravity, upward. The lift pushes at the middle of that area, so a floating body turns upright.
- A body heavier than `density` times its colliders' area sinks. A lighter one floats with that share of its area under the surface. A Rigidbody2D's `mass` is the body's weight, unless `use_auto_mass` takes it from the colliders' density.
- The body's gravity scale scales the lift too: a body that ignores gravity is not lifted.
- Box and polygon colliders are measured exactly, circle and capsule colliders as 16-sided polygons. Edge colliders have no area and get no lift. Triggers are left out.
- The drags slow a body by the share of its area under the surface. The flow is the fluid's velocity: the linear drag pulls bodies toward it.
- Under the surface is under the box's top wherever the body touches the box: the box's sides and bottom do not cut the area.
- Only dynamic bodies move. Its own object and the objects under it are left out. The box is in world axes, from the object's position.

## Example

```
Pool           BuoyancyEffector2D size 10, 4
Crate          Rigidbody2D mass 1, BoxCollider2D size 1, 1
Stone          Rigidbody2D mass 4, BoxCollider2D size 1, 1
```

With the pool's density 2, the crate floats half under and the stone sinks.

## Properties

| Field | Default | What it does |
|---|---|---|
| `offset` | 0, 0 | The box's center, from the object's position, in world axes. |
| `size` | 4, 2 | The box's size, in world axes. The surface is its top. |
| `density` | 2 | The fluid's mass per square metre. |
| `linear_drag` | 1 | Slows each body's motion through the fluid, per second, times the share of its area under the surface. |
| `angular_drag` | 1 | Slows each body's turning, per second, times the share of its area under the surface. |
| `flow` | 0, 0 | The fluid's velocity, in metres per second. The linear drag carries bodies along it. |
| `layers` | all | The [layers](../concepts/CollisionLayers.md) whose bodies it floats: a body is found when one of its colliders is on one of them. |

## In the editor

A selected BuoyancyEffector2D draws its box and an arrow from its center along the flow. In the running game, F3 draws every effector the same way.
