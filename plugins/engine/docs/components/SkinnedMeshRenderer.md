---
title: "SkinnedMeshRenderer"
description: "Draws a skinned mesh posed by a Skeleton, skinned on the GPU"
weight: 80
tags: ["engine", "rendering", "components"]
path: engine/components
---

Draws a skinned mesh, posed by a [Skeleton](Skeleton.md). The mesh comes from a [MeshFilter](MeshFilter.md) on the same object.

## Example

```
Character          Animation
└── Armature       Skeleton
    └── Body       MeshFilter mesh Character.glb Body, SkinnedMeshRenderer
```

The body mesh follows the skeleton's bones as the Animation component poses them. With no `skeleton` set, the first Skeleton in the parent's subtree is taken. Extract Assets on a skinned model builds this tree.

## Properties

| Field | Default | What it does |
|---|---|---|
| `materials` | empty | One material per submesh, as on a MeshRenderer. |
| `skeleton` | none | The Skeleton whose bones pose the mesh. None takes the first Skeleton in the parent's subtree. |
| `cast_shadows`, `reflections` | On, Visible | As on a MeshRenderer. |

## Behavior

- A compute pass skins the vertices on the GPU each frame the pose changes. An idle pose costs one palette build and compare, not an upload and a dispatch.
- The renderers posed in a frame are sent to the GPU together, in one submit.
- Culling and picking use the posed bounds, since a posed character has usually left its bind-pose box.
- The renderer's own transform does not move the mesh. The mesh is where the skeleton's bones are, so moving a character means moving the object that carries the Skeleton, or one above it.
- A joint of the mesh that the skeleton has no bone for keeps its bind pose, and the Console says how many once.
- With no Skeleton named and none in the parent's subtree the mesh draws in its bind pose, with one warning. It is posed from the frame a Skeleton is there.
