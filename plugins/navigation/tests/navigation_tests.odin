package navigation_tests

import "core:math"
import "core:os"
import "core:testing"
import engine "moonhug:packages/engine"
import nav "moonhug:packages/navigation"
import common "moonhug:tests/common"

@(private = "file")
_append_quad_xz :: proc(out: ^[dynamic]nav.Nav_Triangle, min_x, max_x, min_z, max_z, y: f32) {
	a := [3]f32{min_x, y, min_z}
	b := [3]f32{max_x, y, min_z}
	c := [3]f32{max_x, y, max_z}
	d := [3]f32{min_x, y, max_z}
	append(out, nav.Nav_Triangle{a = a, b = b, c = c})
	append(out, nav.Nav_Triangle{a = a, b = c, c = d})
}

@(private = "file")
_append_box :: proc(out: ^[dynamic]nav.Nav_Triangle, c, half: [3]f32) {
	lo := c - half
	hi := c + half
	// Top and bottom
	_append_quad_xz(out, lo.x, hi.x, lo.z, hi.z, hi.y)
	_append_quad_xz(out, lo.x, hi.x, lo.z, hi.z, lo.y)
	// Four vertical walls (for headroom / side blocking)
	append(out, nav.Nav_Triangle{a = {lo.x, lo.y, lo.z}, b = {hi.x, lo.y, lo.z}, c = {hi.x, hi.y, lo.z}})
	append(out, nav.Nav_Triangle{a = {lo.x, lo.y, lo.z}, b = {hi.x, hi.y, lo.z}, c = {lo.x, hi.y, lo.z}})
	append(out, nav.Nav_Triangle{a = {lo.x, lo.y, hi.z}, b = {hi.x, lo.y, hi.z}, c = {hi.x, hi.y, hi.z}})
	append(out, nav.Nav_Triangle{a = {lo.x, lo.y, hi.z}, b = {hi.x, hi.y, hi.z}, c = {lo.x, hi.y, hi.z}})
	append(out, nav.Nav_Triangle{a = {lo.x, lo.y, lo.z}, b = {lo.x, lo.y, hi.z}, c = {lo.x, hi.y, hi.z}})
	append(out, nav.Nav_Triangle{a = {lo.x, lo.y, lo.z}, b = {lo.x, hi.y, hi.z}, c = {lo.x, hi.y, lo.z}})
	append(out, nav.Nav_Triangle{a = {hi.x, lo.y, lo.z}, b = {hi.x, lo.y, hi.z}, c = {hi.x, hi.y, hi.z}})
	append(out, nav.Nav_Triangle{a = {hi.x, lo.y, lo.z}, b = {hi.x, hi.y, hi.z}, c = {hi.x, hi.y, lo.z}})
}

@(test)
test_grid_3d_floor_and_obstacle :: proc(t: ^testing.T) {
	tris := make([dynamic]nav.Nav_Triangle, context.temp_allocator)
	// 10x10 floor at y = 0 centered at origin, plus a 2x2x2 obstacle box at (0, 1, 0).
	_append_quad_xz(&tris, -5, 5, -5, 5, 0)
	_append_box(&tris, {0, 1, 0}, {1, 1, 1})

	cfg := nav.Grid_Build_Config{
		plane         = .XZ_3D,
		center        = {0, 0, 0},
		size          = {12, 6, 12},
		cell_size     = 1.0,
		agent_radius  = 0.3,
		agent_height  = 1.8,
		max_slope_deg = 45.0,
		step_height   = 0.4,
	}

	g: nav.Grid_Graph
	defer nav.grid_graph_destroy(&g)
	nav.grid_graph_build_from_triangles(&g, cfg, tris[:])

	testing.expect_value(t, g.width, i32(12))
	testing.expect_value(t, g.height, i32(12))

	// Open floor corner at (-4, 0, -4) should be walkable at y = 0.
	gx, gz, ok := nav.grid_world_to_cell(&g, {-4, 0, -4})
	testing.expect(t, ok)
	cell, _ := nav.grid_cell_get(&g, gx, gz)
	testing.expect(t, cell.walkable, "open floor cell should be walkable")
	testing.expect_value(t, cell.elevation, f32(0))

	// Outside the 10x10 floor at (-5.5, 0, -5.5) -> no floor -> blocked.
	ox, oz, ok_out := nav.grid_world_to_cell(&g, {-5.5, 0, -5.5})
	testing.expect(t, ok_out)
	out_cell, _ := nav.grid_cell_get(&g, ox, oz)
	testing.expect(t, !out_cell.walkable, "cell outside floor should be blocked")

	// Cell right next to obstacle wall at (0.5, 0, 0.5) is on top of the box (y=2),
	// while a low ceiling overhanging at y=1.0 should block the floor below it.
	walkable, blocked := nav.grid_walkable_count(&g)
	testing.expect(t, walkable > 50, "most of the 10x10 floor should be walkable")
	testing.expect(t, blocked > 30, "void border + wall-blocked cells should be non-walkable")
}

