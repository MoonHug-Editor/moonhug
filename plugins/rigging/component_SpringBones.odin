package rigging

// SpringBones (plugins/rigging/docs/components/SpringBones.md): a chain of
// bones that lags behind its root and swings back, for hair, tails, ears,
// capes and antennas. Nothing is animated by hand: the motion comes from how
// the root moves.
//
// - The chain is objects or bones of a Skeleton. `root` is the first bone
//   of a chain of objects, empty for this object. `root_bone` names the
//   first bone of a chain in a Skeleton instead: the one `skeleton` names,
//   else the one on this object, else the nearest one above it.
// - Every bone under the first that has a child swings. A bone points at
//   its first child, and a bone with no child is the end of a chain and
//   only follows.
// - Each bone's far end is a point with inertia. Every frame the point keeps
//   moving as it was (less `drag`), is pulled toward where the pose puts it
//   (`stiffness`) and along `gravity`, is pushed out of the colliders, and
//   is put back at the bone's length from the bone. The bone then turns to
//   point at it.
// - The pose the bones return to is the one they have when the component
//   starts, or the one animation writes each frame.
// - `colliders` is an object: every SpringBoneCollider on it or under it
//   keeps the chain's points outside its sphere. Empty for none.

import "core:math/linalg"
import "moonhug:packages/engine"

@(component={menu="Rigging/SpringBones", icon="WAVES"})
@(typ_guid={guid="5eb047b4-f145-4d04-9826-11f4a7ef51af"})
SpringBones :: struct {
	using base: engine.CompData `inspect:"-"`,
	root:       engine.Ref_Local `ref:"Transform"`, // the first bone of a chain of objects, empty = this object
	// A chain of bones: the skeleton (empty = on this object, else the
	// nearest above) and the name of the chain's first bone.
	skeleton:   engine.Ref_Local `ref:"Skeleton"`,
	root_bone:  engine.Bone_Name,
	stiffness:  f32 `decor:min(0)`,      // how hard a bone returns to its pose
	drag:       f32 `decor:range(0, 1)`, // the part of its motion a bone loses each frame
	gravity:    [3]f32,                   // a steady pull, world units per second
	radius:     f32 `decor:min(0)`,      // a bone end's size against the colliders
	colliders:  engine.Ref_Local `ref:"Transform"`, // the object whose SpringBoneColliders this chain stays out of
	// The chain as simulated, rebuilt when its bones change.
	joints:     [dynamic]Spring_Joint `json:"-" inspect:"-"`,
	built_for:  engine.Transform_Handle `json:"-" inspect:"-"`,
	// A chain of bones: the skeleton it was built from, at its version, and
	// which bones sit under the chain's first, by their place in the list.
	bones_of:      engine.Handle `json:"-" inspect:"-"`,
	bones_version: u32 `json:"-" inspect:"-"`,
	under:         [dynamic]bool `json:"-" inspect:"-"`,
}

// One swinging bone: `bone` points at `child`, whose position is the
// simulated point. In a chain of bones the two are places in the
// skeleton's list (`bone_index`, `child_index`) and the handles are empty.
Spring_Joint :: struct {
	bone, child: engine.Transform_Handle,
	bone_index, child_index: i32,
	axis:        [3]f32, // the direction to the child in the bone's own space
	length:      f32,    // world distance to the child
	rest:        [4]f32, // the local rotation the bone returns to
	written:     [4]f32, // the local rotation written last frame
	tail, prev:  [3]f32, // the point now and a frame ago, world
}

// A sphere the bones of a SpringBones chain stay out of: a head for hair, a
// body for a cape.
@(component={menu="Rigging/SpringBoneCollider", icon="CIRCLE"})
@(typ_guid={guid="f7f0458e-eaf1-4e70-9b88-28b1fb7058a4"})
SpringBoneCollider :: struct {
	using base: engine.CompData `inspect:"-"`,
	radius:     f32 `decor:min(0)`,
	offset:     [3]f32, // the sphere's center from the object, in its space
}

type_reset_SpringBones :: proc(s: ^SpringBones) {
	type_cleanup_SpringBones(s)
	s.stiffness = 1
	s.drag = 0.4
	s.radius = 0.02
}

type_cleanup_SpringBones :: proc(s: ^SpringBones) {
	delete(s.joints)
	delete(s.under)
	delete(string(s.root_bone))
	engine.comp_zero(s)
}

type_reset_SpringBoneCollider :: proc(c: ^SpringBoneCollider) {
	engine.comp_zero(c)
	c.radius = 0.1
}

// After a load and after an edit: the chain is collected again.
type_on_validate_SpringBones :: proc(s: ^SpringBones) {
	s.built_for = {}
	s.bones_of = {}
}

