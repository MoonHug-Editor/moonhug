package navigation

// `NavSurface`: defines a navigation volume and bakes a `Grid_Graph` (and later
// a tiled 3D Recast NavMesh) from scene geometry collected via `@(nav_geometry_collector)`.

import "core:encoding/uuid"
import "core:math/linalg"
import "core:time"
import "moonhug:libs/log"
import engine "moonhug:packages/engine"
import rc "moonhug:packages/navigation/recast"

@(typ_guid={guid = "6a4d82f1-9e3c-4b75-8120-5f7c3d9a2e42"})
NavGraph_Grid :: struct {
	plane:        Nav_Plane `decor:tooltip(desc="XZ_3D for 3D ground levels; XY_2D for 2D top-down/side levels.")`,
	layout:       Grid_Layout `decor:tooltip(desc="Square (8-neighbor) or Hex (6-neighbor pointy-top) grid layout.")`,
	cell_size:    f32 `decor:min(0.1) decor:tooltip(desc="Width of each grid cell in world units.")`,
	show_blocked: bool `decor:tooltip(desc="Also draw blocked (non-walkable) grid cells in red.")`,
}

type_reset_NavGraph_Grid :: proc(g: ^NavGraph_Grid) {
	g.plane = .XZ_3D
	g.layout = .Square
	g.cell_size = 1.0
	g.show_blocked = true
}

@(typ_guid={guid = "6a4d82f1-9e3c-4b75-8120-5f7c3d9a2e43"})
NavGraph_Recast :: struct {
	voxel_size:          f32 `decor:min(0.05) decor:tooltip(desc="XZ voxel resolution for Recast NavMesh baking (smaller = finer detail, slower bake).")`,
	voxel_height:        f32 `decor:min(0.05) decor:tooltip(desc="Y voxel height resolution for Recast NavMesh baking.")`,
	tile_size:           i32 `decor:min(0) decor:tooltip(desc="Voxels per Recast tile along X and Z (0 = single tile).")`,
	cut_update_interval: f32 `decor:tooltip(desc="Seconds between dynamic NavObstacle polygon cut flushes (0 = every frame, -1 = manual via nav_surface_force_update).")`,
}

type_reset_NavGraph_Recast :: proc(r: ^NavGraph_Recast) {
	r.voxel_size = 0.2
	r.voxel_height = 0.1
	r.tile_size = 48
	r.cut_update_interval = 0.05
}

@(typ_guid={guid = "6a4d82f1-9e3c-4b75-8120-5f7c3d9a2e44"})
NavGraph_Point :: struct {
	max_distance: f32 `decor:min(0) decor:tooltip(desc="Maximum distance to auto-connect two PointGraph nodes (0 = connect all within line-of-sight).")`,
	check_los:    bool `decor:tooltip(desc="Raycast against scene geometry between PointGraph nodes so edges do not pass through walls.")`,
}

type_reset_NavGraph_Point :: proc(p: ^NavGraph_Point) {
	p.max_distance = 6.0
	p.check_los = true
}

NavGraph :: union #no_nil {
	NavGraph_Grid,
	NavGraph_Recast,
	NavGraph_Point,
}

