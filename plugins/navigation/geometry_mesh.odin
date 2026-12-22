package navigation

// Built-in `@(nav_geometry_collector)` that collects world-space triangles from
// enabled `engine.MeshRenderer` + `engine.MeshFilter` pairs matching the
// `NavSurface`'s `render_layer_mask` and bounding volume.

import "core:math/linalg"
import engine "moonhug:packages/engine"

@(private = "file")
_has_nav_dynamic_ancestor :: proc(world: ^engine.World, tH: engine.Transform_Handle) -> bool {
	cur := tH
	for _ in 0 ..< 64 {
		if !engine.pool_valid(&world.transforms, engine.Handle(cur)) do return false
		if _, ag := get_comp(cur, NavAgent); ag != nil do return true
		if _, ob := get_comp(cur, NavObstacle); ob != nil do return true
		tr := engine.pool_get(&world.transforms, engine.Handle(cur))
		if tr == nil || tr.parent.handle == {} do return false
		cur = engine.Transform_Handle(tr.parent.handle)
	}
	return false
}

@(nav_geometry_collector={order=0})
nav_collect_mesh_renderers :: proc(
	world: ^engine.World,
	bounds_min, bounds_max: [3]f32,
	render_layer_mask: u32,
	out_tris: ^[dynamic]Nav_Triangle,
) {
	if world == nil || out_tris == nil do return

	it := engine.pool_iterator(engine.pool_get_MeshRenderer(world))
	for mr, _ in engine.pool_next(&it) {
		if !mr.enabled do continue
		tH := engine.Transform_Handle(mr.owner)
		if !engine.transform_active_in_hierarchy(tH) do continue
		if _has_nav_dynamic_ancestor(world, tH) do continue
		tr := engine.pool_get(&world.transforms, engine.Handle(tH))
		if tr == nil do continue
		if (tr.render_layer & render_layer_mask) == 0 do continue

		_, mf := engine.transform_get_comp(tH, engine.MeshFilter)
		if mf == nil || engine.asset_guid_is_empty(mf.mesh.guid) do continue

		geom, ok := engine.mesh_geometry_of(mf.mesh)
		if !ok || geom == nil || len(geom.positions) == 0 do continue

		tw := engine.transform_world(tH)
		rot := engine.quat_to_matrix3(tw.rotation)
		mirrored := (tw.scale.x * tw.scale.y * tw.scale.z) < 0

		xform :: proc(p: [3]f32, pos, scl: [3]f32, rot: matrix[3, 3]f32) -> [3]f32 {
			return pos + rot * (p * scl)
		}

		tri_overlaps :: proc(a, b, c, bmin, bmax: [3]f32) -> bool {
			tmin := linalg.min(a, linalg.min(b, c))
			tmax := linalg.max(a, linalg.max(b, c))
			return !(tmax.x < bmin.x || tmin.x > bmax.x ||
			         tmax.y < bmin.y || tmin.y > bmax.y ||
			         tmax.z < bmin.z || tmin.z > bmax.z)
		}

		if len(geom.indices) >= 3 {
			for i := 0; i + 2 < len(geom.indices); i += 3 {
				ia, ib, ic := geom.indices[i], geom.indices[i + 1], geom.indices[i + 2]
				if int(ia) >= len(geom.positions) || int(ib) >= len(geom.positions) || int(ic) >= len(geom.positions) do continue
				a := xform(geom.positions[ia], tw.position, tw.scale, rot)
				b := xform(geom.positions[ib], tw.position, tw.scale, rot)
				c := xform(geom.positions[ic], tw.position, tw.scale, rot)
				if mirrored do b, c = c, b
				if tri_overlaps(a, b, c, bounds_min, bounds_max) {
					append(out_tris, Nav_Triangle{a = a, b = b, c = c})
				}
			}
		} else {
			for i := 0; i + 2 < len(geom.positions); i += 3 {
				a := xform(geom.positions[i], tw.position, tw.scale, rot)
				b := xform(geom.positions[i + 1], tw.position, tw.scale, rot)
				c := xform(geom.positions[i + 2], tw.position, tw.scale, rot)
				if mirrored do b, c = c, b
				if tri_overlaps(a, b, c, bounds_min, bounds_max) {
					append(out_tris, Nav_Triangle{a = a, b = b, c = c})
				}
			}
		}
	}
}
