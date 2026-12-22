package navigation_tests

import "core:testing"
import engine "moonhug:packages/engine"
import nav "moonhug:packages/navigation"
import rc "moonhug:packages/navigation/recast"
import "moonhug:tests/common"

@(private = "file")
_obs_open_grid :: proc(w, h: i32) -> (g: nav.Grid_Graph) {
	g.plane = .XZ_3D
	g.layout = .Square
	g.origin = {-f32(w) * 0.5, 0, -f32(h) * 0.5}
	g.cell_size = 1.0
	g.width = w
	g.height = h
	g.cells = make([dynamic]nav.Grid_Cell, int(w * h))
	for &c in g.cells {
		c.walkable = true
	}
	return g
}

@(private = "file")
_obs_quad_xz :: proc(out: ^[dynamic]rc.Triangle, min_x, max_x, min_z, max_z, y: f32) {
	a := [3]f32{min_x, y, min_z}
	b := [3]f32{max_x, y, min_z}
	c := [3]f32{max_x, y, max_z}
	d := [3]f32{min_x, y, max_z}
	append(out, rc.Triangle{a = a, b = c, c = b})
	append(out, rc.Triangle{a = a, b = d, c = c})
}

@(test)
test_nav_obstacle_grid_move_and_restore :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc, "")
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	surf_tH := engine.transform_new("GridSurface")
	_, surf_raw := engine.transform_add_comp(surf_tH, .NavSurface)
	surf := cast(^nav.NavSurface)surf_raw
	nav.type_reset_NavSurface(surf)
	surf.enabled = true
	surf.graph_kind = .Grid
	surf.size = {14, 4, 14}
	surf.agent_radius = 0.0
	surf.grid = _obs_open_grid(12, 12)
	surf.baked = true

	// Spawn a NavObstacle blocking cell (5, 5) area.
	obs_tH := engine.transform_new("Gate")
	p_center := nav.grid_cell_center(&surf.grid, 5, 5)
	engine.transform_set_world_position(obs_tH, p_center)
	_, ob_raw := engine.transform_add_comp(obs_tH, .NavObstacle)
	ob := cast(^nav.NavObstacle)ob_raw
	nav.type_reset_NavObstacle(ob)
	ob.enabled = true
	ob.size = {2.0, 2.0, 2.0}
	ob.carving = true
	nav.nav_obstacle_sync(ob)

	c_mid, ok := nav.grid_cell_get(&surf.grid, 5, 5)
	testing.expect(t, ok && c_mid.blocked_count > 0, "obstacle should block cells under its footprint")

	// Move obstacle away to (10, 10) -> old cell (5, 5) must be restored, new cell (10, 10) blocked.
	p_far := nav.grid_cell_center(&surf.grid, 10, 10)
	engine.transform_set_world_position(obs_tH, p_far)
	nav.nav_obstacle_sync(ob)

	c_old, _ := nav.grid_cell_get(&surf.grid, 5, 5)
	c_new, _ := nav.grid_cell_get(&surf.grid, 10, 10)
	testing.expect_value(t, c_old.blocked_count, u16(0))
	testing.expect(t, c_new.blocked_count > 0, "moved obstacle should block new cells")

	// Disable carving -> new cell restored too.
	ob.carving = false
	nav.nav_obstacle_sync(ob)
	c_new_after, _ := nav.grid_cell_get(&surf.grid, 10, 10)
	testing.expect_value(t, c_new_after.blocked_count, u16(0))
}

@(test)
test_would_block_path_grid :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc, "")
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	surf_tH := engine.transform_new("GridSurface")
	_, surf_raw := engine.transform_add_comp(surf_tH, .NavSurface)
	surf := cast(^nav.NavSurface)surf_raw
	nav.type_reset_NavSurface(surf)
	surf.enabled = true
	surf.graph_kind = .Grid
	surf.size = {14, 4, 14}
	surf.agent_radius = 0.0
	surf.grid = _obs_open_grid(12, 12)
	// Full wall along x = 5 with a single 1-cell doorway at (5, 5).
	for z in i32(0) ..< 12 {
		if z == 5 do continue
		idx, _ := nav.grid_cell_index(&surf.grid, 5, z)
		surf.grid.cells[idx].walkable = false
	}
	surf.baked = true

	pairs := [?]nav.Nav_Path_Pair{{
		start = nav.grid_cell_center(&surf.grid, 2, 5),
		end   = nav.grid_cell_center(&surf.grid, 9, 5),
	}}

	// Blocking the doorway (5, 5) MUST report would_block = true.
	door := nav.grid_cell_center(&surf.grid, 5, 5)
	testing.expect(t, nav.nav_surface_would_block_path(surf, door - {0.4, 1, 0.4}, door + {0.4, 1, 0.4}, pairs[:]),
		"blocking sole doorway must report would_block = true")

	// Live grid must remain unmodified after the non-destructive test.
	c_door, _ := nav.grid_cell_get(&surf.grid, 5, 5)
	testing.expect_value(t, c_door.blocked_count, u16(0))

	// Blocking an off-path cell (2, 2) MUST report would_block = false.
	side := nav.grid_cell_center(&surf.grid, 2, 2)
	testing.expect(t, !nav.nav_surface_would_block_path(surf, side - {0.4, 1, 0.4}, side + {0.4, 1, 0.4}, pairs[:]),
		"blocking non-choke cell must report would_block = false")
}

