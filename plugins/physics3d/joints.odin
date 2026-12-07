package physics3d

// Joints: a constraint between the Rigidbody on the joint's own object and
// another body, or a point fixed in the world. A hinge turns about an axis, a
// slider slides along one, a wheel spins on a sprung, steerable axle, a ball
// joint turns any way about a point, a distance joint keeps two anchors apart
// and a fixed joint holds two bodies as one. The 3D sibling of
// physics2d/joints.odin, with the same rules:
//
// - `connected` names the other body, a Rigidbody. Empty holds the object to
//   the world.
// - The fixed step builds a joint once both bodies exist, from the pose they
//   have then: the anchors are where they are at that moment, and the angle
//   between the bodies then is a hinge's zero.
// - Motor, limit and spring fields reach the live joint every step, so game
//   code drives a motor by setting motor_speed. The anchors, the axis, the
//   connected body and enable_collision apply when the joint is built:
//   disabling and enabling the component builds it again.
// - break_force and break_torque, when above 0: a step whose joint force or
//   torque goes above them breaks the joint. The joint goes and the
//   component is disabled.

import "core:math"
import "core:math/linalg"
import b3 "vendor:box3d"
import "moonhug:packages/engine"
import "moonhug:libs/log"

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

// Holds the two bodies together as one.
@(component={menu="Physics/FixedJoint", icon="LINK"})
@(typ_guid={guid = "8f04b6d2-71ea-4c39-b85d-e2a9c6f1037b"})
FixedJoint :: struct {
	using base:       engine.CompData `inspect:"-"`,
	// The other body. Empty: the world.
	connected:        engine.Ref_Local `ref:"Rigidbody"`,
	// The two bodies collide with each other.
	enable_collision: bool,
	// Newtons and newton-meters above which the joint breaks. 0 never breaks.
	break_force:      f32 `decor:min(0)`,
	break_torque:     f32 `decor:min(0)`,

	joint:  b3.JointId `json:"-" inspect:"-"`,
	warned: bool `json:"-" inspect:"-"`,
}

type_cleanup_FixedJoint :: proc(j: ^FixedJoint) {
	_destroy_joint(&j.joint)
	engine.comp_zero(j)
}

// The world point an anchor in `owner`'s own space is at now.
joint_anchor_world :: proc(owner: engine.Transform_Handle, anchor: [3]f32) -> [3]f32 {
	tw := engine.transform_world(owner)
	p := engine.trs_matrix(tw.position, tw.rotation, tw.scale) * [4]f32{anchor.x, anchor.y, anchor.z, 1}
	return p.xyz
}

// The world direction of an axis in `owner`'s own space, of length 1. +X
// for a zero axis.
joint_axis_world :: proc(owner: engine.Transform_Handle, axis: [3]f32) -> [3]f32 {
	tw := engine.transform_world(owner)
	d := engine.trs_matrix(tw.position, tw.rotation, tw.scale) * [4]f32{axis.x, axis.y, axis.z, 0}
	if n := linalg.normalize0(d.xyz); n != {} do return n
	return {1, 0, 0}
}

// The connected Rigidbody's object, {} for the world (an empty reference)
// or one that is gone.
joint_connected_object :: proc(connected: engine.Ref_Local) -> engine.Transform_Handle {
	if connected.handle == {} do return {}
	rb := cast(^Rigidbody)engine.world_pool_get(engine.ctx_world(), connected.handle)
	return rb != nil ? rb.owner : {}
}

// --- Sync ------------------------------------------------------------------------

// The two bodies of a joint on `owner`: `own` on the object, `other` the
// connected body or, for an empty reference, the ground body. ok=false while
// one does not exist yet. A joint on an object without a Rigidbody says so
// once.
@(private = "file")
_joint_bodies :: proc(w: ^engine.World, owner: engine.Transform_Handle, connected: engine.Ref_Local, warned: ^bool, kind: string) -> (own, other: b3.BodyId, ok: bool) {
	own, ok = body_of(owner)
	if !ok {
		if _, rb := engine.transform_get_comp(owner, Rigidbody); rb == nil && !warned^ {
			warned^ = true
			t := engine.pool_get(&w.transforms, engine.Handle(owner))
			log.warningf("[Physics3D] the %s on %q does nothing: it needs a Rigidbody on its own object", kind, t != nil ? t.name : "?")
		}
		return {}, {}, false
	}
	if connected.local_id == 0 && connected.handle == {} do return own, _ground(), true
	rb := cast(^Rigidbody)engine.world_pool_get(w, connected.handle)
	if rb == nil || !b3.Body_IsValid(rb.body) do return {}, {}, false
	return own, rb.body, true
}