@(test)
test_grid_3d_steep_wall_blocks_floor :: proc(t: ^testing.T) {
	tris := make([dynamic]nav.Nav_Triangle, context.temp_allocator)
	// Floor at y = 0 covering [-3, 3] x [-3, 3].
	_append_quad_xz(&tris, -3, 3, -3, 3, 0)
	// Steep 70-degree wall/slope over x in [1.0, 2.0], y in [0.0, 2.75] (ny = 0.34 < cos(45°)).
	append(&tris, nav.Nav_Triangle{a = {1.0, 0.0, -2}, b = {2.0, 2.75, -2}, c = {2.0, 2.75, 2}})
	append(&tris, nav.Nav_Triangle{a = {1.0, 0.0, -2}, b = {2.0, 2.75, 2}, c = {1.0, 0.0, 2}})

	cfg := nav.Grid_Build_Config{
		plane         = .XZ_3D,
		center        = {0, 0, 0},
		size          = {6, 6, 6},
		cell_size     = 1.0,
		agent_radius  = 0.3,
		agent_height  = 1.8,
		max_slope_deg = 45.0,
		step_height   = 0.4,
	}

	g: nav.Grid_Graph
	defer nav.grid_graph_destroy(&g)
	nav.grid_graph_build_from_triangles(&g, cfg, tris[:])

	// Clear left side at (-2, 0, 0) -> walkable.
	lx, lz, _ := nav.grid_world_to_cell(&g, {-2, 0, 0})
	left_cell, _ := nav.grid_cell_get(&g, lx, lz)
	testing.expect(t, left_cell.walkable, "open side should be walkable")

	// Cell intersecting the 70-degree wall at (1.5, 0, 0) -> blocked (slope > 45° + headroom).
	rx, rz, _ := nav.grid_world_to_cell(&g, {1.5, 0, 0})
	right_cell, _ := nav.grid_cell_get(&g, rx, rz)
	testing.expect(t, !right_cell.walkable, "cell intersecting steep wall should be blocked")
}

@(test)
test_grid_2d_xy_obstacle :: proc(t: ^testing.T) {
	tris := make([dynamic]nav.Nav_Triangle, context.temp_allocator)
	// Blocking 2x2 quad in XY centered at (0, 0, 0).
	append(&tris, nav.Nav_Triangle{a = {-1, -1, 0}, b = {1, -1, 0}, c = {1, 1, 0}})
	append(&tris, nav.Nav_Triangle{a = {-1, -1, 0}, b = {1, 1, 0}, c = {-1, 1, 0}})

	cfg := nav.Grid_Build_Config{
		plane        = .XY_2D,
		center       = {0, 0, 0},
		size         = {8, 8, 2},
		cell_size    = 1.0,
		agent_radius = 0.2,
	}

	g: nav.Grid_Graph
	defer nav.grid_graph_destroy(&g)
	nav.grid_graph_build_from_triangles(&g, cfg, tris[:])

	// Center cell at (0.5, 0.5) overlaps the blocker -> blocked.
	cx, cy, ok_c := nav.grid_world_to_cell(&g, {0.5, 0.5, 0})
	testing.expect(t, ok_c)
	c_cell, _ := nav.grid_cell_get(&g, cx, cy)
	testing.expect(t, !c_cell.walkable, "2D obstacle cell should be blocked")

	// Far corner at (-3.5, -3.5) is clear -> walkable.
	ox, oy, ok_o := nav.grid_world_to_cell(&g, {-3.5, -3.5, 0})
	testing.expect(t, ok_o)
	o_cell, _ := nav.grid_cell_get(&g, ox, oy)
	testing.expect(t, o_cell.walkable, "open 2D cell should be walkable")
}

