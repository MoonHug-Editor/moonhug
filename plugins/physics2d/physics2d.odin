package physics2d

// 2D physics on vendor:box2d, authored as plain components (docs/core/Plugins.md
// picked the surface, memory holds the decisions):
//
// - Components are plain data; this fixed step syncs them to box2d. The
//   editor never simulates — bodies exist only while the app runs.
// - Units: 1 world unit = 1 meter (= 100 px on screen). No conversion here.
// - A collider without a Rigidbody2D anywhere above it is STATIC (implicit
//   static body). A collider below a Rigidbody2D attaches to that body as a
//   shape with its relative transform baked at creation (compound bodies).
// - Contacts are POLLED, not called back: the step buffers box2d's begin/end
//   contact + sensor events; read them from a @(fixed_update) subscriber
//   ordered AFTER this step (order > 1000), or next tick at any order.
// - Joints (joints.odin) connect a body to another or to the world.
// - Effectors (effectors.odin) push the dynamic bodies in an area each tick.
// - A CharacterController2D (character_controller_2d.odin) moves an object
//   by code without going through colliders.
// - Escape hatch: body_of(tH) returns the live b2.BodyId — use vendor:box2d
//   directly for forces, filter groups, shape casts and runtime mutation.
//
// Transform scale affects shapes (see collider_scale). A live shape follows
// its collider: each step compares what the shape was built from (the
// collider's fields, its material, its place on its body, the scales above
// it) with the collider now, and builds it again when they differ
// (_collider_sig). A disabled collider has no shape. A collider's `layers`
// and `layer_overrides`, its body's `layer_overrides` and the project's
// collision matrix go into the live shape's filter without a rebuild. A
// collider with no Rigidbody2D above it moves its implicit static body to
// its object each step.

import "base:runtime"
import "core:hash"
import "core:math"
import b2 "vendor:box2d"
import "moonhug:packages/engine"
import "moonhug:libs/log"

GRAVITY_DEFAULT :: [2]f32{0, -9.81}
_SUB_STEPS :: 4

Contact :: struct {
	a, b: engine.Transform_Handle, // sensor events: a = sensor, b = visitor
}

_state: struct {
	world:         b2.WorldId,
	world_ready:   bool,
	gravity:       [2]f32,
	shape_owner:   map[u64]engine.Transform_Handle,
	// The shapes of one-way platforms, by shape key (platform_effector.odin).
	platforms:     map[u64]_Platform,
	// The static body a joint with no connected body holds to (joints.odin).
	ground:        b2.BodyId,
	contact_begin: [dynamic]Contact,
	contact_end:   [dynamic]Contact,
	sensor_begin:  [dynamic]Contact,
	sensor_end:    [dynamic]Contact,
	// The joints the step broke (joints.odin).
	joint_breaks:  [dynamic]Joint_Break,
}

// --- Public API ---------------------------------------------------------------

set_gravity :: proc(g: [2]f32) {
	_state.gravity = g
	if _state.world_ready {
		b2.World_SetGravity(_state.world, g)
	}
}

world :: proc() -> b2.WorldId {
	_ensure_world()
	return _state.world
}

// The live body for a transform carrying a Rigidbody2D ({}, false before the
// first step or without the component).
body_of :: proc(tH: engine.Transform_Handle) -> (b2.BodyId, bool) {
	w := engine.ctx_world()
	t := engine.pool_get(&w.transforms, engine.Handle(tH))
	if t == nil do return {}, false
	owned, idx := engine.transform_find_comp(t, .Rigidbody2D)
	if idx < 0 do return {}, false
	pool := pool_get_Rigidbody2D(w)
	if pool == nil do return {}, false
	rb := engine.pool_get(pool, owned.handle)
	if rb == nil || !b2.Body_IsValid(rb.body) do return {}, false
	return rb.body, true
}

// Events from the LAST physics step, valid until the next one.
contact_begin_events :: proc() -> []Contact { return _state.contact_begin[:] }
contact_end_events   :: proc() -> []Contact { return _state.contact_end[:] }
sensor_begin_events  :: proc() -> []Contact { return _state.sensor_begin[:] }
sensor_end_events    :: proc() -> []Contact { return _state.sensor_end[:] }

// --- Fixed step -----------------------------------------------------------------

@(fixed_update={order=1000})
physics_step :: proc(fixed_dt: f32) {
	// Package-global state (shape map, event buffers) must never borrow the
	// caller's allocator — same rule as engine.component_register (the test
	// runner hands each test a scoped tracking allocator).
	context.allocator = runtime.default_allocator()
	_settings_sync()
	_ensure_world()
	w := engine.ctx_world()
	_sync_bodies(w, fixed_dt)
	_sync_controllers(w, fixed_dt)
	_sync_colliders(w)
	_sync_platforms(w)
	_sync_mass(w)
	_sync_joints(w)
	b2.World_Step(_state.world, fixed_dt, _SUB_STEPS)
	_break_joints(w)
	_write_back(w)
	_collect_events(w)
	_dispatch_events()
}

