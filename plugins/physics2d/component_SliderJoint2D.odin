package physics2d

import b2 "vendor:box2d"
import "moonhug:packages/engine"

// A slider: the object slides along an axis and does not turn relative to
// the other body.
@(component={menu="Physics2D/SliderJoint2D", icon="SWAP_HORIZ"})
@(typ_guid={guid = "57f7e501-9675-48ee-a2e4-3380732ca733"})
SliderJoint2D :: struct {
	using base:        engine.CompData `inspect:"-"`,
	// The other body. Empty: the world.
	connected:         engine.Ref_Local `ref:"Rigidbody2D"`,
	// The point on the axis, in the object's own space.
	anchor:            [2]f32,
	// The direction the object slides along, in its own space.
	axis:              [2]f32,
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

	joint:  b2.JointId `json:"-" inspect:"-"`,
	warned: bool `json:"-" inspect:"-"`,
}

type_reset_SliderJoint2D :: proc(j: ^SliderJoint2D) {
	type_cleanup_SliderJoint2D(j)
	j.axis = {1, 0}
	j.lower_translation = -1
	j.upper_translation = 1
	j.max_motor_force = 10000
}

type_cleanup_SliderJoint2D :: proc(j: ^SliderJoint2D) {
	_destroy_joint(&j.joint)
	engine.comp_zero(j)
}
