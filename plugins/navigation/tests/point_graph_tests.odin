package navigation_tests

import "core:math/linalg"
import "core:os"
import "core:testing"
import engine "moonhug:packages/engine"
import nav "moonhug:packages/navigation"
import common "moonhug:tests/common"

@(test)
test_point_graph_los_and_astar :: proc(t: ^testing.T) {
	// 4 nodes around a vertical wall at x = 0 spanning z in [-3, 3], y in [0, 3]:
	//   0: (-2, 0, 0) -- left of wall
	//   1: ( 2, 0, 0) -- right of wall (blocked from 0 by wall!)
	//   2: (-2, 0, 4) -- top-left corridor
	//   3: ( 2, 0, 4) -- top-right corridor
	inputs := []nav.Point_Input{
		{position = {-2, 0, 0}, walkable = true, tag = 0},
		{position = { 2, 0, 0}, walkable = true, tag = 0},
		{position = {-2, 0, 4}, walkable = true, tag = 0},
		{position = { 2, 0, 4}, walkable = true, tag = 0},
	}
	wall := []nav.Nav_Triangle{
		{a = {0, 0, -3}, b = {0, 3, -3}, c = {0, 3, 3}},
		{a = {0, 0, -3}, b = {0, 3,  3}, c = {0, 0, 3}},
	}

	pg: nav.Point_Graph
	defer nav.point_graph_destroy(&pg)
	testing.expect(t, nav.point_graph_bake(&pg, inputs, wall, 5.0, true, 0.5))
	testing.expect_value(t, len(pg.nodes), 4)

	// Direct edge 0 <-> 1 must be culled by the wall.
	has_direct := false
	for e in pg.nodes[0].edges {
		if e.to == 1 do has_direct = true
	}
	testing.expect(t, !has_direct, "LOS wall should block direct edge between node 0 and node 1")

	res: nav.Path_Result
	defer nav.path_result_destroy(&res)
	req := nav.Path_Request{
		kind   = .AB,
		start  = {-2, 0, 0},
		end    = {2, 0, 0},
		filter = nav.path_filter_default(),
	}
	status := nav.point_graph_find_path(&pg, req, &res, false)
	testing.expect_value(t, status, nav.Path_Status.Complete)
	testing.expect_value(t, len(res.waypoints), 4)
	testing.expect(t, res.waypoints[1].z > 3.5 && res.waypoints[2].z > 3.5, "path must detour around wall via top corridor")
}

@(test)
test_point_graph_tag_penalty_detour :: proc(t: ^testing.T) {
	// Start (0) -> End (3) via either:
	//   - Short mud node (1) with tag 2
	//   - Longer clean node (2) with tag 0
	inputs := []nav.Point_Input{
		{position = {0, 0, 0}, walkable = true, tag = 0},
		{position = {2, 0, 0}, walkable = true, tag = 2},
		{position = {2, 0, 2.5}, walkable = true, tag = 0},
		{position = {4, 0, 0}, walkable = true, tag = 0},
	}

	pg: nav.Point_Graph
	defer nav.point_graph_destroy(&pg)
	testing.expect(t, nav.point_graph_bake(&pg, inputs, nil, 3.6, false))

	filter := nav.path_filter_default()
	res: nav.Path_Result
	defer nav.path_result_destroy(&res)

	// Without penalty, takes straight mud node (1).
	req := nav.Path_Request{kind = .AB, start = {0, 0, 0}, end = {4, 0, 0}, filter = filter}
	testing.expect_value(t, nav.point_graph_find_path(&pg, req, &res, false), nav.Path_Status.Complete)
	testing.expect(t, abs(res.waypoints[1].z) < 0.1, "without penalty should take short mud path")

	// With high penalty on tag 2, detours through clean node (2).
	filter.tag_penalties[2] = 5.0
	req.filter = filter
	testing.expect_value(t, nav.point_graph_find_path(&pg, req, &res, false), nav.Path_Status.Complete)
	testing.expect(t, res.waypoints[1].z > 2.0, "with tag 2 penalty should detour through clean node")
}

