package navigation_tests

import "core:math/linalg"
import "core:testing"
import engine "moonhug:packages/engine"
import nav "moonhug:packages/navigation"
import rc "moonhug:packages/navigation/recast"
import "moonhug:tests/common"

@(private = "file")
_q_open_grid :: proc(w, h: i32) -> (g: nav.Grid_Graph) {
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
_q_quad_xz :: proc(out: ^[dynamic]rc.Triangle, min_x, max_x, min_z, max_z, y: f32) {
	a := [3]f32{min_x, y, min_z}
	b := [3]f32{max_x, y, min_z}
	c := [3]f32{max_x, y, max_z}
	d := [3]f32{min_x, y, max_z}
	append(out, rc.Triangle{a = a, b = c, c = b})
	append(out, rc.Triangle{a = a, b = d, c = c})
}

@(test)
test_grid_multi_target_flood_flee_random :: proc(t: ^testing.T) {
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
	gcfg: nav.NavGraph_Grid
	nav.type_reset_NavGraph_Grid(&gcfg)
	surf.graph = gcfg
	surf.grid = _q_open_grid(14, 14)
	surf.baked = true

	start := nav.grid_cell_center(&surf.grid, 7, 7)

	// 1. Sample point & reachability.
	snapped, sok := nav.nav_surface_sample_point(surf, start + {0.2, 0, -0.2}, 2.0)
	testing.expect(t, sok)
	testing.expect(t, linalg.length(snapped - start) < 0.5)
	testing.expect(t, nav.nav_surface_is_path_possible(surf, start, nav.grid_cell_center(&surf.grid, 12, 12)))

	// 2. MultiTarget: should pick target index 1 (distance 2) over index 0 (distance 6) and index 2 (distance 5).
	targets := [?][3]f32{
		nav.grid_cell_center(&surf.grid, 1, 7),
		nav.grid_cell_center(&surf.grid, 9, 7),
		nav.grid_cell_center(&surf.grid, 7, 12),
	}
	res: nav.Path_Result
	defer nav.path_result_destroy(&res)
	best_idx, st := nav.nav_surface_find_multi_target(surf, start, targets[:], &res)
	testing.expect_value(t, st, nav.Path_Status.Complete)
	testing.expect_value(t, best_idx, 1)

	// 3. Constant / Flood range: max_cost = 2.0 should return a compact subset (> 5 and < 25 cells).
	reachable := make([dynamic][3]f32, context.temp_allocator)
	count := nav.nav_surface_find_reachable(surf, start, 2.0, &reachable)
	testing.expect(t, count >= 5 && count <= 25, "bounded flood should return cells within cost 2.0")

	// 4. Flee: threat directly east at (9, 7) -> flee endpoint should move west (x < start.x).
	threat := nav.grid_cell_center(&surf.grid, 9, 7)
	flee_st := nav.nav_surface_find_flee_path(surf, start, threat, 4.0, &res)
	testing.expect_value(t, flee_st, nav.Path_Status.Complete)
	testing.expect(t, len(res.waypoints) >= 2)
	flee_end := res.waypoints[len(res.waypoints) - 1]
	testing.expect(t, linalg.length(flee_end - threat) > linalg.length(start - threat) + 2.0, "flee path should move further from threat")

	// 5. Random: should return a complete path to a point near target_distance = 4.0.
	rand_st := nav.nav_surface_find_random_path(surf, start, 4.0, &res, 42)
	testing.expect_value(t, rand_st, nav.Path_Status.Complete)
	testing.expect(t, len(res.waypoints) >= 2)
}

@(test)
test_recast_multi_target_flood_flee_random :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc, "")
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	tris := make([dynamic]rc.Triangle, context.temp_allocator)
	_q_quad_xz(&tris, -10, 10, -10, 10, 0.0)

	surf_tH := engine.transform_new("RecastSurface")
	_, surf_raw := engine.transform_add_comp(surf_tH, .NavSurface)
	surf := cast(^nav.NavSurface)surf_raw
	nav.type_reset_NavSurface(surf)
	surf.enabled = true
	rcfg: nav.NavGraph_Recast
	nav.type_reset_NavGraph_Recast(&rcfg)
	surf.graph = rcfg

	cfg := rc.config_default({-10, -1, -10}, {10, 4, 10})
	cfg.tile_size = 24
	testing.expect(t, rc.nav_mesh_build(&surf.navmesh, cfg, tris[:]))
	surf.baked = true

	start := [3]f32{0, 0, 0}
	testing.expect(t, nav.nav_surface_is_path_possible(surf, start, {7, 0, 7}))

	// MultiTarget: index 2 ({2, 0, 0}) is closest.
	targets := [?][3]f32{{-8, 0, 0}, {0, 0, 7}, {2, 0, 0}}
	res: nav.Path_Result
	defer nav.path_result_destroy(&res)
	best_idx, st := nav.nav_surface_find_multi_target(surf, start, targets[:], &res)
	testing.expect_value(t, st, nav.Path_Status.Complete)
	testing.expect_value(t, best_idx, 2)

	// Flood reachable on Recast.
	reachable := make([dynamic][3]f32, context.temp_allocator)
	count := nav.nav_surface_find_reachable(surf, start, 6.0, &reachable)
	testing.expect(t, count > 0, "Recast flood should find reachable polygons")

	// Flee on Recast.
	threat := [3]f32{3, 0, 0}
	flee_st := nav.nav_surface_find_flee_path(surf, start, threat, 5.0, &res)
	testing.expect_value(t, flee_st, nav.Path_Status.Complete)
	flee_end := res.waypoints[len(res.waypoints) - 1]
	testing.expect(t, linalg.length(flee_end - threat) > linalg.length(start - threat), "Recast flee should move away from threat")

	// Random on Recast.
	rand_st := nav.nav_surface_find_random_path(surf, start, 5.0, &res, 7)
	testing.expect_value(t, rand_st, nav.Path_Status.Complete)
}