@(test)
test_grid_3d_tall_pillar_interior_blocked :: proc(t: ^testing.T) {
	tris := make([dynamic]nav.Nav_Triangle, context.temp_allocator)
	// 20x20 floor at y = 0, plus a tall 1.8x7.0x1.8 pillar at (-4.86, 3.5, -4.20)
	// (matching vcam_demo.scene: top at y = 7.0, wider than 2 * agent_radius).
	_append_quad_xz(&tris, -10, 10, -10, 10, 0)
	_append_box(&tris, {-4.86, 3.5, -4.20}, {0.9, 3.5, 0.9})

	cfg := nav.Grid_Build_Config{
		plane         = .XZ_3D,
		center        = {0, 0, 0},
		size          = {20, 10, 20},
		cell_size     = 1.0,
		agent_radius  = 0.4,
		agent_height  = 1.8,
		max_slope_deg = 45.0,
		step_height   = 0.4,
	}

	g: nav.Grid_Graph
	defer nav.grid_graph_destroy(&g)
	nav.grid_graph_build_from_triangles(&g, cfg, tris[:])

	// Cell strictly inside the hollow pillar at (-4.5, 0, -4.5) must be BLOCKED.
	ix, iz, ok_i := nav.grid_world_to_cell(&g, {-4.5, 0, -4.5})
	testing.expect(t, ok_i)
	in_cell, _ := nav.grid_cell_get(&g, ix, iz)
	testing.expect(t, !in_cell.walkable, "interior cell of a tall pillar must be blocked")

	// Open floor well away from the pillar at (2.5, 0, 2.5) must remain walkable.
	ox, oz, ok_o := nav.grid_world_to_cell(&g, {2.5, 0, 2.5})
	testing.expect(t, ok_o)
	out_cell, _ := nav.grid_cell_get(&g, ox, oz)
	testing.expect(t, out_cell.walkable, "open floor away from pillar should be walkable")
}

@(private = "file")
_make_open_grid :: proc(w, h: i32) -> nav.Grid_Graph {
	g := nav.Grid_Graph{
		plane     = .XZ_3D,
		origin    = {0, 0, 0},
		cell_size = 1.0,
		width     = w,
		height    = h,
		cells     = make([dynamic]nav.Grid_Cell, int(w * h)),
	}
	for i in 0 ..< int(w * h) {
		g.cells[i] = nav.Grid_Cell{walkable = true, tag = 0, elevation = 0}
	}
	return g
}

@(test)
test_grid_astar_routes_around_wall_and_partial :: proc(t: ^testing.T) {
	g := _make_open_grid(10, 10)
	defer nav.grid_graph_destroy(&g)

	// Vertical wall along x = 5 from z = 0..7 (leaving a gap at z = 8, 9).
	for z in i32(0) ..= 7 {
		idx, _ := nav.grid_cell_index(&g, 5, z)
		g.cells[idx].walkable = false
	}

	req := nav.Path_Request{
		kind   = .AB,
		start  = {1.5, 0, 2.5},
		end    = {8.5, 0, 2.5},
		filter = nav.path_filter_default(),
	}
	res: nav.Path_Result
	defer nav.path_result_destroy(&res)
	status := nav.grid_find_path(&g, req, &res, 0.5, false, false, false)
	testing.expect_value(t, status, nav.Path_Status.Complete)
	testing.expect(t, len(res.nodes) > 8, "path should detour around the wall")

	// Verify every node on the path is walkable.
	for n in res.nodes {
		testing.expect(t, g.cells[n.node_index].walkable, "path must never traverse a blocked cell")
	}

	// Seal the remaining gap at z = 8, 9 -> target becomes unreachable, returns Partial.
	for z in i32(8) ..= 9 {
		idx, _ := nav.grid_cell_index(&g, 5, z)
		g.cells[idx].walkable = false
	}
	status2 := nav.grid_find_path(&g, req, &res, 0.5, false, false, false)
	testing.expect_value(t, status2, nav.Path_Status.Partial)
	testing.expect(t, len(res.waypoints) >= 2, "partial path should approach the wall")
}