// A static body at the origin, for joints that hold an object to the world.
@(private = "file")
_ground :: proc() -> b3.BodyId {
	if !b3.Body_IsValid(_state.ground) {
		def := b3.DefaultBodyDef()
		def.type = .staticBody
		_state.ground = b3.CreateBody(_state.world, def)
	}
	return _state.ground
}

// The frame `world` (a world position and rotation) in `body`'s own space.
@(private = "file")
_local_frame :: proc(body: b3.BodyId, p: [3]f32, q: b3.Quat) -> b3.Transform {
	return {p = b3.Body_GetLocalPoint(body, p), q = linalg.quaternion_inverse(b3.Body_GetRotation(body)) * q}
}

// The world rotation whose x axis is `x` and whose z axis is `z` made
// square to it. A z along x falls back to any z across it.
@(private = "file")
_frame_xz :: proc(x, z: [3]f32) -> b3.Quat {
	zz := linalg.normalize0(z - x * linalg.dot(x, z))
	if zz == {} do zz = linalg.normalize(linalg.cross(x, abs(x.x) < 0.9 ? [3]f32{1, 0, 0} : [3]f32{0, 1, 0}))
	m: b3.Matrix3
	m[0] = x
	m[1] = linalg.cross(zz, x)
	m[2] = zz
	return b3.MakeQuatFromMatrix(m)
}

