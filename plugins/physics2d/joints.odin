package physics2d

// Joints: a constraint between the Rigidbody2D on the joint's own object and
// another body, or a point fixed in the world. A hinge turns about a point, a
// slider slides along an axis, a wheel turns freely on a sprung axis, a
// distance joint keeps two anchors apart and a fixed joint holds two bodies
// as one.
//
// - `connected` names the other body, a Rigidbody2D. Empty holds the object
//   to the world.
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
// - A disabled joint has no live joint. Enabled again, it is built again
//   from the pose of that moment.

import "core:fmt"
import "core:math"
import "core:math/linalg"
import b2 "vendor:box2d"
import "moonhug:packages/engine"
import "moonhug:libs/log"

// The world point an anchor in `owner`'s own space is at now.
joint_anchor_world :: proc(owner: engine.Transform_Handle, anchor: [2]f32) -> [2]f32 {
	tw := engine.transform_world(owner)
	p := engine.trs_matrix(tw.position, tw.rotation, tw.scale) * [4]f32{anchor.x, anchor.y, 0, 1}
	return p.xy
}

// The world direction of an axis in `owner`'s own space, of length 1. +X
// for a zero axis.
joint_axis_world :: proc(owner: engine.Transform_Handle, axis: [2]f32) -> [2]f32 {
	tw := engine.transform_world(owner)
	d := engine.trs_matrix(tw.position, tw.rotation, tw.scale) * [4]f32{axis.x, axis.y, 0, 0}
	if n := linalg.normalize0(d.xy); n != {} do return n
	return {1, 0}
}

// The connected Rigidbody2D's object, {} for the world (an empty reference)
// or one that is gone.
joint_connected_object :: proc(connected: engine.Ref_Local) -> engine.Transform_Handle {
	if connected.handle == {} do return {}
	rb := cast(^Rigidbody2D)engine.world_pool_get(engine.ctx_world(), connected.handle)
	return rb != nil ? rb.owner : {}
}

// --- Sync ------------------------------------------------------------------------

// The two bodies of a joint on `owner`, ok=false while one does not exist
// yet. `connected` empty is the world: the ground body. A joint on an object
// without a Rigidbody2D says so once.
@(private = "file")
_joint_bodies :: proc(w: ^engine.World, owner: engine.Transform_Handle, connected: engine.Ref_Local, warned: ^bool, kind: string) -> (a, b: b2.BodyId, ok: bool) {
	a, ok = body_of(owner)
	if !ok {
		if _, rb := engine.transform_get_comp(owner, Rigidbody2D); rb == nil && !warned^ {
			warned^ = true
			log.warningf("[Physics2D] the %s on %q does nothing: it needs a Rigidbody2D on its own object", kind, _owner_name(w, owner))
		}
		return {}, {}, false
	}
	if connected.local_id == 0 && connected.handle == {} do return a, _ground(), true
	rb := cast(^Rigidbody2D)engine.world_pool_get(w, connected.handle)
	if rb == nil || !b2.Body_IsValid(rb.body) do return {}, {}, false
	return a, rb.body, true
}

// A static body at the origin, for joints that hold an object to the world.
@(private = "file")
_ground :: proc() -> b2.BodyId {
	if !b2.Body_IsValid(_state.ground) {
		def := b2.DefaultBodyDef()
		def.type = .staticBody
		_state.ground = b2.CreateBody(_state.world, def)
	}
	return _state.ground
}

@(private = "file")
_owner_name :: proc(w: ^engine.World, tH: engine.Transform_Handle) -> string {
	t := engine.pool_get(&w.transforms, engine.Handle(tH))
	return t != nil ? t.name : fmt.tprintf("%v", tH)
}

// A joint frame at world point `p` whose x axis points along the world
// direction `x`, in `body`'s own space.
@(private = "file")
_axis_frame :: proc(body: b2.BodyId, p, x: [2]f32) -> b2.Transform {
	return {p = b2.Body_GetLocalPoint(body, p), q = b2.InvMulRot(b2.Body_GetRotation(body), b2.Rot{c = x.x, s = x.y})}
}

