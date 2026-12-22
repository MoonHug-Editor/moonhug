package navigation

// `NavSurface`: defines a navigation volume and bakes a `Grid_Graph` (and later
// a tiled 3D Recast NavMesh) from scene geometry collected via `@(nav_geometry_collector)`.

import "core:encoding/uuid"
import "core:math/linalg"
import "moonhug:libs/log"
import engine "moonhug:packages/engine"
import rc "moonhug:packages/navigation/recast"

@(component={max=16, menu="Navigation/NavSurface", icon="MAP"})
@(typ_guid={guid = "6a4d82f1-9e3c-4b75-8120-5f7c3d9a2e41"})
NavSurface :: struct {
	using base:        engine.CompData `inspect:"-"`,
	graph_kind:        Nav_Graph_Kind `decor:header(text="Graph") decor:tooltip(desc="Graph type built for this surface (Grid in M1; Recast and Point in later milestones).")`,
	plane:             Nav_Plane `show_if:"graph_kind=Grid" decor:tooltip(desc="XZ_3D for 3D ground levels; XY_2D for 2D top-down/side levels.")`,
	layout:            Grid_Layout `show_if:"graph_kind=Grid" decor:tooltip(desc="Square (8-neighbor) or Hex (6-neighbor pointy-top) grid layout.")`,
	graph_asset:       engine.Asset_GUID `ref:"Nav_Graph_Asset" decor:tooltip(desc="Optional .navgraph asset. Loaded automatically on awake; clicking Bake writes the baked graph to this asset.")`,
	render_layer_mask: u32 `decor:header(text="Volume & Baking") decor:layers(domain="render") decor:tooltip(desc="Which object render layers contribute geometry to this bake.")`,
	size:              [3]f32 `decor:tooltip(desc="World-space baking volume size centered on this object's Transform.")`,
	cell_size:         f32 `show_if:"graph_kind=Grid" decor:min(0.1) decor:tooltip(desc="Width of each grid cell in world units.")`,
	voxel_size:        f32 `show_if:"graph_kind=Recast" decor:min(0.05) decor:tooltip(desc="XZ voxel resolution for Recast NavMesh baking (smaller = finer detail, slower bake).")`,
	voxel_height:      f32 `show_if:"graph_kind=Recast" decor:min(0.05) decor:tooltip(desc="Y voxel height resolution for Recast NavMesh baking.")`,
	tile_size:         i32 `show_if:"graph_kind=Recast" decor:min(0) decor:tooltip(desc="Voxels per Recast tile along X and Z (0 = single tile).")`,
	agent_radius:      f32 `decor:min(0) decor:tooltip(desc="Clearance radius around obstacles for agents.")`,
	agent_height:      f32 `show_if:"plane=XZ_3D" decor:min(0.1) decor:tooltip(desc="Minimum vertical headroom required above walkable floors.")`,
	max_slope_deg:     f32 `show_if:"plane=XZ_3D" decor:range(0, 89) decor:tooltip(desc="Maximum walkable floor slope angle in degrees.")`,
	step_height:       f32 `show_if:"plane=XZ_3D" decor:min(0) decor:tooltip(desc="Maximum vertical step an agent can climb over without being blocked.")`,
	show_overlay:      Nav_Gizmo_Mode `decor:header(text="Overlay") decor:tooltip(desc="When to draw the baked navigation overlay in the Scene window (Always, Selected, or None).")`,
	show_blocked:      bool `show_if:"graph_kind=Grid" decor:tooltip(desc="Also draw blocked (non-walkable) grid cells in red.")`,

	// Edit-mode Path Test tool (drag Start/End handles in Scene window with the Handles tool).
	test_path:         bool `decor:header(text="Path Test") decor:tooltip(desc="Show draggable Start/End handles in the Scene window (use the Handles tool) to test live A* pathfinding and modifiers.")`,
	test_start:        [3]f32 `show_if:"test_path=true" decor:tooltip(desc="Start position for the edit-mode Path Test.")`,
	test_end:          [3]f32 `show_if:"test_path=true" decor:tooltip(desc="End position for the edit-mode Path Test.")`,
	test_simplify:     bool `show_if:"test_path=true" decor:tooltip(desc="Run Raycast Simplify modifier on the test path.")`,
	test_smooth:       bool `show_if:"test_path=true" decor:tooltip(desc="Run Smooth modifier on the test path.")`,
	test_penalty_tag:  u8 `show_if:"test_path=true" decor:range(0, 31) decor:tooltip(desc="Tag index (0..31) to apply test_penalty_cost to (e.g. tag 2 for Mud).")`,
	test_penalty_cost: f32 `show_if:"test_path=true" decor:min(0) decor:tooltip(desc="Extra cost multiplier on test_penalty_tag cells (0 = no penalty, 5 = strong detour).")`,

	grid:              Grid_Graph `json:"-" inspect:"-"`,
	navmesh:           rc.Nav_Mesh `json:"-" inspect:"-"`,
	baked:             bool `json:"-" inspect:"-"`,
}

