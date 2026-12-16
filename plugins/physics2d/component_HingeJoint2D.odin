package physics2d

import b2 "vendor:box2d"
import "moonhug:packages/engine"

// A hinge: the two bodies share a point and turn about it.
@(component={menu="Physics2D/HingeJoint2D", icon="SYNC"})
@(typ_guid={guid = "4c7f2a91-3e6b-4d58-9a1f-6b2e8c0d7f13"})
HingeJoint2D :: struct {
	using base:       engine.CompData `inspect:"-"`,
	// The other body. Empty: a point fixed in the world.
	connected:        engine.Ref_Local `ref:"Rigidbody2D"`,
	// The pivot, in the object's own space.
	anchor:           [2]f32,
	// The two bodies collide with each other.
	enable_collision: bool,
	use_limits:       bool,
	// The turn allowed each way, in degrees from the angle the joint was built at.
	lower_angle:      f32 `decor:range(-359, 359)`,
	upper_angle:      f32 `decor:range(-359, 359)`,
	use_motor:        bool,
	// The turn the motor aims at, in degrees per second, counterclockwise.
	motor_speed:      f32,
	// The most torque the motor applies, in newton-meters.
	max_motor_torque: f32 `decor:min(0)`,
	// Newtons and newton-meters above which the joint breaks. 0 never breaks.
	break_force:      f32 `decor:min(0)`,
	break_torque:     f32 `decor:min(0)`,

	joint:  b2.JointId `json:"-" inspect:"-"`,
	warned: bool `json:"-" inspect:"-"`,
}

type_reset_HingeJoint2D :: proc(j: ^HingeJoint2D) {
	type_cleanup_HingeJoint2D(j)
	j.lower_angle = -90
	j.upper_angle = 90
	j.max_motor_torque = 10000
}

// Runs on destroy, removal, Reset and undo: the joint goes with the component.
type_cleanup_HingeJoint2D :: proc(j: ^HingeJoint2D) {
	_destroy_joint(&j.joint)
	engine.comp_zero(j)
}
