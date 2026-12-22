package navigation_tests

import "core:testing"
import nav "moonhug:packages/navigation"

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