type_reset_NavSurface :: proc(s: ^NavSurface) {
	s.graph_kind = .Grid
	s.plane = .XZ_3D
	s.layout = .Square
	s.graph_asset = {}
	s.render_layer_mask = ~u32(0)
	s.size = {20, 10, 20}
	s.cell_size = 1.0
	s.voxel_size = 0.2
	s.voxel_height = 0.1
	s.tile_size = 48
	s.agent_radius = 0.4
	s.agent_height = 1.8
	s.max_slope_deg = 45.0
	s.step_height = 0.4
	s.show_overlay = .Always
	s.show_blocked = true
	s.test_path = false
	s.test_start = {-4, 0, -4}
	s.test_end = {4, 0, 4}
	s.test_simplify = true
	s.test_smooth = false
	s.test_penalty_tag = 2
	s.test_penalty_cost = 4.0
	s.baked = false
}

type_cleanup_NavSurface :: proc(s: ^NavSurface) {
	grid_graph_destroy(&s.grid)
	rc.nav_mesh_destroy(&s.navmesh)
	engine.comp_zero(s)
}

// Loads baked graph data from `s.graph_asset` if assigned.
nav_surface_load_asset :: proc(s: ^NavSurface) -> bool {
	if s == nil || engine.asset_guid_is_empty(s.graph_asset) do return false
	a, ok := engine.asset_load_as(s.graph_asset, Nav_Graph_Asset)
	if !ok do return false
	defer type_cleanup_Nav_Graph_Asset(&a)
	if a.kind == .Recast {
		if !nav_graph_asset_to_recast(&a, &s.navmesh) do return false
		s.graph_kind = .Recast
		s.baked = true
		return true
	}
	if !nav_graph_asset_to_grid(&a, &s.grid) do return false
	s.baked = true
	return true
}

@(comp_awake={component=NavSurface})
comp_awake_NavSurface :: proc(s: ^NavSurface) {
	if !s.baked && !engine.asset_guid_is_empty(s.graph_asset) {
		nav_surface_load_asset(s)
	}
}