// Builds missing joints, removes those of disabled components and pushes the
// live fields. Before the world step.
//
// Body A is the connected body and body B the joint's own object: box3d's
// angle and motor are B's turn relative to A, so they are the object's own.
_sync_joints :: proc(w: ^engine.World) {
	{
		it := engine.pool_iterator(hinge_joints(w))
		for j, _ in engine.pool_next(&it) {
			if !j.enabled {
				_destroy_joint(&j.joint)
				continue
			}
			if !b3.Joint_IsValid(j.joint) {
				own, other, ok := _joint_bodies(w, j.owner, j.connected, &j.warned, "HingeJoint")
				if !ok do continue
				// The joint turns about its frames' z axes: a frame whose z
				// is the hinge axis, at the pivot.
				pivot := joint_anchor_world(j.owner, j.anchor)
				q := b3.ComputeQuatBetweenUnitVectors({0, 0, 1}, joint_axis_world(j.owner, j.axis))
				def := b3.DefaultRevoluteJointDef()
				def.bodyIdA = other
				def.bodyIdB = own
				def.localFrameA = _local_frame(other, pivot, q)
				def.localFrameB = _local_frame(own, pivot, q)
				def.collideConnected = j.enable_collision
				j.joint = b3.CreateRevoluteJoint(_state.world, def)
			}
			_push_hinge(j)
		}
	}
	{
		it := engine.pool_iterator(distance_joints(w))
		for j, _ in engine.pool_next(&it) {
			if !j.enabled {
				_destroy_joint(&j.joint)
				continue
			}
			if !b3.Joint_IsValid(j.joint) {
				own, other, ok := _joint_bodies(w, j.owner, j.connected, &j.warned, "DistanceJoint")
				if !ok do continue
				from := joint_anchor_world(j.owner, j.anchor)
				to := j.connected_anchor
				if o := joint_connected_object(j.connected); o != {} do to = joint_anchor_world(o, j.connected_anchor)
				if j.auto_distance do j.distance = linalg.length(to - from)
				def := b3.DefaultDistanceJointDef()
				def.bodyIdA = other
				def.bodyIdB = own
				def.localFrameA = _local_frame(other, to, b3.Quat(1))
				def.localFrameB = _local_frame(own, from, b3.Quat(1))
				def.length = max(j.distance, 0.005)
				def.collideConnected = j.enable_collision
				j.joint = b3.CreateDistanceJoint(_state.world, def)
			}
			_push_distance(j)
		}
	}
	{
		it := engine.pool_iterator(slider_joints(w))
		for j, _ in engine.pool_next(&it) {
			if !j.enabled {
				_destroy_joint(&j.joint)
				continue
			}
			if !b3.Joint_IsValid(j.joint) {
				own, other, ok := _joint_bodies(w, j.owner, j.connected, &j.warned, "SliderJoint")
				if !ok do continue
				// The object slides along frame A's x axis: a frame whose x
				// is the slide axis, at the anchor.
				at := joint_anchor_world(j.owner, j.anchor)
				q := b3.ComputeQuatBetweenUnitVectors({1, 0, 0}, joint_axis_world(j.owner, j.axis))
				def := b3.DefaultPrismaticJointDef()
				def.bodyIdA = other
				def.bodyIdB = own
				def.localFrameA = _local_frame(other, at, q)
				def.localFrameB = _local_frame(own, at, q)
				def.collideConnected = j.enable_collision
				j.joint = b3.CreatePrismaticJoint(_state.world, def)
			}
			_push_slider(j)
		}
	}
	{
		it := engine.pool_iterator(wheel_joints(w))
		for j, _ in engine.pool_next(&it) {
			if !j.enabled {
				_destroy_joint(&j.joint)
				continue
			}
			if !b3.Joint_IsValid(j.joint) {
				own, other, ok := _joint_bodies(w, j.owner, j.connected, &j.warned, "WheelJoint")
				if !ok do continue
				// The wheel slides and steers along frame A's x axis and
				// spins about frame B's z axis: one frame with x the
				// suspension axis and z the axle, at the wheel's center.
				at := joint_anchor_world(j.owner, j.anchor)
				q := _frame_xz(joint_axis_world(j.owner, j.suspension_axis), joint_axis_world(j.owner, j.axis))
				def := b3.DefaultWheelJointDef()
				def.bodyIdA = other
				def.bodyIdB = own
				def.localFrameA = _local_frame(other, at, q)
				def.localFrameB = _local_frame(own, at, q)
				def.collideConnected = j.enable_collision
				j.joint = b3.CreateWheelJoint(_state.world, def)
			}
			_push_wheel(j)
		}
	}
	{
		it := engine.pool_iterator(ball_joints(w))
		for j, _ in engine.pool_next(&it) {
			if !j.enabled {
				_destroy_joint(&j.joint)
				continue
			}
			if !b3.Joint_IsValid(j.joint) {
				own, other, ok := _joint_bodies(w, j.owner, j.connected, &j.warned, "BallJoint")
				if !ok do continue
				// The cone is about frame A's z axis and the twist about
				// frame B's: a frame whose z is the joint's axis, at the pivot.
				pivot := joint_anchor_world(j.owner, j.anchor)
				q := b3.ComputeQuatBetweenUnitVectors({0, 0, 1}, joint_axis_world(j.owner, j.axis))
				def := b3.DefaultSphericalJointDef()
				def.bodyIdA = other
				def.bodyIdB = own
				def.localFrameA = _local_frame(other, pivot, q)
				def.localFrameB = _local_frame(own, pivot, q)
				def.collideConnected = j.enable_collision
				j.joint = b3.CreateSphericalJoint(_state.world, def)
			}
			_push_ball(j)
		}
	}
	{
		it := engine.pool_iterator(fixed_joints(w))
		for j, _ in engine.pool_next(&it) {
			if !j.enabled {
				_destroy_joint(&j.joint)
				continue
			}
			if b3.Joint_IsValid(j.joint) do continue
			own, other, ok := _joint_bodies(w, j.owner, j.connected, &j.warned, "FixedJoint")
			if !ok do continue
			// The weld frame: this body's own, as it is now.
			p, q := b3.Body_GetPosition(own), b3.Body_GetRotation(own)
			def := b3.DefaultWeldJointDef()
			def.bodyIdA = other
			def.bodyIdB = own
			def.localFrameA = _local_frame(other, p, q)
			def.localFrameB = _local_frame(own, p, q)
			def.collideConnected = j.enable_collision
			j.joint = b3.CreateWeldJoint(_state.world, def)
		}
	}
}