@(test)
test_point_graph_asset_roundtrip :: proc(t: ^testing.T) {
	inputs := []nav.Point_Input{
		{position = {0, 0, 0}, walkable = true, tag = 0},
		{position = {3, 0, 0}, walkable = true, tag = 2},
		{position = {6, 1, 0}, walkable = true, tag = 0},
	}
	pg: nav.Point_Graph
	defer nav.point_graph_destroy(&pg)
	testing.expect(t, nav.point_graph_bake(&pg, inputs, nil, 4.0, false))

	tmp_path := "/tmp/moonhug_test_point_graph.navgraph"
	defer os.remove(tmp_path)
	testing.expect(t, nav.nav_graph_asset_save_point_file(tmp_path, &pg))

	loaded: nav.Point_Graph
	defer nav.point_graph_destroy(&loaded)
	testing.expect(t, nav.nav_graph_asset_load_point_file(tmp_path, &loaded))
	testing.expect_value(t, len(loaded.nodes), 3)
	testing.expect_value(t, loaded.nodes[1].tag, u8(2))
	testing.expect(t, len(loaded.nodes[1].edges) == 2, "middle node should preserve both edges")
}

@(test)
test_point_graph_surface_agent_queries_and_blocker :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc, "")
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	surf_tH := engine.transform_new("PointSurface")
	_, surf_raw := engine.transform_add_comp(surf_tH, .NavSurface)
	surf := cast(^nav.NavSurface)surf_raw
	nav.type_reset_NavSurface(surf)
	surf.enabled = true
	surf.graph_kind = .Point
	surf.size = {20, 6, 20}
	surf.point_max_distance = 4.5
	surf.point_check_los = false

	// Place 4 NavPoints in a chain: (0,0,0) -> (3,0,0) -> (6,0,0) -> (9,0,0).
	coords := [][3]f32{{0, 0, 0}, {3, 0, 0}, {6, 0, 0}, {9, 0, 0}}
	for p in coords {
		ptH := engine.transform_new("WP")
		engine.transform_set_world_position(ptH, p)
		_, praw := engine.transform_add_comp(ptH, .NavPoint)
		np := cast(^nav.NavPoint)praw
		nav.type_reset_NavPoint(np)
		np.enabled = true
	}

	testing.expect(t, nav.nav_surface_bake(surf))
	testing.expect_value(t, len(surf.point.nodes), 4)

	// Stateless queries.
	snapped, sok := nav.nav_surface_sample_point(surf, {2.8, 0, 0.3}, 2.0)
	testing.expect(t, sok)
	testing.expect(t, linalg.length(snapped - [3]f32{3, 0, 0}) < 0.01)

	reachable := make([dynamic][3]f32, 0, 8, context.temp_allocator)
	n_reach := nav.nav_surface_find_reachable(surf, {0, 0, 0}, 6.5, &reachable)
	testing.expect_value(t, n_reach, 3)

	// Hypothetical blocker check at (3,0,0) disconnects (0,0,0) -> (9,0,0).
	pairs := []nav.Nav_Path_Pair{{start = {0, 0, 0}, end = {9, 0, 0}}}
	testing.expect(t, nav.nav_surface_would_block_path(surf, {2.5, -1, -1}, {3.5, 2, 1}, pairs))

	// NavAgent walks the PointGraph to destination.
	agent_tH := engine.transform_new("PointAgent")
	engine.transform_set_world_position(agent_tH, {0, 0, 0})
	_, ag_raw := engine.transform_add_comp(agent_tH, .NavAgent)
	ag := cast(^nav.NavAgent)ag_raw
	nav.type_reset_NavAgent(ag)
	ag.enabled = true
	ag.speed = 6.0
	ag.repath_interval = 0

	testing.expect(t, nav.nav_agent_set_destination(ag, {9, 0, 0}))
	for _ in 0 ..< 300 {
		nav.comp_update_NavAgent(1.0 / 60.0, ag)
		if ag.reached_destination do break
	}
	testing.expect(t, ag.reached_destination, "NavAgent should traverse PointGraph to destination")
}