@(test)
test_grid_astar_tag_mask_and_penalty_detour :: proc(t: ^testing.T) {
	g := _make_open_grid(10, 7)
	defer nav.grid_graph_destroy(&g)

	// Put a "Mud" strip (tag = 2) across x = 4..5, z = 2..4 (direct line at z = 3).
	for z in i32(2) ..= 4 {
		for x in i32(4) ..= 5 {
			idx, _ := nav.grid_cell_index(&g, x, z)
			g.cells[idx].tag = 2
		}
	}

	// 1. With no penalty, path goes straight through Mud at z = 3.
	req := nav.Path_Request{
		kind   = .AB,
		start  = {1.5, 0, 3.5},
		end    = {8.5, 0, 3.5},
		filter = nav.path_filter_default(),
	}
	res: nav.Path_Result
	defer nav.path_result_destroy(&res)
	testing.expect_value(t, nav.grid_find_path(&g, req, &res, 0.5, false, false, false), nav.Path_Status.Complete)
	hit_mud := false
	for n in res.nodes {
		if g.cells[n.node_index].tag == 2 do hit_mud = true
	}
	testing.expect(t, hit_mud, "without penalty, shortest path crosses tag 2")

	// 2. With high penalty (10.0) on tag 2, path detours around Mud.
	req.filter.tag_penalties[2] = 10.0
	testing.expect_value(t, nav.grid_find_path(&g, req, &res, 0.5, false, false, false), nav.Path_Status.Complete)
	hit_mud = false
	for n in res.nodes {
		if g.cells[n.node_index].tag == 2 do hit_mud = true
	}
	testing.expect(t, !hit_mud, "high tag penalty should make A* detour around Mud")

	// 3. With tag 2 masked out in tag_mask, path also avoids tag 2.
	req.filter = nav.path_filter_default()
	req.filter.tag_mask &~= (u32(1) << 2)
	testing.expect_value(t, nav.grid_find_path(&g, req, &res, 0.5, false, false, false), nav.Path_Status.Complete)
	for n in res.nodes {
		testing.expect(t, g.cells[n.node_index].tag != 2, "masked-out tag must never be traversed")
	}
}

@(test)
test_path_modifiers_simplify_and_smooth :: proc(t: ^testing.T) {
	g := _make_open_grid(12, 12)
	defer nav.grid_graph_destroy(&g)

	// Open floor diagonal path (1,1) -> (10,4): raw A* has ~10 nodes; simplify collapses to 2!
	req := nav.Path_Request{
		kind   = .AB,
		start  = {1.5, 0, 1.5},
		end    = {10.5, 0, 4.5},
		filter = nav.path_filter_default(),
	}
	res: nav.Path_Result
	defer nav.path_result_destroy(&res)

	nav.grid_find_path(&g, req, &res, 0.5, false, false, false)
	raw_count := len(res.waypoints)
	testing.expect(t, raw_count >= 9, "raw grid path should contain intermediate cells")

	nav.grid_find_path(&g, req, &res, 0.5, true, false, true)
	testing.expect_value(t, len(res.waypoints), 2)

	// Now add a wall at x = 5, z = 0..6 and test Simplify + Smooth never cut through it.
	for z in i32(0) ..= 6 {
		idx, _ := nav.grid_cell_index(&g, 5, z)
		g.cells[idx].walkable = false
	}
	nav.grid_find_path(&g, req, &res, 0.5, true, false, true)
	testing.expect_value(t, res.status, nav.Path_Status.Complete)
	testing.expect(t, len(res.waypoints) >= 3, "simplified path must not cut straight through the wall")
	// Sample densely along every simplified segment to ensure zero obstacle intersections.
	for i in 0 ..< len(res.waypoints) - 1 {
		a := res.waypoints[i]
		b := res.waypoints[i + 1]
		for s in 0 ..= 20 {
			t_frac := f32(s) / 20.0
			p := a + (b - a) * t_frac
			gx, gz, ok := nav.grid_world_to_cell(&g, p)
			testing.expect(t, ok)
			c, _ := nav.grid_cell_get(&g, gx, gz)
			testing.expect(t, c.walkable, "simplified segment must never cross a blocked cell")
		}
	}

	nav.grid_find_path(&g, req, &res, 0.5, true, true, true)
	testing.expect_value(t, res.status, nav.Path_Status.Complete)
	testing.expect(t, len(res.waypoints) >= 3, "detour path should bend around the wall")
	for wp in res.waypoints {
		gx, gz, ok := nav.grid_world_to_cell(&g, wp)
		testing.expect(t, ok)
		c, _ := nav.grid_cell_get(&g, gx, gz)
		testing.expect(t, c.walkable, "smoothed waypoints must stay on walkable cells")
	}
}

