package physics3d

// 3D physics on vendor:box3d, authored as plain components — the 3D sibling
// of packages/physics2d, same architecture (docs/core/Plugins.md):
//
// - Components are plain data; this fixed step syncs them to box3d. The
//   editor never simulates — bodies exist only while the app runs.
// - Units: 1 world unit = 1 meter.
// - A collider without a Rigidbody anywhere above it is STATIC (implicit
//   static body). A collider below a Rigidbody attaches to that body as a
//   shape with its relative transform baked at creation (compound bodies).
// - Contacts are POLLED, not called back: the step buffers box3d's begin/end
//   contact + sensor events; read them from a @(fixed_update) subscriber
//   ordered AFTER this step (order > 1000), or next tick at any order.
// - Queries: raycast (queries.odin) for what a ray hits.
// - A CharacterController (character_controller.odin) moves an object by code
//   without going through colliders.
// - Joints (joints.odin) connect a body to another or to the world.
// - Effectors (effectors.odin) push the dynamic bodies in an area each tick.
// - Escape hatch: body_of(tH) returns the live b3.BodyId — use vendor:box3d
//   directly for forces, mass overrides, shape casts, runtime mutation.
//
// Transform scale affects shapes (see collider_scale). A live shape follows
// its collider: each step compares what the shape was built from (the
// collider's fields, its place on its body, the scales above it) with the
// collider now, and builds it again when they differ (_collider_sig). A
// disabled collider has no shape. A collider's `layers` and
// `layer_overrides`, its body's `layer_overrides` and the project's collision
// matrix go into the live shape's filter without a rebuild. A collider with
// no Rigidbody above it moves its implicit static body to its object each
// step.

import "base:runtime"
import "core:hash"
import "core:math"
import "core:math/linalg"
import b3 "vendor:box3d"
import "moonhug:packages/engine"
import "moonhug:libs/log"

GRAVITY_DEFAULT :: [3]f32{0, -9.81, 0}
_SUB_STEPS :: 4

Contact :: struct {
	a, b: engine.Transform_Handle, // sensor events: a = sensor, b = visitor
}

_state: struct {
	world:         b3.WorldId,
	world_ready:   bool,
	gravity:       [3]f32,
	shape_owner:   map[u64]engine.Transform_Handle,
	// The static body a joint with no connected body holds to (joints.odin).
	ground:        b3.BodyId,
	contact_begin: [dynamic]Contact,
	contact_end:   [dynamic]Contact,
	sensor_begin:  [dynamic]Contact,
	sensor_end:    [dynamic]Contact,
	// The joints the step broke (joints.odin).
	joint_breaks:  [dynamic]Joint_Break,
}

// --- Public API ---------------------------------------------------------------

set_gravity :: proc(g: [3]f32) {
	_state.gravity = g
	if _state.world_ready {
		b3.World_SetGravity(_state.world, g)
	}
}

world :: proc() -> b3.WorldId {
	_ensure_world()
	return _state.world
}

// The live body for a transform carrying a Rigidbody ({}, false before the
// first step or without the component).
body_of :: proc(tH: engine.Transform_Handle) -> (b3.BodyId, bool) {
	w := engine.ctx_world()
	t := engine.pool_get(&w.transforms, engine.Handle(tH))
	if t == nil do return {}, false
	owned, idx := engine.transform_find_comp(t, .Rigidbody)
	if idx < 0 do return {}, false
	pool := pool_get_Rigidbody(w)
	if pool == nil do return {}, false
	rb := engine.pool_get(pool, owned.handle)
	if rb == nil || !b3.Body_IsValid(rb.body) do return {}, false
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
	// Package-global state must never borrow the caller's allocator — same
	// rule as engine.component_register (test tracking allocators).
	context.allocator = runtime.default_allocator()
	_ensure_world()
	w := engine.ctx_world()
	_sync_bodies(w, fixed_dt)
	_sync_controllers(w, fixed_dt)
	_sync_colliders(w)
	_sync_mass(w)
	_sync_joints(w)
	b3.World_Step(_state.world, fixed_dt, _SUB_STEPS)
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
	def := b3.DefaultWorldDef()
	def.gravity = _state.gravity
	// The colliders' combine modes (physics_material.odin).
	def.frictionCallback = _combine_friction
	def.restitutionCallback = _combine_bounce
	_state.world = b3.CreateWorld(def)
	_state.world_ready = true
}