// The first bone of a chain of objects.
spring_bones_root :: proc(s: ^SpringBones) -> engine.Transform_Handle {
	if h := engine.Transform_Handle(s.root.handle); h != {} do return h
	return s.owner
}

// Collects the chain from the hierarchy as it is posed now: that pose is
// the one the bones return to.
spring_bones_rebuild :: proc(s: ^SpringBones) {
	w := engine.ctx_world()
	if s.joints == nil do s.joints = make([dynamic]Spring_Joint)
	clear(&s.joints)
	root := spring_bones_root(s)
	s.built_for = root
	stack := make([dynamic]engine.Transform_Handle, context.temp_allocator)
	append(&stack, root)
	for len(stack) > 0 {
		h := pop(&stack)
		t := engine.pool_get(&w.transforms, engine.Handle(h))
		if t == nil do continue
		// Parents before children: a bone is turned before the bones under it.
		#reverse for c in t.children do append(&stack, engine.Transform_Handle(c.handle))
		if len(t.children) == 0 do continue
		child := engine.Transform_Handle(t.children[0].handle)
		ct := engine.pool_get(&w.transforms, engine.Handle(child))
		if ct == nil || linalg.length(ct.position) < 1e-6 do continue
		head := engine.transform_world(h).position
		tail := engine.transform_world(child).position
		rot := t.rotation if t.rotation != {} else engine.QUAT_IDENTITY
		append(&s.joints, Spring_Joint{
			bone = h, child = child,
			axis = linalg.normalize(ct.position),
			length = linalg.length(tail - head),
			rest = rot, written = rot,
			tail = tail, prev = tail,
		})
	}
}

@(private = "file")
_chain_alive :: proc(s: ^SpringBones) -> bool {
	w := engine.ctx_world()
	if s.joints == nil || s.built_for != spring_bones_root(s) do return false
	for j in s.joints {
		if !engine.pool_valid(&w.transforms, engine.Handle(j.bone)) do return false
		if !engine.pool_valid(&w.transforms, engine.Handle(j.child)) do return false
	}
	return true
}

@(private = "file")
_Sphere :: struct {
	center: [3]f32,
	radius: f32,
}

// The spheres of the enabled SpringBoneColliders on `under` or below it.
@(private = "file")
_collider_spheres :: proc(under: engine.Transform_Handle) -> []_Sphere {
	w := engine.ctx_world()
	out := make([dynamic]_Sphere, context.temp_allocator)
	if under == {} || !engine.pool_valid(&w.transforms, engine.Handle(under)) do return out[:]
	pool := pool_get_SpringBoneCollider(w)
	if pool == nil do return out[:]
	it := engine.pool_iterator(pool)
	for c, _ in engine.pool_next(&it) {
		if !c.enabled || !engine.transform_active_in_hierarchy(c.owner) do continue
		if c.owner != under && !engine.transform_is_under(c.owner, under) do continue
		center, radius := spring_collider_sphere(c)
		append(&out, _Sphere{center, radius})
	}
	return out[:]
}

// The collider's sphere in the world: the radius grows with the object's
// largest scale.
spring_collider_sphere :: proc(c: ^SpringBoneCollider) -> (center: [3]f32, radius: f32) {
	tw := engine.transform_world(c.owner)
	center = tw.position + linalg.quaternion128_mul_vector3(engine.quat_to_native(tw.rotation), c.offset * tw.scale)
	radius = c.radius * max(abs(tw.scale.x), abs(tw.scale.y), abs(tw.scale.z))
	return
}

// Moves one bone's point a step: it keeps moving as it was, is pulled to
// where the pose puts it and along gravity, stays at the bone's length from
// `head` and out of the spheres. Returns where the point is now.
@(private = "file")
_spring_point :: proc(s: ^SpringBones, j: ^Spring_Joint, head, rest_dir: [3]f32, spheres: []_Sphere, keep, dt: f32) -> [3]f32 {
	next := j.tail + (j.tail - j.prev) * keep + rest_dir * (s.stiffness * dt) + s.gravity * dt
	next = head + linalg.normalize0(next - head) * j.length
	for sp in spheres {
		reach := sp.radius + s.radius
		away := next - sp.center
		if d := linalg.length(away); d < reach && d > 1e-6 {
			next = sp.center + away * (reach / d)
			next = head + linalg.normalize0(next - head) * j.length
		}
	}
	if next == head do next = head + rest_dir * j.length
	j.prev = j.tail
	j.tail = next
	return next
}

// The skeleton and first bone of a chain of bones. ok false for a chain of
// objects, for no skeleton, and for a name the skeleton does not have.
spring_bones_chain :: proc(s: ^SpringBones) -> (skeleton: ^engine.Skeleton, handle: engine.Handle, first: i32, ok: bool) {
	if s.root_bone == "" do return
	skeleton, handle = rig_skeleton(s.owner, s.skeleton)
	if skeleton == nil do return
	first = engine.skeleton_find(skeleton, string(s.root_bone)) or_return
	return skeleton, handle, first, true
}