@(test)
test_recast_dirty_tile_rebuild_and_cut :: proc(t: ^testing.T) {
	tris := make([dynamic]rc.Triangle, context.temp_allocator)
	_obs_quad_xz(&tris, -12, 12, -6, 6, 0.0)

	cfg := rc.config_default({-12, -1, -6}, {12, 4, 6})
	cfg.tile_size = 30 // 30 * 0.2 = 6.0m -> 4x2 = 8 tiles

	nm: rc.Nav_Mesh
	defer rc.nav_mesh_destroy(&nm)
	testing.expect(t, rc.nav_mesh_build(&nm, cfg, tris[:]))
	testing.expect(t, nm.tiles_x >= 4)

	// Record hash of an untouched far-east tile (tx = 3, tz = 0).
	far_tile_idx := 3
	orig_far_hash := nm.tiles[far_tile_idx].input_hash

	// Cut a dynamic obstacle in the west-center (x in [-4, -2], z in [-2, 2]).
	cut_boxes := [?]rc.Area_Box{{
		bmin = {-4.0, -0.5, -2.0},
		bmax = {-2.0, 2.5, 2.0},
		area = rc.NULL_AREA,
	}}
	rebuilt := rc.nav_mesh_rebuild_tiles_in_bounds(&nm, {-4.0, -0.5, -2.0}, {-2.0, 2.5, 2.0}, tris[:], cut_boxes[:])
	testing.expect(t, rebuilt > 0 && rebuilt < len(nm.tiles), "only overlapping tiles should be rebuilt")
	testing.expect_value(t, nm.tiles[far_tile_idx].input_hash, orig_far_hash)

	// Verify path from (-8, 0, 0) to (8, 0, 0) routes cleanly around the cut obstacle.
	filter := rc.query_filter_default()
	ext := [3]f32{2, 2, 2}
	sref, spt, sok := rc.nav_mesh_find_nearest_poly(&nm, {-8, 0, 0}, ext, filter)
	eref, ept, eok := rc.nav_mesh_find_nearest_poly(&nm, {8, 0, 0}, ext, filter)
	testing.expect(t, sok && eok)

	corridor := make([dynamic]rc.Corridor_Step, context.temp_allocator)
	status, _ := rc.nav_mesh_find_corridor(&nm, sref, eref, spt, ept, filter, &corridor)
	testing.expect_value(t, status, rc.Query_Status.Complete)

	wps := make([dynamic][3]f32, context.temp_allocator)
	spans := make([dynamic]rc.Straight_Link_Span, context.temp_allocator)
	rc.nav_mesh_find_straight_path(&nm, spt, ept, corridor[:], &wps, &spans)
	testing.expect(t, len(wps) >= 3, "path should bend around dynamically cut Recast obstacle")

	// Remove the cut box and rebuild dirty tiles -> straight 2-waypoint path restored!
	rebuilt2 := rc.nav_mesh_rebuild_tiles_in_bounds(&nm, {-4.0, -0.5, -2.0}, {-2.0, 2.5, 2.0}, tris[:], nil)
	testing.expect(t, rebuilt2 > 0)
	sref2, spt2, sok2 := rc.nav_mesh_find_nearest_poly(&nm, {-8, 0, 0}, ext, filter)
	eref2, ept2, eok2 := rc.nav_mesh_find_nearest_poly(&nm, {8, 0, 0}, ext, filter)
	testing.expect(t, sok2 && eok2)
	status2, _ := rc.nav_mesh_find_corridor(&nm, sref2, eref2, spt2, ept2, filter, &corridor)
	testing.expect_value(t, status2, rc.Query_Status.Complete)
	rc.nav_mesh_find_straight_path(&nm, spt2, ept2, corridor[:], &wps, &spans)
	testing.expect_value(t, len(wps), 2)
}
