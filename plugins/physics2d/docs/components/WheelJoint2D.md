---
title: "WheelJoint2D"
description: "Holds a 2D wheel to its chassis: it turns freely, rides a spring along the suspension axis and can be driven by a motor"
weight: 74
tags: ["physics2d", "components", "joints"]
---

Holds the Rigidbody2D on its object, a wheel, to a chassis. The wheel turns freely about its center and rides a spring along the suspension axis ([Joints](../concepts/Joints.md)). The joint goes on the wheel, and `connected` is the chassis.

## Example

```
Car            Rigidbody2D, BoxCollider2D size 3, 0.6
Front Wheel    Rigidbody2D, CircleCollider2D radius 0.4, WheelJoint2D connected Car, use_motor, motor_speed -720, max_motor_torque 200
Back Wheel     Rigidbody2D, CircleCollider2D radius 0.4, WheelJoint2D connected Car
```

The front wheel drives the car to the right at two turns a second. Both wheels bounce on 4 hertz springs.

## Properties

| Field | Default | What it does |
|---|---|---|
| `connected` | none | The chassis. None holds the wheel to the world. |
| `anchor` | 0, 0 | The wheel's center, in the object's own space. |
| `axis` | 0, 1 | The direction the suspension moves along, in the object's own space. |
| `enable_collision` | off | The wheel and the chassis collide with each other. |
| `spring_frequency` | 4 | How stiff the suspension is, in hertz. 0: the wheel slides freely along the axis. |
| `damping_ratio` | 0.7 | How fast the suspension stops bouncing: 0 never, 1 without overshooting. |
| `use_limits` | off | Keeps the suspension between `lower_translation` and `upper_translation`. |
| `lower_translation`, `upper_translation` | -0.25, 0.25 | The suspension travel each way, in meters from where the joint was built. |
| `use_motor` | off | Turns the wheel at `motor_speed`. |
| `motor_speed` | 0 | Degrees per second, counterclockwise. |
| `max_motor_torque` | 10000 | The most torque the motor applies, in newton-meters. |
| `break_force`, `break_torque` | 0 | The force and torque above which the joint breaks. 0 never breaks. |

## In the editor

A selected wheel joint draws a ring at the wheel's center, an arrow along the suspension axis and a line to the chassis.
