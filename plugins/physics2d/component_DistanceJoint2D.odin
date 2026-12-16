package physics2d

import b2 "vendor:box2d"
import "moonhug:packages/engine"

// Keeps two anchors at a distance: a rod, a rope, or a spring.
@(component={menu="Physics2D/DistanceJoint2D", icon="STRAIGHTEN"})
@(typ_guid={guid = "9b3e5d27-8a41-4f6c-b2d9-1e7a0c4f5b68"})
DistanceJoint2D :: struct {
	using base:        engine.CompData `inspect:"-"`,
	// The other body. Empty: a point fixed in the world.
	connected:         engine.Ref_Local `ref:"Rigidbody2D"`,
	// The anchor on this object, in its own space.
	anchor:            [2]f32,
	// The anchor on the other body, in its object's own space, or in the
	// world when there is none.
	connected_anchor:  [2]f32,
	// The distance is the anchors' when the joint is built.
	auto_distance:     bool,
	distance:          f32 `decor:min(0)`,
	// A rope: the anchors may come closer, never farther apart.
	max_distance_only: bool,
	// How stiffly the distance springs back, in hertz. 0 is a rigid rod.
	spring_frequency:  f32 `decor:min(0)`,
	// How fast the spring stops swinging: 0 never, 1 without overshooting.
	damping_ratio:     f32 `decor:range(0, 1)`,
	// The two bodies collide with each other.
	enable_collision:  bool,
	// Newtons above which the joint breaks. 0 never breaks.
	break_force:       f32 `decor:min(0)`,

	joint:  b2.JointId `json:"-" inspect:"-"`,
	warned: bool `json:"-" inspect:"-"`,
}

type_reset_DistanceJoint2D :: proc(j: ^DistanceJoint2D) {
	type_cleanup_DistanceJoint2D(j)
	j.auto_distance = true
	j.distance = 1
}

type_cleanup_DistanceJoint2D :: proc(j: ^DistanceJoint2D) {
	_destroy_joint(&j.joint)
	engine.comp_zero(j)
}
