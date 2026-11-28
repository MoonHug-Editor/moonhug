---
title: "Humanoid roles"
description: "Finds the head, the hands and the feet of a skeleton from its bone names, so a component needs no bone names typed in"
weight: 30
tags: ["rigging", "skeleton"]
---

Finds which bone of a skeleton is the head, the left hand or the right foot, from the bone names. [TwoBoneIK](components/TwoBoneIK.md) uses it: `limb` Right Arm bends the right arm of any character whose bones have usual names.

## Roles

| Part | Roles |
|---|---|
| Body | Hips, Spine, Chest, Neck, Head |
| Arm, left and right | Shoulder, Upper Arm, Lower Arm, Hand |
| Leg, left and right | Upper Leg, Lower Leg, Foot, Toes |

## How a bone is matched

- A name is compared in a plain form: its namespace left out (`mixamorig:` or `mixamorig1:` in `mixamorig1:Hips`), lower case, with spaces and `. _ - :` removed, and the prefix a tool puts before every bone dropped (`J_Bip_L_`, `CC_Base_`, `Bip001`).
- Each role has its names in order, best first. The first name that some bone has wins. `Head` is tried on every bone before any other name is.
- A sided role tries each name with the side after it and before it, as a letter and as a word: `hand_l`, `l_hand`, `LeftHand`, `hand.L`.
- A role no bone answers to has no bone. A component that needs it does nothing.

| Role | Names, best first |
|---|---|
| Hips | pelvis, hips, hip |
| Spine | spine, spine_01, spine1 |
| Chest | chest, upperchest, spine_03, spine2, spine_02 |
| Neck | neck, neck_01, neck1 |
| Head | head |
| Shoulder | clavicle, shoulder, collar |
| Upper Arm | upperarm, arm, uparm |
| Lower Arm | lowerarm, forearm |
| Hand | hand, wrist |
| Upper Leg | thigh, upperleg, upleg |
| Lower Leg | calf, lowerleg, shin, leg |
| Foot | foot, ankle |
| Toes | ball, toes, toebase, toe |

The lists cover the names of the essentials characters and of skeletons that name bones the way Mixamo and VRM files do. A skeleton with other names uses `tip_bone` on the component.

## From code

```odin
import "moonhug:packages/rigging"

skeleton := engine.skeleton_of(armature)
if head, ok := rigging.humanoid_find(skeleton, .Head); ok {
	where := engine.skeleton_bone_world(skeleton, head).position
}

// Every role at once, for code that asks for several.
roles := rigging.humanoid_roles(engine.skeleton_bones(skeleton))
```

`humanoid_roles` reads every bone name, so code that needs roles each frame keeps the result and asks again when the skeleton's `version` changes.