@(test)
test_navgraph_asset_roundtrip :: proc(t: ^testing.T) {
	g := _make_open_grid(6, 5)
	defer nav.grid_graph_destroy(&g)
	g.layout = .Hex
	idx, _ := nav.grid_cell_index(&g, 2, 2)
	g.cells[idx].walkable = false
	idx2, _ := nav.grid_cell_index(&g, 3, 1)
	g.cells[idx2].tag = 2
	g.cells[idx2].elevation = 1.5

	path := "builds/_test_roundtrip.navgraph"
	defer _ = os.remove(path)
	testing.expect(t, nav.nav_graph_asset_save_file(path, &g))

	loaded: nav.Grid_Graph
	defer nav.grid_graph_destroy(&loaded)
	testing.expect(t, nav.nav_graph_asset_load_file(path, &loaded))
	testing.expect_value(t, loaded.width, i32(6))
	testing.expect_value(t, loaded.height, i32(5))
	testing.expect_value(t, loaded.layout, nav.Grid_Layout.Hex)

	c1, _ := nav.grid_cell_get(&loaded, 2, 2)
	testing.expect(t, !c1.walkable)
	c2, _ := nav.grid_cell_get(&loaded, 3, 1)
	testing.expect_value(t, c2.tag, u8(2))
	testing.expect_value(t, c2.elevation, f32(1.5))
}

@(test)
test_hex_grid_astar_and_region_blockers :: proc(t: ^testing.T) {
	tris := make([dynamic]nav.Nav_Triangle, context.temp_allocator)
	_append_quad_xz(&tris, -6, 6, -6, 6, 0)

	cfg := nav.Grid_Build_Config{
		plane         = .XZ_3D,
		layout        = .Hex,
		center        = {0, 0, 0},
		size          = {10, 4, 10},
		cell_size     = 1.0,
		agent_radius  = 0.3,
		agent_height  = 1.8,
		max_slope_deg = 45.0,
		step_height   = 0.4,
	}
	g: nav.Grid_Graph
	defer nav.grid_graph_destroy(&g)
	nav.grid_graph_build_from_triangles(&g, cfg, tris[:])

	// Fast runtime region update: block a vertical strip across x in [-0.5, 0.5], z in [-4, 2].
	n_updated := nav.grid_update_region_walkable(&g, {-0.5, -1, -4}, {0.5, 1, 2}, false)
	testing.expect(t, n_updated >= 4, "region update should block cells in the strip")

	req := nav.Path_Request{
		kind   = .AB,
		start  = {-3, 0, -1},
		end    = {3, 0, -1},
		filter = nav.path_filter_default(),
	}
	res: nav.Path_Result
	defer nav.path_result_destroy(&res)
	testing.expect_value(t, nav.grid_find_path(&g, req, &res, 0.5, false, false, false), nav.Path_Status.Complete)
	for n in res.nodes {
		testing.expect(t, g.cells[n.node_index].walkable, "hex path must avoid region-blocked cells")
	}

	// Ref-counted turn-based node blockers: adding twice requires removing twice.
	bx, bz, ok_b := nav.grid_world_to_cell(&g, {-3, 0, -1})
	testing.expect(t, ok_b)
	testing.expect(t, nav.grid_blocker_add(&g, bx, bz))
	testing.expect(t, nav.grid_blocker_add(&g, bx, bz))
	c, _ := nav.grid_cell_get(&g, bx, bz)
	testing.expect(t, !nav.grid_cell_passable(c, nav.path_filter_default()), "blocked cell must not be passable")

	testing.expect(t, nav.grid_blocker_remove(&g, bx, bz))
	c, _ = nav.grid_cell_get(&g, bx, bz)
	testing.expect(t, !nav.grid_cell_passable(c, nav.path_filter_default()), "refcount 1 must stay blocked")

	testing.expect(t, nav.grid_blocker_remove(&g, bx, bz))
	c, _ = nav.grid_cell_get(&g, bx, bz)
	testing.expect(t, nav.grid_cell_passable(c, nav.path_filter_default()), "refcount 0 must become passable again")
}

