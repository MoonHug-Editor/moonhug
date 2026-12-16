package physics3d

import b3 "vendor:box3d"
import "moonhug:packages/engine"

// A slider: the object slides along an axis and does not turn relative to
// the other body.
@(component={menu="Physics/SliderJoint", icon="SWAP_HORIZ"})
@(typ_guid={guid = "92731846-d7c2-4246-951c-9b7df9bcd0f4"})
SliderJoint :: struct {
	using base:        engine.CompData `inspect:"-"`,
	// The other body. Empty: the world.
	connected:         engine.Ref_Local `ref:"Rigidbody"`,
	// The point on the axis, in the object's own space.
	anchor:            [3]f32,
	// The direction the object slides along, in its own space.
	axis:              [3]f32,
	// The two bodies collide with each other.
	enable_collision:  bool,
	use_limits:        bool,
	// The slide allowed each way, in meters from where the joint was built.
	lower_translation: f32,
	upper_translation: f32,
	use_motor:         bool,
	// The slide the motor aims at, in meters per second along the axis.
	motor_speed:       f32,
	// The most force the motor applies, in newtons.
	max_motor_force:   f32 `decor:min(0)`,
	// How stiffly the object springs back to where the joint was built, in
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

type_reset_SliderJoint :: proc(j: ^SliderJoint) {
	type_cleanup_SliderJoint(j)
	j.axis = {1, 0, 0}
	j.lower_translation = -1
	j.upper_translation = 1
	j.max_motor_force = 10000
}

type_cleanup_SliderJoint :: proc(j: ^SliderJoint) {
	_destroy_joint(&j.joint)
	engine.comp_zero(j)
}
