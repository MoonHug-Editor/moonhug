package physics3d

import b3 "vendor:box3d"
import "moonhug:packages/engine"

// A hinge: the two bodies share a point and turn about an axis through it.
@(component={menu="Physics/HingeJoint", icon="SYNC"})
@(typ_guid={guid = "6a2d9f14-c83b-4e75-a10f-3b8e5d7c2a96"})
HingeJoint :: struct {
	using base:       engine.CompData `inspect:"-"`,
	// The other body. Empty: a point fixed in the world.
	connected:        engine.Ref_Local `ref:"Rigidbody"`,
	// The pivot, in the object's own space.
	anchor:           [3]f32,
	// The axis the bodies turn about, in the object's own space.
	axis:             [3]f32,
	// The two bodies collide with each other.
	enable_collision: bool,
	use_limits:       bool,
	// The turn allowed each way about the axis, in degrees from the angle the
	// joint was built at.
	lower_angle:      f32 `decor:range(-359, 359)`,
	upper_angle:      f32 `decor:range(-359, 359)`,
	use_motor:        bool,
	// The turn the motor aims at, in degrees per second, counterclockwise
	// seen from where the axis points.
	motor_speed:      f32,
	// The most torque the motor applies, in newton-meters.
	max_motor_torque: f32 `decor:min(0)`,
	// Newtons and newton-meters above which the joint breaks. 0 never breaks.
	break_force:      f32 `decor:min(0)`,
	break_torque:     f32 `decor:min(0)`,

	joint:  b3.JointId `json:"-" inspect:"-"`,
	warned: bool `json:"-" inspect:"-"`,
}

type_reset_HingeJoint :: proc(j: ^HingeJoint) {
	type_cleanup_HingeJoint(j)
	j.axis = {1, 0, 0}
	j.lower_angle = -90
	j.upper_angle = 90
	j.max_motor_torque = 10000
}

// Runs on destroy, removal, Reset and undo: the joint goes with the component.
type_cleanup_HingeJoint :: proc(j: ^HingeJoint) {
	_destroy_joint(&j.joint)
	engine.comp_zero(j)
}
