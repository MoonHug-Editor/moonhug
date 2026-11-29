---
title: "BoneAttachment"
description: "Ties an object to one bone of a Skeleton: the bone moves the object, or the object moves the bone"
weight: 83
tags: ["engine", "rendering", "components", "animation"]
path: engine/components
---

Ties an object to one bone of a [Skeleton](Skeleton.md), for a bone that something has to be an object for. The object is a child of the object that carries the Skeleton.

## Example

```
Character      Skeleton
├── Sword      MeshFilter, MeshRenderer, BoneAttachment bone hand_r, mode Follow
└── Look At    BoneAttachment bone head, mode Drive
```

The sword stays in the hand as the character animates. The head bone takes the pose of `Look At`, which game code moves.

## Properties

| Field | Default | What it does |
|---|---|---|
| `bone` | empty | The bone's name in the Skeleton on the object's parent. The Inspector shows it as a dropdown of that skeleton's bones, as a tree with a search field. |
| `mode` | Follow | Follow: the bone moves the object. Drive: the object moves the bone. |
| `position`, `rotation`, `scale` | none, none, 1 | Follow only: where the object sits under the bone. |

## Behavior

- **Follow** writes the object's transform every frame: the bone's place under the skeleton's object, then the attachment's own position, rotation and scale. A collider, a mesh or a script on the object moves with the bone.
- **Drive** reads the object's transform as the bone's place under the skeleton's object and sets the bone's pose from it. The bones under it follow.
- **Once a frame**, after the frame's updates and before anything is drawn. Driven bones are set first, so every following object sees the result.
- **Again when a pose changes after that**, before the frame draws: the Animation window's preview poses the skeleton after play mode's update, and the objects follow the previewed pose.
- **The bone is found by name** once, and again when the skeleton's bone list changes. A name the skeleton does not have leaves the object alone, with one warning.
