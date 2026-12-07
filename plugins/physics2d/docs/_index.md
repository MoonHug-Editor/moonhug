---
title: "physics2d"
description: "2D physics on box2d: Rigidbody2D, five collider shapes, joints, effectors, physics materials, collision layers and polled contact events"
tags: ["physics2d", "plugin"]
---

The physics2d plugin simulates 2D physics with box2d. Add a Rigidbody2D and colliders to objects, press Play, and the plugin builds box2d bodies from them and steps them on the engine's fixed tick. The editor never simulates: bodies exist only while the game runs. Bodies move in the XY plane and turn around Z, and 1 world unit is 1 metre, 100 pixels of a sprite at the default pixels per unit.

## What it adds

**Components**

- [Rigidbody2D](components/Rigidbody2D.md) makes an object a simulated body.
- [CharacterController2D](components/CharacterController2D.md) moves an object by code without going through colliders: walls, slopes, steps, ground.
- [Physics2DRaycaster](components/Physics2DRaycaster.md) lets the pointer reach colliders, so an object is clicked like a UI node.
- [BoxCollider2D](components/BoxCollider2D.md), [CircleCollider2D](components/CircleCollider2D.md) and [CapsuleCollider2D](components/CapsuleCollider2D.md): primitive shapes.
- [PolygonCollider2D](components/PolygonCollider2D.md): any simple polygon, concave included, taken from a sprite's outline when it has one.
- [EdgeCollider2D](components/EdgeCollider2D.md): an open line, for ground.
- [HingeJoint2D](components/HingeJoint2D.md), [SliderJoint2D](components/SliderJoint2D.md), [WheelJoint2D](components/WheelJoint2D.md), [DistanceJoint2D](components/DistanceJoint2D.md) and [FixedJoint2D](components/FixedJoint2D.md): joints between two bodies or a body and the world.
- [AreaEffector2D](components/AreaEffector2D.md) and [PointEffector2D](components/PointEffector2D.md): areas that push the bodies inside, in one direction or toward and away from a point.
- [BuoyancyEffector2D](components/BuoyancyEffector2D.md): a box of fluid that floats the bodies inside, slows them and carries them along its flow.
- [PlatformEffector2D](components/PlatformEffector2D.md): makes the colliders on its object one-way, so bodies jump up through and land on top.

**Assets**

- [Physics Material 2D](assets/PhysicsMaterial2D.md): friction, bounciness and how they combine.
- [Physics 2D Layers](assets/Physics2DLayers.md): the layer names and which layers collide.

**Concepts**

- [Bodies](concepts/Bodies.md): how components become box2d bodies, the fixed step, and contact events.
- [Collision layers](concepts/CollisionLayers.md): which colliders collide, with the matrix and per-object overrides.
- [Joints](concepts/Joints.md): how a joint is built, which fields stay live, and how it breaks.
- [Queries](concepts/Queries.md): what a ray hits, with `raycast`.

**Extends**

- sprites: [Sprite outline](extends/sprites/concepts/SpriteOutline.md), a PolygonCollider2D on a sprite starts as its outline.

[Roadmap](Roadmap.md): nothing planned right now.

## What it needs

- The engine plugin. box2d is Odin's `vendor:box2d` and needs no install.
- Optional, the sprites plugin. A PolygonCollider2D added to a sprite then starts as the outline of its opaque pixels. That part lives in the plugin's `sprites` subpackage ([Plugins](/docs/core/Plugins.md)).

## Project settings

Edit, Project Settings, Physics 2D. Saved in `ProjectSettings/physics_2d.json`, which the game reads too.

| Setting | Default | What it does |
|---|---|---|
| `gravity` | 0, -9.81 | The world's gravity, in metres per second squared. |
| `layers` | none | The [Physics 2D Layers](assets/Physics2DLayers.md) asset the colliders use. None is layer 0 "Default" with every pair colliding. |
| `default_material` | none | The [Physics Material 2D](assets/PhysicsMaterial2D.md) of every collider and body that names none. None is a new material's defaults. |