// The live fields of a hinge, set only when they differ: a change wakes the
// bodies, so a motor started on a sleeping body turns it.
@(private = "file")
_push_hinge :: proc(j: ^HingeJoint) {
	id := j.joint
	changed := false
	lo, hi := math.to_radians(min(j.lower_angle, j.upper_angle)), math.to_radians(max(j.lower_angle, j.upper_angle))
	if b3.RevoluteJoint_IsLimitEnabled(id) != j.use_limits {
		b3.RevoluteJoint_EnableLimit(id, j.use_limits)
		changed = true
	}
	if b3.RevoluteJoint_GetLowerLimit(id) != lo || b3.RevoluteJoint_GetUpperLimit(id) != hi {
		b3.RevoluteJoint_SetLimits(id, lo, hi)
		changed = true
	}
	if b3.RevoluteJoint_IsMotorEnabled(id) != j.use_motor {
		b3.RevoluteJoint_EnableMotor(id, j.use_motor)
		changed = true
	}
	speed := math.to_radians(j.motor_speed)
	if b3.RevoluteJoint_GetMotorSpeed(id) != speed {
		b3.RevoluteJoint_SetMotorSpeed(id, speed)
		changed = true
	}
	if b3.RevoluteJoint_GetMaxMotorTorque(id) != j.max_motor_torque {
		b3.RevoluteJoint_SetMaxMotorTorque(id, j.max_motor_torque)
		changed = true
	}
	if changed do b3.Joint_WakeBodies(id)
}

// A rod is the joint's rigid length. A spring springs toward it. A rope has
// no spring force and a limit of the length, so only stretching is stopped.
@(private = "file")
_push_distance :: proc(j: ^DistanceJoint) {
	id := j.joint
	changed := false
	spring := j.spring_frequency > 0 || j.max_distance_only
	if b3.DistanceJoint_IsSpringEnabled(id) != spring {
		b3.DistanceJoint_EnableSpring(id, spring)
		changed = true
	}
	if b3.DistanceJoint_GetSpringHertz(id) != j.spring_frequency {
		b3.DistanceJoint_SetSpringHertz(id, j.spring_frequency)
		changed = true
	}
	if b3.DistanceJoint_GetSpringDampingRatio(id) != j.damping_ratio {
		b3.DistanceJoint_SetSpringDampingRatio(id, j.damping_ratio)
		changed = true
	}
	length := max(j.distance, 0.005)
	if b3.DistanceJoint_GetLength(id) != length {
		b3.DistanceJoint_SetLength(id, length)
		changed = true
	}
	if b3.DistanceJoint_IsLimitEnabled(id) != j.max_distance_only {
		b3.DistanceJoint_EnableLimit(id, j.max_distance_only)
		changed = true
	}
	if j.max_distance_only && b3.DistanceJoint_GetMaxLength(id) != length {
		b3.DistanceJoint_SetLengthRange(id, 0, length)
		changed = true
	}
	if changed do b3.Joint_WakeBodies(id)
}

