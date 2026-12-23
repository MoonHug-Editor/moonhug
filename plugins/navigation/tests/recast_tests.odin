package navigation_tests

import "core:os"
import "core:testing"
import engine "moonhug:packages/engine"
import nav "moonhug:packages/navigation"
import rc "moonhug:packages/navigation/recast"
import "moonhug:tests/common"

@(private = "file")
_rc_quad_xz :: proc(out: ^[dynamic]rc.Triangle, min_x, max_x, min_z, max_z, y: f32) {
	a := [3]f32{min_x, y, min_z}
	b := [3]f32{max_x, y, min_z}
	c := [3]f32{max_x, y, max_z}
	d := [3]f32{min_x, y, max_z}
	// Standard right-handed CCW winding (upward +Y normal).
	append(out, rc.Triangle{a = a, b = c, c = b})
	append(out, rc.Triangle{a = a, b = d, c = c})
}

@(private = "file")
_rc_box :: proc(out: ^[dynamic]rc.Triangle, center, half: [3]f32) {
	lo := center - half
	hi := center + half
	_rc_quad_xz(out, lo.x, hi.x, lo.z, hi.z, hi.y)
	_rc_quad_xz(out, lo.x, hi.x, lo.z, hi.z, lo.y)
	append(out, rc.Triangle{a = {lo.x, lo.y, lo.z}, b = {hi.x, lo.y, lo.z}, c = {hi.x, hi.y, lo.z}})
	append(out, rc.Triangle{a = {lo.x, lo.y, lo.z}, b = {hi.x, hi.y, lo.z}, c = {lo.x, hi.y, lo.z}})
	append(out, rc.Triangle{a = {lo.x, lo.y, hi.z}, b = {hi.x, lo.y, hi.z}, c = {hi.x, hi.y, hi.z}})
	append(out, rc.Triangle{a = {lo.x, lo.y, hi.z}, b = {hi.x, hi.y, hi.z}, c = {lo.x, hi.y, hi.z}})
	append(out, rc.Triangle{a = {lo.x, lo.y, lo.z}, b = {lo.x, lo.y, hi.z}, c = {lo.x, hi.y, hi.z}})
	append(out, rc.Triangle{a = {lo.x, lo.y, lo.z}, b = {lo.x, hi.y, hi.z}, c = {lo.x, hi.y, lo.z}})
	append(out, rc.Triangle{a = {hi.x, lo.y, lo.z}, b = {hi.x, lo.y, hi.z}, c = {hi.x, hi.y, hi.z}})
	append(out, rc.Triangle{a = {hi.x, lo.y, lo.z}, b = {hi.x, hi.y, hi.z}, c = {hi.x, hi.y, lo.z}})
}

@(test)
test_recast_flat_floor_and_wall_detour :: proc(t: ^testing.T) {
	tris := make([dynamic]rc.Triangle, context.temp_allocator)
	_rc_quad_xz(&tris, -10, 10, -10, 10, 0)
	// Wall reaching the north edge (z in [-10, 3.5]), forcing a south detour around z > 3.5.
	_rc_box(&tris, {0, 1.5, -3.25}, {0.8, 1.5, 6.75})

	cfg := rc.config_default({-10, -1, -10}, {10, 5, 10})
	cfg.tile_size = 32

	nm: rc.Nav_Mesh
	defer rc.nav_mesh_destroy(&nm)
	testing.expect(t, rc.nav_mesh_build(&nm, cfg, tris[:]), "Recast NavMesh should build")
	testing.expect(t, rc.nav_mesh_poly_count(&nm) > 0, "NavMesh should produce walkable polygons")

	filter := rc.query_filter_default()
	ext := [3]f32{2, 2, 2}
	sref, spt, sok := rc.nav_mesh_find_nearest_poly(&nm, {-5, 0, -2}, ext, filter)
	eref, ept, eok := rc.nav_mesh_find_nearest_poly(&nm, {5, 0, -2}, ext, filter)
	testing.expect(t, sok && eok, "start and end should snap to walkable polygons")

	corridor := make([dynamic]rc.Corridor_Step, context.temp_allocator)
	status, _ := rc.nav_mesh_find_corridor(&nm, sref, eref, spt, ept, filter, &corridor)
	testing.expect_value(t, status, rc.Query_Status.Complete)

	wps := make([dynamic][3]f32, context.temp_allocator)
	spans := make([dynamic]rc.Straight_Link_Span, context.temp_allocator)
	rc.nav_mesh_find_straight_path(&nm, spt, ept, corridor[:], &wps, &spans)
	testing.expect(t, len(wps) >= 3, "funnel path should bend around the wall")

	// Path must go around the south tip of the wall (z > 3.5), never cutting through x in [-0.7, 0.7], z < 3.0.
	max_z := f32(-1e9)
	for wp in wps {
		if wp.z > max_z do max_z = wp.z
	}
	testing.expect(t, max_z > 3.0, "path should detour around south end of wall")
}