@(component={max=16, menu="Navigation/NavSurface", icon="MAP"})
@(typ_guid={guid = "6a4d82f1-9e3c-4b75-8120-5f7c3d9a2e41"})
NavSurface :: struct {
	using base:        engine.CompData `inspect:"-"`,
	graph:             NavGraph `decor:header(text="Graph") decor:tooltip(desc="Graph type built for this surface:\nGrid: 2D/3D square or hex cells.\nRecast: 3D tiled NavMesh polygons.\nPoint: sparse waypoint graph from NavPoint components (or child Transforms).")`,
	graph_asset:       engine.Asset_GUID `ref:"Nav_Graph_Asset" decor:tooltip(desc="Optional .navgraph asset. Loaded automatically on awake; clicking Bake writes the baked graph to this asset.")`,
	render_layer_mask: u32 `decor:header(text="Volume & Baking") decor:layers(domain="render") decor:tooltip(desc="Which object render layers contribute geometry to this bake.")`,
	size:              [3]f32 `decor:tooltip(desc="World-space baking volume size centered on this object's Transform.")`,
	agent_radius:      f32 `decor:min(0) decor:tooltip(desc="Clearance radius around obstacles for agents.")`,
	agent_height:      f32 `decor:min(0.1) decor:tooltip(desc="Minimum vertical headroom required above walkable floors.")`,
	max_slope_deg:     f32 `decor:range(0, 89) decor:tooltip(desc="Maximum walkable floor slope angle in degrees.")`,
	step_height:       f32 `decor:min(0) decor:tooltip(desc="Maximum vertical step an agent can climb over without being blocked.")`,
	show_overlay:      Nav_Gizmo_Mode `decor:header(text="Overlay") decor:tooltip(desc="When to draw the baked navigation overlay in the Scene window (Always, Selected, or None).")`,

	// Edit-mode Path Test tool (drag Start/End handles in Scene window with the Handles tool).
	test_path:         bool `decor:header(text="Path Test") decor:tooltip(desc="Show draggable Start/End handles in the Scene window (use the Handles tool) to test live A* pathfinding and modifiers.")`,
	test_start:        [3]f32 `show_if:"test_path=true" decor:tooltip(desc="Start position for the edit-mode Path Test.")`,
	test_end:          [3]f32 `show_if:"test_path=true" decor:tooltip(desc="End position for the edit-mode Path Test.")`,
	test_simplify:     bool `show_if:"test_path=true" decor:tooltip(desc="Run Raycast Simplify modifier on the test path.")`,
	test_smooth:       bool `show_if:"test_path=true" decor:tooltip(desc="Run Smooth modifier on the test path.")`,
	test_penalty_tag:  u8 `show_if:"test_path=true" decor:range(0, 31) decor:tooltip(desc="Tag index (0..31) to apply test_penalty_cost to (e.g. tag 2 for Mud).")`,
	test_penalty_cost: f32 `show_if:"test_path=true" decor:min(0) decor:tooltip(desc="Extra cost multiplier on test_penalty_tag cells (0 = no penalty, 5 = strong detour).")`,

	grid:               Grid_Graph `json:"-" inspect:"-"`,
	navmesh:            rc.Nav_Mesh `json:"-" inspect:"-"`,
	point:              Point_Graph `json:"-" inspect:"-"`,
	baked:              bool `json:"-" inspect:"-"`,
	dirty_bounds_valid:  bool `json:"-" inspect:"-"`,
	dirty_bmin:          [3]f32 `json:"-" inspect:"-"`,
	dirty_bmax:          [3]f32 `json:"-" inspect:"-"`,
	cut_timer:           f32 `json:"-" inspect:"-"`,
}

nav_surface_graph_kind :: proc(s: ^NavSurface) -> Nav_Graph_Kind {
	if s == nil do return .Grid
	switch _ in s.graph {
	case NavGraph_Grid:   return .Grid
	case NavGraph_Recast: return .Recast
	case NavGraph_Point:  return .Point
	}
	return .Grid
}

type_reset_NavSurface :: proc(s: ^NavSurface) {
	grid_cfg: NavGraph_Grid
	type_reset_NavGraph_Grid(&grid_cfg)
	s.graph = grid_cfg
	s.graph_asset = {}
	s.render_layer_mask = ~u32(0)
	s.size = {20, 10, 20}
	s.agent_radius = 0.4
	s.agent_height = 1.8
	s.max_slope_deg = 45.0
	s.step_height = 0.4
	s.show_overlay = .Always
	s.test_path = false
	s.test_start = {-4, 0, -4}
	s.test_end = {4, 0, 4}
	s.test_simplify = true
	s.test_smooth = false
	s.test_penalty_tag = 2
	s.test_penalty_cost = 4.0
	s.baked = false
	s.dirty_bounds_valid = false
	s.dirty_bmin = {}
	s.dirty_bmax = {}
	s.cut_timer = 0
}

