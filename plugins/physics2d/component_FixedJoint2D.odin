package physics2d

import b2 "vendor:box2d"
import "moonhug:packages/engine"

// Holds the two bodies together as one.
@(component={menu="Physics2D/FixedJoint2D", icon="LINK"})
@(typ_guid={guid = "e18a6c40-5f2d-4b97-8c3e-7d4a9b2f6e05"})
FixedJoint2D :: struct {
	using base:       engine.CompData `inspect:"-"`,
	// The other body. Empty: the world.
	connected:        engine.Ref_Local `ref:"Rigidbody2D"`,
	// The two bodies collide with each other.
	enable_collision: bool,
	// Newtons and newton-meters above which the joint breaks. 0 never breaks.
	break_force:      f32 `decor:min(0)`,
	break_torque:     f32 `decor:min(0)`,

	joint:  b2.JointId `json:"-" inspect:"-"`,
	warned: bool `json:"-" inspect:"-"`,
}

type_cleanup_FixedJoint2D :: proc(j: ^FixedJoint2D) {
	_destroy_joint(&j.joint)
	engine.comp_zero(j)
}