@(test)
test_modifiers_respect_step_height_on_elevated_wall :: proc(t: ^testing.T) {
	g := _make_open_grid(12, 12)
	defer nav.grid_graph_destroy(&g)

	// Wall whose top surface is walkable at elevation 3.0 (above step_height 0.4).
	for z in i32(0) ..< 8 {
		idx, _ := nav.grid_cell_index(&g, 6, z)
		g.cells[idx].walkable = true
		g.cells[idx].elevation = 3.0
	}

	req := nav.Path_Request{
		kind   = .AB,
		start  = nav.grid_cell_center(&g, 2, 2),
		end    = nav.grid_cell_center(&g, 10, 2),
		filter = nav.path_filter_default(),
	}
	res: nav.Path_Result
	defer nav.path_result_destroy(&res)

	for smooth in ([2]bool{false, true}) {
		nav.grid_find_path(&g, req, &res, 0.4, true, smooth, true)
		testing.expect_value(t, res.status, nav.Path_Status.Complete)
		testing.expect(t, len(res.waypoints) >= 3, "path must route around elevated wall")
		for i in 0 ..< len(res.waypoints) - 1 {
			a := res.waypoints[i]
			b := res.waypoints[i + 1]
			for s in 0 ..= 20 {
				p := a + (b - a) * (f32(s) / 20.0)
				gx, gz, ok := nav.grid_world_to_cell(&g, p)
				testing.expect(t, ok)
				c, _ := nav.grid_cell_get(&g, gx, gz)
				testing.expect(t, c.elevation < 0.5, "simplified/smoothed segment must never cross elevated wall cells")
			}
		}
	}
}

@(test)
test_nav_agent_follows_path_around_wall :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc, "")
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	surf_tH := engine.transform_new("Surface")
	_, surf_raw := engine.transform_add_comp(surf_tH, .NavSurface)
	surf := cast(^nav.NavSurface)surf_raw
	nav.type_reset_NavSurface(surf)
	surf.enabled = true
	surf.grid = _make_open_grid(12, 12)
	for z in i32(0) ..< 8 {
		idx, _ := nav.grid_cell_index(&surf.grid, 6, z)
		surf.grid.cells[idx].walkable = false
	}
	surf.baked = true

	agent_tH := engine.transform_new("Agent")
	start := nav.grid_cell_center(&surf.grid, 2, 2)
	goal := nav.grid_cell_center(&surf.grid, 10, 2)
	engine.transform_set_world_position(agent_tH, start)

	_, ag_raw := engine.transform_add_comp(agent_tH, .NavAgent)
	ag := cast(^nav.NavAgent)ag_raw
	nav.type_reset_NavAgent(ag)
	ag.enabled = true
	ag.surface = engine.Ref_Local{handle = engine.Handle(surf_tH)}
	ag.speed = 6.0
	if st, ok := &ag.mover.(nav.NavMover_Steer); ok {
		st.acceleration = 30.0
	}
	ag.stopping_distance = 0.25
	ag.repath_interval = 0

	testing.expect(t, nav.nav_agent_set_destination(ag, goal), "agent should find a path around wall")
	testing.expect(t, nav.nav_agent_has_path(ag))

	dt :: f32(1.0 / 60.0)
	for _ in 0 ..< 600 {
		nav.comp_update_NavAgent(dt, ag)
		pos := engine.transform_world(agent_tH).position
		gx, gz, ok := nav.grid_world_to_cell(&surf.grid, pos)
		testing.expect(t, ok)
		c, _ := nav.grid_cell_get(&surf.grid, gx, gz)
		testing.expect(t, c.walkable, "agent must never step into a blocked wall cell")
		if ag.reached_destination do break
	}

	testing.expect(t, ag.reached_destination, "agent should reach destination within 10s")
	end_pos := engine.transform_world(agent_tH).position
	dx := end_pos.x - goal.x
	dz := end_pos.z - goal.z
	testing.expect(t, dx * dx + dz * dz <= 0.35 * 0.35, "agent should stop near goal")
}

