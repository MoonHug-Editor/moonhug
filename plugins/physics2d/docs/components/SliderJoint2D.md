---
title: "SliderJoint2D"
description: "Holds a 2D body to another or to the world so it slides along an axis without turning, with limits, a motor and a spring"
weight: 72
tags: ["physics2d", "components", "joints"]
---

Holds the Rigidbody2D on its object to another body, or to the world, so it slides along an axis and does not turn relative to it ([Joints](../concepts/Joints.md)).

## Example

```
Lift           Rigidbody2D, BoxCollider2D size 2, 0.2, SliderJoint2D axis 0, 1, use_limits, lower_translation 0, upper_translation 3, use_motor, motor_speed 1, max_motor_force 500
Piston         Rigidbody2D, BoxCollider2D, SliderJoint2D connected Engine, axis 1, 0, spring_frequency 3, damping_ratio 0.3
```

The lift rises 3 meters at a meter a second and stops. The piston slides along its engine and springs back to where it started.

## Properties

| Field | Default | What it does |
|---|---|---|
| `connected` | none | The other Rigidbody2D. None holds the object to the world. |
| `anchor` | 0, 0 | A point on the axis, in the object's own space. |
| `axis` | 1, 0 | The direction the object slides along, in its own space. |
| `enable_collision` | off | The two bodies collide with each other. |
| `use_limits` | off | Keeps the slide between `lower_translation` and `upper_translation`. |
| `lower_translation`, `upper_translation` | -1, 1 | The slide allowed each way, in meters from where the joint was built. |
| `use_motor` | off | Slides the body at `motor_speed`. |
| `motor_speed` | 0 | Meters per second along the axis. |
| `max_motor_force` | 10000 | The most force the motor applies, in newtons. |
| `spring_frequency` | 0 | How stiffly the body springs back to where the joint was built, in hertz. 0 is no spring. |
| `damping_ratio` | 0 | How fast the spring stops swinging: 0 never, 1 without overshooting. |
| `break_force`, `break_torque` | 0 | The force and torque above which the joint breaks. 0 never breaks. |

- A limit is soft: a motor far stronger than the body's weight pushes it a little past. Set `max_motor_force` to what the body needs.

## In the editor

A selected slider draws a ring at its anchor and an arrow along its axis, from the lower to the upper limit when it has limits.
