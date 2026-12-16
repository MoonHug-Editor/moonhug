package physics3d

import b3 "vendor:box3d"
import "moonhug:packages/engine"

// Keeps two anchors at a distance: a rod, a rope, or a spring.
@(component={menu="Physics/DistanceJoint", icon="STRAIGHTEN"})
@(typ_guid={guid = "c35e81b7-29d4-4a6f-9e0c-5f71a8b3d24e"})
DistanceJoint :: struct {
	using base:        engine.CompData `inspect:"-"`,
	// The other body. Empty: a point fixed in the world.
	connected:         engine.Ref_Local `ref:"Rigidbody"`,
	// The anchor on this object, in its own space.
	anchor:            [3]f32,
	// The anchor on the other body, in its object's own space, or in the
	// world when there is none.
	connected_anchor:  [3]f32,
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

	joint:  b3.JointId `json:"-" inspect:"-"`,
	warned: bool `json:"-" inspect:"-"`,
}

type_reset_DistanceJoint :: proc(j: ^DistanceJoint) {
	type_cleanup_DistanceJoint(j)
	j.auto_distance = true
	j.distance = 1
}

type_cleanup_DistanceJoint :: proc(j: ^DistanceJoint) {
	_destroy_joint(&j.joint)
	engine.comp_zero(j)
}