// The step's begin and end events reach the components' contact hooks
// (engine/physics_hooks.odin) in the same tick, after the solver is done.
_dispatch_events :: proc() {
	for c in _state.contact_begin do engine.physics_contact_dispatch(.Collision_Enter, c.a, c.b)
	for c in _state.contact_end do engine.physics_contact_dispatch(.Collision_Exit, c.a, c.b)
	for c in _state.sensor_begin do engine.physics_contact_dispatch(.Trigger_Enter, c.a, c.b)
	for c in _state.sensor_end do engine.physics_contact_dispatch(.Trigger_Exit, c.a, c.b)
	for b in _state.joint_breaks do engine.physics_joint_break_dispatch(b.owner, b.joint)
}

_ensure_world :: proc() {
	if _state.world_ready do return
	if _state.gravity == {} do _state.gravity = GRAVITY_DEFAULT
	def := b2.DefaultWorldDef()
	def.gravity = _state.gravity
	// The colliders' combine modes (physics_material.odin).
	def.frictionCallback = _combine_friction
	def.restitutionCallback = _combine_bounce
	_state.world = b2.CreateWorld(def)
	// One-way platforms (platform_effector.odin).
	b2.World_SetPreSolveCallback(_state.world, _platform_pre_solve, _platform_pre_continuous, nil)
	_state.world_ready = true
}

// After the engine's world is gone (order 0): its components destroyed their
// bodies and shapes on the way. The physics world lives in the physics
// library's own memory, which no leak report sees, and the editor's process
// outlives an editor session (docs/general/InstallBuildAndRun.md, "Reload").
@(phase={key=EngineShutdown, order=-5})
engine_shutdown_physics2d :: proc() {
	if _state.world_ready do b2.DestroyWorld(_state.world)
	delete(_state.shape_owner)
	delete(_state.platforms)
	delete(_state.contact_begin)
	delete(_state.contact_end)
	delete(_state.sensor_begin)
	delete(_state.sensor_end)
	delete(_state.joint_breaks)
	_state = {}
}

// --- Sync: components -> box2d --------------------------------------------------

_world_z_angle :: proc(rotation: [4]f32) -> f32 {
	return math.to_radians(engine.quat_to_euler_xyz(rotation).z)
}

_sync_bodies :: proc(w: ^engine.World, fixed_dt: f32) {
	it := engine.pool_iterator(pool_get_Rigidbody2D(w))
	for rb, _ in engine.pool_next(&it) {
		if !engine.pool_valid(&w.transforms, engine.Handle(rb.owner)) do continue

		if !b2.Body_IsValid(rb.body) {
			if !rb.enabled do continue
			tw := engine.transform_world(rb.owner)
			def := b2.DefaultBodyDef()
			switch rb.body_type {
			case .Dynamic:   def.type = .dynamicBody
			case .Kinematic: def.type = .kinematicBody
			case .Static:    def.type = .staticBody
			}
			def.position = {tw.position.x, tw.position.y}
			def.rotation = b2.MakeRot(_world_z_angle(tw.rotation))
			def.gravityScale = rb.gravity_scale
			def.linearDamping = rb.linear_damping
			def.angularDamping = rb.angular_damping
			def.motionLocks.angularZ = rb.fixed_rotation
			def.isBullet = rb.continuous
			rb.body = b2.CreateBody(_state.world, def)
			continue
		}

		if rb.enabled != b2.Body_IsEnabled(rb.body) {
			if rb.enabled do b2.Body_Enable(rb.body)
			else do b2.Body_Disable(rb.body)
		}
		// Kinematic bodies follow their transforms (scripts move the
		// transform, physics obeys) — driven by VELOCITY, not teleport
		// (a move, not a teleport): the step itself moves the body, so contacts
		// push dynamic bodies. A Body_SetTransform teleport carries zero
		// velocity — dynamics would only depenetrate, never be pushed.
		// Static bodies keep the teleport (they aren't supposed to move),
		// dynamic transforms are owned by the write-back below.
		if rb.body_type != .Dynamic && rb.enabled {
			tw := engine.transform_world(rb.owner)
			pos := b2.Body_GetPosition(rb.body)
			angle := b2.Rot_GetAngle(b2.Body_GetRotation(rb.body))
			want := [2]f32{tw.position.x, tw.position.y}
			want_angle := _world_z_angle(tw.rotation)
			if rb.body_type == .Kinematic {
				inv_dt := 1.0 / fixed_dt
				b2.Body_SetLinearVelocity(rb.body, (want - pos) * inv_dt)
				// Shortest-arc angle delta, wrapped to [-pi, pi].
				dang := math.mod(want_angle - angle + math.PI, math.TAU)
				if dang < 0 do dang += math.TAU
				b2.Body_SetAngularVelocity(rb.body, (dang - math.PI) * inv_dt)
			} else if pos != want || angle != want_angle {
				b2.Body_SetTransform(rb.body, want, b2.MakeRot(want_angle))
			}
		}
	}
}

