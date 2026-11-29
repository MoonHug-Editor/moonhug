---
title: "Skeleton"
description: "A character's bones as one list on one object: the bones of a model, a pose per instance, and where each bone is"
weight: 82
tags: ["engine", "rendering", "components", "animation"]
path: engine/components
---

Poses a character's bones as one list on one object. A bone is not a scene object: it is a name, a parent and a rest pose in the skeleton of a model. The component names that skeleton and holds this instance's pose. An animation writes the pose, and a [SkinnedMeshRenderer](SkinnedMeshRenderer.md) reads where each bone is.

## Example

```
Character          Animation, Skeleton asset Character.glb Skeleton (65 bones: root, pelvis, spine_01, ...)
├── Body           MeshFilter mesh Character.glb Body, SkinnedMeshRenderer
└── Sword          MeshFilter, MeshRenderer, BoneAttachment bone hand_r
```

A model with a skin builds this tree when it is dropped into a scene. The Skeleton is on the model's root object, whatever nodes the file has. Its joints, and the nodes between two joints, are the bones: the import keeps them as the model's skeleton, a sub-asset listed under the model in the Project window ([Skinned models](../Meshes.md#skinned-models)). A node that is not a joint but hung under one, the sword, is an object with a [BoneAttachment](BoneAttachment.md).

## Properties

| Field | Default | What it does |
|---|---|---|
| `asset` | none | The skeleton of a model: the bones, as `name`, `parent` (the parent's place in the list, -1 for a bone under the skeleton's object) and the rest `position`, `rotation`, `scale` under that parent. A parent comes before its children. |
| `show_bones` | off | Draws the bones in the Scene view, selected or not. |

## Behavior

- **The bones belong to the model.** Every character made from one model reads one bone list, and a scene saves only which skeleton it uses. A reimport of the model gives each of them the new bones, with the pose back at rest. `engine.skeleton_bones(s)` gives the list to read.
- **A bone name field** in a component (`engine.Bone_Name`, a string when saved) is a dropdown in the Inspector: the bones of the Skeleton the component works on, the one on its object, else the nearest one above it, as a tree with a search field and None. A name the skeleton does not have shows in the warning colour. With no skeleton there or above, the field is typed. A component whose skeleton is set elsewhere, such as TwoBoneIK's `skeleton` field, still lists the nearest one.
- **A skeleton built in code** has a list of its own: `engine.skeleton_set_bones(s, bones)` copies one in and the component then names no asset. That list is not saved with the scene.
- **The pose** is a position, rotation and scale per bone, beside the bone list. It starts at rest. `engine.skeleton_pose(s)` gives it to read and write, and `engine.skeleton_pose_changed(s)` says it was written.
- **Where the bones are** follows from the pose in one pass over the list, a parent before its children, and is kept until the pose changes: `engine.skeleton_model(s)` under the skeleton's object, `engine.skeleton_bone_world(s, index)` in the world.
- **A bone is found by its name and used by its index**: `engine.skeleton_find(s, name)`. A model's import gives each bone a name of its own. Whoever keeps an index keeps the skeleton's `version` with it and looks the bone up again when the number changes, which it does when the component names another skeleton, a list is set in code, or the model reimports.
- **A list out of order** would pose children from parents not worked out yet. One set in code stops the program with the bone and its parent named. A skeleton file with one does not load, and the Console says so once.
- **An animation row animates a bone** when a step of its path starts with `¤`: the steps before it walk objects by name, and the rest of the path after the `¤` is the name of a bone of the Skeleton on the object they reach. `¤pelvis` names the bone `pelvis` in the skeleton on the Animation's own object, `Mount/¤pelvis` the one in the skeleton on the child `Mount`. A path with no such step names an object, so a child named `pelvis` is that child, and the bone is still `¤pelvis`. A bone is named by its own name, never by the bones above it, so a clip plays on any skeleton whose bones have its names.
- **Moving the character** means moving the skeleton's object or one above it.
- **In the Scene view** a skeleton with `show_bones` on draws its bones, selected or not: a dot where each bone is and a long octahedron from each bone's parent to it, drawn over the mesh. Gizmo Settings turns every skeleton's off at once (the Skeleton row).