// Builds missing joints, removes those of disabled components and pushes the
// live fields. Before the world step.
_sync_joints :: proc(w: ^engine.World) {
	{
		it := engine.pool_iterator(pool_get_HingeJoint2D(w))
		for j, _ in engine.pool_next(&it) {
			if !j.enabled {
				_destroy_joint(&j.joint)
				continue
			}
			if !b2.Joint_IsValid(j.joint) {
				a, b, ok := _joint_bodies(w, j.owner, j.connected, &j.warned, "HingeJoint2D")
				if !ok do continue
				// box2d's angle and motor are body B's turn relative to body
				// A: B is the joint's own object, so a positive speed turns
				// it counterclockwise and the limits are its own turn.
				pivot := joint_anchor_world(j.owner, j.anchor)
				def := b2.DefaultRevoluteJointDef()
				def.bodyIdA = b
				def.bodyIdB = a
				// Both frames point the same way in the world now, so the
				// joint's angle starts at zero.
				def.localFrameA = {p = b2.Body_GetLocalPoint(b, pivot), q = b2.Rot_identity}
				def.localFrameB = {p = b2.Body_GetLocalPoint(a, pivot), q = b2.InvMulRot(b2.Body_GetRotation(a), b2.Body_GetRotation(b))}
				def.collideConnected = j.enable_collision
				j.joint = b2.CreateRevoluteJoint(_state.world, def)
			}
			_push_hinge(j)
		}
	}
	{
		it := engine.pool_iterator(pool_get_DistanceJoint2D(w))
		for j, _ in engine.pool_next(&it) {
			if !j.enabled {
				_destroy_joint(&j.joint)
				continue
			}
			if !b2.Joint_IsValid(j.joint) {
				a, b, ok := _joint_bodies(w, j.owner, j.connected, &j.warned, "DistanceJoint2D")
				if !ok do continue
				from := joint_anchor_world(j.owner, j.anchor)
				to := j.connected_anchor
				if other := joint_connected_object(j.connected); other != {} do to = joint_anchor_world(other, j.connected_anchor)
				if j.auto_distance do j.distance = linalg.length(to - from)
				def := b2.DefaultDistanceJointDef()
				def.bodyIdA = a
				def.bodyIdB = b
				def.localFrameA.p = b2.Body_GetLocalPoint(a, from)
				def.localFrameB.p = b2.Body_GetLocalPoint(b, to)
				def.length = max(j.distance, 0.005)
				def.collideConnected = j.enable_collision
				j.joint = b2.CreateDistanceJoint(_state.world, def)
			}
			_push_distance(j)
		}
	}
	// Sliders and wheels: body A is the other body and B the joint's own
	// object, both frames at the anchor with their x axis along the joint's
	// axis. B slides along A's x axis, and a wheel's motor is B's own spin.
	{
		it := engine.pool_iterator(pool_get_SliderJoint2D(w))
		for j, _ in engine.pool_next(&it) {
			if !j.enabled {
				_destroy_joint(&j.joint)
				continue
			}
			if !b2.Joint_IsValid(j.joint) {
				a, b, ok := _joint_bodies(w, j.owner, j.connected, &j.warned, "SliderJoint2D")
				if !ok do continue
				at, x := joint_anchor_world(j.owner, j.anchor), joint_axis_world(j.owner, j.axis)
				def := b2.DefaultPrismaticJointDef()
				def.bodyIdA = b
				def.bodyIdB = a
				def.localFrameA = _axis_frame(b, at, x)
				def.localFrameB = _axis_frame(a, at, x)
				def.collideConnected = j.enable_collision
				j.joint = b2.CreatePrismaticJoint(_state.world, def)
			}
			_push_slider(j)
		}
	}
	{
		it := engine.pool_iterator(pool_get_WheelJoint2D(w))
		for j, _ in engine.pool_next(&it) {
			if !j.enabled {
				_destroy_joint(&j.joint)
				continue
			}
			if !b2.Joint_IsValid(j.joint) {
				a, b, ok := _joint_bodies(w, j.owner, j.connected, &j.warned, "WheelJoint2D")
				if !ok do continue
				at, x := joint_anchor_world(j.owner, j.anchor), joint_axis_world(j.owner, j.axis)
				def := b2.DefaultWheelJointDef()
				def.bodyIdA = b
				def.bodyIdB = a
				def.localFrameA = _axis_frame(b, at, x)
				def.localFrameB = _axis_frame(a, at, x)
				def.collideConnected = j.enable_collision
				j.joint = b2.CreateWheelJoint(_state.world, def)
			}
			_push_wheel(j)
		}
	}
	{
		it := engine.pool_iterator(pool_get_FixedJoint2D(w))
		for j, _ in engine.pool_next(&it) {
			if !j.enabled {
				_destroy_joint(&j.joint)
				continue
			}
			if b2.Joint_IsValid(j.joint) do continue
			a, b, ok := _joint_bodies(w, j.owner, j.connected, &j.warned, "FixedJoint2D")
			if !ok do continue
			// The weld point: this object's origin.
			at := b2.Body_GetPosition(a)
			def := b2.DefaultWeldJointDef()
			def.bodyIdA = a
			def.bodyIdB = b
			// Both frames point the same way in the world now: the weld
			// keeps the bodies' turn relative to each other as it is.
			def.localFrameA = {p = b2.Body_GetLocalPoint(a, at), q = b2.Rot_identity}
			def.localFrameB = {p = b2.Body_GetLocalPoint(b, at), q = b2.InvMulRot(b2.Body_GetRotation(b), b2.Body_GetRotation(a))}
			def.collideConnected = j.enable_collision
			j.joint = b2.CreateWeldJoint(_state.world, def)
		}
	}
}