type_cleanup_NavSurface :: proc(s: ^NavSurface) {
	grid_graph_destroy(&s.grid)
	rc.nav_mesh_destroy(&s.navmesh)
	point_graph_destroy(&s.point)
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
		if _, ok_r := s.graph.(NavGraph_Recast); !ok_r {
			rc_cfg: NavGraph_Recast
			type_reset_NavGraph_Recast(&rc_cfg)
			s.graph = rc_cfg
		}
		s.baked = true
		return true
	}
	if a.kind == .Point {
		if !nav_graph_asset_to_point(&a, &s.point) do return false
		if _, ok_p := s.graph.(NavGraph_Point); !ok_p {
			pt_cfg: NavGraph_Point
			type_reset_NavGraph_Point(&pt_cfg)
			s.graph = pt_cfg
		}
		s.baked = true
		return true
	}
	if !nav_graph_asset_to_grid(&a, &s.grid) do return false
	if _, ok_g := s.graph.(NavGraph_Grid); !ok_g {
		g_cfg: NavGraph_Grid
		type_reset_NavGraph_Grid(&g_cfg)
		s.graph = g_cfg
	}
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
	t0 := time.tick_now()

	center := engine.transform_world(engine.Transform_Handle(s.owner)).position
	half := s.size * 0.5
	bmin := center - half
	bmax := center + half
	// In 3D XZ mode, keep triangles above `bmax.y` so tall pillars/obstacles
	// retain their top caps for solid-interior parity checks.
	collect_max := bmax
	is_2d_grid := false
	if gcfg, ok_g := s.graph.(NavGraph_Grid); ok_g && gcfg.plane == .XY_2D {
		is_2d_grid = true
	}
	if !is_2d_grid {
		collect_max.y = 1e9
	}

	tris := make([dynamic]Nav_Triangle, 0, 256, context.temp_allocator)
	nav_collect_geometry(w, bmin, collect_max, s.render_layer_mask, &tris)

	if pcfg, is_point := s.graph.(NavGraph_Point); is_point {
		grid_graph_destroy(&s.grid)
		rc.nav_mesh_destroy(&s.navmesh)

		inputs := make([dynamic]Point_Input, 0, 64, context.temp_allocator)
		if ppool := pool_get_NavPoint(w); ppool != nil && ppool.count > 0 {
			pit := engine.pool_iterator(ppool)
			for pt, _ in engine.pool_next(&pit) {
				if !pt.enabled do continue
				ptH := engine.Transform_Handle(pt.owner)
				if !engine.transform_active_in_hierarchy(ptH) do continue
				p := engine.transform_world(ptH).position
				if p.x < bmin.x || p.x > bmax.x || p.y < bmin.y || p.y > bmax.y || p.z < bmin.z || p.z > bmax.z {
					continue
				}
				append(&inputs, Point_Input{position = p, walkable = pt.walkable, tag = pt.tag})
			}
		}
		// Fallback: if no NavPoint components exist in the volume, use direct children of this NavSurface.
		if len(inputs) == 0 {
			surf_tH := engine.Transform_Handle(s.owner)
			if tr := engine.pool_get(&w.transforms, engine.Handle(surf_tH)); tr != nil {
				for child_ref in tr.children {
					ch := engine.Transform_Handle(child_ref.handle)
					if !engine.transform_active_in_hierarchy(ch) do continue
					p := engine.transform_world(ch).position
					append(&inputs, Point_Input{position = p, walkable = true, tag = 0})
				}
			}
		}

		los_h := max(s.agent_height * 0.4, f32(0.4))
		point_graph_bake(&s.point, inputs[:], tris[:], pcfg.max_distance, pcfg.check_los, los_h)
		point_graph_apply_modifiers(&s.point, w)
		point_graph_apply_nav_links(&s.point, w)

		if opool := pool_get_NavObstacle(w); opool != nil && opool.count > 0 {
			pad := [3]f32{s.agent_radius, 0.5, s.agent_radius}
			oit := engine.pool_iterator(opool)
			for ob, _ in engine.pool_next(&oit) {
				if !ob.enabled || !nav_obstacle_can_carve(ob) do continue
				otH := engine.Transform_Handle(ob.owner)
				if !engine.transform_active_in_hierarchy(otH) do continue
				obmin, obmax := nav_obstacle_world_bounds(ob)
				point_graph_apply_box_blocker(&s.point, obmin - pad, obmax + pad, 1)
				ob.applied = true
				ob.applied_bmin = obmin
				ob.applied_bmax = obmax
				tw := engine.transform_world(otH)
				ob.applied_pos = tw.position
				ob.applied_scale = tw.scale
			}
		}

		s.baked = true
		s.dirty_bounds_valid = false
		if !engine.asset_guid_is_empty(s.graph_asset) {
			if path, has_path := engine.asset_db_get_path(uuid.Identifier(s.graph_asset)); has_path {
				nav_graph_asset_save_point_file(path, &s.point)
			}
		}
		edge_count := 0
		for &n in s.point.nodes do edge_count += len(n.edges)
		elapsed_ms := time.duration_milliseconds(time.tick_since(t0))
		log.infof("[Navigation] Baked PointGraph (%d nodes, %d edges, LOS=%v) in %.2f ms",
			len(s.point.nodes), edge_count / 2, pcfg.check_los, elapsed_ms)
		return true
	}

	if rcfg, is_recast := s.graph.(NavGraph_Recast); is_recast {
		grid_graph_destroy(&s.grid)
		point_graph_destroy(&s.point)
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

		// Bake the clean static Recast base mesh (NavModifierVolumes only — NavObstacles
		// are applied immediately afterward as fast 2D polygon cuts so base snapshots stay uncut).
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
					radius          = max(s.agent_radius * 2.5, rcfg.voxel_size * 4.0),
					cost_multiplier = max(lk.cost_multiplier, f32(0.01)),
					area            = lk.tag & 31,
					kind            = u8(lk.kind),
					arc_height      = max(lk.arc_height, f32(0)),
					bidirectional   = lk.bidirectional,
				})
			}
		}

		rc_cfg := rc.config_default(bmin, bmax)
		rc_cfg.cell_size = max(rcfg.voxel_size, f32(0.05))
		rc_cfg.cell_height = max(rcfg.voxel_height, f32(0.05))
		rc_cfg.agent_radius = max(s.agent_radius, f32(0))
		rc_cfg.agent_height = max(s.agent_height, f32(0.1))
		rc_cfg.max_slope_deg = clamp(s.max_slope_deg, 0, 89)
		rc_cfg.max_climb = max(s.step_height, f32(0))
		rc_cfg.tile_size = max(rcfg.tile_size, i32(0))

		rc.nav_mesh_build(&s.navmesh, rc_cfg, rc_tris[:], area_boxes[:], rc_links[:])
		s.baked = true
		s.dirty_bounds_valid = false
		// Apply any currently active NavObstacles as 2D polygon cuts onto the base mesh.
		if opool := pool_get_NavObstacle(w); opool != nil && opool.count > 0 {
			cuts := make([dynamic]rc.Nav_Cut, 0, 16, context.temp_allocator)
			oit := engine.pool_iterator(opool)
			for ob, _ in engine.pool_next(&oit) {
				if !ob.enabled || !nav_obstacle_can_carve(ob) do continue
				otH := engine.Transform_Handle(ob.owner)
				if !engine.transform_active_in_hierarchy(otH) do continue
				obmin, obmax := nav_obstacle_world_bounds(ob)
				ob.applied = true
				ob.applied_bmin = obmin
				ob.applied_bmax = obmax
				tw := engine.transform_world(otH)
				ob.applied_pos = tw.position
				ob.applied_rot = tw.rotation
				ob.applied_scale = tw.scale
				append(&cuts, nav_obstacle_to_recast_cut(ob, s.agent_radius))
			}
			if len(cuts) > 0 {
				rc.nav_mesh_apply_cuts_in_bounds(&s.navmesh, bmin, bmax, cuts[:])
			}
		}
		if !engine.asset_guid_is_empty(s.graph_asset) {
			if path, has_path := engine.asset_db_get_path(uuid.Identifier(s.graph_asset)); has_path {
				nav_graph_asset_save_recast_file(path, &s.navmesh)
			}
		}
		elapsed_ms := time.duration_milliseconds(time.tick_since(t0))
		log.infof("[Navigation] Baked Recast NavMesh (%dx%d tiles, %d polys from %d tris) in %.2f ms",
			s.navmesh.tiles_x, s.navmesh.tiles_z, rc.nav_mesh_poly_count(&s.navmesh), len(tris), elapsed_ms)
		return true
	}

	rc.nav_mesh_destroy(&s.navmesh)
	point_graph_destroy(&s.point)
	gcfg, _ := s.graph.(NavGraph_Grid)
	cfg := Grid_Build_Config{
		plane         = gcfg.plane,
		layout        = gcfg.layout,
		center        = center,
		size          = s.size,
		cell_size     = gcfg.cell_size,
		agent_radius  = s.agent_radius,
		agent_height  = s.agent_height,
		max_slope_deg = s.max_slope_deg,
		step_height   = s.step_height,
	}
	grid_graph_build_from_triangles(&s.grid, cfg, tris[:])
	grid_apply_modifier_volumes(&s.grid, w)
	grid_apply_nav_links(&s.grid, w)
	// Apply active NavObstacle dynamic blockers onto the freshly baked grid.
	if opool := pool_get_NavObstacle(w); opool != nil && opool.count > 0 {
		pad := [3]f32{s.agent_radius, 0, s.agent_radius} if s.grid.plane == .XZ_3D else [3]f32{s.agent_radius, s.agent_radius, 0}
		oit := engine.pool_iterator(opool)
		for ob, _ in engine.pool_next(&oit) {
			if !ob.enabled || !nav_obstacle_can_carve(ob) do continue
			otH := engine.Transform_Handle(ob.owner)
			if !engine.transform_active_in_hierarchy(otH) do continue
			obmin, obmax := nav_obstacle_world_bounds(ob)
			grid_blocker_box_add(&s.grid, obmin - pad, obmax + pad)
			ob.applied = true
			ob.applied_bmin = obmin
			ob.applied_bmax = obmax
			tw := engine.transform_world(otH)
			ob.applied_pos = tw.position
			ob.applied_scale = tw.scale
		}
	}
	s.baked = true
	s.dirty_bounds_valid = false
	if !engine.asset_guid_is_empty(s.graph_asset) {
		if path, has_path := engine.asset_db_get_path(uuid.Identifier(s.graph_asset)); has_path {
			nav_graph_asset_save_file(path, &s.grid)
		}
	}
	walkable, blocked := grid_walkable_count(&s.grid)
	elapsed_ms := time.duration_milliseconds(time.tick_since(t0))
	log.infof("[Navigation] Baked %dx%d %v grid (%d tris): %d walkable, %d blocked in %.2f ms",
		s.grid.width, s.grid.height, gcfg.layout, len(tris), walkable, blocked, elapsed_ms)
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

	if _, is_point := s.graph.(NavGraph_Point); is_point {
		return point_graph_find_path(&s.point, req, out, do_smooth)
	}

	if _, is_recast := s.graph.(NavGraph_Recast); is_recast {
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
	point_graph_destroy(&s.point)
	s.baked = false
	s.dirty_bounds_valid = false
}

