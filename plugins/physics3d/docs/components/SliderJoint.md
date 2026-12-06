---
title: "SliderJoint"
description: "Holds a body to another or to the world so it slides along an axis without turning, with limits, a motor and a spring"
weight: 72
tags: ["physics3d", "components", "joints"]
---

Holds the Rigidbody on its object to another body, or to the world, so it slides along an axis and does not turn relative to it ([Joints](../concepts/Joints.md)).

## Example

```
Lift           Rigidbody, BoxCollider size 2, 0.2, 2, SliderJoint axis 0, 1, 0, use_limits, lower_translation 0, upper_translation 3, use_motor, motor_speed 1, max_motor_force 5000
Drawer         Rigidbody, BoxCollider, SliderJoint connected Desk, axis 0, 0, 1, use_limits, lower_translation 0, upper_translation 0.4
```

The lift rises 3 meters at a meter a second and stops. The drawer slides out of its desk 40 centimeters at most.

## Properties

| Field | Default | What it does |
|---|---|---|
| `connected` | none | The other Rigidbody. None holds the object to the world. |
| `anchor` | 0, 0, 0 | A point on the axis, in the object's own space. |
| `axis` | 1, 0, 0 | The direction the object slides along, in its own space. |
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

A selected slider draws a cross at its anchor and an arrow along its axis, from the lower to the upper limit when it has limits.
