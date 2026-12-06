---
title: "BallJoint"
description: "Holds a body to another or to the world at a point it turns about any way, within a cone and a twist when limited"
weight: 76
tags: ["physics3d", "components", "joints"]
---

Holds the Rigidbody on its object to another body, or to the world, at a pivot both share. The body turns about the pivot any way, like a ball in a socket ([Joints](../concepts/Joints.md)).

## Example

```
Lamp           Rigidbody, SphereCollider, BallJoint anchor 0, 2, 0, axis 0, 1, 0
Arm            Rigidbody, CapsuleCollider, BallJoint connected Body, anchor 0, 0.5, 0, axis 0, 1, 0, use_cone_limit, cone_angle 60, use_twist_limit, lower_twist_angle -30, upper_twist_angle 30
```

The lamp swings any way from a point 2 meters above it. The arm swings 60 degrees at most from the way it was built and twists 30 degrees each way.

## Properties

| Field | Default | What it does |
|---|---|---|
| `connected` | none | The other Rigidbody. None holds the object to a point in the world. |
| `anchor` | 0, 0, 0 | The pivot, in the object's own space. |
| `axis` | 0, 1, 0 | The center line of the cone and the axis of the twist, in the object's own space. |
| `enable_collision` | off | The two bodies collide with each other. |
| `use_cone_limit` | off | Keeps the axis within `cone_angle` of where it was when the joint was built. |
| `cone_angle` | 45 | Degrees, 0 to 180. |
| `use_twist_limit` | off | Keeps the turn about the axis between `lower_twist_angle` and `upper_twist_angle`. |
| `lower_twist_angle`, `upper_twist_angle` | -45, 45 | Degrees from the angle at which the joint was built. |
| `spring_frequency` | 0 | How stiffly the body springs back to the turn it was built at, in hertz. 0 is no spring. |
| `damping_ratio` | 0 | How fast the spring stops swinging: 0 never, 1 without overshooting. |
| `break_force`, `break_torque` | 0 | The force and torque above which the joint breaks. 0 never breaks. |

## In the editor

A selected ball joint draws a ring at its pivot around the axis, an arrow along the axis, and a line to its connected body.