// Marks a world-space region on `s` dirty so overlapping Recast tiles are rebuilt on the next flush.
nav_surface_mark_dirty_bounds :: proc(s: ^NavSurface, bmin, bmax: [3]f32) {
	if s == nil || !s.baked do return
	if !s.dirty_bounds_valid {
		s.dirty_bounds_valid = true
		s.dirty_bmin = bmin
		s.dirty_bmax = bmax
	} else {
		s.dirty_bmin = linalg.min(s.dirty_bmin, bmin)
		s.dirty_bmax = linalg.max(s.dirty_bmax, bmax)
	}
}

// Triggers an immediate repath on moving agents on `s` whose current path may be affected by `[bmin, bmax]`.
nav_surface_notify_agents_in_bounds :: proc(s: ^NavSurface, bmin, bmax: [3]f32) {
	if s == nil do return
	w := engine.ctx_world()
	if w == nil do return
	pool := pool_get_NavAgent(w)
	if pool == nil || pool.count == 0 do return
	_ = bmin
	_ = bmax
	it := engine.pool_iterator(pool)
	for a, _ in engine.pool_next(&it) {
		if !a.enabled || !a.has_destination || a.on_link do continue
		if nav_agent_resolve_surface(a) == s {
			a.repath_timer = 0
		}
	}
}