@(private = "file")
_push_slider :: proc(j: ^SliderJoint) {
	id := j.joint
	changed := false
	lo, hi := min(j.lower_translation, j.upper_translation), max(j.lower_translation, j.upper_translation)
	if b3.PrismaticJoint_IsLimitEnabled(id) != j.use_limits {
		b3.PrismaticJoint_EnableLimit(id, j.use_limits)
		changed = true
	}
	if b3.PrismaticJoint_GetLowerLimit(id) != lo || b3.PrismaticJoint_GetUpperLimit(id) != hi {
		b3.PrismaticJoint_SetLimits(id, lo, hi)
		changed = true
	}
	if b3.PrismaticJoint_IsMotorEnabled(id) != j.use_motor {
		b3.PrismaticJoint_EnableMotor(id, j.use_motor)
		changed = true
	}
	if b3.PrismaticJoint_GetMotorSpeed(id) != j.motor_speed {
		b3.PrismaticJoint_SetMotorSpeed(id, j.motor_speed)
		changed = true
	}
	if b3.PrismaticJoint_GetMaxMotorForce(id) != j.max_motor_force {
		b3.PrismaticJoint_SetMaxMotorForce(id, j.max_motor_force)
		changed = true
	}
	spring := j.spring_frequency > 0
	if b3.PrismaticJoint_IsSpringEnabled(id) != spring {
		b3.PrismaticJoint_EnableSpring(id, spring)
		changed = true
	}
	if b3.PrismaticJoint_GetSpringHertz(id) != j.spring_frequency {
		b3.PrismaticJoint_SetSpringHertz(id, j.spring_frequency)
		changed = true
	}
	if b3.PrismaticJoint_GetSpringDampingRatio(id) != j.damping_ratio {
		b3.PrismaticJoint_SetSpringDampingRatio(id, j.damping_ratio)
		changed = true
	}
	if changed do b3.Joint_WakeBodies(id)
}

@(private = "file")
_push_wheel :: proc(j: ^WheelJoint) {
	id := j.joint
	changed := false
	spring := j.spring_frequency > 0
	if b3.WheelJoint_IsSuspensionEnabled(id) != spring {
		b3.WheelJoint_EnableSuspension(id, spring)
		changed = true
	}
	if b3.WheelJoint_GetSuspensionHertz(id) != j.spring_frequency {
		b3.WheelJoint_SetSuspensionHertz(id, j.spring_frequency)
		changed = true
	}
	if b3.WheelJoint_GetSuspensionDampingRatio(id) != j.damping_ratio {
		b3.WheelJoint_SetSuspensionDampingRatio(id, j.damping_ratio)
		changed = true
	}
	lo, hi := min(j.lower_translation, j.upper_translation), max(j.lower_translation, j.upper_translation)
	if b3.WheelJoint_IsSuspensionLimitEnabled(id) != j.use_limits {
		b3.WheelJoint_EnableSuspensionLimit(id, j.use_limits)
		changed = true
	}
	if b3.WheelJoint_GetLowerSuspensionLimit(id) != lo || b3.WheelJoint_GetUpperSuspensionLimit(id) != hi {
		b3.WheelJoint_SetSuspensionLimits(id, lo, hi)
		changed = true
	}
	if b3.WheelJoint_IsSpinMotorEnabled(id) != j.use_motor {
		b3.WheelJoint_EnableSpinMotor(id, j.use_motor)
		changed = true
	}
	speed := math.to_radians(j.motor_speed)
	if b3.WheelJoint_GetSpinMotorSpeed(id) != speed {
		b3.WheelJoint_SetSpinMotorSpeed(id, speed)
		changed = true
	}
	if b3.WheelJoint_GetMaxSpinTorque(id) != j.max_motor_torque {
		b3.WheelJoint_SetMaxSpinTorque(id, j.max_motor_torque)
		changed = true
	}
	if b3.WheelJoint_IsSteeringEnabled(id) != j.use_steering {
		b3.WheelJoint_EnableSteering(id, j.use_steering)
		changed = true
	}
	steer := math.to_radians(j.steer_angle)
	if b3.WheelJoint_GetTargetSteeringAngle(id) != steer {
		b3.WheelJoint_SetTargetSteeringAngle(id, steer)
		changed = true
	}
	if b3.WheelJoint_GetMaxSteeringTorque(id) != j.max_steering_torque {
		b3.WheelJoint_SetMaxSteeringTorque(id, j.max_steering_torque)
		changed = true
	}
	if changed do b3.Joint_WakeBodies(id)
}