// Collects scene geometry inside `s`'s bounding volume and bakes its graph.
nav_surface_bake :: proc(s: ^NavSurface) -> bool {
	if s == nil do return false
	w := engine.ctx_world()
	if w == nil do return false

	center := engine.transform_world(engine.Transform_Handle(s.owner)).position
	half := s.size * 0.5
	bmin := center - half
	bmax := center + half
	// In 3D XZ mode, keep triangles above `bmax.y` so tall pillars/obstacles
	// retain their top caps for solid-interior parity checks.
	collect_max := bmax
	if s.plane == .XZ_3D {
		collect_max.y = 1e9
	}

	tris := make([dynamic]Nav_Triangle, 0, 256, context.temp_allocator)
	nav_collect_geometry(w, bmin, collect_max, s.render_layer_mask, &tris)

	if s.graph_kind == .Recast {
		grid_graph_destroy(&s.grid)
		rc_tris := make([dynamic]rc.Triangle, len(tris), context.temp_allocator)
		for tri, i in tris {
			rc_tris[i] = rc.Triangle{a = tri.a, b = tri.b, c = tri.c}
		}

		// Collect NavModifierVolumes as Recast Area_Boxes.
		area_boxes := make([dynamic]rc.Area_Box, 0, 16, context.temp_allocator)
		if mv_pool := pool_get_NavModifierVolume(w); mv_pool != nil && mv_pool.count > 0 {
			it := engine.pool_iterator(mv_pool)
			for mv, _ in engine.pool_next(&it) {
				if !mv.enabled || !engine.transform_active_in_hierarchy(engine.Transform_Handle(mv.owner)) do continue
				tw := engine.transform_world(engine.Transform_Handle(mv.owner))
				half_mv := [3]f32{abs(mv.size.x * tw.scale.x), abs(mv.size.y * tw.scale.y), abs(mv.size.z * tw.scale.z)} * 0.5
				area := rc.NULL_AREA if mv.mode == .Not_Walkable else rc.tag_to_recast_area(mv.tag)
				append(&area_boxes, rc.Area_Box{
					bmin = tw.position - half_mv,
					bmax = tw.position + half_mv,
					area = area,
				})
			}
		}

		// Collect NavLinks as Recast Off_Mesh_Connections.
		rc_links := make([dynamic]rc.Off_Mesh_Connection, 0, 16, context.temp_allocator)
		if lk_pool := pool_get_NavLink(w); lk_pool != nil && lk_pool.count > 0 {
			it := engine.pool_iterator(lk_pool)
			for lk, _ in engine.pool_next(&it) {
				if !lk.enabled || !engine.transform_active_in_hierarchy(engine.Transform_Handle(lk.owner)) do continue
				sp, ep := nav_link_world_endpoints(lk)
				append(&rc_links, rc.Off_Mesh_Connection{
					start           = sp,
					end             = ep,
					radius          = max(s.agent_radius * 2.5, s.voxel_size * 4.0),
					cost_multiplier = max(lk.cost_multiplier, f32(0.01)),
					area            = lk.tag & 31,
					kind            = u8(lk.kind),
					arc_height      = max(lk.arc_height, f32(0)),
					bidirectional   = lk.bidirectional,
				})
			}
		}

		rc_cfg := rc.config_default(bmin, bmax)
		rc_cfg.cell_size = max(s.voxel_size, f32(0.05))
		rc_cfg.cell_height = max(s.voxel_height, f32(0.05))
		rc_cfg.agent_radius = max(s.agent_radius, f32(0))
		rc_cfg.agent_height = max(s.agent_height, f32(0.1))
		rc_cfg.max_slope_deg = clamp(s.max_slope_deg, 0, 89)
		rc_cfg.max_climb = max(s.step_height, f32(0))
		rc_cfg.tile_size = max(s.tile_size, i32(0))

		rc.nav_mesh_build(&s.navmesh, rc_cfg, rc_tris[:], area_boxes[:], rc_links[:])
		s.baked = true
		if !engine.asset_guid_is_empty(s.graph_asset) {
			if path, has_path := engine.asset_db_get_path(uuid.Identifier(s.graph_asset)); has_path {
				nav_graph_asset_save_recast_file(path, &s.navmesh)
			}
		}
		log.infof("[Navigation] Baked Recast NavMesh (%dx%d tiles, %d polys from %d tris)",
			s.navmesh.tiles_x, s.navmesh.tiles_z, rc.nav_mesh_poly_count(&s.navmesh), len(tris))
		return true
	}

	rc.nav_mesh_destroy(&s.navmesh)
	cfg := Grid_Build_Config{
		plane         = s.plane,
		layout        = s.layout,
		center        = center,
		size          = s.size,
		cell_size     = s.cell_size,
		agent_radius  = s.agent_radius,
		agent_height  = s.agent_height,
		max_slope_deg = s.max_slope_deg,
		step_height   = s.step_height,
	}
	grid_graph_build_from_triangles(&s.grid, cfg, tris[:])
	grid_apply_modifier_volumes(&s.grid, w)
	grid_apply_nav_links(&s.grid, w)
	s.baked = true
	if !engine.asset_guid_is_empty(s.graph_asset) {
		if path, has_path := engine.asset_db_get_path(uuid.Identifier(s.graph_asset)); has_path {
			nav_graph_asset_save_file(path, &s.grid)
		}
	}
	walkable, blocked := grid_walkable_count(&s.grid)
	log.infof("[Navigation] Baked %dx%d %v grid (%d tris): %d walkable, %d blocked",
		s.grid.width, s.grid.height, s.layout, len(tris), walkable, blocked)
	return true
}

