---
title: "MeshCollider"
description: "A mesh's own shape: its convex hull, the hulls of a hull file, or its triangles on a static body"
weight: 50
tags: ["physics3d", "components"]
---

A mesh's own shape, in one of three forms: its convex hull, the several hulls of a [hull file](../assets/HullFiles.md), or its triangles as they are.

## Example

```
Level      MeshRenderer, MeshCollider mesh Level.glb, convex off
Barrel     Rigidbody, MeshCollider mesh Barrel.glb, convex on, hulls Convex Hull
```

The level collides as drawn and never moves. The barrel is a dynamic body, so it uses its mesh's convex hull.

## Properties

| Field | Default | What it does |
|---|---|---|
| `mesh` | none | A model or one of its parts. Empty uses the MeshFilter's mesh on the same object. |
| `convex` | off | Collide as convex. Off, the triangles collide as they are, on a static body only. |
| `hulls` | Convex Hull | With `convex` on: the single convex hull, a hull file (a model whose every mesh is one hull), or one part of any model, which is one hull. |
| `density` | 1 | How the body's mass spreads over its colliders: the center of mass and the inertia, in kilograms per cubic metre. |
| `material` | none | The [Physics Material](../assets/PhysicsMaterial.md). None takes the project's default. A foldout edits the asset in place. |
| `is_trigger` | off | A sensor: reports overlaps and lets bodies pass through. |
| `layers` | layer 0 | The collision layers this collider is on. Several are allowed ([Collision layers](../concepts/CollisionLayers.md)). |
| `include`, `exclude` | none | Layers this collider also collides with, or never collides with, whatever the matrix says. Drawn inline, from `layer_overrides`. |

## Behavior

- **Convex Hull.** The convex hull of the mesh's vertices, reduced to the 44 points a box3d hull holds. The only form a Rigidbody can carry besides a hull file.
- **A hull file.** One hull shape per mesh of the file, so a Rigidbody carries a concave mesh. The hulls are in the space of the collider's mesh.
- **A part.** One hull shape from that part's vertices, in the space of the collider's mesh: a simpler mesh to collide as.
- **Triangles.** With `convex` off the mesh collides as drawn, on a static body only. Under a Rigidbody it builds nothing and says so in the log. A mesh of more than 128 triangles is split into chunks of at most 128, one child of a compound shape each, because box3d keeps at most 256 triangles per contact and drops the rest without a word, which lets bodies fall through a dense mesh.
- The object's scale applies per axis, mirrored scale included.

## In the editor

- The Hulls row takes Convex Hull or any model or part dropped on it. Its list offers Convex Hull, the hull files computed from the collider's mesh, Compute, which makes a new one ([Hull files](../assets/HullFiles.md)), and Pick a mesh, which lists every model and part. Under the row, the jobs for the mesh show their state, and a stale file shows Recompute.
- A selected collider draws the hull's edges when convex, and the mesh's triangles otherwise.