// Nearest Rigidbody2D on tH or an ancestor, with its owning transform.
_ancestor_body :: proc(w: ^engine.World, tH: engine.Transform_Handle) -> (body: b2.BodyId, body_tH: engine.Transform_Handle, ok: bool) {
	cur := tH
	for engine.pool_valid(&w.transforms, engine.Handle(cur)) {
		t := engine.pool_get(&w.transforms, engine.Handle(cur))
		owned, idx := engine.transform_find_comp(t, .Rigidbody2D)
		if idx >= 0 {
			pool := pool_get_Rigidbody2D(w)
			if pool != nil {
				rb := engine.pool_get(pool, owned.handle)
				if rb != nil && b2.Body_IsValid(rb.body) {
					return rb.body, cur, true
				}
			}
			return {}, {}, false // RB found but no body yet (disabled) — wait
		}
		cur = engine.Transform_Handle(t.parent.handle)
	}
	return {}, {}, false
}

// The filter mask of the collider on `owner`: the collision matrix's rows for
// its `layers`, plus its own and its body's includes, minus both excludes.
_collider_mask :: proc(w: ^engine.World, owner: engine.Transform_Handle, layers: u32, own: Physics2D_Layer_Overrides) -> u32 {
	return collision_mask(layers, own, _body_overrides(w, owner))
}

// The layer overrides of the nearest Rigidbody2D on tH or an ancestor, the
// body the collider attaches to. None without one.
_body_overrides :: proc(w: ^engine.World, tH: engine.Transform_Handle) -> Physics2D_Layer_Overrides {
	cur := tH
	for engine.pool_valid(&w.transforms, engine.Handle(cur)) {
		t := engine.pool_get(&w.transforms, engine.Handle(cur))
		owned, idx := engine.transform_find_comp(t, .Rigidbody2D)
		if idx >= 0 {
			pool := pool_get_Rigidbody2D(w)
			if pool == nil do return {}
			rb := engine.pool_get(pool, owned.handle)
			return rb != nil ? rb.layer_overrides : {}
		}
		cur = engine.Transform_Handle(t.parent.handle)
	}
	return {}
}

_Shape_Target :: struct {
	body:   b2.BodyId,
	center: [2]f32, // shape center in body-local space
	angle:  f32,    // shape rotation in body-local space
}

_rotate2 :: proc(v: [2]f32, angle: f32) -> [2]f32 {
	s, c := math.sin(angle), math.cos(angle)
	return {v.x * c - v.y * s, v.x * s + v.y * c}
}

// --- Scale ----------------------------------------------------------------------
// The owner's ABSOLUTE world scale affects collider dims: box/capsule size
// scales per-axis, circle radius by the LARGER axis, offsets scale too.
// Shared by the sync and the editor gizmos; baked at shape creation like the
// rest of the relative transform (rescaling later doesn't re-bake).

collider_scale :: proc(owner: engine.Transform_Handle) -> [2]f32 {
	tw := engine.transform_world(owner)
	return {abs(tw.scale.x), abs(tw.scale.y)}
}

box_scaled :: proc(c: ^BoxCollider2D, s: [2]f32) -> (size, offset: [2]f32) {
	return c.size * s, c.offset * s
}

circle_scaled :: proc(c: ^CircleCollider2D, s: [2]f32) -> (radius: f32, offset: [2]f32) {
	return c.radius * max(s.x, s.y), c.offset * s
}

capsule_scaled :: proc(c: ^CapsuleCollider2D, s: [2]f32) -> (size, offset: [2]f32) {
	return c.size * s, c.offset * s
}

// Resolve which body a collider attaches to and the baked relative
// transform. Creates the implicit static body when no RB is above.
_shape_target :: proc(w: ^engine.World, owner: engine.Transform_Handle, offset: [2]f32, static_body: ^b2.BodyId) -> (_Shape_Target, bool) {
	if body, body_tH, ok := _ancestor_body(w, owner); ok {
		cw := engine.transform_world(owner)
		bw := engine.transform_world(body_tH)
		body_angle := _world_z_angle(bw.rotation)
		col_angle := _world_z_angle(cw.rotation)
		rel_angle := col_angle - body_angle
		rel_pos := _rotate2({cw.position.x - bw.position.x, cw.position.y - bw.position.y}, -body_angle)
		return {body = body, center = rel_pos + _rotate2(offset, rel_angle), angle = rel_angle}, true
	}
	// No rigidbody above: implicit static body at the collider's transform.
	if !b2.Body_IsValid(static_body^) {
		tw := engine.transform_world(owner)
		def := b2.DefaultBodyDef()
		def.type = .staticBody
		def.position = {tw.position.x, tw.position.y}
		def.rotation = b2.MakeRot(_world_z_angle(tw.rotation))
		static_body^ = b2.CreateBody(_state.world, def)
	}
	return {body = static_body^, center = offset, angle = 0}, true
}