## Quick start

1. Add Component, Physics2D/BoxCollider2D on a wide, flat object: the ground.
2. On a sprite above it, add Physics2D/Rigidbody2D and Physics2D/CircleCollider2D.
3. Press Play: the sprite falls and lands on the ground.

## Extending

The plugin declares no attributes and has no registries.

- Game code reads contacts and triggers from `@(fixed_update)` procs ordered after the physics step ([Bodies](concepts/Bodies.md), "Contact events").
- `raycast` asks what a ray hits, `circle_cast`, `box_cast` and `capsule_cast` what a moving shape hits, and `overlap_circle`, `overlap_box` and `overlap_capsule` what a shape touches ([Queries](concepts/Queries.md)).
- `body_of(handle)` returns an object's live box2d body, and `world()` the box2d world, so forces and the rest of box2d work from game code.

## Sample

Open `physics2d_sample.scene` from the `physics2d_sample` plugin and press Play. A marble goes around a machine, and each station shows one part of the plugin. In the running game, F3 shows every collider's outline.

| Station | What it shows |
|---|---|
| Ice chute | A one-sided [EdgeCollider2D](components/EdgeCollider2D.md) with a frictionless [Physics Material 2D](assets/PhysicsMaterial2D.md) |
| Trampoline | A bouncy material on a [BoxCollider2D](components/BoxCollider2D.md) |
| Funnel | Two [PolygonCollider2D](components/PolygonCollider2D.md) wedges |
| Roller | A [HingeJoint2D](components/HingeJoint2D.md) motor turning a [CircleCollider2D](components/CircleCollider2D.md) |
| Eye and trapdoor | `raycast` sees the marble, and a hinge with limits opens a [CapsuleCollider2D](components/CapsuleCollider2D.md) door by its motor |
| Weak bridge | A [FixedJoint2D](components/FixedJoint2D.md) that breaks under the marble, and a [DistanceJoint2D](components/DistanceJoint2D.md) rope that keeps the plank. MachineCrack turns the plank red from `@(comp_on_joint_break)` until the lap welds it again |
| Pit and walker | A two-sided edge, a trigger collider with a trigger hook, and a [CharacterController2D](components/CharacterController2D.md) that finds the marble with `circle_cast` and kicks it |
| Cannon and bell | A shell with continuous collision, a set mass and no gravity, a collision hook on the bell, and a distance joint as a spring |
| Elevator | A kinematic [Rigidbody2D](components/Rigidbody2D.md) of two colliders, moved and tipped by its script |
| Fan and balloons | an [AreaEffector2D](components/AreaEffector2D.md) that a script turns on and off, gravity scale, damping, fixed rotation, and a layer a body leaves out ([Collision layers](concepts/CollisionLayers.md)) |
| Pool | Beside the machine, a [BuoyancyEffector2D](components/BuoyancyEffector2D.md): a light and a heavy crate float at their own depths, a stone sinks, a raft floats flat |
| Hopper | Beside the machine, a box hops up through two one-way ledges, [PlatformEffector2D](components/PlatformEffector2D.md), and lands on each. It slides off the icy top ledge and back to the start |
| Car | Above the machine, a car on two [WheelJoint2D](components/WheelJoint2D.md) wheels drives over two bumps on its springs. It pushes in a bumper on a [SliderJoint2D](components/SliderJoint2D.md) spring at each end and turns back |
| Clicking a body | A [Physics2DRaycaster](components/Physics2DRaycaster.md) on the camera lets the pointer reach colliders: a balloon or a pool body lights under the pointer and a click pushes it up, through `@(comp_on_pointer)` ([Pointer events](/plugins/engine/docs/Pointer.md)) |

The scripts are in the sample's `machine.odin`, one component per station. When the elevator tips the marble out, a lap ends and every station goes back to its start.

## Reference

- [API reference](/docs/reference/packages/physics2d/physics2d.md) of the `physics2d` package.
