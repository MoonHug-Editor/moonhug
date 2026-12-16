package physics2d

import b2 "vendor:box2d"
import "moonhug:packages/engine"

// A wheel on a chassis: the joint's object is the wheel and `connected` the
// chassis. The wheel turns freely and rides a spring along the suspension
// axis.
@(component={menu="Physics2D/WheelJoint2D", icon="TIRE_REPAIR"})
@(typ_guid={guid = "f9067ecc-5721-48dc-b4f5-6da9a43ab170"})
WheelJoint2D :: struct {
	using base:        engine.CompData `inspect:"-"`,
	// The chassis. Empty: the world.
	connected:         engine.Ref_Local `ref:"Rigidbody2D"`,
	// The wheel's center, in the object's own space.
	anchor:            [2]f32,
	// The direction the suspension moves along, in the object's own space.
	axis:              [2]f32,
	// The two bodies collide with each other.
	enable_collision:  bool,
	// How stiff the suspension is, in hertz. 0: the wheel slides freely
	// along the axis.
	spring_frequency:  f32 `decor:min(0)`,
	// How fast the suspension stops bouncing: 0 never, 1 without overshooting.
	damping_ratio:     f32 `decor:range(0, 1)`,
	use_limits:        bool,
	// The suspension travel each way, in meters from where the joint was built.
	lower_translation: f32,
	upper_translation: f32,
	use_motor:         bool,
	// The spin the motor aims at, in degrees per second, counterclockwise.
	motor_speed:       f32,
	// The most torque the motor applies, in newton-meters.
	max_motor_torque:  f32 `decor:min(0)`,
	// Newtons and newton-meters above which the joint breaks. 0 never breaks.
	break_force:       f32 `decor:min(0)`,
	break_torque:      f32 `decor:min(0)`,

	joint:  b2.JointId `json:"-" inspect:"-"`,
	warned: bool `json:"-" inspect:"-"`,
}

type_reset_WheelJoint2D :: proc(j: ^WheelJoint2D) {
	type_cleanup_WheelJoint2D(j)
	j.axis = {0, 1}
	j.spring_frequency = 4
	j.damping_ratio = 0.7
	j.lower_translation = -0.25
	j.upper_translation = 0.25
	j.max_motor_torque = 10000
}

type_cleanup_WheelJoint2D :: proc(j: ^WheelJoint2D) {
	_destroy_joint(&j.joint)
	engine.comp_zero(j)
}
