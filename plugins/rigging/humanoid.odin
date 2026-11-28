package rigging

// Humanoid roles (plugins/rigging/docs/Humanoid.md): which bone of a
// skeleton is the head, the left hand, the right foot, found from the bone
// names. A component that works on a part of a body asks for a role and
// needs no bone names typed in.
//
// - A name is compared in a plain form: lower case, with spaces and
//   `. _ - :` removed, its namespace (`mixamorig:`, `mixamorig1:`) left out
//   and the prefix a tool adds to every bone dropped (`J_Bip_L_`, `CC_Base_`).
// - Each role has its names in order. The first name that some bone has
//   wins, so `head` is tried on every bone before a fallback is.
// - A sided role tries each name with the side as a suffix and as a prefix:
//   `hand_l`, `l_hand`, `LeftHand`, `hand.L`.
// - A role no bone answers to is -1.

import "core:strings"
import "moonhug:packages/engine"

Humanoid_Role :: enum {
	Hips,
	Spine,
	Chest,
	Neck,
	Head,
	Left_Shoulder,
	Left_Upper_Arm,
	Left_Lower_Arm,
	Left_Hand,
	Right_Shoulder,
	Right_Upper_Arm,
	Right_Lower_Arm,
	Right_Hand,
	Left_Upper_Leg,
	Left_Lower_Leg,
	Left_Foot,
	Left_Toes,
	Right_Upper_Leg,
	Right_Lower_Leg,
	Right_Foot,
	Right_Toes,
}

// Each role's bone, by its place in the bone list. -1 for a role with none.
Humanoid_Roles :: [Humanoid_Role]i32

@(private = "file")
_Side :: enum {
	Center,
	Left,
	Right,
}

// A role's side and its names in plain form, best first.
@(private = "file")
_Role_Names :: struct {
	side:  _Side,
	names: []string,
}

@(private = "file") _SHOULDER := []string{"clavicle", "shoulder", "collar"}
@(private = "file") _UPPER_ARM := []string{"upperarm", "arm", "uparm"}
@(private = "file") _LOWER_ARM := []string{"lowerarm", "forearm"}
@(private = "file") _HAND := []string{"hand", "wrist"}
@(private = "file") _UPPER_LEG := []string{"thigh", "upperleg", "upleg"}
@(private = "file") _LOWER_LEG := []string{"calf", "lowerleg", "shin", "leg"}
@(private = "file") _FOOT := []string{"foot", "ankle"}
@(private = "file") _TOES := []string{"ball", "toes", "toebase", "toe"}

@(private = "file")
_ROLE_NAMES := [Humanoid_Role]_Role_Names {
	.Hips            = {.Center, {"pelvis", "hips", "hip"}},
	.Spine           = {.Center, {"spine", "spine01", "spine1"}},
	// The chest is the last spine bone of a three-bone spine.
	.Chest           = {.Center, {"chest", "upperchest", "spine03", "spine2", "spine02"}},
	.Neck            = {.Center, {"neck", "neck01", "neck1"}},
	.Head            = {.Center, {"head"}},
	.Left_Shoulder   = {.Left, _SHOULDER},
	.Left_Upper_Arm  = {.Left, _UPPER_ARM},
	.Left_Lower_Arm  = {.Left, _LOWER_ARM},
	.Left_Hand       = {.Left, _HAND},
	.Right_Shoulder  = {.Right, _SHOULDER},
	.Right_Upper_Arm = {.Right, _UPPER_ARM},
	.Right_Lower_Arm = {.Right, _LOWER_ARM},
	.Right_Hand      = {.Right, _HAND},
	.Left_Upper_Leg  = {.Left, _UPPER_LEG},
	.Left_Lower_Leg  = {.Left, _LOWER_LEG},
	.Left_Foot       = {.Left, _FOOT},
	.Left_Toes       = {.Left, _TOES},
	.Right_Upper_Leg = {.Right, _UPPER_LEG},
	.Right_Lower_Leg = {.Right, _LOWER_LEG},
	.Right_Foot      = {.Right, _FOOT},
	.Right_Toes      = {.Right, _TOES},
}

// What a tool puts before every bone name, in plain form, the longer of two
// that start alike first.
@(private = "file")
_PREFIXES := []string{"ccbase", "jbipc", "jbip", "bip001", "bip01"}

// A bone name in plain form, temp-allocated.
humanoid_plain_name :: proc(name: string) -> string {
	// A namespace (`mixamorig:`, `mixamorig1:`) is no part of the name.
	name := name
	if at := strings.last_index_byte(name, ':'); at >= 0 do name = name[at + 1:]
	b := strings.builder_make(0, len(name), context.temp_allocator)
	for i in 0 ..< len(name) {
		c := name[i]
		switch c {
		case ' ', '.', '_', '-', ':':
			continue
		case 'A' ..= 'Z':
			c += 'a' - 'A'
		}
		strings.write_byte(&b, c)
	}
	plain := strings.to_string(b)
	for p in _PREFIXES {
		if len(plain) > len(p) && strings.has_prefix(plain, p) do return plain[len(p):]
	}
	return plain
}

// Each role's bone in a bone list, from the names.
humanoid_roles :: proc(bones: []engine.Skeleton_Bone) -> (roles: Humanoid_Roles) {
	plain := make([]string, len(bones), context.temp_allocator)
	for b, i in bones do plain[i] = humanoid_plain_name(b.name)
	find :: proc(plain: []string, name: string) -> i32 {
		for p, i in plain do if p == name do return i32(i)
		return -1
	}
	for role in Humanoid_Role {
		roles[role] = -1
		entry := _ROLE_NAMES[role]
		sides: []string
		switch entry.side {
		case .Center: sides = nil
		case .Left:   sides = {"l", "left"}
		case .Right:  sides = {"r", "right"}
		}
		search: for name in entry.names {
			if entry.side == .Center {
				if at := find(plain, name); at >= 0 {
					roles[role] = at
					break search
				}
				continue
			}
			for side in sides {
				for candidate in ([2]string{strings.concatenate({name, side}, context.temp_allocator), strings.concatenate({side, name}, context.temp_allocator)}) {
					if at := find(plain, candidate); at >= 0 {
						roles[role] = at
						break search
					}
				}
			}
		}
	}
	return
}

// The bone of one role in a skeleton, false when it has none.
humanoid_find :: proc(s: ^engine.Skeleton, role: Humanoid_Role) -> (index: i32, ok: bool) {
	index = humanoid_roles(engine.skeleton_bones(s))[role]
	return index, index >= 0
}