// After the engine's world is gone (order 0): its components destroyed their
// bodies and shapes on the way. The physics world lives in the physics
// library's own memory, which no leak report sees, and the editor's process
// outlives an editor session (docs/general/InstallBuildAndRun.md, "Reload").
@(phase={key=EngineShutdown, order=-5})
engine_shutdown_physics3d :: proc() {
	if _state.world_ready do b3.DestroyWorld(_state.world)
	delete(_state.shape_owner)
	delete(_state.contact_begin)
	delete(_state.contact_end)
	delete(_state.sensor_begin)
	delete(_state.sensor_end)
	delete(_state.joint_breaks)
	_state = {}
}

// --- Sync: components -> box3d --------------------------------------------------

// Every dynamic body gets its Rigidbody's mass. box3d computes a body's mass
// from its shapes' density whenever a shape is added, so the check runs each
// step, after the colliders sync: the inertia scales by the same ratio, and
// the center of mass stays where the shapes put it.
_sync_mass :: proc(w: ^engine.World) {
	it := engine.pool_iterator(pool_get_Rigidbody(w))
	for rb, _ in engine.pool_next(&it) {
		if rb.is_kinematic || !b3.Body_IsValid(rb.body) do continue
		want := max(rb.mass, 0.0001)
		md := b3.Body_GetMassData(rb.body)
		if abs(md.mass - want) <= want * 1e-6 do continue
		// A body with no shape yet has no inertia to scale: a unit sphere's.
		if md.mass > 0 {
			k := want / md.mass
			for i in 0 ..< 3 do for j in 0 ..< 3 do md.inertia[i, j] *= k
		} else {
			md.inertia = matrix[3, 3]f32{0.4 * want, 0, 0, 0, 0.4 * want, 0, 0, 0, 0.4 * want}
		}
		md.mass = want
		b3.Body_SetMassData(rb.body, md)
	}
}

// A material changed (an inspector edit, its file on disk): every live shape
// takes its collider's material again.
_push_materials :: proc(w: ^engine.World) {
	push :: proc(shape: b3.ShapeId, material: engine.Asset_GUID) {
		if !b3.Shape_IsValid(shape) do return
		s := b3.Shape_GetSurfaceMaterial(shape)
		material_apply(&s, material_of(material))
		b3.Shape_SetSurfaceMaterial(shape, s)
	}
	{ it := engine.pool_iterator(pool_get_BoxCollider(w)); for c, _ in engine.pool_next(&it) do push(c.shape, c.material) }
	{ it := engine.pool_iterator(pool_get_SphereCollider(w)); for c, _ in engine.pool_next(&it) do push(c.shape, c.material) }
	{ it := engine.pool_iterator(pool_get_CapsuleCollider(w)); for c, _ in engine.pool_next(&it) do push(c.shape, c.material) }
	// A MeshCollider's hull, mesh or decomposition takes the edit in place. A
	// compound of mesh chunks keeps the surface in each child, which box3d
	// cannot change, so one whose surface changed is taken down here and the
	// mesh collider sync, later in this same step, builds it again.
	{
		it := engine.pool_iterator(pool_get_MeshCollider(w))
		for c, _ in engine.pool_next(&it) {
			for sh in c.shapes do push(sh, c.material)
			if c.compound == nil {
				push(c.shape, c.material)
				continue
			}
			want := c.compound_material
			material_apply(&want, material_of(c.material))
			if want == c.compound_material do continue
			_destroy_shape(&c.shape, &c.static_body)
			b3.DestroyCompound(c.compound)
			c.compound = nil
		}
	}
}

_world_quat :: proc(rotation: [4]f32) -> b3.Quat {
	return engine.quat_to_native(rotation)
}

