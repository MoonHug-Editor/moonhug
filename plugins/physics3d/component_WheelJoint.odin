package physics3d

import b3 "vendor:box3d"
import "moonhug:packages/engine"

// A wheel on a chassis: the joint's object is the wheel and `connected` the
// chassis. The wheel spins freely about its axle, rides a spring along the
// suspension axis and may steer about it.
@(component={menu="Physics/WheelJoint", icon="TIRE_REPAIR"})
@(typ_guid={guid = "69f4428a-2b6b-4bf1-8ef1-c890f6ce2e4a"})
WheelJoint :: struct {
	using base:          engine.CompData `inspect:"-"`,
	// The chassis. Empty: the world.
	connected:           engine.Ref_Local `ref:"Rigidbody"`,
	// The wheel's center, in the object's own space.
	anchor:              [3]f32,
	// The axle the wheel spins about, in the object's own space.
	axis:                [3]f32,
	// The direction the suspension moves along and the wheel steers about,
	// in the object's own space. Only its part across the axle counts.
	suspension_axis:     [3]f32,
	// The two bodies collide with each other.
	enable_collision:    bool,
	// How stiff the suspension is, in hertz. 0: the wheel slides freely
	// along the suspension axis.
	spring_frequency:    f32 `decor:min(0)`,
	// How fast the suspension stops bouncing: 0 never, 1 without overshooting.
	damping_ratio:       f32 `decor:range(0, 1)`,
	use_limits:          bool,
	// The suspension travel each way, in meters from where the joint was built.
	lower_translation:   f32,
	upper_translation:   f32,
	use_motor:           bool,
	// The spin the motor aims at, in degrees per second, counterclockwise
	// seen from where the axle points.
	motor_speed:         f32,
	// The most torque the motor applies, in newton-meters.
	max_motor_torque:    f32 `decor:min(0)`,
	// Off: the wheel points the way it was built. On: it turns about the
	// suspension axis toward steer_angle.
	use_steering:        bool,
	// The steering angle aimed at, in degrees from the way the wheel was built.
	steer_angle:         f32 `decor:range(-90, 90)`,
	// The most torque the steering applies, in newton-meters.
	max_steering_torque: f32 `decor:min(0)`,
	// Newtons and newton-meters above which the joint breaks. 0 never breaks.
	break_force:         f32 `decor:min(0)`,
	break_torque:        f32 `decor:min(0)`,

	joint:  b3.JointId `json:"-" inspect:"-"`,
	warned: bool `json:"-" inspect:"-"`,
}

type_reset_WheelJoint :: proc(j: ^WheelJoint) {
	type_cleanup_WheelJoint(j)
	j.axis = {1, 0, 0}
	j.suspension_axis = {0, 1, 0}
	j.spring_frequency = 4
	j.damping_ratio = 0.7
	j.lower_translation = -0.25
	j.upper_translation = 0.25
	j.max_motor_torque = 10000
	j.max_steering_torque = 10000
}

type_cleanup_WheelJoint :: proc(j: ^WheelJoint) {
	_destroy_joint(&j.joint)
	engine.comp_zero(j)
}
