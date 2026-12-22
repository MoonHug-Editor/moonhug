package navigation

// `NavLink`: connects two world-space points across a gap, wall, ledge, or
// vertical drop with an off-mesh navigation link (Jump, Drop, Ladder, Teleport).
// Links are baked into `Grid_Graph.off_mesh_links` when `NavSurface` bakes.

import "core:math/linalg"
import engine "moonhug:packages/engine"

Nav_Link_Kind :: enum u8 {
	Jump,
	Drop,
	Ladder,
	Teleport,
}

@(component={max=128, menu="Navigation/NavLink", icon="LINK"})
@(typ_guid={guid = "7b3e9d21-5c48-4a70-8f12-9d6a3e4b2c10"})
NavLink :: struct {
	using base:      engine.CompData `inspect:"-"`,
	kind:            Nav_Link_Kind `decor:header(text="Link Type") decor:tooltip(desc="Traversal style for NavAgent when crossing this link.")`,
	arc_height:      f32 `show_if:"kind=Jump" decor:min(0) decor:tooltip(desc="Peak arc height above the chord for Jump links and Scene-view preview.")`,
	start_offset:    [3]f32 `decor:header(text="Endpoints") decor:tooltip(desc="Local-space start endpoint relative to this object's Transform.")`,
	end_offset:      [3]f32 `decor:tooltip(desc="Local-space end endpoint relative to this object's Transform.")`,
	bidirectional:   bool `decor:header(text="Traversal") decor:tooltip(desc="Allow agents to traverse this link in both directions.")`,
	cost_multiplier: f32 `decor:min(0.01) decor:tooltip(desc="Cost multiplier relative to straight-line distance (>1 discourages using the link unless necessary).")`,
	tag:             u8 `decor:range(0, 31) decor:tooltip(desc="Area/tag index (0..31) checked against each agent's tag_mask and tag_penalties.")`,
}

type_reset_NavLink :: proc(l: ^NavLink) {
	l.kind = .Jump
	l.start_offset = {-2, 0, 0}
	l.end_offset = {2, 0, 0}
	l.bidirectional = true
	l.cost_multiplier = 1.0
	l.tag = 0
	l.arc_height = 1.2
}

type_cleanup_NavLink :: proc(l: ^NavLink) {
	engine.comp_zero(l)
}

// Returns the world-space `(start, end)` positions of `l`.
nav_link_world_endpoints :: proc(l: ^NavLink) -> (start, end: [3]f32) {
	if l == nil do return {}, {}
	tw := engine.transform_world(engine.Transform_Handle(l.owner))
	rot := engine.quat_to_matrix3(tw.rotation)
	start = tw.position + rot * (l.start_offset * tw.scale)
	end = tw.position + rot * (l.end_offset * tw.scale)
	return start, end
}

// Converts a world-space point into `l`'s local offset space (for Scene handles).
nav_link_world_to_local :: proc(l: ^NavLink, world_pt: [3]f32) -> [3]f32 {
	if l == nil do return world_pt
	tw := engine.transform_world(engine.Transform_Handle(l.owner))
	inv_rot := linalg.quaternion_inverse(engine.quat_to_native(tw.rotation))
	local := linalg.quaternion128_mul_vector3(inv_rot, world_pt - tw.position)
	sx := tw.scale.x if abs(tw.scale.x) > 1e-5 else f32(1)
	sy := tw.scale.y if abs(tw.scale.y) > 1e-5 else f32(1)
	sz := tw.scale.z if abs(tw.scale.z) > 1e-5 else f32(1)
	return {local.x / sx, local.y / sy, local.z / sz}
}

// Collects all enabled `NavLink` components in `world` whose endpoints snap to
// walkable cells on `g`, and appends them to `g.off_mesh_links`.
grid_apply_nav_links :: proc(g: ^Grid_Graph, world: ^engine.World) {
	if g == nil || world == nil || len(g.cells) == 0 do return
	clear(&g.off_mesh_links)
	pool := pool_get_NavLink(world)
	if pool == nil || pool.count == 0 do return

	filter := path_filter_default()
	it := engine.pool_iterator(pool)
	for l, _ in engine.pool_next(&it) {
		if !l.enabled do continue
		if !engine.transform_active_in_hierarchy(engine.Transform_Handle(l.owner)) do continue
		s_world, e_world := nav_link_world_endpoints(l)
		sx, sy, sok := grid_nearest_walkable(g, s_world, filter, 2)
		ex, ey, eok := grid_nearest_walkable(g, e_world, filter, 2)
		if !sok || !eok do continue
		from_idx := i32(sy * g.width + sx)
		to_idx := i32(ey * g.width + ex)
		if from_idx == to_idx do continue

		grid_add_off_mesh_link(g, Grid_Off_Mesh_Link{
			from_idx        = from_idx,
			to_idx          = to_idx,
			start_pos       = grid_cell_center(g, sx, sy),
			end_pos         = grid_cell_center(g, ex, ey),
			cost_multiplier = max(l.cost_multiplier, f32(0.01)),
			tag             = l.tag & 31,
			kind            = l.kind,
			arc_height      = max(l.arc_height, f32(0)),
			bidirectional   = l.bidirectional,
		})
	}
}
