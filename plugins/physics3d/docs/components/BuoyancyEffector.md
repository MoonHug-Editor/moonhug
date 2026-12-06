---
title: "BuoyancyEffector"
description: "Floats every dynamic body in a box of fluid: water, lava, a pool"
weight: 100
tags: ["physics3d", "components", "effectors"]
---

Floats every dynamic Rigidbody body inside a box of fluid, each fixed tick, before the physics step. Water, lava or a pool are each one BuoyancyEffector. The fluid's surface is the top of the box.

- It finds the bodies with `overlap_box` ([Queries](../concepts/Queries.md)), so it needs no collider of its own. A body is inside when one of its colliders touches the box.
- Each collider gets a lift: the fluid's `density` times the collider's volume under the surface, times gravity, upward. The lift pushes at the middle of that volume, so a floating body turns upright.
- A body heavier than `density` times its colliders' volume sinks. A lighter one floats with that share of its volume under the surface. The Rigidbody's `mass` is the body's weight.
- A Rigidbody with `use_gravity` off is not lifted.
- Box colliders and convex mesh colliders are clipped at the surface exactly. A sphere collider is cut exactly, a capsule collider as six spheres along its axis. Other shapes (a mesh collider that is not convex) take their volume from their mass and density, and the share under the surface from their bounding box. Triggers are left out.
- The drags slow a body by the share of its volume under the surface. The flow is the fluid's velocity: the linear drag pulls bodies toward it.
- Under the surface is under the box's top wherever the body touches the box: the box's sides and bottom do not cut the volume.
- Only dynamic bodies move. Its own object and the objects under it are left out. The box is in world axes, from the object's position.

## Example

```
Pool           BuoyancyEffector size 10, 4, 10
Crate          Rigidbody mass 1, BoxCollider size 1, 1, 1
Stone          Rigidbody mass 4, BoxCollider size 1, 1, 1
```

With the pool's density 2, the crate floats half under and the stone sinks.

## Properties

| Field | Default | What it does |
|---|---|---|
| `offset` | 0, 0, 0 | The box's center, from the object's position, in world axes. |
| `size` | 4, 2, 4 | The box's size, in world axes. The surface is its top. |
| `density` | 2 | The fluid's mass per cubic metre. |
| `linear_drag` | 1 | Slows each body's motion through the fluid, per second, times the share of its volume under the surface. |
| `angular_drag` | 1 | Slows each body's turning, per second, times the share of its volume under the surface. |
| `flow` | 0, 0, 0 | The fluid's velocity, in metres per second. The linear drag carries bodies along it. |
| `layers` | all | The [layers](../concepts/CollisionLayers.md) whose bodies it floats: a body is found when one of its colliders is on one of them. |

## In the editor

A selected BuoyancyEffector draws its box and an arrow from its center along the flow. In the running game, F3 draws every effector the same way.