// Every dynamic body with use_auto_mass off gets its Rigidbody2D's mass. box2d
// computes a body's mass from its shapes' density whenever a shape is added,
// so the check runs each step, after the colliders sync: the inertia scales by
// the same ratio, and the center of mass stays where the shapes put it. A
// body switched to auto mass gets its shapes' mass back.
_sync_mass :: proc(w: ^engine.World) {
	it := engine.pool_iterator(pool_get_Rigidbody2D(w))
	for rb, _ in engine.pool_next(&it) {
		if rb.body_type != .Dynamic || !b2.Body_IsValid(rb.body) do continue
		if rb.use_auto_mass {
			if rb.mass_set {
				b2.Body_UpdateMassFromShapes(rb.body)
				rb.mass_set = false
			}
			continue
		}
		rb.mass_set = true
		want := max(rb.mass, 0.0001)
		md := b2.Body_GetMassData(rb.body)
		if abs(md.mass - want) <= want * 1e-6 do continue
		// A body with no shape yet has no inertia to scale: a unit disc's.
		md.rotationalInertia = md.rotationalInertia * want / md.mass if md.mass > 0 else 0.5 * want
		md.mass = want
		b2.Body_SetMassData(rb.body, md)
	}
}

// A collider's material: its own, else the Rigidbody2D it attaches to's.
_collider_material :: proc(w: ^engine.World, owner: engine.Transform_Handle, own: engine.Asset_GUID) -> engine.Asset_GUID {
	if own != {} do return own
	if _, body_tH, ok := _ancestor_body(w, owner); ok {
		if _, rb := engine.transform_get_comp(body_tH, Rigidbody2D); rb != nil do return rb.material
	}
	return {}
}

// A material changed (an inspector edit, its file on disk): every live shape
// takes its collider's material again.
_push_materials :: proc(w: ^engine.World) {
	push :: proc(w: ^engine.World, shape: b2.ShapeId, owner: engine.Transform_Handle, material: engine.Asset_GUID) {
		if !b2.Shape_IsValid(shape) do return
		s := b2.Shape_GetSurfaceMaterial(shape)
		material_apply(&s, material_of(_collider_material(w, owner, material)))
		b2.Shape_SetSurfaceMaterial(shape, s)
	}
	{ it := engine.pool_iterator(pool_get_BoxCollider2D(w)); for c, _ in engine.pool_next(&it) do push(w, c.shape, c.owner, c.material) }
	{ it := engine.pool_iterator(pool_get_CircleCollider2D(w)); for c, _ in engine.pool_next(&it) do push(w, c.shape, c.owner, c.material) }
	{ it := engine.pool_iterator(pool_get_CapsuleCollider2D(w)); for c, _ in engine.pool_next(&it) do push(w, c.shape, c.owner, c.material) }
	{ it := engine.pool_iterator(pool_get_PolygonCollider2D(w)); for c, _ in engine.pool_next(&it) do for sh in c.shapes do push(w, sh, c.owner, c.material) }
	{ it := engine.pool_iterator(pool_get_EdgeCollider2D(w)); for c, _ in engine.pool_next(&it) do for sh in c.segments do push(w, sh, c.owner, c.material) }
}

_shape_def :: proc(density: f32, material: engine.Asset_GUID, is_trigger: bool, layer, mask: u32) -> b2.ShapeDef {
	def := b2.DefaultShapeDef()
	def.filter.categoryBits = u64(layer)
	// A solid collider stops character controllers (MOVER_QUERY_BIT).
	def.filter.maskBits = u64(mask) | (is_trigger ? 0 : MOVER_QUERY_BIT)
	def.density = density
	material_apply(&def.material, material_of(material))
	def.isSensor = is_trigger
	def.enableContactEvents = true
	def.enableSensorEvents = true
	return def
}

// Writes a collider's layers and computed mask into its live shape, with
// MOVER_QUERY_BIT when the shape is solid and `stops_movers`, or
// PLATFORM_QUERY_BIT for a one-way platform's shape. A filter change
// costs box2d about as much as a new shape, so the call happens only when the
// bits differ. The group index stays as the shape has it.
_sync_filter :: proc(shape: b2.ShapeId, layer, mask: u32, stops_movers := true) {
	want := u64(mask)
	// A one-way platform's solid shape answers the controllers' platform
	// queries instead (character_controller_2d.odin).
	if stops_movers && !b2.Shape_IsSensor(shape) do want |= PLATFORM_QUERY_BIT if _shape_key(shape) in _state.platforms else MOVER_QUERY_BIT
	f := b2.Shape_GetFilter(shape)
	if f.categoryBits == u64(layer) && f.maskBits == want do return
	f.categoryBits = u64(layer)
	f.maskBits = want
	b2.Shape_SetFilter(shape, f)
}

