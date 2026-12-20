package rigging_editor

// Rigging gizmos, for the components in the selection:
// - TwoBoneIK: the limb as two lines, a line from the tip to the target and
//   a dashed one from the middle joint to the hint.
// - SpringBones: every swinging bone as a line with a sphere of `radius` at
//   its end, and the colliders it stays out of.
// - SpringBoneCollider: its sphere.

import "moonhug:packages/engine"
import "moonhug:libs/gizmos"
import "moonhug:editor/handles"
import rigging "moonhug:packages/rigging"

RIG_COLOR :: [4]f32{1, 0.75, 0.2, 1}
RIG_TARGET_COLOR :: [4]f32{0.3, 0.9, 1, 1}
RIG_COLLIDER_COLOR :: [4]f32{1, 0.4, 0.8, 0.8}

@(comp_on_draw_gizmos={component=TwoBoneIK})
comp_on_draw_gizmos_TwoBoneIK :: proc(ik: ^rigging.TwoBoneIK, ctx: handles.Gizmo_Context) {
	if .In_Selection not_in ctx.state do return
	a, b, c, ok := rigging.two_bone_points(ik)
	if !ok do return
	w := engine.ctx_world()
	gizmos.with_depth_test(false)
	gizmos.with_color(RIG_COLOR)
	gizmos.line(a, b)
	gizmos.line(b, c)
	gizmos.with_color(RIG_TARGET_COLOR)
	if target := engine.Transform_Handle(ik.target.handle); engine.pool_valid(&w.transforms, engine.Handle(target)) {
		goal := engine.transform_world(target).position
		gizmos.line(c, goal)
		gizmos.wire_sphere(goal, handles.world_per_pixels(goal, 6), 12)
	}
	if hint := engine.Transform_Handle(ik.hint.handle); engine.pool_valid(&w.transforms, engine.Handle(hint)) {
		gizmos.line_dashed(b, engine.transform_world(hint).position, handles.world_per_pixels(b, 6))
	}
}

@(comp_on_draw_gizmos={component=SpringBones})
comp_on_draw_gizmos_SpringBones :: proc(s: ^rigging.SpringBones, ctx: handles.Gizmo_Context) {
	if .In_Selection not_in ctx.state do return
	w := engine.ctx_world()
	gizmos.with_depth_test(false)
	gizmos.with_color(RIG_COLOR)
	// The chain as it is now, so it shows before the game runs.
	for seg in rigging.spring_bones_segments(s) {
		gizmos.line(seg[0], seg[1])
		if s.radius > 0 do gizmos.wire_sphere(seg[1], s.radius, 12)
	}
	under := engine.Transform_Handle(s.colliders.handle)
	if !engine.pool_valid(&w.transforms, engine.Handle(under)) do return
	pool := rigging.pool_get_SpringBoneCollider(w)
	if pool == nil do return
	gizmos.with_color(RIG_COLLIDER_COLOR)
	it := engine.pool_iterator(pool)
	for c, _ in engine.pool_next(&it) {
		if !c.enabled || (c.owner != under && !engine.transform_is_under(c.owner, under)) do continue
		center, radius := rigging.spring_collider_sphere(c)
		gizmos.wire_sphere(center, radius)
	}
}

@(comp_on_draw_gizmos={component=SpringBoneCollider})
comp_on_draw_gizmos_SpringBoneCollider :: proc(c: ^rigging.SpringBoneCollider, ctx: handles.Gizmo_Context) {
	if .In_Selection not_in ctx.state do return
	gizmos.with_color(RIG_COLLIDER_COLOR)
	center, radius := rigging.spring_collider_sphere(c)
	gizmos.wire_sphere(center, radius)
}