@(private = "file")
_push_ball :: proc(j: ^BallJoint) {
	id := j.joint
	changed := false
	if b3.SphericalJoint_IsConeLimitEnabled(id) != j.use_cone_limit {
		b3.SphericalJoint_EnableConeLimit(id, j.use_cone_limit)
		changed = true
	}
	cone := math.to_radians(clamp(j.cone_angle, 0, 180))
	if b3.SphericalJoint_GetConeLimit(id) != cone {
		b3.SphericalJoint_SetConeLimit(id, cone)
		changed = true
	}
	if b3.SphericalJoint_IsTwistLimitEnabled(id) != j.use_twist_limit {
		b3.SphericalJoint_EnableTwistLimit(id, j.use_twist_limit)
		changed = true
	}
	lo, hi := math.to_radians(min(j.lower_twist_angle, j.upper_twist_angle)), math.to_radians(max(j.lower_twist_angle, j.upper_twist_angle))
	if b3.SphericalJoint_GetLowerTwistLimit(id) != lo || b3.SphericalJoint_GetUpperTwistLimit(id) != hi {
		b3.SphericalJoint_SetTwistLimits(id, lo, hi)
		changed = true
	}
	spring := j.spring_frequency > 0
	if b3.SphericalJoint_IsSpringEnabled(id) != spring {
		b3.SphericalJoint_EnableSpring(id, spring)
		changed = true
	}
	if b3.SphericalJoint_GetSpringHertz(id) != j.spring_frequency {
		b3.SphericalJoint_SetSpringHertz(id, j.spring_frequency)
		changed = true
	}
	if b3.SphericalJoint_GetSpringDampingRatio(id) != j.damping_ratio {
		b3.SphericalJoint_SetSpringDampingRatio(id, j.damping_ratio)
		changed = true
	}
	if changed do b3.Joint_WakeBodies(id)
}

// Breaks the joints whose force or torque in the step went over their
// limits, and keeps each for the joint break hooks. After the world step.
_break_joints :: proc(w: ^engine.World) {
	clear(&_state.joint_breaks)
	check :: proc(id: ^b3.JointId, enabled: ^bool, force, torque: f32) -> bool {
		if !b3.Joint_IsValid(id^) || force <= 0 && torque <= 0 do return false
		over := force > 0 && linalg.length(b3.Joint_GetConstraintForce(id^)) > force
		over ||= torque > 0 && linalg.length(b3.Joint_GetConstraintTorque(id^)) > torque
		if !over do return false
		_destroy_joint(id)
		enabled^ = false
		return true
	}
	{
		it := engine.pool_iterator(hinge_joints(w))
		for j, h in engine.pool_next(&it) do if check(&j.joint, &j.enabled, j.break_force, j.break_torque) do _joint_broke(j.owner, h, .HingeJoint)
	}
	{
		it := engine.pool_iterator(distance_joints(w))
		for j, h in engine.pool_next(&it) do if check(&j.joint, &j.enabled, j.break_force, 0) do _joint_broke(j.owner, h, .DistanceJoint)
	}
	{
		it := engine.pool_iterator(slider_joints(w))
		for j, h in engine.pool_next(&it) do if check(&j.joint, &j.enabled, j.break_force, j.break_torque) do _joint_broke(j.owner, h, .SliderJoint)
	}
	{
		it := engine.pool_iterator(wheel_joints(w))
		for j, h in engine.pool_next(&it) do if check(&j.joint, &j.enabled, j.break_force, j.break_torque) do _joint_broke(j.owner, h, .WheelJoint)
	}
	{
		it := engine.pool_iterator(ball_joints(w))
		for j, h in engine.pool_next(&it) do if check(&j.joint, &j.enabled, j.break_force, j.break_torque) do _joint_broke(j.owner, h, .BallJoint)
	}
	{
		it := engine.pool_iterator(fixed_joints(w))
		for j, h in engine.pool_next(&it) do if check(&j.joint, &j.enabled, j.break_force, j.break_torque) do _joint_broke(j.owner, h, .FixedJoint)
	}
}

// A joint the step broke, for the joint break hooks.
Joint_Break :: struct {
	owner: engine.Transform_Handle,
	joint: engine.Handle,
}

@(private = "file")
_joint_broke :: proc(owner: engine.Transform_Handle, h: engine.Handle, key: engine.TypeKey) {
	joint := h
	joint.type_key = key
	append(&_state.joint_breaks, Joint_Break{owner, joint})
}

_destroy_joint :: proc(joint: ^b3.JointId) {
	if _state.world_ready && b3.Joint_IsValid(joint^) do b3.DestroyJoint(joint^, true)
	joint^ = {}
}
