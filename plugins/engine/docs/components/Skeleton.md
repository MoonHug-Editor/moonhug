---
title: "Skeleton"
description: "A character's bones as one list on one object: a rest pose, a pose per instance, and where each bone is"
weight: 82
tags: ["engine", "rendering", "components", "animation"]
path: engine/components
---

Holds a character's bones as one list on one object. A bone is not a scene object: it is a name, a parent and a rest pose in the list. An animation writes the pose, and a [SkinnedMeshRenderer](SkinnedMeshRenderer.md) reads where each bone is.

## Example

```
Character          Animation
└── Armature       Skeleton (65 bones: root, pelvis, spine_01, ...)
    ├── Body       MeshFilter mesh Character.glb Body, SkinnedMeshRenderer
    └── Sword      MeshFilter, MeshRenderer, BoneAttachment bone hand_r
```

A model with a skin builds this tree when it is dropped into a scene or extracted: its joints, and the nodes between two joints, are the skeleton's bones. A node that is not a joint but hung under one, the sword, is an object with a [BoneAttachment](BoneAttachment.md).

## Properties

| Field | Default | What it does |
|---|---|---|
| `bones` | empty | The bones: `name`, `parent` (the parent's place in the list, -1 for a bone under the skeleton's object) and the rest `position`, `rotation`, `scale` under that parent. A parent comes before its children. |

## Behavior

- **The pose** is a position, rotation and scale per bone, beside the bone list. It starts at rest. `engine.skeleton_pose(s)` gives it to read and write, and `engine.skeleton_pose_changed(s)` says it was written.
- **Where the bones are** follows from the pose in one pass over the list, a parent before its children, and is kept until the pose changes: `engine.skeleton_model(s)` under the skeleton's object, `engine.skeleton_bone_world(s, index)` in the world.
- **A bone is found by its name and used by its index**: `engine.skeleton_find(s, name)`. The first bone of a name answers for it. Whoever keeps an index keeps the skeleton's `version` with it and looks the bone up again when the number changes, which it does when the bone list is set or edited.
- **A list out of order stops the program** with the bone and its parent named, since children would be posed from parents not worked out yet.
- **An animation row animates a bone** when its path ends inside a skeleton: the path walks objects by name, and from the object that carries the Skeleton it walks the bones. `Armature/root/pelvis` names the bone `pelvis` under `root` in the skeleton on `Armature`.
- **Moving the character** means moving the skeleton's object or one above it.