@(test)
test_recast_multilevel_ramp_and_bridge :: proc(t: ^testing.T) {
	tris := make([dynamic]rc.Triangle, context.temp_allocator)
	// Lower floor at y = 0
	_rc_quad_xz(&tris, -8, 8, -4, 4, 0)
	// Walkable ramp climbing from x=-4..0, y=0..2.4, z=-1.5..1.5 (slope ~31 deg < 45 deg)
	r0 := [3]f32{-4, 0.0, -1.5}
	r1 := [3]f32{0, 2.4, -1.5}
	r2 := [3]f32{0, 2.4, 1.5}
	r3 := [3]f32{-4, 0.0, 1.5}
	append(&tris, rc.Triangle{a = r0, b = r2, c = r1})
	append(&tris, rc.Triangle{a = r0, b = r3, c = r2})
	// Upper bridge deck at y = 2.4 directly above the lower floor
	_rc_quad_xz(&tris, 0, 8, -1.5, 1.5, 2.4)

	cfg := rc.config_default({-8, -1, -4}, {8, 6, 4})
	cfg.tile_size = 0 // single tile
	cfg.agent_height = 1.6

	nm: rc.Nav_Mesh
	defer rc.nav_mesh_destroy(&nm)
	testing.expect(t, rc.nav_mesh_build(&nm, cfg, tris[:]))

	filter := rc.query_filter_default()
	ext := [3]f32{1.5, 1.0, 1.5}

	// Verify multi-level distinction at (4, y, 0): y=0 under bridge vs y=2.4 on bridge.
	_, low_pt, low_ok := rc.nav_mesh_find_nearest_poly(&nm, {4, 0.0, 0}, ext, filter)
	top_ref, top_pt, top_ok := rc.nav_mesh_find_nearest_poly(&nm, {4, 2.4, 0}, ext, filter)
	testing.expect(t, low_ok && top_ok, "both lower floor and upper bridge should be walkable")
	testing.expect(t, low_pt.y < 0.6 && top_pt.y > 1.8, "multi-level query should distinguish lower vs upper deck")

	// Verify the ramp-to-bridge hinge at x=0 stays aligned with the upper deck (no sag cutting through the bridge).
	_, hinge_pt, hinge_ok := rc.nav_mesh_find_nearest_poly(&nm, {0.0, 2.4, 0}, ext, filter)
	testing.expect(t, hinge_ok, "ramp-bridge hinge should be walkable")
	testing.expect(t, abs(hinge_pt.y - 2.4) < 0.35, "ramp-bridge hinge navmesh must align with bridge height (no sag)")

	// Verify 3D straight path from ground (-6, 0, 0) up ramp to bridge (4, 2.4, 0) inserts surface-hugging bend waypoints.
	g_ref, g_pt, g_ok := rc.nav_mesh_find_nearest_poly(&nm, {-6, 0.0, 0}, ext, filter)
	testing.expect(t, g_ok)
	ramp_corridor := make([dynamic]rc.Corridor_Step, context.temp_allocator)
	rstatus, _ := rc.nav_mesh_find_corridor(&nm, g_ref, top_ref, g_pt, top_pt, filter, &ramp_corridor)
	testing.expect_value(t, rstatus, rc.Query_Status.Complete)
	ramp_wps := make([dynamic][3]f32, context.temp_allocator)
	ramp_spans := make([dynamic]rc.Straight_Link_Span, context.temp_allocator)
	rc.nav_mesh_find_straight_path(&nm, g_pt, top_pt, ramp_corridor[:], &ramp_wps, &ramp_spans)
	testing.expect(t, len(ramp_wps) >= 3, "3D straight path across floor->ramp->bridge must insert slope-change waypoints")

	// Find complete 3D path from bottom of ramp to top of bridge.
	sref, spt, sok := rc.nav_mesh_find_nearest_poly(&nm, {-6.5, 0.0, 0}, ext, filter)
	testing.expect(t, sok)

	corridor := make([dynamic]rc.Corridor_Step, context.temp_allocator)
	status, _ := rc.nav_mesh_find_corridor(&nm, sref, top_ref, spt, top_pt, filter, &corridor)
	testing.expect_value(t, status, rc.Query_Status.Complete)

	wps := make([dynamic][3]f32, context.temp_allocator)
	spans := make([dynamic]rc.Straight_Link_Span, context.temp_allocator)
	rc.nav_mesh_find_straight_path(&nm, spt, top_pt, corridor[:], &wps, &spans)
	testing.expect(t, len(wps) >= 2)
	testing.expect(t, wps[len(wps) - 1].y > 1.8, "final waypoint should sit on the upper bridge")
}