// Unified pathfinding query over a `NavSurface` (dispatches to Grid or Recast).
nav_surface_find_path :: proc(
	s: ^NavSurface,
	req: Path_Request,
	out: ^Path_Result,
	do_simplify := true,
	do_smooth := false,
	run_modifiers := true,
) -> Path_Status {
	if s == nil || !s.baked || out == nil do return .Unreachable

	if s.graph_kind == .Recast {
		clear(&out.nodes)
		clear(&out.waypoints)
		clear(&out.link_spans)
		out.status = .Unreachable
		out.total_cost = 0
		out.grid = nil
		out.filter = req.filter
		out.step_height = s.step_height
		out.do_simplify = do_simplify
		out.do_smooth = do_smooth

		if rc.nav_mesh_poly_count(&s.navmesh) == 0 do return .Unreachable
		qf := rc.Query_Filter{
			tag_mask      = req.filter.tag_mask if req.filter.tag_mask != 0 else ~u32(0),
			tag_penalties = req.filter.tag_penalties,
		}
		ext := [3]f32{max(s.agent_radius * 6.0, f32(2.5)), max(s.agent_height * 2.0, f32(3.0)), max(s.agent_radius * 6.0, f32(2.5))}
		sref, spt, sok := rc.nav_mesh_find_nearest_poly(&s.navmesh, req.start, ext, qf)
		eref, ept, eok := rc.nav_mesh_find_nearest_poly(&s.navmesh, req.end, ext, qf)
		if !sok || !eok do return .Unreachable

		corridor := make([dynamic]rc.Corridor_Step, 0, 64, context.temp_allocator)
		qstatus, cost := rc.nav_mesh_find_corridor(&s.navmesh, sref, eref, spt, ept, qf, &corridor)
		if qstatus == .Unreachable || len(corridor) == 0 do return .Unreachable

		target_pt := ept
		if qstatus == .Partial {
			last_ref := corridor[len(corridor) - 1].ref
			target_pt = s.navmesh.tiles[last_ref.tile].polys[last_ref.poly].center
		}

		rc_spans := make([dynamic]rc.Straight_Link_Span, 0, 8, context.temp_allocator)
		rc.nav_mesh_find_straight_path(&s.navmesh, spt, target_pt, corridor[:], &out.waypoints, &rc_spans)
		for sp in rc_spans {
			append(&out.link_spans, Path_Link_Span{
				waypoint_index = sp.waypoint_index,
				kind           = Nav_Link_Kind(sp.kind),
				arc_height     = sp.arc_height,
			})
		}
		for step in corridor {
			append(&out.nodes, Node_Ref{graph_id = u32(step.ref.tile), node_index = u32(step.ref.poly)})
		}
		out.total_cost = cost
		out.status = .Complete if qstatus == .Complete else .Partial
		if len(out.waypoints) == 0 && linalg.length(target_pt - spt) >= 0 {
			append(&out.waypoints, spt)
		}
		return out.status
	}

	return grid_find_path(&s.grid, req, out, s.step_height, do_simplify, do_smooth, run_modifiers)
}

nav_surface_clear :: proc(s: ^NavSurface) {
	if s == nil do return
	grid_graph_destroy(&s.grid)
	rc.nav_mesh_destroy(&s.navmesh)
	s.baked = false
}

@(inspector_button={label="Bake", row=-1, tooltip="Bake the navigation graph from scene geometry inside this volume."})
nav_surface_bake_button :: proc(s: ^NavSurface) {
	nav_surface_bake(s)
}

@(inspector_button={label="Clear", row=-1, tooltip="Clear the baked navigation graph."})
nav_surface_clear_button :: proc(s: ^NavSurface) {
	nav_surface_clear(s)
}
