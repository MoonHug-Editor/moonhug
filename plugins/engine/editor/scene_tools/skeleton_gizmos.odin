package scene_tools

// Skeleton gizmo: the bones of a Skeleton with `show_bones` on, drawn in the
// Scene view whether or not it is selected. Each bone is a dot where it is,
// and a bone with a parent bone is an elongated octahedron from the parent to
// it, pointing along the chain. Drawn over the mesh, so the bones inside a
// body show. Gizmo Settings turns every skeleton's off at once.

import "core:math/linalg"
import "moonhug:packages/engine"
import "moonhug:libs/gizmos"
import "moonhug:editor/handles"

SKELETON_GIZMO_COLOR :: [4]f32{0.55, 0.8, 1, 0.75}

@(comp_on_draw_gizmos={component=Skeleton})
comp_on_draw_gizmos_Skeleton :: proc(s: ^engine.Skeleton, ctx: handles.Gizmo_Context) {
	if !s.show_bones do return
	bones := engine.skeleton_bones(s)
	if len(bones) == 0 do return
	model := engine.skeleton_model(s)
	root := engine.transform_world(engine.Transform_Handle(s.owner))
	at := make([][3]f32, len(bones), context.temp_allocator)
	for i in 0 ..< len(bones) do at[i] = engine.world_under(model[i], root).position

	gizmos.with_depth_test(false)
	gizmos.with_color(SKELETON_GIZMO_COLOR)
	for b, i in bones {
		gizmos.wire_sphere(at[i], handles.world_per_pixels(at[i], 3), 8)
		if b.parent >= 0 do _bone_shape(at[b.parent], at[i])
	}
}

// An elongated octahedron from `head` to `tail`: four corners a tenth of the
// way along, as wide as a tenth of the length.
@(private = "file")
_bone_shape :: proc(head, tail: [3]f32) {
	axis := tail - head
	length := linalg.length(axis)
	if length < 1e-6 do return
	dir := axis / length
	side := linalg.cross(dir, [3]f32{0, 1, 0})
	if linalg.length(side) < 1e-3 do side = linalg.cross(dir, [3]f32{1, 0, 0})
	u := linalg.normalize(side) * length * 0.1
	v := linalg.cross(dir, u)
	mid := head + axis * 0.1
	ring := [4][3]f32{mid + u, mid + v, mid - u, mid - v}
	for i in 0 ..< 4 {
		gizmos.line(head, ring[i])
		gizmos.line(ring[i], tail)
		gizmos.line(ring[i], ring[(i + 1) % 4])
	}
}