@(test)
test_recast_cross_tile_pathfinding :: proc(t: ^testing.T) {
	tris := make([dynamic]rc.Triangle, context.temp_allocator)
	_rc_quad_xz(&tris, -12, 12, -4, 4, 0)

	cfg := rc.config_default({-12, -1, -4}, {12, 4, 4})
	cfg.cell_size = 0.3
	cfg.tile_size = 20 // 6.0m tiles -> 4 tiles across X

	nm: rc.Nav_Mesh
	defer rc.nav_mesh_destroy(&nm)
	testing.expect(t, rc.nav_mesh_build(&nm, cfg, tris[:]))
	testing.expect(t, nm.tiles_x >= 3, "corridor should span multiple tiles")

	filter := rc.query_filter_default()
	ext := [3]f32{2, 2, 2}
	sref, spt, sok := rc.nav_mesh_find_nearest_poly(&nm, {-10, 0, 0}, ext, filter)
	eref, ept, eok := rc.nav_mesh_find_nearest_poly(&nm, {10, 0, 0}, ext, filter)
	testing.expect(t, sok && eok)
	testing.expect(t, sref.tile != eref.tile, "start and end should reside in different tiles")

	corridor := make([dynamic]rc.Corridor_Step, context.temp_allocator)
	status, _ := rc.nav_mesh_find_corridor(&nm, sref, eref, spt, ept, filter, &corridor)
	testing.expect_value(t, status, rc.Query_Status.Complete)

	wps := make([dynamic][3]f32, context.temp_allocator)
	spans := make([dynamic]rc.Straight_Link_Span, context.temp_allocator)
	rc.nav_mesh_find_straight_path(&nm, spt, ept, corridor[:], &wps, &spans)
	testing.expect_value(t, len(wps), 2)
}

@(test)
test_recast_off_mesh_link_across_chasm :: proc(t: ^testing.T) {
	tris := make([dynamic]rc.Triangle, context.temp_allocator)
	_rc_quad_xz(&tris, -10, -2, -4, 4, 0)
	_rc_quad_xz(&tris, 2, 10, -4, 4, 0)

	links := [1]rc.Off_Mesh_Connection{{
		start           = {-3.0, 0, 0},
		end             = {3.0, 0, 0},
		radius          = 1.2,
		cost_multiplier = 1.0,
		area            = 0,
		kind            = 0,
		arc_height      = 2.0,
		bidirectional   = true,
	}}

	cfg := rc.config_default({-10, -1, -4}, {10, 4, 4})
	cfg.tile_size = 32

	nm: rc.Nav_Mesh
	defer rc.nav_mesh_destroy(&nm)
	testing.expect(t, rc.nav_mesh_build(&nm, cfg, tris[:], nil, links[:]))

	filter := rc.query_filter_default()
	ext := [3]f32{2, 2, 2}
	sref, spt, sok := rc.nav_mesh_find_nearest_poly(&nm, {-7, 0, 0}, ext, filter)
	eref, ept, eok := rc.nav_mesh_find_nearest_poly(&nm, {7, 0, 0}, ext, filter)
	testing.expect(t, sok && eok)

	corridor := make([dynamic]rc.Corridor_Step, context.temp_allocator)
	status, _ := rc.nav_mesh_find_corridor(&nm, sref, eref, spt, ept, filter, &corridor)
	testing.expect_value(t, status, rc.Query_Status.Complete)

	wps := make([dynamic][3]f32, context.temp_allocator)
	spans := make([dynamic]rc.Straight_Link_Span, context.temp_allocator)
	rc.nav_mesh_find_straight_path(&nm, spt, ept, corridor[:], &wps, &spans)
	testing.expect_value(t, len(spans), 1)
	testing.expect(t, len(wps) >= 2)
}

