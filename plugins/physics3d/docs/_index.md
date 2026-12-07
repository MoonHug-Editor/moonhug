---
title: "physics3d"
description: "3D physics on box3d: Rigidbody, box, sphere, capsule and mesh colliders, hull files, joints, effectors, physics materials, collision layers and polled contact events"
tags: ["physics3d", "plugin"]
---

The physics3d plugin simulates 3D physics with box3d. Add a Rigidbody and colliders to objects, press Play, and the plugin builds box3d bodies from them and steps them on the engine's fixed tick. The editor never simulates: bodies exist only while the game runs. 1 world unit is 1 metre.

## What it adds

**Components**

- [Rigidbody](components/Rigidbody.md) makes an object a dynamic or kinematic body.
- [CharacterController](components/CharacterController.md) moves an object by code without going through colliders: walls, slopes, steps, ground.
- [PhysicsRaycaster](components/PhysicsRaycaster.md) lets the pointer reach colliders, so an object is clicked like a UI node.
- [BoxCollider](components/BoxCollider.md), [SphereCollider](components/SphereCollider.md) and [CapsuleCollider](components/CapsuleCollider.md): primitive shapes.
- [MeshCollider](components/MeshCollider.md): a mesh's own shape, as one convex hull, the hulls of a hull file, or its triangles.
- [HingeJoint](components/HingeJoint.md), [SliderJoint](components/SliderJoint.md), [WheelJoint](components/WheelJoint.md), [BallJoint](components/BallJoint.md), [DistanceJoint](components/DistanceJoint.md) and [FixedJoint](components/FixedJoint.md): joints between two bodies or a body and the world.
- [AreaEffector](components/AreaEffector.md) and [PointEffector](components/PointEffector.md): areas that push the bodies inside, in one direction or toward and away from a point.
- [BuoyancyEffector](components/BuoyancyEffector.md): a box of fluid that floats the bodies inside, slows them and carries them along its flow.

**Assets**

- [Physics Material](assets/PhysicsMaterial.md): friction, bounciness and how they combine.
- [Physics 3D Layers](assets/Physics3DLayers.md): the layer names and which layers collide.
- [Hull files](assets/HullFiles.md): models whose every mesh is one convex hull, computed by CoACD or made by hand.

**Concepts**

- [Bodies](concepts/Bodies.md): how components become box3d bodies, the fixed step, and contact events.
- [Collision layers](concepts/CollisionLayers.md): which colliders collide, with the matrix and per-object overrides.
- [Joints](concepts/Joints.md): how a joint is built, which fields stay live, and how it breaks.
- [Queries](concepts/Queries.md): what a ray hits, with `raycast`.

**Extends**

- essentials: [Physics primitives](extends/essentials/concepts/PhysicsPrimitives.md), a cube, sphere or capsule with a Rigidbody and a matching collider.

[Roadmap](Roadmap.md): faster hull computing and CoACD progress.

## What it needs