@(private = "file")
_collect_recast_cuts :: proc(s: ^NavSurface, w: ^engine.World, out: ^[dynamic]rc.Nav_Cut) {
	if opool := pool_get_NavObstacle(w); opool != nil && opool.count > 0 {
		oit := engine.pool_iterator(opool)
		for ob, _ in engine.pool_next(&oit) {
			if !ob.enabled || !nav_obstacle_can_carve(ob) do continue
			if !engine.transform_active_in_hierarchy(engine.Transform_Handle(ob.owner)) do continue
			append(out, nav_obstacle_to_recast_cut(ob, s.agent_radius))
		}
	}
}

// Applies fast 2D polygon Navmesh Cutting (no tile re-voxelization) to ONLY the Recast
// tiles overlapping `s.dirty_bmin..s.dirty_bmax` and notifies affected agents.
nav_surface_flush_dirty_tiles :: proc(s: ^NavSurface) -> int {
	if s == nil || !s.baked || !s.dirty_bounds_valid do return 0
	s.dirty_bounds_valid = false
	if _, is_recast := s.graph.(NavGraph_Recast); !is_recast do return 0
	w := engine.ctx_world()
	if w == nil do return 0

	dmin := s.dirty_bmin
	dmax := s.dirty_bmax
	cuts := make([dynamic]rc.Nav_Cut, 0, 16, context.temp_allocator)
	_collect_recast_cuts(s, w, &cuts)

	updated := rc.nav_mesh_apply_cuts_in_bounds(&s.navmesh, dmin, dmax, cuts[:])
	if updated > 0 {
		nav_surface_notify_agents_in_bounds(s, dmin, dmax)
	}
	return updated
}