_sync_bodies :: proc(w: ^engine.World, fixed_dt: f32) {
	it := engine.pool_iterator(pool_get_Rigidbody(w))
	for rb, _ in engine.pool_next(&it) {
		if !engine.pool_valid(&w.transforms, engine.Handle(rb.owner)) do continue

		if !b3.Body_IsValid(rb.body) {
			if !rb.enabled do continue
			tw := engine.transform_world(rb.owner)
			def := b3.DefaultBodyDef()
			def.type = rb.is_kinematic ? .kinematicBody : .dynamicBody
			def.position = tw.position
			def.rotation = _world_quat(tw.rotation)
			def.gravityScale = rb.use_gravity ? 1 : 0
			def.linearDamping = rb.linear_damping
			def.angularDamping = rb.angular_damping
			def.isBullet = rb.continuous
			def.motionLocks = {
				linearX  = rb.freeze_position.x,
				linearY  = rb.freeze_position.y,
				linearZ  = rb.freeze_position.z,
				angularX = rb.freeze_rotation.x,
				angularY = rb.freeze_rotation.y,
				angularZ = rb.freeze_rotation.z,
			}
			rb.body = b3.CreateBody(_state.world, def)
			continue
		}

		if rb.enabled != b3.Body_IsEnabled(rb.body) {
			if rb.enabled do b3.Body_Enable(rb.body)
			else do b3.Body_Disable(rb.body)
		}
		// Kinematic bodies follow their transforms (scripts move the
		// transform, physics obeys) — driven by VELOCITY, not teleport
		// (a move, not a teleport): the step itself moves the body, so contacts
		// push dynamic bodies. A Body_SetTransform teleport carries zero
		// velocity — dynamics would only depenetrate, never be pushed.
		// Dynamic transforms are owned by the write-back below.
		if rb.is_kinematic && rb.enabled {
			tw := engine.transform_world(rb.owner)
			pos := b3.Body_GetPosition(rb.body)
			inv_dt := 1.0 / fixed_dt
			b3.Body_SetLinearVelocity(rb.body, (tw.position - pos) * inv_dt)
			// Angular velocity from the shortest-arc delta rotation.
			dq := _world_quat(tw.rotation) * linalg.quaternion_inverse(b3.Body_GetRotation(rb.body))
			if dq.w < 0 do dq = -dq
			omega := [3]f32{}
			half_sin := math.sqrt(max(1 - dq.w*dq.w, 0))
			if half_sin > 1e-6 {
				angle := 2 * math.acos(clamp(dq.w, -1, 1))
				omega = [3]f32{dq.x, dq.y, dq.z} * (angle / half_sin * inv_dt)
			}
			b3.Body_SetAngularVelocity(rb.body, omega)
		}
	}
}

