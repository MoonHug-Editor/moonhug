---
title: "PlatformEffector2D"
description: "Makes the colliders on its object one-way: bodies pass through from below and land on top"
weight: 100
tags: ["physics2d", "components", "effectors"]
---

Makes the colliders on its object one-way. A body that comes from below passes through, and a body that comes from above lands on top. Jump-through floors and ledges are a collider with a PlatformEffector2D.

- Every collider on the same object is one-way while the effector is enabled. Colliders on other objects, child objects included, stay solid.
- Up is the object's up, turned by its z rotation. A platform turned 180 degrees lets bodies fall through and stops them from below.
- A contact holds when it pushes the body out of the platform within `surface_arc` around up. The rest of the platform lets bodies through.
- A body that is moving up through the platform passes it even past the middle. A body that lands fast sinks in for a step and is held. A body that stops inside a platform is pushed out on top.
- A moving platform (a kinematic body) works the same: the rule reads the body's velocity against the platform's.
- A Rigidbody2D with `continuous` on lands on a platform from above and passes through from below.
- A [CharacterController2D](CharacterController2D.md) keeps the same rule: it jumps up through a platform and lands on it, and walks through its sides. Moving down onto a platform, it stops on top even from a fast fall. A controller whose jump ends inside a platform falls on through.

## Example

```
Ground         BoxCollider2D
Ledge          BoxCollider2D size 4, 0.2, PlatformEffector2D
Player         Rigidbody2D, CapsuleCollider2D
```

The player jumps up through the ledge from below and stands on it.

## Properties

| Field | Default | What it does |
|---|---|---|
| `surface_arc` | 180 | Degrees around the object's up in which contacts hold. 180 is the top half. A smaller arc lets bodies slip in from the sides. |

## In the editor

A selected PlatformEffector2D draws an arrow along its up and its surface arc around the object's position. In the running game, F3 draws every effector the same way.
