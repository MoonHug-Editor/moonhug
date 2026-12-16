package physics3d

import b3 "vendor:box3d"
import "moonhug:packages/engine"

// A ball and socket: the two bodies share a point and turn about it any way,
// within a cone and a twist when limited.
@(component={menu="Physics/BallJoint", icon="SPORTS_BASEBALL"})
@(typ_guid={guid = "54930155-8e99-488a-bcd1-d47cd4a8c449"})
BallJoint :: struct {
	using base:        engine.CompData `inspect:"-"`,
	// The other body. Empty: a point fixed in the world.
	connected:         engine.Ref_Local `ref:"Rigidbody"`,
	// The pivot, in the object's own space.
	anchor:            [3]f32,
	// The center line of the cone and the axis of the twist, in the object's
	// own space.
	axis:              [3]f32,
	// The two bodies collide with each other.
	enable_collision:  bool,
	// Keeps the axis within cone_angle of where it was when the joint was built.
	use_cone_limit:    bool,
	cone_angle:        f32 `decor:range(0, 180)`,
	// Keeps the turn about the axis between lower_twist_angle and
	// upper_twist_angle, in degrees from the angle the joint was built at.
	use_twist_limit:   bool,
	lower_twist_angle: f32 `decor:range(-178, 178)`,
	upper_twist_angle: f32 `decor:range(-178, 178)`,
	// How stiffly the object springs back to the turn it was built at, in
	// hertz. 0 is no spring.
	spring_frequency:  f32 `decor:min(0)`,
	// How fast the spring stops swinging: 0 never, 1 without overshooting.
	damping_ratio:     f32 `decor:range(0, 1)`,
	// Newtons and newton-meters above which the joint breaks. 0 never breaks.
	break_force:       f32 `decor:min(0)`,
	break_torque:      f32 `decor:min(0)`,

	joint:  b3.JointId `json:"-" inspect:"-"`,
	warned: bool `json:"-" inspect:"-"`,
}

type_reset_BallJoint :: proc(j: ^BallJoint) {
	type_cleanup_BallJoint(j)
	j.axis = {0, 1, 0}
	j.cone_angle = 45
	j.lower_twist_angle = -45
	j.upper_twist_angle = 45
}

type_cleanup_BallJoint :: proc(j: ^BallJoint) {
	_destroy_joint(&j.joint)
	engine.comp_zero(j)
}