// --- Live shapes follow their colliders ------------------------------------------

// What a collider's shapes are built from, as one hash: `fields`, the bytes
// of the collider's shape fields, its material after the Rigidbody2D's, the
// body it attaches to, the local position and rotation of each object from
// the collider up to that body, and the scale of each object up to the root.
// Local values, not world ones: a child of a moving body keeps its locals
// exactly, while its world pose moves by float error each step. With no body
// above, positions and rotations are left out: _follow_static moves the
// implicit static body instead.
_collider_sig :: proc(w: ^engine.World, owner: engine.Transform_Handle, material: engine.Asset_GUID, fields: []byte) -> u64 {
	h := hash.fnv64a(fields)
	mat := _collider_material(w, owner, material)
	h = hash.fnv64a(([^]byte)(&mat)[:size_of(mat)], h)
	_, body_tH, has_body := _ancestor_body(w, owner)
	h = hash.fnv64a(([^]byte)(&body_tH)[:size_of(body_tH)], h)
	below_body := has_body
	cur := owner
	for engine.pool_valid(&w.transforms, engine.Handle(cur)) {
		if has_body && cur == body_tH do below_body = false
		t := engine.pool_get(&w.transforms, engine.Handle(cur))
		h = hash.fnv64a(([^]byte)(&t.scale)[:size_of(t.scale)], h)
		if below_body {
			h = hash.fnv64a(([^]byte)(&t.position)[:size_of(t.position)], h)
			h = hash.fnv64a(([^]byte)(&t.rotation)[:size_of(t.rotation)], h)
		}
		cur = engine.Transform_Handle(t.parent.handle)
	}
	return h
}

// The bytes of a value, for _collider_sig's `fields`.
_bytes :: proc(v: ^$T) -> []byte {
	return ([^]byte)(v)[:size_of(T)]
}

// The bytes of a list of points, for _collider_sig's `fields`.
_point_bytes :: proc(points: [][2]f32) -> []byte {
	return ([^]byte)(raw_data(points))[:len(points) * size_of([2]f32)]
}

// An implicit static body sits where its collider's object is.
_follow_static :: proc(body: b2.BodyId, owner: engine.Transform_Handle) {
	if !b2.Body_IsValid(body) do return
	tw := engine.transform_world(owner)
	want := [2]f32{tw.position.x, tw.position.y}
	want_angle := _world_z_angle(tw.rotation)
	pos := b2.Body_GetPosition(body)
	angle := b2.Rot_GetAngle(b2.Body_GetRotation(body))
	if abs(pos.x - want.x) < 1e-5 && abs(pos.y - want.y) < 1e-5 && abs(angle - want_angle) < 1e-5 do return
	b2.Body_SetTransform(body, want, b2.MakeRot(want_angle))
}

_shape_key :: proc(s: b2.ShapeId) -> u64 {
	return transmute(u64)s
}

_register_shape :: proc(shape: b2.ShapeId, owner: engine.Transform_Handle) {
	_state.shape_owner[_shape_key(shape)] = owner
}