// Forces an immediate dynamic cut flush on `s` (useful when `cut_update_interval < 0`
// or when gameplay code needs the updated graph on the current frame).
nav_surface_force_update :: proc(s: ^NavSurface) -> int {
	if s == nil || !s.baked do return 0
	s.cut_timer = 0
	return nav_surface_flush_dirty_tiles(s)
}

@(comp_update={component=NavSurface})
comp_update_NavSurface :: proc(dt: f32, s: ^NavSurface) {
	if s == nil || !s.baked do return
	// Reconcile any NavObstacle whose transform was deactivated/reactivated (since
	// inactive transforms do not receive comp_update).
	if w := engine.ctx_world(); w != nil {
		if opool := pool_get_NavObstacle(w); opool != nil && opool.count > 0 {
			oit := engine.pool_iterator(opool)
			for ob, _ in engine.pool_next(&oit) {
				tH := engine.Transform_Handle(ob.owner)
				active := ob.enabled && nav_obstacle_can_carve(ob) && engine.transform_active_in_hierarchy(tH)
				if ob.mode == .Carve_When_Stationary && ob.stationary_timer < max(ob.stationary_time, f32(0.05)) {
					active = false
				}
				if ob.applied != active {
					nav_obstacle_sync(ob)
				}
			}
		}
	}
	if rcfg, is_recast := s.graph.(NavGraph_Recast); is_recast && s.dirty_bounds_valid && rcfg.cut_update_interval >= 0 {
		s.cut_timer -= dt
		if s.cut_timer <= 0 {
			s.cut_timer = rcfg.cut_update_interval
			nav_surface_flush_dirty_tiles(s)
		}
	}
}

// Start/end pair used by `nav_surface_would_block_path`.
Nav_Path_Pair :: struct {
	start: [3]f32,
	end:   [3]f32,
}