// The live fields of a hinge, set only when they differ: a change wakes the
// bodies, so a motor started on a sleeping body turns it.
@(private = "file")
_push_hinge :: proc(j: ^HingeJoint2D) {
	id := j.joint
	changed := false
	lo, hi := math.to_radians(min(j.lower_angle, j.upper_angle)), math.to_radians(max(j.lower_angle, j.upper_angle))
	if b2.RevoluteJoint_IsLimitEnabled(id) != j.use_limits {
		b2.RevoluteJoint_EnableLimit(id, j.use_limits)
		changed = true
	}
	if b2.RevoluteJoint_GetLowerLimit(id) != lo || b2.RevoluteJoint_GetUpperLimit(id) != hi {
		b2.RevoluteJoint_SetLimits(id, lo, hi)
		changed = true
	}
	if b2.RevoluteJoint_IsMotorEnabled(id) != j.use_motor {
		b2.RevoluteJoint_EnableMotor(id, j.use_motor)
		changed = true
	}
	speed := math.to_radians(j.motor_speed)
	if b2.RevoluteJoint_GetTargetMotorSpeed(id) != speed {
		b2.RevoluteJoint_SetTargetMotorSpeed(id, speed)
		changed = true
	}
	if b2.RevoluteJoint_GetMaxMotorTorque(id) != j.max_motor_torque {
		b2.RevoluteJoint_SetMaxMotorTorque(id, j.max_motor_torque)
		changed = true
	}
	if changed do b2.Joint_WakeBodies(id)
}

// A rod is the joint's rigid length. A spring springs toward it. A rope has
// no spring force and a limit of the length, so only stretching is stopped.
@(private = "file")
_push_distance :: proc(j: ^DistanceJoint2D) {
	id := j.joint
	changed := false
	spring := j.spring_frequency > 0 || j.max_distance_only
	if b2.DistanceJoint_IsSpringEnabled(id) != spring {
		b2.DistanceJoint_EnableSpring(id, spring)
		changed = true
	}
	if b2.DistanceJoint_GetSpringHertz(id) != j.spring_frequency {
		b2.DistanceJoint_SetSpringHertz(id, j.spring_frequency)
		changed = true
	}
	if b2.DistanceJoint_GetSpringDampingRatio(id) != j.damping_ratio {
		b2.DistanceJoint_SetSpringDampingRatio(id, j.damping_ratio)
		changed = true
	}
	length := max(j.distance, 0.005)
	if b2.DistanceJoint_GetRestLength(id) != length {
		b2.DistanceJoint_SetRestLength(id, length)
		changed = true
	}
	if b2.DistanceJoint_IsLimitEnabled(id) != j.max_distance_only {
		b2.DistanceJoint_EnableLimit(id, j.max_distance_only)
		changed = true
	}
	if j.max_distance_only && b2.DistanceJoint_GetUpperLimit(id) != length {
		b2.DistanceJoint_SetLimits(id, 0, length)
		changed = true
	}
	if changed do b2.Joint_WakeBodies(id)
}

@(private = "file")
_push_slider :: proc(j: ^SliderJoint2D) {
	id := j.joint
	changed := false
	lo, hi := min(j.lower_translation, j.upper_translation), max(j.lower_translation, j.upper_translation)
	if b2.PrismaticJoint_IsLimitEnabled(id) != j.use_limits {
		b2.PrismaticJoint_EnableLimit(id, j.use_limits)
		changed = true
	}
	if b2.PrismaticJoint_GetLowerLimit(id) != lo || b2.PrismaticJoint_GetUpperLimit(id) != hi {
		b2.PrismaticJoint_SetLimits(id, lo, hi)
		changed = true
	}
	if b2.PrismaticJoint_IsMotorEnabled(id) != j.use_motor {
		b2.PrismaticJoint_EnableMotor(id, j.use_motor)
		changed = true
	}
	if b2.PrismaticJoint_GetTargetMotorSpeed(id) != j.motor_speed {
		b2.PrismaticJoint_SetTargetMotorSpeed(id, j.motor_speed)
		changed = true
	}
	if b2.PrismaticJoint_GetMaxMotorForce(id) != j.max_motor_force {
		b2.PrismaticJoint_SetMaxMotorForce(id, j.max_motor_force)
		changed = true
	}
	spring := j.spring_frequency > 0
	if b2.PrismaticJoint_IsSpringEnabled(id) != spring {
		b2.PrismaticJoint_EnableSpring(id, spring)
		changed = true
	}
	if b2.PrismaticJoint_GetSpringHertz(id) != j.spring_frequency {
		b2.PrismaticJoint_SetSpringHertz(id, j.spring_frequency)
		changed = true
	}
	if b2.PrismaticJoint_GetSpringDampingRatio(id) != j.damping_ratio {
		b2.PrismaticJoint_SetSpringDampingRatio(id, j.damping_ratio)
		changed = true
	}
	if changed do b2.Joint_WakeBodies(id)
}