@(test)
test_nav_agent_custom_mover_desired_velocity :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc, "")
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	surf_tH := engine.transform_new("Surface")
	_, surf_raw := engine.transform_add_comp(surf_tH, .NavSurface)
	surf := cast(^nav.NavSurface)surf_raw
	nav.type_reset_NavSurface(surf)
	surf.enabled = true
	surf.grid = _make_open_grid(10, 10)
	surf.baked = true

	agent_tH := engine.transform_new("Agent")
	start := nav.grid_cell_center(&surf.grid, 1, 5)
	goal := nav.grid_cell_center(&surf.grid, 8, 5)
	engine.transform_set_world_position(agent_tH, start)

	_, ag_raw := engine.transform_add_comp(agent_tH, .NavAgent)
	ag := cast(^nav.NavAgent)ag_raw
	nav.type_reset_NavAgent(ag)
	ag.enabled = true
	ag.speed = 4.0
	ag.mover = nav.NavMover_Manual{}

	testing.expect(t, nav.nav_agent_set_destination(ag, goal))
	nav.comp_update_NavAgent(1.0 / 60.0, ag)

	testing.expect(t, ag.desired_velocity.x > 1.0, "desired_velocity should point toward +X goal")
	pos := engine.transform_world(agent_tH).position
	testing.expect_value(t, pos.x, start.x)
	testing.expect_value(t, pos.z, start.z)
}

@(test)
test_nav_link_crosses_impassable_wall :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc, "")
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	surf_tH := engine.transform_new("Surface")
	_, surf_raw := engine.transform_add_comp(surf_tH, .NavSurface)
	surf := cast(^nav.NavSurface)surf_raw
	nav.type_reset_NavSurface(surf)
	surf.enabled = true
	surf.grid = _make_open_grid(12, 12)
	// Solid wall splitting the entire grid into left (x <= 4) and right (x >= 7).
	for z in i32(0) ..< 12 {
		for x in i32(5) ..= 6 {
			idx, _ := nav.grid_cell_index(&surf.grid, x, z)
			surf.grid.cells[idx].walkable = false
		}
	}
	surf.baked = true

	start := nav.grid_cell_center(&surf.grid, 2, 5)
	goal := nav.grid_cell_center(&surf.grid, 9, 5)

	// Without a NavLink, goal is unreachable across the full wall.
	req := nav.Path_Request{kind = .AB, start = start, end = goal, filter = nav.path_filter_default()}
	res: nav.Path_Result
	defer nav.path_result_destroy(&res)
	testing.expect(t, nav.grid_find_path(&surf.grid, req, &res, 0.4, true, true, true) != .Complete)

	// Place a bidirectional Jump NavLink bridging cell (4, 5) <-> (7, 5).
	link_tH := engine.transform_new("JumpLink")
	p_from := nav.grid_cell_center(&surf.grid, 4, 5)
	p_to := nav.grid_cell_center(&surf.grid, 7, 5)
	mid := (p_from + p_to) * 0.5
	engine.transform_set_world_position(link_tH, mid)
	_, lk_raw := engine.transform_add_comp(link_tH, .NavLink)
	lk := cast(^nav.NavLink)lk_raw
	nav.type_reset_NavLink(lk)
	lk.enabled = true
	lk.kind = .Jump
	lk.start_offset = p_from - mid
	lk.end_offset = p_to - mid
	lk.arc_height = 1.5
	lk.bidirectional = true

	nav.grid_apply_nav_links(&surf.grid, engine.ctx_world())
	testing.expect_value(t, len(surf.grid.off_mesh_links), 1)

	// Both simplify and smooth must preserve the off-mesh link span.
	status := nav.grid_find_path(&surf.grid, req, &res, 0.4, true, true, true)
	testing.expect_value(t, status, nav.Path_Status.Complete)
	testing.expect_value(t, len(res.link_spans), 1)

	// Run NavAgent across the jump link and verify it arcs upward and reaches the goal.
	agent_tH := engine.transform_new("Jumper")
	engine.transform_set_world_position(agent_tH, start)
	_, ag_raw := engine.transform_add_comp(agent_tH, .NavAgent)
	ag := cast(^nav.NavAgent)ag_raw
	nav.type_reset_NavAgent(ag)
	ag.enabled = true
	ag.avoidance = false
	ag.speed = 6.0
	if st, ok := &ag.mover.(nav.NavMover_Steer); ok {
		st.acceleration = 30.0
	}
	ag.repath_interval = 0

	testing.expect(t, nav.nav_agent_set_destination(ag, goal))
	max_y := f32(0)
	for _ in 0 ..< 600 {
		nav.comp_update_NavAgent(1.0 / 60.0, ag)
		p := engine.transform_world(agent_tH).position
		if p.y > max_y do max_y = p.y
		if ag.reached_destination do break
	}
	testing.expect(t, ag.reached_destination, "agent should cross NavLink and reach goal")
	testing.expect(t, max_y > 0.8, "Jump NavLink should lift agent along parabolic arc")
}