_sync_colliders :: proc(w: ^engine.World) {
	// The collision matrix the masks read, once per step.
	layers_sync()
	// A new default material in the settings reaches the shapes that use it.
	if physics2d_settings.default_material != _materials.default_guid {
		_materials.default_guid = physics2d_settings.default_material
		_materials.dirty = true
	}
	if _materials.dirty {
		_materials.dirty = false
		_push_materials(w)
	}
	{
		it := engine.pool_iterator(pool_get_BoxCollider2D(w))
		for c, _ in engine.pool_next(&it) {
			if !engine.pool_valid(&w.transforms, engine.Handle(c.owner)) do continue
			fields := struct #packed { size, offset: [2]f32, density: f32, trigger: bool }{c.size, c.offset, c.density, c.is_trigger}
			sig := _collider_sig(w, c.owner, c.material, _bytes(&fields))
			if b2.Shape_IsValid(c.shape) {
				if c.enabled && sig == c.built {
					_follow_static(c.static_body, c.owner)
					_sync_filter(c.shape, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
					continue
				}
				_destroy_shape(&c.shape, &c.static_body)
			}
			if !c.enabled do continue
			c.built = sig
			size, offset := box_scaled(c, collider_scale(c.owner))
			target, ok := _shape_target(w, c.owner, offset, &c.static_body)
			if !ok do continue
			def := _shape_def(c.density, _collider_material(w, c.owner, c.material), c.is_trigger, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
			box := b2.MakeOffsetBox(size.x * 0.5, size.y * 0.5, target.center, b2.MakeRot(target.angle))
			c.shape = b2.CreatePolygonShape(target.body, def, box)
			_register_shape(c.shape, c.owner)
		}
	}
	{
		it := engine.pool_iterator(pool_get_CircleCollider2D(w))
		for c, _ in engine.pool_next(&it) {
			if !engine.pool_valid(&w.transforms, engine.Handle(c.owner)) do continue
			fields := struct #packed { offset: [2]f32, radius, density: f32, trigger: bool }{c.offset, c.radius, c.density, c.is_trigger}
			sig := _collider_sig(w, c.owner, c.material, _bytes(&fields))
			if b2.Shape_IsValid(c.shape) {
				if c.enabled && sig == c.built {
					_follow_static(c.static_body, c.owner)
					_sync_filter(c.shape, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
					continue
				}
				_destroy_shape(&c.shape, &c.static_body)
			}
			if !c.enabled do continue
			c.built = sig
			radius, offset := circle_scaled(c, collider_scale(c.owner))
			target, ok := _shape_target(w, c.owner, offset, &c.static_body)
			if !ok do continue
			def := _shape_def(c.density, _collider_material(w, c.owner, c.material), c.is_trigger, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
			circle := b2.Circle{center = target.center, radius = radius}
			c.shape = b2.CreateCircleShape(target.body, def, circle)
			_register_shape(c.shape, c.owner)
		}
	}
	{
		it := engine.pool_iterator(pool_get_CapsuleCollider2D(w))
		for c, _ in engine.pool_next(&it) {
			if !engine.pool_valid(&w.transforms, engine.Handle(c.owner)) do continue
			fields := struct #packed { size, offset: [2]f32, density: f32, direction: Capsule_Direction, trigger: bool }{c.size, c.offset, c.density, c.direction, c.is_trigger}
			sig := _collider_sig(w, c.owner, c.material, _bytes(&fields))
			if b2.Shape_IsValid(c.shape) {
				if c.enabled && sig == c.built {
					_follow_static(c.static_body, c.owner)
					_sync_filter(c.shape, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
					continue
				}
				_destroy_shape(&c.shape, &c.static_body)
			}
			if !c.enabled do continue
			c.built = sig
			size, offset := capsule_scaled(c, collider_scale(c.owner))
			target, ok := _shape_target(w, c.owner, offset, &c.static_body)
			if !ok do continue
			def := _shape_def(c.density, _collider_material(w, c.owner, c.material), c.is_trigger, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
			radius, half: f32
			axis: [2]f32
			if c.direction == .Vertical {
				radius = size.x * 0.5
				half = max(size.y * 0.5 - radius, 0)
				axis = {0, 1}
			} else {
				radius = size.y * 0.5
				half = max(size.x * 0.5 - radius, 0)
				axis = {1, 0}
			}
			axis = _rotate2(axis, target.angle)
			capsule := b2.Capsule{
				center1 = target.center - axis * half,
				center2 = target.center + axis * half,
				radius  = radius,
			}
			c.shape = b2.CreateCapsuleShape(target.body, def, capsule)
			_register_shape(c.shape, c.owner)
		}
	}
	_sync_polygon_colliders(w)
	_sync_edge_colliders(w)
}

// A polygon collider's shapes: the convex pieces of its scaled path, placed
// in the body's space.
@(private = "file")
_sync_polygon_colliders :: proc(w: ^engine.World) {
	it := engine.pool_iterator(pool_get_PolygonCollider2D(w))
	for c, _ in engine.pool_next(&it) {
		if !engine.pool_valid(&w.transforms, engine.Handle(c.owner)) do continue
		fields := struct #packed { offset: [2]f32, density: f32, trigger: bool, points: u64 }{c.offset, c.density, c.is_trigger, hash.fnv64a(_point_bytes(c.points[:]))}
		sig := _collider_sig(w, c.owner, c.material, _bytes(&fields))
		if len(c.shapes) > 0 || c.build_failed {
			if c.enabled && sig == c.built {
				_follow_static(c.static_body, c.owner)
				mask := _collider_mask(w, c.owner, c.layers, c.layer_overrides)
				for sh in c.shapes do _sync_filter(sh, c.layers, mask)
				continue
			}
			// An edit: build again, and try again a path that failed.
			_destroy_shapes(&c.shapes, &c.static_body)
			c.build_failed = false
		}
		if !c.enabled do continue
		c.built = sig
		scale := collider_scale(c.owner)
		scaled := make([][2]f32, len(c.points), context.temp_allocator)
		for p, i in c.points do scaled[i] = p * scale
		pieces, pok := polygon_partition(scaled, context.temp_allocator)
		if !pok {
			c.build_failed = true
			log.errorf("[Physics2D] PolygonCollider2D on %q: the path is not a simple polygon, it needs three points not on a line and no crossing edges", _owner_name(w, c.owner))
			continue
		}
		target, ok := _shape_target(w, c.owner, c.offset * scale, &c.static_body)
		if !ok do continue
		def := _shape_def(c.density, _collider_material(w, c.owner, c.material), c.is_trigger, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
		if c.shapes == nil do c.shapes = make([dynamic]b2.ShapeId, runtime.default_allocator())
		for piece in pieces {
			local := make([][2]f32, len(piece), context.temp_allocator)
			for p, i in piece do local[i] = target.center + _rotate2(p, target.angle)
			hull := b2.ComputeHull(local)
			if hull.count < 3 do continue // a sliver with no area
			polygon := b2.MakePolygon(hull, 0)
			shape := b2.CreatePolygonShape(target.body, def, polygon)
			append(&c.shapes, shape)
			_register_shape(shape, c.owner)
		}
	}
}

// An edge collider's segment shapes when two-sided, else its chain: the
// scaled path in the body's space, with a
// ghost point past each end on the end segment's line, the way box2d wants
// an open chain.
@(private = "file")
_sync_edge_colliders :: proc(w: ^engine.World) {
	it := engine.pool_iterator(pool_get_EdgeCollider2D(w))
	for c, _ in engine.pool_next(&it) {
		if !engine.pool_valid(&w.transforms, engine.Handle(c.owner)) do continue
		fields := struct #packed { offset: [2]f32, two_sided: bool, points: u64 }{c.offset, c.two_sided, hash.fnv64a(_point_bytes(c.points[:]))}
		sig := _collider_sig(w, c.owner, c.material, _bytes(&fields))
		if b2.Chain_IsValid(c.chain) || len(c.segments) > 0 {
			if c.enabled && sig == c.built {
				_follow_static(c.static_body, c.owner)
				mask := _collider_mask(w, c.owner, c.layers, c.layer_overrides)
				for sh in c.segments do _sync_filter(sh, c.layers, mask)
				continue
			}
			_destroy_chain(&c.chain, &c.segments, &c.static_body)
		}
		if !c.enabled || len(c.points) < 2 do continue
		c.built = sig
		scale := collider_scale(c.owner)
		target, ok := _shape_target(w, c.owner, c.offset * scale, &c.static_body)
		if !ok do continue
		def := _shape_def(1, _collider_material(w, c.owner, c.material), false, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
		if c.segments == nil do c.segments = make([dynamic]b2.ShapeId, runtime.default_allocator())
		if c.two_sided {
			for i in 0 ..< len(c.points) - 1 {
				seg := b2.Segment{
					point1 = target.center + _rotate2(c.points[i] * scale, target.angle),
					point2 = target.center + _rotate2(c.points[i + 1] * scale, target.angle),
				}
				sh := b2.CreateSegmentShape(target.body, def, seg)
				append(&c.segments, sh)
				_register_shape(sh, c.owner)
			}
			continue
		}
		n := len(c.points)
		local := make([][2]f32, n + 2, context.temp_allocator)
		for p, i in c.points do local[i + 1] = target.center + _rotate2(p * scale, target.angle)
		local[0] = local[1] + (local[1] - local[2])
		local[n + 1] = local[n] + (local[n] - local[n - 1])
		material := def.material
		cdef := b2.DefaultChainDef()
		cdef.points = raw_data(local[1:])
		cdef.pointCount = i32(n)
		cdef.ghost1 = local[0]
		cdef.ghost2 = local[n + 1]
		cdef.materials = &material
		cdef.materialCount = 1
		cdef.filter = def.filter
		cdef.enableSensorEvents = true
		c.chain = b2.CreateChain(target.body, cdef)
		resize(&c.segments, int(b2.Chain_GetSegmentCount(c.chain)))
		got := b2.Chain_GetSegments(c.chain, c.segments[:])
		resize(&c.segments, len(got))
		for sh in c.segments do _register_shape(sh, c.owner)
	}
}

@(private = "file")
_owner_name :: proc(w: ^engine.World, tH: engine.Transform_Handle) -> string {
	t := engine.pool_get(&w.transforms, engine.Handle(tH))
	return t != nil ? t.name : "?"
}

// --- Write back: box2d -> transforms --------------------------------------------

_write_back :: proc(w: ^engine.World) {
	it := engine.pool_iterator(pool_get_Rigidbody2D(w))
	for rb, _ in engine.pool_next(&it) {
		if rb.body_type != .Dynamic || !rb.enabled || !b2.Body_IsValid(rb.body) do continue
		if !engine.pool_valid(&w.transforms, engine.Handle(rb.owner)) do continue
		pos := b2.Body_GetPosition(rb.body)
		angle := b2.Rot_GetAngle(b2.Body_GetRotation(rb.body))
		z := engine.transform_world(rb.owner).position.z
		engine.transform_set_world_position(rb.owner, {pos.x, pos.y, z})
		engine.transform_set_world_rotation(rb.owner, engine.quat_from_euler_xyz(0, 0, math.to_degrees(angle)))
	}
}

// --- Events ---------------------------------------------------------------------

_owner_of_shape :: proc(w: ^engine.World, shape: b2.ShapeId) -> (engine.Transform_Handle, bool) {
	tH, found := _state.shape_owner[_shape_key(shape)]
	if !found || !engine.pool_valid(&w.transforms, engine.Handle(tH)) do return {}, false
	return tH, true
}

_collect_events :: proc(w: ^engine.World) {
	clear(&_state.contact_begin)
	clear(&_state.contact_end)
	clear(&_state.sensor_begin)
	clear(&_state.sensor_end)

	ce := b2.World_GetContactEvents(_state.world)
	for i in 0 ..< ce.beginCount {
		a, aok := _owner_of_shape(w, ce.beginEvents[i].shapeIdA)
		b, bok := _owner_of_shape(w, ce.beginEvents[i].shapeIdB)
		if aok && bok do append(&_state.contact_begin, Contact{a, b})
	}
	for i in 0 ..< ce.endCount {
		a, aok := _owner_of_shape(w, ce.endEvents[i].shapeIdA)
		b, bok := _owner_of_shape(w, ce.endEvents[i].shapeIdB)
		if aok && bok do append(&_state.contact_end, Contact{a, b})
	}

	se := b2.World_GetSensorEvents(_state.world)
	for i in 0 ..< se.beginCount {
		a, aok := _owner_of_shape(w, se.beginEvents[i].sensorShapeId)
		b, bok := _owner_of_shape(w, se.beginEvents[i].visitorShapeId)
		if aok && bok do append(&_state.sensor_begin, Contact{a, b})
	}
	for i in 0 ..< se.endCount {
		a, aok := _owner_of_shape(w, se.endEvents[i].sensorShapeId)
		b, bok := _owner_of_shape(w, se.endEvents[i].visitorShapeId)
		if aok && bok do append(&_state.sensor_end, Contact{a, b})
	}
}

// --- Teardown (component cleanup/on_destroy hooks) --------------------------------

// The body's shapes go with it, so their owner entries go too: a stale entry
// names a shape id that box2d hands out again, and _sync_platforms reaches
// every shape in the map.
_destroy_body :: proc(body: ^b2.BodyId) {
	if _state.world_ready && b2.Body_IsValid(body^) {
		shapes := make([]b2.ShapeId, b2.Body_GetShapeCount(body^), context.temp_allocator)
		for sh in b2.Body_GetShapes(body^, shapes) do delete_key(&_state.shape_owner, _shape_key(sh))
		b2.DestroyBody(body^)
	}
	body^ = {}
}

// A polygon collider's pieces go together, with the implicit static body.
_destroy_shapes :: proc(shapes: ^[dynamic]b2.ShapeId, static_body: ^b2.BodyId) {
	for &sh in shapes {
		if _state.world_ready && b2.Shape_IsValid(sh) {
			delete_key(&_state.shape_owner, _shape_key(sh))
			b2.DestroyShape(sh, true)
		}
	}
	if shapes^ != nil do delete(shapes^)
	shapes^ = nil
	_destroy_body(static_body)
}

// An edge collider's chain, or its two-sided segment shapes, and their owner
// entries.
_destroy_chain :: proc(chain: ^b2.ChainId, segments: ^[dynamic]b2.ShapeId, static_body: ^b2.BodyId) {
	if _state.world_ready && b2.Chain_IsValid(chain^) {
		for sh in segments do delete_key(&_state.shape_owner, _shape_key(sh))
		b2.DestroyChain(chain^)
	} else if _state.world_ready {
		// Two-sided: segment shapes of their own.
		for sh in segments do if b2.Shape_IsValid(sh) {
			delete_key(&_state.shape_owner, _shape_key(sh))
			b2.DestroyShape(sh, true)
		}
	}
	chain^ = {}
	if segments^ != nil do delete(segments^)
	segments^ = nil
	_destroy_body(static_body)
}

_destroy_shape :: proc(shape: ^b2.ShapeId, static_body: ^b2.BodyId) {
	if _state.world_ready && b2.Shape_IsValid(shape^) {
		delete_key(&_state.shape_owner, _shape_key(shape^))
		b2.DestroyShape(shape^, true)
	}
	shape^ = {}
	// The implicit static body belongs to this collider alone.
	_destroy_body(static_body)
}
