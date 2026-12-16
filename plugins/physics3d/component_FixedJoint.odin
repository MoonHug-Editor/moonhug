package physics3d

import b3 "vendor:box3d"
import "moonhug:packages/engine"

// Holds the two bodies together as one.
@(component={menu="Physics/FixedJoint", icon="LINK"})
@(typ_guid={guid = "8f04b6d2-71ea-4c39-b85d-e2a9c6f1037b"})
FixedJoint :: struct {
	using base:       engine.CompData `inspect:"-"`,
	// The other body. Empty: the world.
	connected:        engine.Ref_Local `ref:"Rigidbody"`,
	// The two bodies collide with each other.
	enable_collision: bool,
	// Newtons and newton-meters above which the joint breaks. 0 never breaks.
	break_force:      f32 `decor:min(0)`,
	break_torque:     f32 `decor:min(0)`,

	joint:  b3.JointId `json:"-" inspect:"-"`,
	warned: bool `json:"-" inspect:"-"`,
}

type_cleanup_FixedJoint :: proc(j: ^FixedJoint) {
	_destroy_joint(&j.joint)
	engine.comp_zero(j)
}