@(test)
test_orca_circle_crowd_avoidance :: proc(t: ^testing.T) {
	N :: 8
	R :: f32(5.0)
	AGENT_R :: f32(0.45)
	MAX_SPD :: f32(3.0)
	DT :: f32(1.0 / 30.0)

	agents: [N]nav.ORCA_Agent
	goals: [N][2]f32
	for i in 0 ..< N {
		ang := f32(i) * (6.2831853 / f32(N)) + f32(i % 3) * 0.08
		ri := R + f32(i % 3) * 0.65
		px := ri * math.cos(ang)
		py := ri * math.sin(ang)
		agents[i] = nav.ORCA_Agent{
			position     = {px, py},
			radius       = AGENT_R,
			max_speed    = MAX_SPD,
			time_horizon = 2.0,
		}
		goals[i] = {-R * math.cos(ang), -R * math.sin(ang)}
	}

	min_dist := f32(1e9)
	new_vels: [N][2]f32
	neighbors: [N - 1]nav.ORCA_Agent

	for _ in 0 ..< 600 {
		for i in 0 ..< N {
			to_goal := goals[i] - agents[i].position
			d := math.sqrt(to_goal.x * to_goal.x + to_goal.y * to_goal.y)
			if d > 0.1 {
				spd := min(MAX_SPD, d * 3.0)
				agents[i].pref_velocity = (to_goal / d) * spd
			} else {
				agents[i].pref_velocity = {}
			}
		}
		for i in 0 ..< N {
			k := 0
			for j in 0 ..< N {
				if j == i do continue
				neighbors[k] = agents[j]
				k += 1
			}
			new_vels[i] = nav.orca_compute_velocity(agents[i], neighbors[:], DT)
		}
		for i in 0 ..< N {
			agents[i].velocity = new_vels[i]
			agents[i].position += agents[i].velocity * DT
		}
		for i in 0 ..< N {
			for j in i + 1 ..< N {
				dx := agents[i].position.x - agents[j].position.x
				dy := agents[i].position.y - agents[j].position.y
				d := math.sqrt(dx * dx + dy * dy)
				if d < min_dist do min_dist = d
			}
		}
	}

	testing.expect(t, min_dist >= AGENT_R * 2.0 - 0.12, "ORCA agents should stay separated while crossing circle")
	for i in 0 ..< N {
		dx := agents[i].position.x - goals[i].x
		dy := agents[i].position.y - goals[i].y
		dist := math.sqrt(dx * dx + dy * dy)
		testing.expectf(t, dist < 0.4, "agent %d dist=%.3f pos=%v goal=%v min_dist=%.3f", i, dist, agents[i].position, goals[i], min_dist)
	}
}

@(test)
test_nav_agent_exact_mover :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc, "")
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	surf_tH := engine.transform_new("Surface")
	_, surf_raw := engine.transform_add_comp(surf_tH, .NavSurface)
	surf := cast(^nav.NavSurface)surf_raw
	nav.type_reset_NavSurface(surf)
	surf.enabled = true
	surf.grid = _make_open_grid(12, 12)
	for z in i32(0) ..< 8 {
		idx, _ := nav.grid_cell_index(&surf.grid, 6, z)
		surf.grid.cells[idx].walkable = false
	}
	surf.baked = true

	agent_tH := engine.transform_new("ExactAgent")
	start := nav.grid_cell_center(&surf.grid, 2, 2)
	goal := nav.grid_cell_center(&surf.grid, 10, 2)
	engine.transform_set_world_position(agent_tH, start)

	_, ag_raw := engine.transform_add_comp(agent_tH, .NavAgent)
	ag := cast(^nav.NavAgent)ag_raw
	nav.type_reset_NavAgent(ag)
	ag.enabled = true
	ag.speed = 6.0
	ag.stopping_distance = 0.25
	ag.repath_interval = 0
	exact: nav.NavMover_Exact
	nav.type_reset_NavMover_Exact(&exact)
	ag.mover = exact

	testing.expect(t, nav.nav_agent_set_destination(ag, goal))
	for _ in 0 ..< 600 {
		nav.comp_update_NavAgent(1.0 / 60.0, ag)
		if ag.reached_destination do break
	}
	testing.expect(t, ag.reached_destination, "NavMover_Exact should reach destination cleanly")
}