@(test)
test_recast_area_box_penalty_detour :: proc(t: ^testing.T) {
	tris := make([dynamic]rc.Triangle, context.temp_allocator)
	_rc_quad_xz(&tris, -8, 8, -6, 6, 0)

	// High-cost Mud box (tag 2) blocking the direct center route.
	boxes := [1]rc.Area_Box{{
		bmin = {-2, -1, -2.5},
		bmax = {2, 2, 2.5},
		area = rc.tag_to_recast_area(2),
	}}

	cfg := rc.config_default({-8, -1, -6}, {8, 4, 6})
	cfg.tile_size = 0

	nm: rc.Nav_Mesh
	defer rc.nav_mesh_destroy(&nm)
	testing.expect(t, rc.nav_mesh_build(&nm, cfg, tris[:], boxes[:]))

	filter := rc.query_filter_default()
	filter.tag_penalties[2] = 10.0

	ext := [3]f32{2, 2, 2}
	sref, spt, sok := rc.nav_mesh_find_nearest_poly(&nm, {-6, 0, 0}, ext, filter)
	eref, ept, eok := rc.nav_mesh_find_nearest_poly(&nm, {6, 0, 0}, ext, filter)
	testing.expect(t, sok && eok)

	corridor := make([dynamic]rc.Corridor_Step, context.temp_allocator)
	status, _ := rc.nav_mesh_find_corridor(&nm, sref, eref, spt, ept, filter, &corridor)
	testing.expect_value(t, status, rc.Query_Status.Complete)

	// None of the corridor polygons should be tag 2 (Mud) when penalty is high.
	for step in corridor {
		poly := nm.tiles[step.ref.tile].polys[step.ref.poly]
		testing.expect(t, poly.area != 2, "high penalty should detour around Mud area polygons")
	}

	// With penalty = 0, crossing directly through Mud should produce a straight 2-waypoint funnel path (no turns/circling).
	zero_filter := rc.query_filter_default()
	corridor_zero := make([dynamic]rc.Corridor_Step, context.temp_allocator)
	zstatus, _ := rc.nav_mesh_find_corridor(&nm, sref, eref, spt, ept, zero_filter, &corridor_zero)
	testing.expect_value(t, zstatus, rc.Query_Status.Complete)
	wps := make([dynamic][3]f32, context.temp_allocator)
	spans := make([dynamic]rc.Straight_Link_Span, context.temp_allocator)
	rc.nav_mesh_find_straight_path(&nm, spt, ept, corridor_zero[:], &wps, &spans)
	testing.expect_value(t, len(wps), 2)
}

