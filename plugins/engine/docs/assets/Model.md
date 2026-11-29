---
title: "Model"
description: "A glTF model: its meshes as parts, its materials and images, its skeleton, its animation clips and its convex decompositions"
weight: 20
tags: ["engine", "assets"]
path: engine/assets
---

A `.glb` or `.gltf` file. The importer bakes its meshes and lists them as parts a MeshFilter names, with its materials, the images it holds and its skeleton. The animation plugin adds its clips, and the physics3d plugin its convex decompositions ([Meshes](../Meshes.md)).

## Import settings

Shown in the Project Inspector when the model is selected, and applied with Apply or dropped with Revert.

| Setting | Default | What it does |
|---|---|---|
| `scale` | 1 | A uniform scale applied at import. |
| `parts` | | One entry per glTF mesh, in file order, with a persistent id. Kept by the importer. |
| clips | | The model's animation clips, with an id and their own settings, shown under each clip ([Animation clip](/plugins/animation/docs/assets/AnimationClip.md)). |
| images | | The images the model holds inside it, with an id and their own texture settings, shown under each image ([Meshes](../Meshes.md#materials-and-images)). |
| hull sets | | Convex decompositions, with the physics3d plugin ([Convex decompositions](/plugins/physics3d/docs/assets/ConvexDecompositions.md)). |

## Parts

- A [MeshFilter](../components/MeshFilter.md) names the whole model, baked into one mesh with its nodes' transforms applied, or one part, in its own space.
- An id is given at the first import and never reused, so a reference to a removed part stays broken instead of naming a newcomer.

## In the editor

- In the Project window a model expands to its parts, clips, skeleton, materials, images and hull sets.
- Dragging a model into the Scene window or the Hierarchy makes an object of its node hierarchy, drawn with the model's own materials, and dragging a part makes one object drawing it ([Asset drop](../attributes/AssetDrop.md)).
- What the import makes is read-only. Edit, Duplicate on a clip, a material or an image writes an editable copy beside the model: a `.anim`, a `.mat`, a `.png` or `.jpg` ([Sub-assets](../../../../docs/core/SubAssets.md)).
- To keep an edited setup of a model, drop it into a scene, point its slots at the copies and drag the object into the Project window to make a prefab.
