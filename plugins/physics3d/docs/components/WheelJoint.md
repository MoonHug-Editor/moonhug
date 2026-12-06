---
title: "WheelJoint"
description: "Holds a wheel to its chassis: it spins freely about its axle, rides a spring along the suspension axis, steers about it and can be driven by a motor"
weight: 74
tags: ["physics3d", "components", "joints"]
---

Holds the Rigidbody on its object, a wheel, to a chassis. The wheel spins freely about its axle, rides a spring along the suspension axis and steers about it ([Joints](../concepts/Joints.md)). The joint goes on the wheel, and `connected` is the chassis.

## Example

```
Car            Rigidbody, BoxCollider size 1.6, 0.5, 3
Front Left     Rigidbody, SphereCollider radius 0.4, WheelJoint connected Car, use_steering, steer_angle 20
Back Left      Rigidbody, SphereCollider radius 0.4, WheelJoint connected Car, use_motor, motor_speed 720, max_motor_torque 300
```

The back wheel drives the car toward +Z at two turns a second, and the front wheel is turned 20 degrees about the suspension axis. Game code steers by setting `steer_angle`.

## Properties

| Field | Default | What it does |
|---|---|---|
| `connected` | none | The chassis. None holds the wheel to the world. |
| `anchor` | 0, 0, 0 | The wheel's center, in the object's own space. |
| `axis` | 1, 0, 0 | The axle the wheel spins about, in the object's own space. |
| `suspension_axis` | 0, 1, 0 | The direction the suspension moves along and the wheel steers about, in the object's own space. Only its part across the axle counts. |
| `enable_collision` | off | The wheel and the chassis collide with each other. |
| `spring_frequency` | 4 | How stiff the suspension is, in hertz. 0: the wheel slides freely along the suspension axis. |
| `damping_ratio` | 0.7 | How fast the suspension stops bouncing: 0 never, 1 without overshooting. |
| `use_limits` | off | Keeps the suspension between `lower_translation` and `upper_translation`. |
| `lower_translation`, `upper_translation` | -0.25, 0.25 | The suspension travel each way, in meters from where the joint was built. |
| `use_motor` | off | Spins the wheel at `motor_speed`. |
| `motor_speed` | 0 | Degrees per second, counterclockwise seen from where the axle points. |
| `max_motor_torque` | 10000 | The most torque the motor applies, in newton-meters. |
| `use_steering` | off | Off: the wheel points the way it was built. On: it turns about the suspension axis toward `steer_angle`. |
| `steer_angle` | 0 | Degrees from the way the wheel was built, counterclockwise seen from where the suspension axis points. |
| `max_steering_torque` | 10000 | The most torque the steering applies, in newton-meters. |
| `break_force`, `break_torque` | 0 | The force and torque above which the joint breaks. 0 never breaks. |

## In the editor

A selected wheel joint draws a ring around the axle, an arrow along the suspension axis and a line to the chassis.