@(test)
test_recast_navgraph_asset_roundtrip :: proc(t: ^testing.T) {
	tris := make([dynamic]rc.Triangle, context.temp_allocator)
	_rc_quad_xz(&tris, -10, 10, -6, 6, 0.0)
	_rc_box(&tris, {0, 1.5, 0}, {1.0, 1.5, 2.5})

	cfg := rc.config_default({-10, -1, -6}, {10, 4, 6})
	cfg.tile_size = 24

	nm: rc.Nav_Mesh
	defer rc.nav_mesh_destroy(&nm)
	testing.expect(t, rc.nav_mesh_build(&nm, cfg, tris[:]))
	orig_polys := rc.nav_mesh_poly_count(&nm)
	testing.expect(t, orig_polys > 0)

	tmp_path := "/tmp/moonhug_test_recast.navgraph"
	defer os.remove(tmp_path)
	testing.expect(t, nav.nav_graph_asset_save_recast_file(tmp_path, &nm), "save Recast .navgraph")

	loaded: rc.Nav_Mesh
	defer rc.nav_mesh_destroy(&loaded)
	testing.expect(t, nav.nav_graph_asset_load_recast_file(tmp_path, &loaded), "load Recast .navgraph")
	testing.expect_value(t, loaded.tiles_x, nm.tiles_x)
	testing.expect_value(t, loaded.tiles_z, nm.tiles_z)
	testing.expect_value(t, rc.nav_mesh_poly_count(&loaded), orig_polys)

	filter := rc.query_filter_default()
	ext := [3]f32{2, 2, 2}
	sref, spt, sok := rc.nav_mesh_find_nearest_poly(&loaded, {-7, 0, 0}, ext, filter)
	eref, ept, eok := rc.nav_mesh_find_nearest_poly(&loaded, {7, 0, 0}, ext, filter)
	testing.expect(t, sok && eok)

	corridor := make([dynamic]rc.Corridor_Step, context.temp_allocator)
	status, _ := rc.nav_mesh_find_corridor(&loaded, sref, eref, spt, ept, filter, &corridor)
	testing.expect_value(t, status, rc.Query_Status.Complete)
}

@(test)
test_nav_agent_climbs_recast_ramp :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc, "")
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	tris := make([dynamic]rc.Triangle, context.temp_allocator)
	// Ground floor at Y = 0
	_rc_quad_xz(&tris, -10, 10, -5, 5, 0.0)
	// Walkable ramp from X = -4 (Y = 0) up to X = 2 (Y = 3.0)
	r0 := [3]f32{-4.0, 0.0, -2.0}
	r1 := [3]f32{2.0, 3.0, -2.0}
	r2 := [3]f32{2.0, 3.0, 2.0}
	r3 := [3]f32{-4.0, 0.0, 2.0}
	append(&tris, rc.Triangle{a = r0, b = r2, c = r1})
	append(&tris, rc.Triangle{a = r0, b = r3, c = r2})
	// Upper deck at Y = 3.0 overlapping ground floor
	_rc_quad_xz(&tris, 2.0, 10.0, -2.0, 2.0, 3.0)

	surf_tH := engine.transform_new("RecastSurface")
	_, surf_raw := engine.transform_add_comp(surf_tH, .NavSurface)
	surf := cast(^nav.NavSurface)surf_raw
	nav.type_reset_NavSurface(surf)
	surf.enabled = true
	rcfg: nav.NavGraph_Recast
	nav.type_reset_NavGraph_Recast(&rcfg)
	surf.graph = rcfg

	cfg := rc.config_default({-10, -1, -5}, {10, 6, 5})
	cfg.tile_size = 0
	testing.expect(t, rc.nav_mesh_build(&surf.navmesh, cfg, tris[:]))
	surf.baked = true

	agent_tH := engine.transform_new("RecastAgent")
	start := [3]f32{-7.0, 0.0, 0.0}
	goal := [3]f32{7.0, 3.0, 0.0}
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
	ag.stopping_distance = 0.35
	ag.repath_interval = 0

	testing.expect(t, nav.nav_agent_set_destination(ag, goal), "agent should find path up ramp onto upper deck")
	testing.expect(t, nav.nav_agent_has_path(ag))

	dt :: f32(1.0 / 60.0)
	for _ in 0 ..< 600 {
		nav.comp_update_NavAgent(dt, ag)
		if ag.reached_destination do break
	}

	testing.expect(t, ag.reached_destination, "agent should climb ramp and reach upper deck")
	end_pos := engine.transform_world(agent_tH).position
	testing.expect(t, end_pos.y >= 2.5, "agent should be elevated on upper deck (Y ~ 3.0)")
	dx := end_pos.x - goal.x
	dz := end_pos.z - goal.z
	testing.expect(t, dx * dx + dz * dz <= 0.5 * 0.5, "agent should stop near upper deck goal")
}
