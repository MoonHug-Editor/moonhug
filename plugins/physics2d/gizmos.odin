package physics2d

// Collider outlines, shared by two callers: the editor's selected-object
// gizmos (packages/physics2d/editor delegates here) and the in-app debug
// view — the DebugDraw phase subscriber draws EVERY enabled collider when
// engine.debug_draw_enabled is on. Outlines in the XY plane at the owner's
// z, turned by its world z rotation only, matching the sync's v1 rules.
// Effector areas are in world axes, as the effectors push (effectors.odin).
// Drawn through libs/gizmos.

import "core:math"
import "core:math/linalg"
import "moonhug:packages/engine"
import "moonhug:libs/gizmos"

// The 2D collider gizmo green.
COLLIDER_GIZMO_COLOR :: [4]f32{0.57, 0.96, 0.55, 1}

// The owner's position and world z rotation: the space 2D colliders live in.
collider_space :: proc(owner: engine.Transform_Handle) -> matrix[4, 4]f32 {
	tw := engine.transform_world(owner)
	angle := math.to_radians(engine.quat_to_euler_xyz(tw.rotation).z)
	return linalg.matrix4_translate_f32(tw.position) * linalg.matrix4_rotate_f32(angle, {0, 0, 1})
}

draw_box_collider_wires :: proc(c: ^BoxCollider2D, color: [4]f32) {
	gizmos.with_color(color)
	gizmos.with_matrix(collider_space(c.owner))
	size, o := box_scaled(c, collider_scale(c.owner))
	gizmos.wire_rect({o.x, o.y, 0}, size)
}

draw_circle_collider_wires :: proc(c: ^CircleCollider2D, color: [4]f32) {
	gizmos.with_color(color)
	gizmos.with_matrix(collider_space(c.owner))
	radius, o := circle_scaled(c, collider_scale(c.owner))
	gizmos.wire_circle({o.x, o.y, 0}, {0, 0, 1}, radius)
}

draw_capsule_collider_wires :: proc(c: ^CapsuleCollider2D, color: [4]f32) {
	gizmos.with_color(color)
	gizmos.with_matrix(collider_space(c.owner))
	size, o := capsule_scaled(c, collider_scale(c.owner))
	radius, half: f32
	axis, side: [2]f32
	cap_from: f32
	if c.direction == .Vertical {
		radius = size.x * 0.5
		half = max(size.y * 0.5 - radius, 0)
		axis = {0, 1}
		side = {1, 0}
		cap_from = 0 // top cap sweeps 0..pi, bottom pi..2pi
	} else {
		radius = size.y * 0.5
		half = max(size.x * 0.5 - radius, 0)
		axis = {1, 0}
		side = {0, 1}
		cap_from = math.PI * 0.5
	}
	v3 :: proc(p: [2]f32) -> [3]f32 { return {p.x, p.y, 0} }
	c1 := o + axis * half // cap center on the +axis end
	c2 := o - axis * half
	from1 := [3]f32{math.cos(cap_from), math.sin(cap_from), 0}
	gizmos.wire_arc(v3(c1), {0, 0, 1}, from1, math.PI, radius)
	gizmos.wire_arc(v3(c2), {0, 0, 1}, -from1, math.PI, radius)
	gizmos.line(v3(c1 + side * radius), v3(c2 + side * radius))
	gizmos.line(v3(c1 - side * radius), v3(c2 - side * radius))
}

// The polygon's path as a closed outline, scaled, around the offset.
draw_polygon_collider_wires :: proc(c: ^PolygonCollider2D, color: [4]f32) {
	gizmos.with_color(color)
	gizmos.with_matrix(collider_space(c.owner))
	s := collider_scale(c.owner)
	for p, i in c.points {
		q := c.points[(i + 1) % len(c.points)]
		a, b := (c.offset + p) * s, (c.offset + q) * s
		gizmos.line({a.x, a.y, 0}, {b.x, b.y, 0})
	}
}

// The edge's path as an open line, scaled, around the offset.
draw_edge_collider_wires :: proc(c: ^EdgeCollider2D, color: [4]f32) {
	gizmos.with_color(color)
	gizmos.with_matrix(collider_space(c.owner))
	s := collider_scale(c.owner)
	for i in 0 ..< len(c.points) - 1 {
		a, b := (c.offset + c.points[i]) * s, (c.offset + c.points[i + 1]) * s
		gizmos.line({a.x, a.y, 0}, {b.x, b.y, 0})
	}
}

// An area effector's box in world axes at the owner's z, and an arrow from
// its center along the force.
draw_area_effector_2d_wires :: proc(e: ^AreaEffector2D, color: [4]f32) {
	gizmos.with_color(color)
	gizmos.in_world_space()
	center, half := area_effector_2d_box(e)
	z := engine.transform_world(e.owner).position.z
	gizmos.wire_rect({center.x, center.y, z}, half * 2)
	dir := linalg.normalize0(e.force)
	if dir == {} do return
	length := max(min(half.x, half.y), 0.1)
	tip := center + dir * length
	gizmos.line_arrow({center.x, center.y, z}, {tip.x, tip.y, z})
}