- The engine plugin. box3d is `vendor:box3d` and needs no install. Optional, CoACD, the tool the editor runs to compute hull files. It is built once with `make setup COACD=1` ([Hull files](assets/HullFiles.md#coacd)). The editor, the committed hull files and a game work without it.
- Optional, the essentials plugin. It adds GameObject, 3D Object, Cube, Sphere and Capsule (Physics): a primitive mesh with a Rigidbody and a matching collider, in one undo step. That part lives in the plugin's `essentials` subpackage ([Plugins](/docs/core/Plugins.md)).

## Project settings

Edit, Project Settings, Physics 3D. Saved in `ProjectSettings/physics_3d.json`, which the game reads too.

| Setting | Default | What it does |
|---|---|---|
| `layers` | none | The [Physics 3D Layers](assets/Physics3DLayers.md) asset the colliders use. None is layer 0 "Default" with every pair colliding. |
| `default_material` | none | The [Physics Material](assets/PhysicsMaterial.md) of every collider that names none. None is a new material's defaults. |
| `decompositions_at_once` | 2 | How many hull files the editor computes at the same time, 1 to 4, each in its own process. A dense mesh that is not closed takes about 2 GB of memory, so more than 2 or 3 mostly slows them all down. The game never reads it. |

Gravity is 0, -9.81, 0 by default, and `set_gravity` changes it from code.

## Quick start

1. GameObject, 3D Object, Cube (Physics), with the essentials plugin installed. Or add Physics/Rigidbody and Physics/BoxCollider to any object.
2. Give a wide, flat object a BoxCollider and no Rigidbody: the ground.
3. Press Play: the cube falls and lands.

## Extending

The plugin declares no attributes and has no registries.

- Game code reads contacts and triggers from `@(fixed_update)` procs ordered after the physics step ([Bodies](concepts/Bodies.md), "Contact events").
- `raycast` asks what a ray hits, `sphere_cast`, `box_cast` and `capsule_cast` what a moving shape hits, and `overlap_sphere`, `overlap_box` and `overlap_capsule` what a shape touches ([Queries](concepts/Queries.md)).
- `body_of(handle)` returns an object's live box3d body, and `world()` the box3d world, so forces and the rest of box3d work from game code.

## Sample

Open `physics3d_sample.scene` from the `physics3d_sample` plugin and press Play. A ball goes around a machine on the back board, and each station shows one part of the plugin. Exhibits on the floor in front show the rest. In the running game, F3 shows every collider's wireframe.

| Station | What it shows |
|---|---|
| Ice chute | A chain of [BoxCollider](components/BoxCollider.md) slabs with a frictionless [Physics Material](assets/PhysicsMaterial.md) |
| Ball | A [Rigidbody](components/Rigidbody.md) with its z position frozen, so it stays on the board |
| Trampoline | A bouncy material |
| Funnel | A non-convex [MeshCollider](components/MeshCollider.md) on a static body |
| Roller | A [HingeJoint](components/HingeJoint.md) motor turns a drum, a convex [MeshCollider](components/MeshCollider.md), that grips the ball against the deck and throws it on |
| Eye and trapdoor | `raycast` sees the ball, and a hinge with limits opens the door by its motor |
| Weak bridge | A [FixedJoint](components/FixedJoint.md) that breaks under the ball, and a [DistanceJoint](components/DistanceJoint.md) rope that keeps the plank. Machine3DCrack turns the plank red from `@(comp_on_joint_break)` until the lap welds it again |
| Pit and walker | A trigger collider with a trigger hook, and a [CharacterController](components/CharacterController.md) that finds the ball with `sphere_cast` and kicks it |
| Canal | A [BuoyancyEffector](components/BuoyancyEffector.md) with a flow that floats the ball to the elevator |
| Elevator | A kinematic Rigidbody of several colliders, moved and tipped by its script |
| Cannon and bell | A shell with continuous collision and no gravity, a collision hook on the bell, and a distance joint as a spring |
| Fan cage | An [AreaEffector](components/AreaEffector.md) that a script turns on and off, damping, frozen rotation, and a layer some balloons leave out ([Collision layers](concepts/CollisionLayers.md)) |

| Exhibit | What it shows |
|---|---|
| Pool | Crates, a stone and a raft of different masses in a BuoyancyEffector: the light ones float at their own depth, the stone sinks |
| Magnet | A [PointEffector](components/PointEffector.md) that pulls steel balls in |
| Bullets | Two fast shells at thin walls: the one with `continuous` stops, the other passes through |
| Shapes ramp | A box, a sphere, a [CapsuleCollider](components/CapsuleCollider.md) and a convex MeshCollider rock sliding and rolling down a slope |
| Car | A car on four [WheelJoint](components/WheelJoint.md) wheels drives over two bumps on its springs. It pushes in a bumper on a [SliderJoint](components/SliderJoint.md) spring at each end and turns back. Its antenna stands on a [BallJoint](components/BallJoint.md) spring with a cone limit and whips on every bump |
| Clicking a body | A [PhysicsRaycaster](components/PhysicsRaycaster.md) on the camera lets the pointer reach colliders: a balloon, a pool body or a ramp shape lights under the pointer and a click pushes it, through `@(comp_on_pointer)` ([Pointer events](/plugins/engine/docs/Pointer.md)) |

The scripts are in the sample's `machine.odin`, one component per station. When the elevator tips the ball out, a lap ends and every station goes back to its start.

## Limits

- A non-convex MeshCollider works on a static body only.

## Reference

- [API reference](/docs/reference/packages/physics3d/physics3d.md) of the `physics3d` package.
- Sample: `physics3d_sample`, `physics3d_sample.scene`, described in [Sample](#sample).