// Each bone of the skeleton in the world, as posed now, for the bones the
// chain's first bone is above (`under`) and that bone itself: one pass, a
// parent before its children. Temp-allocated. The other entries are unset.
@(private = "file")
_chain_worlds :: proc(skeleton: ^engine.Skeleton, under: []bool) -> []engine.Transform_World {
	bones := engine.skeleton_bones(skeleton)
	pose := engine.skeleton_pose(skeleton)
	model := engine.skeleton_model(skeleton)
	root := engine.transform_world(skeleton.owner)
	worlds := make([]engine.Transform_World, len(bones), context.temp_allocator)
	for b, i in bones {
		if !under[i] do continue
		worlds[i] = engine.world_under({pose[i].position, pose[i].rotation, pose[i].scale}, _chain_parent_world(b.parent, under, worlds, model, root))
	}
	return worlds
}

// A bone's parent in the world: from this step's pass when the parent is in
// the chain, else as the skeleton has it, else the skeleton's object.
@(private = "file")
_chain_parent_world :: proc(parent: i32, under: []bool, worlds, model: []engine.Transform_World, root: engine.Transform_World) -> engine.Transform_World {
	if parent < 0 do return root
	if under[parent] do return worlds[parent]
	return engine.world_under(model[parent], root)
}

// Collects a chain of bones from the skeleton as it is posed now.
@(private = "file")
_spring_bones_rebuild_bones :: proc(s: ^SpringBones, skeleton: ^engine.Skeleton, handle: engine.Handle, first: i32) {
	bones := engine.skeleton_bones(skeleton)
	pose := engine.skeleton_pose(skeleton)
	if s.joints == nil do s.joints = make([dynamic]Spring_Joint)
	if s.under == nil do s.under = make([dynamic]bool)
	clear(&s.joints)
	resize(&s.under, len(bones))
	// A parent comes before its children, so one pass marks the subtree.
	for b, i in bones do s.under[i] = i32(i) == first || (b.parent >= 0 && i32(i) > first && s.under[b.parent])
	s.bones_of, s.bones_version = handle, skeleton.version
	worlds := _chain_worlds(skeleton, s.under[:])
	for _, i in bones {
		if !s.under[i] do continue
		// The first child: the first bone after this one that names it.
		child := i32(-1)
		for c in i + 1 ..< len(bones) do if bones[c].parent == i32(i) {
			child = i32(c)
			break
		}
		if child < 0 || linalg.length(pose[child].position) < 1e-6 do continue
		rot := pose[i].rotation if pose[i].rotation != {} else engine.QUAT_IDENTITY
		tail := worlds[child].position
		append(&s.joints, Spring_Joint{
			bone_index = i32(i), child_index = child,
			axis = linalg.normalize(pose[child].position),
			length = linalg.length(tail - worlds[i].position),
			rest = rot, written = rot,
			tail = tail, prev = tail,
		})
	}
}

// One step of a chain of bones: as spring_bones_step, written to the
// skeleton's pose.
@(private = "file")
_spring_bones_step_bones :: proc(s: ^SpringBones, skeleton: ^engine.Skeleton, handle: engine.Handle, first: i32, dt: f32) {
	bones := engine.skeleton_bones(skeleton) // first: it brings the version up to date
	if s.bones_of != handle || s.bones_version != skeleton.version || len(s.under) != len(bones) || !s.under[first] || (first > 0 && bones[first].parent >= 0 && s.under[bones[first].parent]) {
		_spring_bones_rebuild_bones(s, skeleton, handle, first)
	}
	if len(s.joints) == 0 do return
	spheres := _collider_spheres(engine.Transform_Handle(s.colliders.handle))
	keep := 1 - clamp(s.drag, 0, 1)
	pose := engine.skeleton_pose(skeleton)
	model := engine.skeleton_model(skeleton)
	root := engine.transform_world(skeleton.owner)
	worlds := make([]engine.Transform_World, len(bones), context.temp_allocator)
	next_joint := 0
	// Parents before children: a bone is turned before the bones under it
	// are placed. The joints are in list order too.
	for b, i in bones {
		if !s.under[i] do continue
		above := _chain_parent_world(b.parent, s.under[:], worlds, model, root)
		worlds[i] = engine.world_under({pose[i].position, pose[i].rotation, pose[i].scale}, above)
		if next_joint >= len(s.joints) || s.joints[next_joint].bone_index != i32(i) do continue
		j := &s.joints[next_joint]
		next_joint += 1
		// A rotation other than the one written last frame came from
		// animation or code: it is the pose to return to now.
		if pose[i].rotation != j.written do j.rest = pose[i].rotation if pose[i].rotation != {} else engine.QUAT_IDENTITY

		rest_rot := engine.quat_to_native(above.rotation) * engine.quat_to_native(j.rest)
		rest_dir := linalg.quaternion128_mul_vector3(rest_rot, j.axis)
		head := worlds[i].position
		next := _spring_point(s, j, head, rest_dir, spheres, keep, dt)

		rot := linalg.quaternion_normalize(quat_from_to(rest_dir, next - head) * rest_rot)
		pose[i].rotation = engine.quat_from_native(linalg.quaternion_normalize(linalg.quaternion_inverse(engine.quat_to_native(above.rotation)) * rot))
		worlds[i].rotation = engine.quat_from_native(rot)
		j.written = pose[i].rotation
	}
	engine.skeleton_pose_changed(skeleton)
}