// Non-destructively tests whether placing a blocking obstacle in `[box_bmin, box_bmax]`
// would disconnect ANY `(start, end)` pair on `s` (e.g., tower-defense placement check).
// Works on both `Grid` and `Recast` surfaces without mutating the live graph.
nav_surface_would_block_path :: proc(
	s: ^NavSurface,
	box_bmin, box_bmax: [3]f32,
	pairs: []Nav_Path_Pair,
	filter := Path_Filter{},
) -> bool {
	if s == nil || !s.baked || len(pairs) == 0 do return false
	eff_filter := filter
	if eff_filter.tag_mask == 0 do eff_filter.tag_mask = ~u32(0)

	if _, is_point := s.graph.(NavGraph_Point); is_point {
		pad := [3]f32{s.agent_radius, 0.5, s.agent_radius}
		point_graph_apply_box_blocker(&s.point, box_bmin - pad, box_bmax + pad, 1)
		defer point_graph_apply_box_blocker(&s.point, box_bmin - pad, box_bmax + pad, -1)

		res: Path_Result
		defer path_result_destroy(&res)
		for pair in pairs {
			req := Path_Request{kind = .AB, start = pair.start, end = pair.end, filter = eff_filter}
			if point_graph_find_path(&s.point, req, &res, false) != .Complete {
				return true
			}
		}
		return false
	}

	if _, is_grid := s.graph.(NavGraph_Grid); is_grid {
		pad := [3]f32{s.agent_radius, 0, s.agent_radius} if s.grid.plane == .XZ_3D else [3]f32{s.agent_radius, s.agent_radius, 0}
		grid_blocker_box_add(&s.grid, box_bmin - pad, box_bmax + pad)
		defer grid_blocker_box_remove(&s.grid, box_bmin - pad, box_bmax + pad)

		res: Path_Result
		defer path_result_destroy(&res)
		for pair in pairs {
			req := Path_Request{kind = .AB, start = pair.start, end = pair.end, filter = eff_filter}
			if grid_find_path(&s.grid, req, &res, s.step_height, false, false, false) != .Complete {
				return true
			}
		}
		return false
	}

	// Recast: clone into a scratch Nav_Mesh, apply the hypothetical 2D polygon cut on
	// affected tiles only (no re-voxelization!), test all pairs, and destroy the scratch copy.
	w := engine.ctx_world()
	if w == nil do return false

	scratch: rc.Nav_Mesh
	defer rc.nav_mesh_destroy(&scratch)
	tmp_asset := nav_graph_asset_from_recast(&s.navmesh)
	defer type_cleanup_Nav_Graph_Asset(&tmp_asset)
	if !nav_graph_asset_to_recast(&tmp_asset, &scratch) do return false

	cuts := make([dynamic]rc.Nav_Cut, 0, 16, context.temp_allocator)
	_collect_recast_cuts(s, w, &cuts)
	center_box := (box_bmin + box_bmax) * 0.5
	half_box := (box_bmax - box_bmin) * 0.5
	id_rot := matrix[3, 3]f32{1, 0, 0, 0, 1, 0, 0, 0, 1}
	hypo_cut := rc.nav_cut_from_box(center_box, half_box, id_rot, s.agent_radius, false)
	append(&cuts, hypo_cut)
	rc.nav_mesh_apply_cuts_in_bounds(&scratch, hypo_cut.bmin, hypo_cut.bmax, cuts[:])

	qf := rc.Query_Filter{tag_mask = eff_filter.tag_mask, tag_penalties = eff_filter.tag_penalties}
	ext := [3]f32{max(s.agent_radius * 6.0, f32(2.5)), max(s.agent_height * 2.0, f32(3.0)), max(s.agent_radius * 6.0, f32(2.5))}
	corridor := make([dynamic]rc.Corridor_Step, 0, 64, context.temp_allocator)
	for pair in pairs {
		sref, spt, sok := rc.nav_mesh_find_nearest_poly(&scratch, pair.start, ext, qf)
		eref, ept, eok := rc.nav_mesh_find_nearest_poly(&scratch, pair.end, ext, qf)
		if !sok || !eok do return true
		qstatus, _ := rc.nav_mesh_find_corridor(&scratch, sref, eref, spt, ept, qf, &corridor)
		if qstatus != .Complete do return true
	}
	return false
}

@(inspector_button={label="Bake", row=-1, tooltip="Bake the navigation graph from scene geometry inside this volume."})
nav_surface_bake_button :: proc(s: ^NavSurface) {
	nav_surface_bake(s)
}

@(inspector_button={label="Clear", row=-1, tooltip="Clear the baked navigation graph."})
nav_surface_clear_button :: proc(s: ^NavSurface) {
	nav_surface_clear(s)
}