// A point effector's circle at the owner's position, and four arrows that
// point out when it pushes and in when it pulls.
draw_point_effector_2d_wires :: proc(e: ^PointEffector2D, color: [4]f32) {
	gizmos.with_color(color)
	gizmos.in_world_space()
	p := engine.transform_world(e.owner).position
	gizmos.wire_circle(p, {0, 0, 1}, e.radius)
	if e.force == 0 || e.radius <= 0 do return
	dirs := [4][3]f32{{1, 0, 0}, {0, 1, 0}, {-1, 0, 0}, {0, -1, 0}}
	for d in dirs {
		inner, outer := p + d * e.radius * 0.4, p + d * e.radius * 0.8
		if e.force > 0 do gizmos.line_arrow(inner, outer)
		else do gizmos.line_arrow(outer, inner)
	}
}

// A buoyancy effector's fluid box in world axes at the owner's z (its top
// is the surface), and an arrow from its center along the flow.
draw_buoyancy_effector_2d_wires :: proc(e: ^BuoyancyEffector2D, color: [4]f32) {
	gizmos.with_color(color)
	gizmos.in_world_space()
	center, half := buoyancy_effector_2d_box(e)
	z := engine.transform_world(e.owner).position.z
	gizmos.wire_rect({center.x, center.y, z}, half * 2)
	dir := linalg.normalize0(e.flow)
	if dir == {} do return
	tip := center + dir * max(min(half.x, half.y), 0.1)
	gizmos.line_arrow({center.x, center.y, z}, {tip.x, tip.y, z})
}

// A platform effector's up as an arrow from the owner's position, and its
// surface arc around it.
draw_platform_effector_2d_wires :: proc(e: ^PlatformEffector2D, color: [4]f32) {
	gizmos.with_color(color)
	gizmos.in_world_space()
	p := engine.transform_world(e.owner).position
	up := platform_effector_2d_up(e)
	RADIUS :: 0.5
	gizmos.line_arrow(p, p + {up.x, up.y, 0} * RADIUS)
	arc := math.to_radians(clamp(e.surface_arc, 1, 360))
	c, s := math.cos(-arc * 0.5), math.sin(-arc * 0.5)
	from := [3]f32{up.x * c - up.y * s, up.x * s + up.y * c, 0}
	gizmos.wire_arc(p, {0, 0, 1}, from, arc, RADIUS)
}

// Every enabled collider and effector as an outline (the physics debug view, there is
// no selection in the app).
@(phase={key=DebugDraw, mode=App})
debug_draw :: proc() {
	w := engine.ctx_world()
	it := engine.pool_iterator(pool_get_BoxCollider2D(w))
	for c, _ in engine.pool_next(&it) {
		if c.enabled do draw_box_collider_wires(c, COLLIDER_GIZMO_COLOR)
	}
	it2 := engine.pool_iterator(pool_get_CircleCollider2D(w))
	for c, _ in engine.pool_next(&it2) {
		if c.enabled do draw_circle_collider_wires(c, COLLIDER_GIZMO_COLOR)
	}
	it3 := engine.pool_iterator(pool_get_CapsuleCollider2D(w))
	for c, _ in engine.pool_next(&it3) {
		if c.enabled do draw_capsule_collider_wires(c, COLLIDER_GIZMO_COLOR)
	}
	it4 := engine.pool_iterator(pool_get_PolygonCollider2D(w))
	for c, _ in engine.pool_next(&it4) {
		if c.enabled do draw_polygon_collider_wires(c, COLLIDER_GIZMO_COLOR)
	}
	it5 := engine.pool_iterator(pool_get_EdgeCollider2D(w))
	for c, _ in engine.pool_next(&it5) {
		if c.enabled do draw_edge_collider_wires(c, COLLIDER_GIZMO_COLOR)
	}
	it6 := engine.pool_iterator(pool_get_CharacterController2D(w))
	for cc, _ in engine.pool_next(&it6) {
		if cc.enabled do draw_character_controller_2d_wires(cc, COLLIDER_GIZMO_COLOR)
	}
	it7 := engine.pool_iterator(pool_get_AreaEffector2D(w))
	for e, _ in engine.pool_next(&it7) {
		if e.enabled do draw_area_effector_2d_wires(e, COLLIDER_GIZMO_COLOR)
	}
	it8 := engine.pool_iterator(pool_get_PointEffector2D(w))
	for e, _ in engine.pool_next(&it8) {
		if e.enabled do draw_point_effector_2d_wires(e, COLLIDER_GIZMO_COLOR)
	}
	it9 := engine.pool_iterator(pool_get_BuoyancyEffector2D(w))
	for e, _ in engine.pool_next(&it9) {
		if e.enabled do draw_buoyancy_effector_2d_wires(e, COLLIDER_GIZMO_COLOR)
	}
	it10 := engine.pool_iterator(pool_get_PlatformEffector2D(w))
	for e, _ in engine.pool_next(&it10) {
		if e.enabled do draw_platform_effector_2d_wires(e, COLLIDER_GIZMO_COLOR)
	}
}
