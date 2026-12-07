package physics3d_sample

// The scripts of the machine scene (assets/physics3d_sample.scene): a ball
// goes around a chain of stations on an upright wall, and each station is
// one object with its own script. Exhibits on the floor in front show the
// rest: a pool, a magnet, a fan, bullets and a ramp of shapes.
//
// - A sensor turns a Machine3DSwitch on: Machine3DTrigger (a trigger collider),
//   Machine3DEye (a ray) and Machine3DBell (a hit).
// - An actor reads the Machine3DSwitch on its own object: Machine3DMotor,
//   Machine3DCannon, Machine3DWalker, Machine3DElevator and Machine3DFan.
// - A look is a child object with a MeshRenderer. A switch, a bell and a
//   poke show what they do by giving it another material.
// - Machine3DRope only draws: a bar from a hook to the body a joint holds.
// - Machine3DPoke takes the pointer: a click pushes its body. The camera's
//   PhysicsRaycaster is what lets the pointer reach a collider.
// - The elevator ends a lap. `machine_lap` goes up by one, and every script
//   puts its object back to how the scene starts: Machine3DReset does it for a
//   plain rigidbody. Machine3DRespawn puts an exhibit's body back on a timer.

import "core:math"
import "core:math/linalg"
import b3 "vendor:box3d"
import "moonhug:packages/engine"
import pointer "moonhug:packages/engine/pointer"
import physics3d "moonhug:packages/physics3d"

// The lap the machine is on. A script that sees a new value resets itself.
machine_lap: int

@(private = "file")
_is_ball :: proc(tH: engine.Transform_Handle) -> bool {
	_, m := engine.transform_get_comp(tH, Machine3DBall)
	return m != nil
}

// The body of `tH` when it is a dynamic one.
@(private = "file")
_dynamic_body :: proc(tH: engine.Transform_Handle) -> (b3.BodyId, bool) {
	body, ok := physics3d.body_of(tH)
	if !ok || b3.Body_GetType(body) != .dynamicBody do return {}, false
	return body, true
}

// The object's own X axis in the world.
@(private = "file")
_forward :: proc(tH: engine.Transform_Handle) -> [3]f32 {
	q := engine.transform_world(tH).rotation
	return linalg.quaternion128_mul_vector3(quaternion(x = q.x, y = q.y, z = q.z, w = q.w), [3]f32{1, 0, 0})
}

// Gives a look its material: the first material of the MeshRenderer.
@(private = "file")
_set_material :: proc(look: engine.Ref_Local, material: engine.PPtr) {
	r := cast(^engine.MeshRenderer)engine.world_pool_get(engine.ctx_world(), look.handle)
	if r == nil || len(r.materials) == 0 || material.guid == {} do return
	r.materials[0] = material
}

// The first material of a look's MeshRenderer.
@(private = "file")
_material_of :: proc(look: engine.Ref_Local) -> engine.PPtr {
	r := cast(^engine.MeshRenderer)engine.world_pool_get(engine.ctx_world(), look.handle)
	if r == nil || len(r.materials) == 0 do return {}
	return r.materials[0]
}

// --- The ball ------------------------------------------------------------------