// Each swinging bone of the chain as a line in the world, from the bone to
// its first child, as posed now: what the gizmo draws. Temp-allocated.
spring_bones_segments :: proc(s: ^SpringBones) -> [][2][3]f32 {
	out := make([dynamic][2][3]f32, context.temp_allocator)
	if skeleton, _, first, in_skeleton := spring_bones_chain(s); in_skeleton {
		bones := engine.skeleton_bones(skeleton)
		under := make([]bool, len(bones), context.temp_allocator)
		for b, i in bones do under[i] = i32(i) == first || (b.parent >= 0 && i32(i) > first && under[b.parent])
		worlds := _chain_worlds(skeleton, under)
		seen := make([]bool, len(bones), context.temp_allocator)
		for b, i in bones {
			// A bone's first child ends its line.
			if !under[i] || b.parent < 0 || !under[b.parent] || seen[b.parent] do continue
			seen[b.parent] = true
			append(&out, [2][3]f32{worlds[b.parent].position, worlds[i].position})
		}
		return out[:]
	}
	w := engine.ctx_world()
	stack := make([dynamic]engine.Transform_Handle, context.temp_allocator)
	append(&stack, spring_bones_root(s))
	for len(stack) > 0 {
		h := pop(&stack)
		t := engine.pool_get(&w.transforms, engine.Handle(h))
		if t == nil do continue
		for c in t.children do append(&stack, engine.Transform_Handle(c.handle))
		if len(t.children) == 0 do continue
		append(&out, [2][3]f32{engine.transform_world(h).position, engine.transform_world(engine.Transform_Handle(t.children[0].handle)).position})
	}
	return out[:]
}

// One step of the chain, `dt` seconds long. The update below calls it for
// every enabled SpringBones.
spring_bones_step :: proc(s: ^SpringBones, dt: f32) {
	if skeleton, handle, first, in_skeleton := spring_bones_chain(s); in_skeleton {
		_spring_bones_step_bones(s, skeleton, handle, first, dt)
		return
	}
	// A chain named in a skeleton that is not there swings nothing.
	if s.root_bone != "" do return
	w := engine.ctx_world()
	if !_chain_alive(s) do spring_bones_rebuild(s)
	spheres := _collider_spheres(engine.Transform_Handle(s.colliders.handle))
	keep := 1 - clamp(s.drag, 0, 1)
	for &j in s.joints {
		t := engine.pool_get(&w.transforms, engine.Handle(j.bone))
		// A rotation other than the one written last frame came from
		// animation or code: it is the pose to return to now.
		if t.rotation != j.written do j.rest = t.rotation if t.rotation != {} else engine.QUAT_IDENTITY

		parent_rot := linalg.QUATERNIONF32_IDENTITY
		if engine.pool_valid(&w.transforms, t.parent.handle) {
			parent_rot = engine.quat_to_native(engine.transform_world(engine.Transform_Handle(t.parent.handle)).rotation)
		}
		rest_rot := parent_rot * engine.quat_to_native(j.rest)
		rest_dir := linalg.quaternion128_mul_vector3(rest_rot, j.axis)
		head := engine.transform_world(j.bone).position

		next := _spring_point(s, &j, head, rest_dir, spheres, keep, dt)

		rot := quat_from_to(rest_dir, next - head) * rest_rot
		engine.transform_set_world_rotation(j.bone, engine.quat_from_native(linalg.quaternion_normalize(rot)))
		j.written = t.rotation
	}
}

// After TwoBoneIK (order 0): a chain on a limb follows the solved limb.
@(late_update={order=10})
spring_bones_update :: proc(dt: f32) {
	w := engine.ctx_world()
	if w == nil do return
	pool := pool_get_SpringBones(w)
	if pool == nil do return
	// A long frame (a load, a breakpoint) is not a long pull.
	step := min(dt, 1.0 / 20)
	it := engine.pool_iterator(pool)
	for s, _ in engine.pool_next(&it) {
		if !s.enabled || !engine.transform_active_in_hierarchy(s.owner) do continue
		spring_bones_step(s, step)
	}
}