@(private = "file")
_push_wheel :: proc(j: ^WheelJoint2D) {
	id := j.joint
	changed := false
	spring := j.spring_frequency > 0
	if b2.WheelJoint_IsSpringEnabled(id) != spring {
		b2.WheelJoint_EnableSpring(id, spring)
		changed = true
	}
	if b2.WheelJoint_GetSpringHertz(id) != j.spring_frequency {
		b2.WheelJoint_SetSpringHertz(id, j.spring_frequency)
		changed = true
	}
	if b2.WheelJoint_GetSpringDampingRatio(id) != j.damping_ratio {
		b2.WheelJoint_SetSpringDampingRatio(id, j.damping_ratio)
		changed = true
	}
	lo, hi := min(j.lower_translation, j.upper_translation), max(j.lower_translation, j.upper_translation)
	if b2.WheelJoint_IsLimitEnabled(id) != j.use_limits {
		b2.WheelJoint_EnableLimit(id, j.use_limits)
		changed = true
	}
	if b2.WheelJoint_GetLowerLimit(id) != lo || b2.WheelJoint_GetUpperLimit(id) != hi {
		b2.WheelJoint_SetLimits(id, lo, hi)
		changed = true
	}
	if b2.WheelJoint_IsMotorEnabled(id) != j.use_motor {
		b2.WheelJoint_EnableMotor(id, j.use_motor)
		changed = true
	}
	speed := math.to_radians(j.motor_speed)
	if b2.WheelJoint_GetTargetMotorSpeed(id) != speed {
		b2.WheelJoint_SetTargetMotorSpeed(id, speed)
		changed = true
	}
	if b2.WheelJoint_GetMaxMotorTorque(id) != j.max_motor_torque {
		b2.WheelJoint_SetMaxMotorTorque(id, j.max_motor_torque)
		changed = true
	}
	if changed do b2.Joint_WakeBodies(id)
}

// Breaks the joints whose force or torque in the step went over their
// limits, and keeps each for the joint break hooks. After the world step.
_break_joints :: proc(w: ^engine.World) {
	clear(&_state.joint_breaks)
	check :: proc(id: ^b2.JointId, enabled: ^bool, force, torque: f32) -> bool {
		if !b2.Joint_IsValid(id^) || force <= 0 && torque <= 0 do return false
		over := force > 0 && linalg.length(b2.Joint_GetConstraintForce(id^)) > force
		over ||= torque > 0 && abs(b2.Joint_GetConstraintTorque(id^)) > torque
		if !over do return false
		_destroy_joint(id)
		enabled^ = false
		return true
	}
	{
		it := engine.pool_iterator(pool_get_HingeJoint2D(w))
		for j, h in engine.pool_next(&it) do if check(&j.joint, &j.enabled, j.break_force, j.break_torque) do _joint_broke(j.owner, h, .HingeJoint2D)
	}
	{
		it := engine.pool_iterator(pool_get_DistanceJoint2D(w))
		for j, h in engine.pool_next(&it) do if check(&j.joint, &j.enabled, j.break_force, 0) do _joint_broke(j.owner, h, .DistanceJoint2D)
	}
	{
		it := engine.pool_iterator(pool_get_SliderJoint2D(w))
		for j, h in engine.pool_next(&it) do if check(&j.joint, &j.enabled, j.break_force, j.break_torque) do _joint_broke(j.owner, h, .SliderJoint2D)
	}
	{
		it := engine.pool_iterator(pool_get_WheelJoint2D(w))
		for j, h in engine.pool_next(&it) do if check(&j.joint, &j.enabled, j.break_force, j.break_torque) do _joint_broke(j.owner, h, .WheelJoint2D)
	}
	{
		it := engine.pool_iterator(pool_get_FixedJoint2D(w))
		for j, h in engine.pool_next(&it) do if check(&j.joint, &j.enabled, j.break_force, j.break_torque) do _joint_broke(j.owner, h, .FixedJoint2D)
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

_destroy_joint :: proc(joint: ^b2.JointId) {
	if _state.world_ready && b2.Joint_IsValid(joint^) do b2.DestroyJoint(joint^)
	joint^ = {}
}