// Marks the ball: the sensors react to it and to nothing else.
@(component={menu="Demo/Machine3DBall"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f01"})
Machine3DBall :: struct {
	using base: engine.CompData `inspect:"-"`,
}

// --- The switch ----------------------------------------------------------------

// On or off. Sensors turn it on, the actor on the same object reads it, and
// `look` shows it.
@(component={menu="Demo/Machine3DSwitch"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f02"})
Machine3DSwitch :: struct {
	using base:  engine.CompData `inspect:"-"`,
	on:          bool,
	// Seconds between a sensor's signal and the switch going on.
	delay:       f32 `decor:min(0)`,
	// A child with a MeshRenderer, and its material while on. None leaves it alone.
	look:        engine.Ref_Local `ref:"MeshRenderer"`,
	on_material: engine.PPtr `ext:"mat"`,

	wait:         f32 `json:"-" inspect:"-"`,
	start_on:     bool `json:"-" inspect:"-"`,
	off_material: engine.PPtr `json:"-" inspect:"-"`,
	started:      bool `json:"-" inspect:"-"`,
	lap:          int `json:"-" inspect:"-"`,
}

// Turns a switch on, after its delay. A switch that is on or waiting stays so.
machine_switch_on :: proc(target: engine.Ref_Local) {
	s := cast(^Machine3DSwitch)engine.world_pool_get(engine.ctx_world(), target.handle)
	if s == nil || s.on || s.wait > 0 do return
	s.wait = max(s.delay, 0.0001)
}

// Before the actors, so an actor sees the switch of this tick.
@(comp_fixed_update={order=-10, component=Machine3DSwitch})
comp_fixed_update_Machine3DSwitch :: proc(dt: f32, s: ^Machine3DSwitch) {
	if !s.started {
		s.started = true
		s.lap = machine_lap
		s.start_on = s.on
		s.off_material = _material_of(s.look)
	}
	if s.lap != machine_lap {
		s.lap = machine_lap
		s.on = s.start_on
		s.wait = 0
	}
	if s.wait > 0 {
		s.wait -= dt
		if s.wait <= 0 do s.on = true
	}
	if s.on_material.guid != {} do _set_material(s.look, s.on_material if s.on else s.off_material)
}

// --- Sensors -------------------------------------------------------------------

// On a trigger collider: the ball entering it turns the target switch on.
@(component={menu="Demo/Machine3DTrigger"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f03"})
Machine3DTrigger :: struct {
	using base: engine.CompData `inspect:"-"`,
	target:     engine.Ref_Local `ref:"Machine3DSwitch"`,
}

@(comp_on_trigger_enter={component=Machine3DTrigger})
comp_on_trigger_enter_Machine3DTrigger :: proc(c: ^Machine3DTrigger, other: engine.Transform_Handle) {
	if c.enabled && _is_ball(other) do machine_switch_on(c.target)
}

// On a collider: anything hitting it turns the target switch on, and `look`
// rings in another material for a moment.
@(component={menu="Demo/Machine3DBell"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f04"})
Machine3DBell :: struct {
	using base:    engine.CompData `inspect:"-"`,
	target:        engine.Ref_Local `ref:"Machine3DSwitch"`,
	look:          engine.Ref_Local `ref:"MeshRenderer"`,
	ring_material: engine.PPtr `ext:"mat"`,

	ring:          f32 `json:"-" inspect:"-"`,
	rest_material: engine.PPtr `json:"-" inspect:"-"`,
	started:       bool `json:"-" inspect:"-"`,
}

@(comp_on_collision_enter={component=Machine3DBell})
comp_on_collision_enter_Machine3DBell :: proc(c: ^Machine3DBell, other: engine.Transform_Handle) {
	if !c.enabled do return
	c.ring = 0.5
	machine_switch_on(c.target)
}

@(comp_fixed_update={component=Machine3DBell})
comp_fixed_update_Machine3DBell :: proc(dt: f32, c: ^Machine3DBell) {
	if !c.started {
		c.started = true
		c.rest_material = _material_of(c.look)
	}
	c.ring = max(c.ring - dt, 0)
	_set_material(c.look, c.ring_material if c.ring > 0 else c.rest_material)
}

// On a body with a breakable joint: when the joint breaks, `look` takes
// `broken_material` until the joint is enabled again (Machine3DReset welds
// it back at the next lap).
@(component={menu="Demo/Machine3DCrack"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f10"})
Machine3DCrack :: struct {
	using base:      engine.CompData `inspect:"-"`,
	look:            engine.Ref_Local `ref:"MeshRenderer"`,
	broken_material: engine.PPtr `ext:"mat"`,

	joint:         engine.Handle `json:"-" inspect:"-"`,
	rest_material: engine.PPtr `json:"-" inspect:"-"`,
	broken:        bool `json:"-" inspect:"-"`,
}

@(comp_on_joint_break={component=Machine3DCrack})
comp_on_joint_break_Machine3DCrack :: proc(c: ^Machine3DCrack, joint: engine.Handle) {
	if !c.enabled || c.broken do return
	c.broken = true
	c.joint = joint
	c.rest_material = _material_of(c.look)
	_set_material(c.look, c.broken_material)
}

@(comp_fixed_update={component=Machine3DCrack})
comp_fixed_update_Machine3DCrack :: proc(dt: f32, c: ^Machine3DCrack) {
	if !c.broken do return
	joint := cast(^engine.CompData)engine.world_pool_get(engine.ctx_world(), c.joint)
	if joint != nil && !joint.enabled do return
	c.broken = false
	_set_material(c.look, c.rest_material)
}

// A ray along the object's own X axis: the ball crossing it turns the target
// switch on. `beam` is stretched along its X from the eye to what the ray
// hits.
@(component={menu="Demo/Machine3DEye"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f05"})
Machine3DEye :: struct {
	using base: engine.CompData `inspect:"-"`,
	target:     engine.Ref_Local `ref:"Machine3DSwitch"`,
	range:      f32 `decor:min(0)`,
	// A child with a mesh one unit long along X.
	beam:       engine.Ref_Local `ref:"Transform"`,
}

type_reset_Machine3DEye :: proc(c: ^Machine3DEye) {
	engine.comp_zero(c)
	c.range = 2
}

@(comp_fixed_update={component=Machine3DEye})
comp_fixed_update_Machine3DEye :: proc(dt: f32, c: ^Machine3DEye) {
	origin := engine.transform_world(c.owner).position
	length := c.range
	if hit, ok := physics3d.raycast(origin, _forward(c.owner), c.range, ignore = c.owner); ok {
		length = hit.distance
		if _is_ball(hit.object) do machine_switch_on(c.target)
	}
	if beam := engine.pool_get(&engine.ctx_world().transforms, c.beam.handle); beam != nil {
		beam.position.x = length * 0.5
		beam.scale.x = length
	}
}

// --- Actors --------------------------------------------------------------------

// Drives the HingeJoint on its object: one motor speed while the switch is
// on, another while it is off.
@(component={menu="Demo/Machine3DMotor"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f06"})
Machine3DMotor :: struct {
	using base: engine.CompData `inspect:"-"`,
	// Degrees per second, around the hinge's axis.
	on_speed:   f32,
	off_speed:  f32,
}

@(comp_fixed_update={component=Machine3DMotor})
comp_fixed_update_Machine3DMotor :: proc(dt: f32, c: ^Machine3DMotor) {
	_, hinge := engine.transform_get_comp(c.owner, physics3d.HingeJoint)
	_, s := engine.transform_get_comp(c.owner, Machine3DSwitch)
	if hinge == nil || s == nil do return
	hinge.use_motor = true
	hinge.motor_speed = c.on_speed if s.on else c.off_speed
}

// Fires `shell` along the object's own X axis when the switch goes on, or
// every `period` seconds when that is above 0 and there is no switch.
@(component={menu="Demo/Machine3DCannon"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f07"})
Machine3DCannon :: struct {
	using base: engine.CompData `inspect:"-"`,
	shell:      engine.Ref_Local `ref:"Rigidbody"`,
	// Meters per second.
	speed:      f32 `decor:min(0)`,
	// Seconds between shots with no switch. The shell goes back to the muzzle first.
	period:     f32 `decor:min(0)`,

	fired: bool `json:"-" inspect:"-"`,
	clock: f32 `json:"-" inspect:"-"`,
	home:  [3]f32 `json:"-" inspect:"-"`,
	homed: bool `json:"-" inspect:"-"`,
}

type_reset_Machine3DCannon :: proc(c: ^Machine3DCannon) {
	engine.comp_zero(c)
	c.speed = 20
}

@(comp_fixed_update={component=Machine3DCannon})
comp_fixed_update_Machine3DCannon :: proc(dt: f32, c: ^Machine3DCannon) {
	body, ok := _dynamic_body(physics3d.joint_connected_object(c.shell))
	if !ok do return
	if !c.homed {
		c.homed = true
		c.home = b3.Body_GetPosition(body)
	}
	fire := false
	if _, s := engine.transform_get_comp(c.owner, Machine3DSwitch); s != nil {
		if !s.on do c.fired = false
		fire = s.on && !c.fired
	} else if c.period > 0 {
		c.clock += dt
		if c.clock >= c.period {
			c.clock = 0
			b3.Body_SetTransform(body, c.home, b3.Body_GetRotation(body))
			fire = true
		}
	}
	if !fire do return
	c.fired = true
	b3.Body_SetLinearVelocity(body, _forward(c.owner) * c.speed)
	b3.Body_SetAngularVelocity(body, {})
	b3.Body_SetAwake(body, true)
}

// Blows in bursts: an AreaEffector on the same object pushes the bodies in
// its box, and the fan turns it on for `blow` seconds and off for `rest`.
// `look` spins while it blows.
@(component={menu="Demo/Machine3DFan"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f08"})
Machine3DFan :: struct {
	using base: engine.CompData `inspect:"-"`,
	// Seconds the effector is on, then off.
	blow:       f32 `decor:min(0)`,
	rest:       f32 `decor:min(0)`,
	look:       engine.Ref_Local `ref:"Transform"`,

	clock: f32 `json:"-" inspect:"-"`,
	spin:  f32 `json:"-" inspect:"-"`,
}

type_reset_Machine3DFan :: proc(c: ^Machine3DFan) {
	engine.comp_zero(c)
	c.blow = 2
}

@(comp_fixed_update={component=Machine3DFan})
comp_fixed_update_Machine3DFan :: proc(dt: f32, c: ^Machine3DFan) {
	_, effector := engine.transform_get_comp(c.owner, physics3d.AreaEffector)
	if effector == nil do panic("Machine3DFan needs an AreaEffector on its object")
	c.clock += dt
	if c.clock >= c.blow + c.rest do c.clock = 0
	blowing := c.clock < c.blow
	if effector.enabled != blowing do engine.comp_set_enabled(&effector.base, blowing)
	if blowing do c.spin = math.mod(c.spin + 720 * dt, 360)
	if look := engine.pool_get(&engine.ctx_world().transforms, c.look.handle); look != nil {
		look.rotation = engine.quat_from_euler_xyz(0, c.spin, 0)
	}
}

// A CharacterController that walks out along X when its switch goes on,
// kicks the ball it meets, turns at a wall or at the end of its beat, and
// walks home.
@(component={menu="Demo/Machine3DWalker"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f09"})
Machine3DWalker :: struct {
	using base: engine.CompData `inspect:"-"`,
	// Meters per second. Negative walks out to the left.
	speed:      f32,
	// How far it walks out.
	beat:       f32 `decor:min(0)`,
	// The velocity the ball gets: x along the way out, y up.
	kick:       [2]f32,

	phase:   Walker3D_Phase `json:"-" inspect:"-"`,
	start:   [3]f32 `json:"-" inspect:"-"`,
	fall:    f32 `json:"-" inspect:"-"`,
	started: bool `json:"-" inspect:"-"`,
	lap:     int `json:"-" inspect:"-"`,
}

Walker3D_Phase :: enum u8 {
	Home,
	Out,
	Back,
}

type_reset_Machine3DWalker :: proc(c: ^Machine3DWalker) {
	engine.comp_zero(c)
	c.speed = -2
	c.beat = 4
	c.kick = {3, 6}
}

@(comp_fixed_update={component=Machine3DWalker})
comp_fixed_update_Machine3DWalker :: proc(dt: f32, c: ^Machine3DWalker) {
	_, cc := engine.transform_get_comp(c.owner, physics3d.CharacterController)
	_, s := engine.transform_get_comp(c.owner, Machine3DSwitch)
	if cc == nil || s == nil do return
	pos := engine.transform_world(c.owner).position
	if !c.started {
		c.started = true
		c.lap = machine_lap
		c.start = pos
	}
	if c.lap != machine_lap {
		c.lap = machine_lap
		c.phase = .Home
		c.fall = 0
		engine.transform_set_world_position(c.owner, c.start)
		return
	}

	out := math.sign(c.speed)
	step: f32
	switch c.phase {
	case .Home:
		if s.on do c.phase = .Out
	case .Out:
		step = c.speed * dt
		// A sphere a little ahead of the capsule: what it is about to walk into.
		middle := pos + cc.center
		if hit, ok := physics3d.sphere_cast(middle, cc.radius * 0.8, {out, 0, 0}, cc.radius * 0.5 + 0.1, ignore = c.owner); ok && _is_ball(hit.object) {
			if body, is_body := _dynamic_body(hit.object); is_body {
				b3.Body_SetLinearVelocity(body, {c.kick.x * out, c.kick.y, 0})
				b3.Body_SetAwake(body, true)
			}
			c.phase = .Back
		}
		if abs(pos.x - c.start.x) >= c.beat || .Sides in cc.collision_flags do c.phase = .Back
	case .Back:
		step = -c.speed * dt
		if (pos.x - c.start.x) * out <= 0 {
			step = 0
			c.phase = .Home
			s.on = false
		}
	}
	c.fall = 0 if cc.is_grounded else c.fall - 20 * dt
	physics3d.character_move(cc, {step, c.fall * dt - 0.01, 0})
	// Faces the way it walks.
	if step != 0 do engine.transform_set_world_rotation(c.owner, engine.quat_from_euler_xyz(0, 0 if step > 0 else 180, 0))
}

// A kinematic car. When its switch goes on it rises, tips around Z to roll
// the ball out, starts the next lap, and comes back down.
@(component={menu="Demo/Machine3DElevator"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f0a"})
Machine3DElevator :: struct {
	using base: engine.CompData `inspect:"-"`,
	// How far up it goes, and how fast, in meters and meters per second.
	rise:       f32 `decor:min(0)`,
	speed:      f32 `decor:min(0)`,
	// The angle around Z it tips to at the top, in degrees. It rests at the
	// angle the scene gives it.
	tip:        f32,
	// Seconds it stays tipped.
	hold:       f32 `decor:min(0)`,

	phase:   Elevator3D_Phase `json:"-" inspect:"-"`,
	start:   [3]f32 `json:"-" inspect:"-"`,
	rest:    f32 `json:"-" inspect:"-"`, // degrees
	angle:   f32 `json:"-" inspect:"-"`,
	timer:   f32 `json:"-" inspect:"-"`,
	started: bool `json:"-" inspect:"-"`,
}

Elevator3D_Phase :: enum u8 {
	Down,
	Rise,
	Tip,
	Hold,
	Untip,
	Descend,
}

type_reset_Machine3DElevator :: proc(c: ^Machine3DElevator) {
	engine.comp_zero(c)
	c.rise = 5
	c.speed = 2
	c.tip = -15
	c.hold = 1.5
}

// How fast the car tips, in degrees per second.
@(private = "file")
_TIP_SPEED :: f32(40)

@(comp_fixed_update={component=Machine3DElevator})
comp_fixed_update_Machine3DElevator :: proc(dt: f32, c: ^Machine3DElevator) {
	_, s := engine.transform_get_comp(c.owner, Machine3DSwitch)
	if s == nil do return
	tw := engine.transform_world(c.owner)
	if !c.started {
		c.started = true
		c.start = tw.position
		c.rest = engine.quat_to_euler_xyz(tw.rotation).z
		c.angle = c.rest
	}
	pos := tw.position
	toward :: proc(value, target, step: f32) -> f32 {
		return min(value + step, target) if value < target else max(value - step, target)
	}
	switch c.phase {
	case .Down:
		if s.on do c.phase = .Rise
	case .Rise:
		pos.y = min(pos.y + c.speed * dt, c.start.y + c.rise)
		if pos.y >= c.start.y + c.rise do c.phase = .Tip
	case .Tip:
		c.angle = toward(c.angle, c.tip, _TIP_SPEED * dt)
		if c.angle == c.tip {
			c.phase = .Hold
			c.timer = c.hold
			// The ball is on its way out: everything else goes back to its start.
			machine_lap += 1
		}
	case .Hold:
		c.timer -= dt
		if c.timer <= 0 do c.phase = .Untip
	case .Untip:
		c.angle = toward(c.angle, c.rest, _TIP_SPEED * dt)
		if c.angle == c.rest do c.phase = .Descend
	case .Descend:
		pos.y = max(pos.y - c.speed * dt, c.start.y)
		if pos.y <= c.start.y do c.phase = .Down
	}
	engine.transform_set_world_position(c.owner, pos)
	engine.transform_set_world_rotation(c.owner, engine.quat_from_euler_xyz(0, 0, c.angle))
}

// --- The car -------------------------------------------------------------------

// On a wheel with a WheelJoint: drives its motor to take `car` toward +X until
// it is past `right`, then toward -X until it is past `left`. Each wheel reads
// the same car, so all turn the same way.
@(component={menu="Demo/Machine3DDrive"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f0f"})
Machine3DDrive :: struct {
	using base: engine.CompData `inspect:"-"`,
	car:        engine.Ref_Local `ref:"Transform"`,
	// The car's x, in the world, where it turns back.
	left:       f32,
	right:      f32,
	// How fast the wheel turns, degrees per second.
	speed:      f32 `decor:min(0)`,

	going_left: bool `json:"-" inspect:"-"`,
}

type_reset_Machine3DDrive :: proc(c: ^Machine3DDrive) {
	engine.comp_zero(c)
	c.speed = 360
}

@(comp_fixed_update={component=Machine3DDrive})
comp_fixed_update_Machine3DDrive :: proc(dt: f32, c: ^Machine3DDrive) {
	w := engine.ctx_world()
	_, wheel := engine.transform_get_comp(c.owner, physics3d.WheelJoint)
	if wheel == nil || !engine.pool_valid(&w.transforms, c.car.handle) do return
	x := engine.transform_world(engine.Transform_Handle(c.car.handle)).position.x
	if x > c.right do c.going_left = true
	if x < c.left do c.going_left = false
	// With the axle along +Z, a clockwise wheel seen from +Z, a negative
	// speed, rolls toward +X.
	wheel.use_motor = true
	wheel.motor_speed = c.speed if c.going_left else -c.speed
}

// --- The pointer ---------------------------------------------------------------

// On a body with a collider: the pointer over it gives `look` another
// material, and a click gives the body a velocity. The camera needs a
// PhysicsRaycaster.
@(component={menu="Demo/Machine3DPoke"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f0b"})
Machine3DPoke :: struct {
	using base:     engine.CompData `inspect:"-"`,
	// Meters per second.
	push:           [3]f32,
	look:           engine.Ref_Local `ref:"MeshRenderer"`,
	hover_material: engine.PPtr `ext:"mat"`,

	rest_material: engine.PPtr `json:"-" inspect:"-"`,
	hovered:       bool `json:"-" inspect:"-"`,
}

type_reset_Machine3DPoke :: proc(c: ^Machine3DPoke) {
	engine.comp_zero(c)
	c.push = {0, 4, 0}
}

@(comp_on_pointer={component=Machine3DPoke})
comp_on_pointer_Machine3DPoke :: proc(c: ^Machine3DPoke, ev: ^pointer.Pointer_Event) {
	#partial switch ev.kind {
	case .Enter:
		if !c.hovered {
			c.hovered = true
			c.rest_material = _material_of(c.look)
			_set_material(c.look, c.hover_material)
		}
	case .Exit:
		if c.hovered {
			c.hovered = false
			_set_material(c.look, c.rest_material)
		}
	case .Click:
		if body, ok := _dynamic_body(c.owner); ok {
			b3.Body_SetLinearVelocity(body, c.push)
			b3.Body_SetAwake(body, true)
		}
		ev.used = true
	}
}

// --- Looks ---------------------------------------------------------------------

// Shows a rope or a spring: stretches its object, a mesh one unit long along
// X, from a point in the world to an anchor on another object.
@(component={menu="Demo/Machine3DRope"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f0c"})
Machine3DRope :: struct {
	using base: engine.CompData `inspect:"-"`,
	from:       [3]f32,
	to:         engine.Ref_Local `ref:"Transform"`,
	// In the other object's own space.
	to_anchor:  [3]f32,
}

// After the physics step has written the bodies back to their objects.
@(comp_fixed_update={order=1100, component=Machine3DRope})
comp_fixed_update_Machine3DRope :: proc(dt: f32, c: ^Machine3DRope) {
	w := engine.ctx_world()
	t := engine.pool_get(&w.transforms, engine.Handle(c.owner))
	if t == nil || !engine.pool_valid(&w.transforms, c.to.handle) do return
	end := physics3d.joint_anchor_world(engine.Transform_Handle(c.to.handle), c.to_anchor)
	along := end - c.from
	length := linalg.length(along)
	if length < 1e-5 do return
	engine.transform_set_world_position(c.owner, (c.from + end) * 0.5)
	engine.transform_set_world_rotation(c.owner, _turn_x_to(along / length))
	t.scale.x = length
}

// The rotation that turns +X onto `dir`.
@(private = "file")
_turn_x_to :: proc(dir: [3]f32) -> [4]f32 {
	x := [3]f32{1, 0, 0}
	d := linalg.dot(x, dir)
	if d < -0.9999 do return {0, 0, 1, 0}
	axis := linalg.cross(x, dir)
	q := linalg.normalize([4]f32{axis.x, axis.y, axis.z, 1 + d})
	return q
}

// --- Reset ---------------------------------------------------------------------

// Puts a dynamic body back where the scene has it when a new lap starts, at
// rest, and builds its broken joints again.
@(component={menu="Demo/Machine3DReset"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f0d"})
Machine3DReset :: struct {
	using base: engine.CompData `inspect:"-"`,

	position: [3]f32 `json:"-" inspect:"-"`,
	rotation: b3.Quat `json:"-" inspect:"-"`,
	started:  bool `json:"-" inspect:"-"`,
	lap:      int `json:"-" inspect:"-"`,
	// Fixed steps until the joints are enabled again: a joint is built from
	// the pose its bodies have then, so the bodies go home first.
	rejoin:   int `json:"-" inspect:"-"`,
}

@(comp_fixed_update={component=Machine3DReset})
comp_fixed_update_Machine3DReset :: proc(dt: f32, c: ^Machine3DReset) {
	body, ok := _dynamic_body(c.owner)
	if !ok do return
	if !c.started {
		c.started = true
		c.lap = machine_lap
		c.position = b3.Body_GetPosition(body)
		c.rotation = b3.Body_GetRotation(body)
	}
	if c.lap != machine_lap {
		c.lap = machine_lap
		_put_back(body, c.position, c.rotation)
		c.rejoin = 2
	}
	if c.rejoin > 0 {
		c.rejoin -= 1
		if c.rejoin == 0 {
			if _, j := engine.transform_get_comp(c.owner, physics3d.HingeJoint); j != nil do j.enabled = true
			if _, j := engine.transform_get_comp(c.owner, physics3d.DistanceJoint); j != nil do j.enabled = true
			if _, j := engine.transform_get_comp(c.owner, physics3d.FixedJoint); j != nil do j.enabled = true
		}
	}
}

@(private = "file")
_put_back :: proc(body: b3.BodyId, position: [3]f32, rotation: b3.Quat) {
	b3.Body_SetTransform(body, position, rotation)
	b3.Body_SetLinearVelocity(body, {})
	b3.Body_SetAngularVelocity(body, {})
	b3.Body_SetAwake(body, true)
}

// Puts an exhibit's dynamic body back where the scene has it every `period`
// seconds, at rest, so the exhibit plays again.
@(component={menu="Demo/Machine3DRespawn"})
@(typ_guid={guid = "9fae796e-1d1f-4046-845f-3406962e0f0e"})
Machine3DRespawn :: struct {
	using base: engine.CompData `inspect:"-"`,
	period:     f32 `decor:min(0.1)`,

	position: [3]f32 `json:"-" inspect:"-"`,
	rotation: b3.Quat `json:"-" inspect:"-"`,
	clock:    f32 `json:"-" inspect:"-"`,
	started:  bool `json:"-" inspect:"-"`,
}

type_reset_Machine3DRespawn :: proc(c: ^Machine3DRespawn) {
	engine.comp_zero(c)
	c.period = 8
}

@(comp_fixed_update={component=Machine3DRespawn})
comp_fixed_update_Machine3DRespawn :: proc(dt: f32, c: ^Machine3DRespawn) {
	body, ok := _dynamic_body(c.owner)
	if !ok do return
	if !c.started {
		c.started = true
		c.position = b3.Body_GetPosition(body)
		c.rotation = b3.Body_GetRotation(body)
	}
	c.clock += dt
	if c.clock < c.period do return
	c.clock = 0
	_put_back(body, c.position, c.rotation)
}