// Nearest Rigidbody on tH or an ancestor, with its owning transform.
_ancestor_body :: proc(w: ^engine.World, tH: engine.Transform_Handle) -> (body: b3.BodyId, body_tH: engine.Transform_Handle, ok: bool) {
	cur := tH
	for engine.pool_valid(&w.transforms, engine.Handle(cur)) {
		t := engine.pool_get(&w.transforms, engine.Handle(cur))
		owned, idx := engine.transform_find_comp(t, .Rigidbody)
		if idx >= 0 {
			pool := pool_get_Rigidbody(w)
			if pool != nil {
				rb := engine.pool_get(pool, owned.handle)
				if rb != nil && b3.Body_IsValid(rb.body) {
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
_collider_mask :: proc(w: ^engine.World, owner: engine.Transform_Handle, layers: u32, own: Physics3D_Layer_Overrides) -> u32 {
	return collision_mask(layers, own, _body_overrides(w, owner))
}

// The layer overrides of the nearest Rigidbody on tH or an ancestor, the
// body the collider attaches to. None without one.
_body_overrides :: proc(w: ^engine.World, tH: engine.Transform_Handle) -> Physics3D_Layer_Overrides {
	cur := tH
	for engine.pool_valid(&w.transforms, engine.Handle(cur)) {
		t := engine.pool_get(&w.transforms, engine.Handle(cur))
		owned, idx := engine.transform_find_comp(t, .Rigidbody)
		if idx >= 0 {
			pool := pool_get_Rigidbody(w)
			if pool == nil do return {}
			rb := engine.pool_get(pool, owned.handle)
			return rb != nil ? rb.layer_overrides : {}
		}
		cur = engine.Transform_Handle(t.parent.handle)
	}
	return {}
}

_Shape_Target :: struct {
	body:   b3.BodyId,
	center: [3]f32, // shape center in body-local space
	rot:    b3.Quat, // shape rotation in body-local space
}

// --- Scale ----------------------------------------------------------------------
// The owner's ABSOLUTE world scale affects collider dims: box size scales
// per-axis, sphere radius by the LARGEST axis, capsule height by its axis
// component and radius by the larger perpendicular axis, centers scale too.
// Shared by the sync and the editor gizmos; baked at shape creation like the
// rest of the relative transform (rescaling later doesn't re-bake).

collider_scale :: proc(owner: engine.Transform_Handle) -> [3]f32 {
	tw := engine.transform_world(owner)
	return {abs(tw.scale.x), abs(tw.scale.y), abs(tw.scale.z)}
}

box_scaled :: proc(c: ^BoxCollider, s: [3]f32) -> (size, center: [3]f32) {
	return c.size * s, c.center * s
}

sphere_scaled :: proc(c: ^SphereCollider, s: [3]f32) -> (radius: f32, center: [3]f32) {
	return c.radius * max(s.x, s.y, s.z), c.center * s
}

capsule_scaled :: proc(c: ^CapsuleCollider, s: [3]f32) -> (radius, height: f32, center: [3]f32) {
	switch c.direction {
	case .X_Axis: return c.radius * max(s.y, s.z), c.height * s.x, c.center * s
	case .Y_Axis: return c.radius * max(s.x, s.z), c.height * s.y, c.center * s
	case .Z_Axis: return c.radius * max(s.x, s.y), c.height * s.z, c.center * s
	}
	return c.radius, c.height, c.center * s
}

// Resolve which body a collider attaches to and the baked relative
// transform. Creates the implicit static body when no RB is above.
_shape_target :: proc(w: ^engine.World, owner: engine.Transform_Handle, center: [3]f32, static_body: ^b3.BodyId) -> (_Shape_Target, bool) {
	if body, body_tH, ok := _ancestor_body(w, owner); ok {
		cw := engine.transform_world(owner)
		bw := engine.transform_world(body_tH)
		inv_bq := linalg.quaternion_inverse(engine.quat_to_native(bw.rotation))
		rel_q := inv_bq * engine.quat_to_native(cw.rotation)
		rel_p := linalg.quaternion128_mul_vector3(inv_bq, cw.position - bw.position)
		return {
			body   = body,
			center = rel_p + linalg.quaternion128_mul_vector3(rel_q, center),
			rot    = rel_q,
		}, true
	}
	// No rigidbody above: implicit static body at the collider's transform.
	if !b3.Body_IsValid(static_body^) {
		tw := engine.transform_world(owner)
		def := b3.DefaultBodyDef()
		def.type = .staticBody
		def.position = tw.position
		def.rotation = _world_quat(tw.rotation)
		static_body^ = b3.CreateBody(_state.world, def)
	}
	return {body = static_body^, center = center, rot = 1}, true
}

_shape_def :: proc(density: f32, material: engine.Asset_GUID, is_trigger: bool, layer, mask: u32) -> b3.ShapeDef {
	def := b3.DefaultShapeDef()
	def.filter.categoryBits = u64(layer)
	def.filter.maskBits = u64(mask)
	def.density = density
	material_apply(&def.baseMaterial, material_of(material))
	def.isSensor = is_trigger
	def.enableContactEvents = true
	def.enableSensorEvents = true
	return def
}

// Writes a collider's layers and computed mask into its live shape. The call happens
// only when the bits differ, since box3d then rebuilds the shape's broadphase
// proxy so pairs are found or dropped on the next step. The group index stays
// as the shape has it.
_sync_filter :: proc(shape: b3.ShapeId, layer, mask: u32) {
	f := b3.Shape_GetFilter(shape)
	if f.categoryBits == u64(layer) && f.maskBits == u64(mask) do return
	f.categoryBits = u64(layer)
	f.maskBits = u64(mask)
	b3.Shape_SetFilter(shape, f, invokeContacts = true)
}

// --- Live shapes follow their colliders ------------------------------------------

// What a collider's shapes are built from, as one hash: `fields`, the bytes
// of the collider's shape fields, its material, the body it attaches to, the
// local position and rotation of each object from the collider up to that
// body, and the scale of each object up to the root. Local values, not world
// ones: a child of a moving body keeps its locals exactly, while its world
// pose moves by float error each step. With no body above, positions and
// rotations are left out: _follow_static moves the implicit static body
// instead.
_collider_sig :: proc(w: ^engine.World, owner: engine.Transform_Handle, material: engine.Asset_GUID, fields: []byte) -> u64 {
	h := hash.fnv64a(fields)
	mat := material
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

// An implicit static body sits where its collider's object is.
_follow_static :: proc(body: b3.BodyId, owner: engine.Transform_Handle) {
	if !b3.Body_IsValid(body) do return
	tw := engine.transform_world(owner)
	want_q := _world_quat(tw.rotation)
	d := tw.position - b3.Body_GetPosition(body)
	q := b3.Body_GetRotation(body)
	if abs(d.x) < 1e-5 && abs(d.y) < 1e-5 && abs(d.z) < 1e-5 && abs(linalg.dot(q, want_q)) > 1 - 1e-9 do return
	b3.Body_SetTransform(body, tw.position, want_q)
}

_shape_key :: proc(s: b3.ShapeId) -> u64 {
	return transmute(u64)s
}

_register_shape :: proc(shape: b3.ShapeId, owner: engine.Transform_Handle) {
	_state.shape_owner[_shape_key(shape)] = owner
}

_capsule_axis :: proc(dir: Capsule_Direction) -> [3]f32 {
	switch dir {
	case .X_Axis: return {1, 0, 0}
	case .Y_Axis: return {0, 1, 0}
	case .Z_Axis: return {0, 0, 1}
	}
	return {0, 1, 0}
}

_sync_colliders :: proc(w: ^engine.World) {
	// The collision matrix the masks read, once per step.
	layers_sync()
	// A new default material in the settings reaches the shapes that use it.
	if physics3d_settings.default_material != _materials.default_guid {
		_materials.default_guid = physics3d_settings.default_material
		_materials.dirty = true
	}
	if _materials.dirty {
		_materials.dirty = false
		_push_materials(w)
	}
	{
		it := engine.pool_iterator(pool_get_BoxCollider(w))
		for c, _ in engine.pool_next(&it) {
			if !engine.pool_valid(&w.transforms, engine.Handle(c.owner)) do continue
			fields := struct #packed { size, center: [3]f32, density: f32, trigger: bool }{c.size, c.center, c.density, c.is_trigger}
			sig := _collider_sig(w, c.owner, c.material, _bytes(&fields))
			if b3.Shape_IsValid(c.shape) {
				if c.enabled && sig == c.built {
					_follow_static(c.static_body, c.owner)
					_sync_filter(c.shape, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
					continue
				}
				_destroy_shape(&c.shape, &c.static_body)
			}
			if !c.enabled do continue
			c.built = sig
			size, center := box_scaled(c, collider_scale(c.owner))
			target, ok := _shape_target(w, c.owner, center, &c.static_body)
			if !ok do continue
			def := _shape_def(c.density, c.material, c.is_trigger, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
			h := size * 0.5
			bh := b3.MakeTransformedBoxHull(h.x, h.y, h.z, b3.Transform{p = target.center, q = target.rot})
			c.shape = b3.CreateHullShape(target.body, def, &bh.base)
			_register_shape(c.shape, c.owner)
		}
	}
	{
		it := engine.pool_iterator(pool_get_SphereCollider(w))
		for c, _ in engine.pool_next(&it) {
			if !engine.pool_valid(&w.transforms, engine.Handle(c.owner)) do continue
			fields := struct #packed { center: [3]f32, radius, density: f32, trigger: bool }{c.center, c.radius, c.density, c.is_trigger}
			sig := _collider_sig(w, c.owner, c.material, _bytes(&fields))
			if b3.Shape_IsValid(c.shape) {
				if c.enabled && sig == c.built {
					_follow_static(c.static_body, c.owner)
					_sync_filter(c.shape, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
					continue
				}
				_destroy_shape(&c.shape, &c.static_body)
			}
			if !c.enabled do continue
			c.built = sig
			radius, center := sphere_scaled(c, collider_scale(c.owner))
			target, ok := _shape_target(w, c.owner, center, &c.static_body)
			if !ok do continue
			def := _shape_def(c.density, c.material, c.is_trigger, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
			sphere := b3.Sphere{center = target.center, radius = radius}
			c.shape = b3.CreateSphereShape(target.body, def, &sphere)
			_register_shape(c.shape, c.owner)
		}
	}
	{
		it := engine.pool_iterator(pool_get_CapsuleCollider(w))
		for c, _ in engine.pool_next(&it) {
			if !engine.pool_valid(&w.transforms, engine.Handle(c.owner)) do continue
			fields := struct #packed { center: [3]f32, radius, height, density: f32, direction: Capsule_Direction, trigger: bool }{c.center, c.radius, c.height, c.density, c.direction, c.is_trigger}
			sig := _collider_sig(w, c.owner, c.material, _bytes(&fields))
			if b3.Shape_IsValid(c.shape) {
				if c.enabled && sig == c.built {
					_follow_static(c.static_body, c.owner)
					_sync_filter(c.shape, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
					continue
				}
				_destroy_shape(&c.shape, &c.static_body)
			}
			if !c.enabled do continue
			c.built = sig
			radius, height, center := capsule_scaled(c, collider_scale(c.owner))
			target, ok := _shape_target(w, c.owner, center, &c.static_body)
			if !ok do continue
			def := _shape_def(c.density, c.material, c.is_trigger, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
			half := max(height * 0.5 - radius, 0)
			axis := linalg.quaternion128_mul_vector3(target.rot, _capsule_axis(c.direction))
			capsule := b3.Capsule{
				center1 = target.center - axis * half,
				center2 = target.center + axis * half,
				radius  = radius,
			}
			c.shape = b3.CreateCapsuleShape(target.body, def, &capsule)
			_register_shape(c.shape, c.owner)
		}
	}
	_sync_mesh_colliders(w)
}

// The most vertices a MeshCollider's hull keeps. box3d's hull holds at most
// 128 half-edges (MAX_HULL_EDGES), and a closed hull of V vertices has
// 3V - 6 edges, so 44 is the largest count whose hull always fits:
// CreateHull returns nil above it for a dense mesh, whatever
// MAX_HULL_VERTICES says.
HULL_MAX_VERTICES :: 44

// A mesh collider's shape: the hull of the vertices, or the triangles on a
// static body. The world scale of the owner is applied per axis by box3d,
// signed, so a mirrored object collides mirrored.
@(private = "file")
_sync_mesh_colliders :: proc(w: ^engine.World) {
	it := engine.pool_iterator(pool_get_MeshCollider(w))
	for c, _ in engine.pool_next(&it) {
		if !engine.pool_valid(&w.transforms, engine.Handle(c.owner)) do continue
		ref, has := mesh_collider_ref(c)
		fields := struct #packed { mesh, hulls: engine.PPtr, density: f32, convex, trigger: bool }{ref, c.hulls, c.density, c.convex, c.is_trigger}
		sig := _collider_sig(w, c.owner, c.material, _bytes(&fields))
		if b3.Shape_IsValid(c.shape) || len(c.shapes) > 0 || c.build_failed {
			if c.enabled && sig == c.built {
				_follow_static(c.static_body, c.owner)
				mask := _collider_mask(w, c.owner, c.layers, c.layer_overrides)
				if b3.Shape_IsValid(c.shape) do _sync_filter(c.shape, c.layers, mask)
				for sh in c.shapes do _sync_filter(sh, c.layers, mask)
				continue
			}
			// An edit: build again, and try again a mesh that failed.
			_mesh_collider_free(c)
			c.build_failed = false
		}
		if !c.enabled || !has do continue
		c.built = sig
		// A hull file or a hull part has its hulls and needs no geometry of
		// the mesh (mesh_hulls.odin).
		is_set := c.convex && !engine.asset_guid_is_empty(c.hulls.guid)
		geom: ^engine.Mesh_Geometry
		if !is_set {
			gok: bool
			geom, gok = engine.mesh_geometry_of(ref)
			if !gok {
				c.build_failed = true
				log.errorf("[Physics3D] MeshCollider on %q: the mesh cannot be loaded", _owner_name(w, c.owner))
				continue
			}
		}
		scale := engine.transform_world(c.owner).scale
		target, ok := _shape_target(w, c.owner, {}, &c.static_body)
		if !ok do continue
		def := _shape_def(c.density, c.material, c.is_trigger, c.layers, _collider_mask(w, c.owner, c.layers, c.layer_overrides))
		if is_set {
			hulls, hok := mesh_hulls(c.hulls)
			if !hok {
				c.build_failed = true
				log.errorf("[Physics3D] MeshCollider on %q: its hulls cannot be loaded, pick others in Hulls", _owner_name(w, c.owner))
				continue
			}
			if c.shapes == nil do c.shapes = make([dynamic]b3.ShapeId, runtime.default_allocator())
			flat := 0
			for points in hulls {
				hull := b3.CreateHull(raw_data(points), i32(len(points)), HULL_MAX_VERTICES)
				if hull == nil {
					flat += 1
					continue
				}
				shape := b3.CreateTransformedHullShape(target.body, def, hull, b3.Transform{p = target.center, q = target.rot}, scale)
				b3.DestroyHull(hull)
				append(&c.shapes, shape)
				_register_shape(shape, c.owner)
			}
			// A hull with every point on one plane has no volume to collide
			// with, and its neighbours cover the surface it lies on.
			if flat > 0 do log.warningf("[Physics3D] MeshCollider on %q: %d of %d hulls are flat and left out", _owner_name(w, c.owner), flat, len(hulls))
			if len(c.shapes) == 0 {
				c.build_failed = true
				log.errorf("[Physics3D] MeshCollider on %q: box3d built no hull from its hulls", _owner_name(w, c.owner))
			}
			continue
		}
		if c.convex {
			hull := b3.CreateHull(raw_data(geom.positions), i32(len(geom.positions)), HULL_MAX_VERTICES)
			if hull == nil {
				c.build_failed = true
				log.errorf("[Physics3D] MeshCollider on %q: box3d built no hull, the mesh needs four vertices not on one plane", _owner_name(w, c.owner))
				continue
			}
			c.shape = b3.CreateTransformedHullShape(target.body, def, hull, b3.Transform{p = target.center, q = target.rot}, scale)
			b3.DestroyHull(hull)
		} else {
			if target.body != c.static_body {
				c.build_failed = true
				log.errorf("[Physics3D] MeshCollider on %q: a non-convex mesh collides on a static body only, remove the Rigidbody above it or set convex", _owner_name(w, c.owner))
				continue
			}
			chunks := _mesh_chunks(geom)
			if len(chunks) == 1 {
				c.mesh_data = _chunk_mesh(geom, chunks[0])
				if c.mesh_data == nil {
					c.build_failed = true
					log.errorf("[Physics3D] MeshCollider on %q: box3d rejected the triangles", _owner_name(w, c.owner))
					continue
				}
				c.shape = b3.CreateMeshShape(target.body, def, c.mesh_data, scale)
			} else {
				// Several chunks: a baked compound, one child mesh each, so each
				// chunk has a contact triangle buffer of its own.
				material := def.baseMaterial
				datas := make([]^b3.MeshData, len(chunks), context.temp_allocator)
				meshes := make([]b3.CompoundMeshDef, len(chunks), context.temp_allocator)
				built := true
				for chunk, i in chunks {
					datas[i] = _chunk_mesh(geom, chunk)
					if datas[i] == nil { built = false; break }
					meshes[i] = b3.CompoundMeshDef{meshData = datas[i], transform = {q = 1}, scale = scale, materials = &material, materialCount = 1}
				}
				if built {
					cdef := b3.CompoundDef{meshes = raw_data(meshes), meshCount = len(meshes)}
					c.compound = b3.CreateCompound(cdef)
					c.compound_material = material
				}
				// The compound clones every mesh, so the chunks go now.
				for d in datas do if d != nil do b3.DestroyMesh(d)
				if c.compound == nil {
					c.build_failed = true
					log.errorf("[Physics3D] MeshCollider on %q: box3d rejected the triangles", _owner_name(w, c.owner))
					continue
				}
				c.shape = b3.CreateBakedCompoundShape(target.body, def, c.compound)
			}
		}
		_register_shape(c.shape, c.owner)
	}
}

// The most triangles one mesh chunk holds. box3d collects the triangles
// under a body into a buffer of B3_MAX_MESH_CONTACT_TRIANGLES per contact
// (256 in the 0.1.0 Odin bundles) and drops the rest without a word, so a
// body over a dense mesh falls through (erincatto/box3d#184). Each child of
// a compound has a buffer of its own, and a chunk holds half of one, so the
// cap is never reached whatever the mesh. A plane of 131k triangles holds a
// ball and a box this way.
MESH_CHUNK_TRIANGLES :: 128

// The triangles of a mesh split into chunks of at most MESH_CHUNK_TRIANGLES,
// by halving the longer side of the chunk's centroids until they fit, so the
// chunks are compact. Temp-allocated lists of triangle indices.
@(private = "file")
_mesh_chunks :: proc(geom: ^engine.Mesh_Geometry) -> [][]u32 {
	count := len(geom.indices) / 3
	centroids := make([][3]f32, count, context.temp_allocator)
	for t in 0 ..< count {
		a := geom.positions[geom.indices[3 * t]]
		b := geom.positions[geom.indices[3 * t + 1]]
		c := geom.positions[geom.indices[3 * t + 2]]
		centroids[t] = (a + b + c) / 3
	}
	all := make([]u32, count, context.temp_allocator)
	for t in 0 ..< count do all[t] = u32(t)
	out := make([dynamic][]u32, context.temp_allocator)
	_mesh_chunks_split(all, centroids, &out)
	return out[:]
}

@(private = "file")
_mesh_chunks_split :: proc(tris: []u32, centroids: [][3]f32, out: ^[dynamic][]u32) {
	if len(tris) <= MESH_CHUNK_TRIANGLES {
		append(out, tris)
		return
	}
	lo, hi := centroids[tris[0]], centroids[tris[0]]
	for t in tris {
		lo = linalg.min(lo, centroids[t])
		hi = linalg.max(hi, centroids[t])
	}
	extent := hi - lo
	axis := 0
	if extent.y > extent[axis] do axis = 1
	if extent.z > extent[axis] do axis = 2
	mid := (lo[axis] + hi[axis]) * 0.5
	// Partition in place: the triangles below the middle first.
	split := 0
	for i in 0 ..< len(tris) {
		if centroids[tris[i]][axis] < mid {
			tris[i], tris[split] = tris[split], tris[i]
			split += 1
		}
	}
	// Centroids all on one point: halve by count.
	if split == 0 || split == len(tris) do split = len(tris) / 2
	_mesh_chunks_split(tris[:split], centroids, out)
	_mesh_chunks_split(tris[split:], centroids, out)
}

// One chunk as box3d mesh data: the chunk's own vertices, welded and with
// edge adjacency, so a hull sliding across the chunk meets no inner edges.
@(private = "file")
_chunk_mesh :: proc(geom: ^engine.Mesh_Geometry, tris: []u32) -> ^b3.MeshData {
	remap := make([]i32, len(geom.positions), context.temp_allocator)
	for &r in remap do r = -1
	verts := make([dynamic][3]f32, 0, 3 * len(tris), context.temp_allocator)
	indices := make([]i32, 3 * len(tris), context.temp_allocator)
	for t, i in tris {
		for k in 0 ..< 3 {
			g := geom.indices[3 * int(t) + k]
			if remap[g] < 0 {
				remap[g] = i32(len(verts))
				append(&verts, geom.positions[g])
			}
			indices[3 * i + k] = remap[g]
		}
	}
	mdef := b3.MeshDef{
		vertices      = raw_data(verts[:]),
		indices       = raw_data(indices),
		vertexCount   = i32(len(verts)),
		triangleCount = i32(len(tris)),
		weldVertices  = true,
		weldTolerance = 1e-5,
		identifyEdges = true,
	}
	return b3.CreateMesh(mdef, nil, 0)
}

@(private = "file")
_owner_name :: proc(w: ^engine.World, tH: engine.Transform_Handle) -> string {
	t := engine.pool_get(&w.transforms, engine.Handle(tH))
	return t != nil ? t.name : "?"
}

// --- Write back: box3d -> transforms --------------------------------------------

_write_back :: proc(w: ^engine.World) {
	it := engine.pool_iterator(pool_get_Rigidbody(w))
	for rb, _ in engine.pool_next(&it) {
		if rb.is_kinematic || !rb.enabled || !b3.Body_IsValid(rb.body) do continue
		if !engine.pool_valid(&w.transforms, engine.Handle(rb.owner)) do continue
		pos := b3.Body_GetPosition(rb.body)
		q := b3.Body_GetRotation(rb.body)
		engine.transform_set_world_position(rb.owner, pos)
		engine.transform_set_world_rotation(rb.owner, engine.quat_from_native(q))
	}
}

// --- Events ---------------------------------------------------------------------

_owner_of_shape :: proc(w: ^engine.World, shape: b3.ShapeId) -> (engine.Transform_Handle, bool) {
	tH, found := _state.shape_owner[_shape_key(shape)]
	if !found || !engine.pool_valid(&w.transforms, engine.Handle(tH)) do return {}, false
	return tH, true
}

_collect_events :: proc(w: ^engine.World) {
	clear(&_state.contact_begin)
	clear(&_state.contact_end)
	clear(&_state.sensor_begin)
	clear(&_state.sensor_end)

	ce := b3.World_GetContactEvents(_state.world)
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

	se := b3.World_GetSensorEvents(_state.world)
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
// names a shape id that box3d hands out again.
_destroy_body :: proc(body: ^b3.BodyId) {
	if _state.world_ready && b3.Body_IsValid(body^) {
		shapes := make([]b3.ShapeId, b3.Body_GetShapeCount(body^), context.temp_allocator)
		n := b3.Body_GetShapes(body^, raw_data(shapes), i32(len(shapes)))
		for sh in shapes[:n] do delete_key(&_state.shape_owner, _shape_key(sh))
		b3.DestroyBody(body^)
	}
	body^ = {}
}

_destroy_shape :: proc(shape: ^b3.ShapeId, static_body: ^b3.BodyId) {
	if _state.world_ready && b3.Shape_IsValid(shape^) {
		delete_key(&_state.shape_owner, _shape_key(shape^))
		b3.DestroyShape(shape^, true)
	}
	shape^ = {}
	// The implicit static body belongs to this collider alone.
	_destroy_body(static_body)
}
