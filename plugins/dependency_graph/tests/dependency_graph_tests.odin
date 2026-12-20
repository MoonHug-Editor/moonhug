package dependency_graph_tests

import "core:encoding/uuid"
import "core:testing"
import "moonhug:editor/builder"
import "moonhug:editor/inspector"
import dg "moonhug:packages/dependency_graph/editor"

@(test)
test_graph_layout_three_zones :: proc(t: ^testing.T) {
	g: dg.Dep_Graph
	defer dg.graph_destroy(&g)

	n_left := dg.graph_add_node(&g, "sample", "sample", "", "plugin", -1, dg.COL_USED_BY)
	n_center := dg.graph_add_node(&g, "physics2d", "physics2d", "", "plugin", 0, dg.COL_CENTER)
	n_right_a := dg.graph_add_node(&g, "engine", "engine", "", "plugin", 1, dg.COL_USES)
	n_right_b := dg.graph_add_node(&g, "sprites", "sprites", "", "plugin", 1, dg.COL_USES)
	dg.graph_add_edge(&g, n_left, n_center, .Compile)
	dg.graph_add_edge(&g, n_center, n_right_a, .Compile)
	dg.graph_add_edge(&g, n_center, n_right_b, .Content)

	dg.graph_layout(&g)
	testing.expect(t, g.has_bounds, "layout should compute bounds")
	testing.expect(t, g.nodes[n_left].pos.x < g.nodes[n_center].pos.x, "Used-by node should be left of center")
	testing.expect(t, g.nodes[n_center].pos.x == 0, "Center node should sit at X=0")
	testing.expect(t, g.nodes[n_right_a].pos.x > g.nodes[n_center].pos.x, "Uses node should be right of center")
	testing.expect(t, g.nodes[n_right_a].pos.x == g.nodes[n_right_b].pos.x, "Same layer shares X")
	testing.expect(t, g.nodes[n_right_a].pos.y != g.nodes[n_right_b].pos.y, "Nodes in same layer must not overlap")
}

@(test)
test_plugin_graph_bfs_and_tests_filter :: proc(t: ^testing.T) {
	deps := []inspector.Plugin_Dep{
		{plugin = "app", needs = "physics2d", compile = true},
		{plugin = "physics2d", needs = "engine", compile = true},
		{plugin = "physics2d", needs = "sprites", content = true},
		{plugin = "physics2d", needs = "test_only_pkg", tests = true},
		{plugin = "engine", needs = "core_ext", compile = true},
	}

	// Without tests, depth=1: should include app (-1), physics2d (0), engine (+1), sprites (+1), NOT core_ext or test_only_pkg.
	g1 := dg.build_plugin_graph("physics2d", 1, false, deps)
	defer dg.graph_destroy(&g1)
	testing.expect_value(t, len(g1.nodes), 4)
	testing.expect_value(t, len(g1.edges), 3)

	// With tests, depth=2: should include test_only_pkg and core_ext too (6 nodes).
	g2 := dg.build_plugin_graph("physics2d", 2, true, deps)
	defer dg.graph_destroy(&g2)
	testing.expect_value(t, len(g2.nodes), 6)
	testing.expect_value(t, len(g2.edges), 5)
}

@(test)
test_report_graph_and_diff :: proc(t: ^testing.T) {
	deps := []inspector.Plugin_Dep{
		{plugin = "game", needs = "physics2d", compile = true},
		{plugin = "physics2d", needs = "engine", compile = true},
	}
	a := builder.Build_Report{
		name         = "game:web",
		target       = "web",
		optimization = "speed",
		totals       = {total = 3_000_000, binary = 2_500_000, wasm_gzip = 900_000, data = 500_000},
		plugins      = {{name = "game", why = "start scene"}, {name = "physics2d", why = "used by game"}, {name = "engine", why = "used by physics2d"}},
		files        = {
			{path = "index.wasm", size = 2_500_000},
			{path = "a.bin", asset = "packages/physics2d/assets/a.asset", size = 100_000},
		},
	}
	b := builder.Build_Report{
		name         = "game:web",
		target       = "web",
		optimization = "speed",
		totals       = {total = 2_850_000, binary = 2_400_000, wasm_gzip = 860_000, data = 450_000},
		plugins      = {{name = "game", why = "start scene"}, {name = "engine", why = "used by game"}, {name = "tween", why = "used by game"}},
		files        = {
			{path = "index.wasm", size = 2_400_000},
			{path = "b.bin", asset = "packages/tween/assets/b.asset", size = 50_000},
		},
	}

	rg := dg.build_report_graph(&a, deps)
	defer dg.graph_destroy(&rg)
	testing.expect_value(t, len(rg.nodes), 3)
	testing.expect_value(t, len(rg.edges), 2)

	diff := dg.compute_report_diff(&a, &b)
	defer dg.report_diff_destroy(&diff)
	testing.expect_value(t, diff.total_delta, i64(-150_000))
	testing.expect_value(t, diff.binary_delta, i64(-100_000))
	testing.expect_value(t, diff.wasm_gzip_delta, i64(-40_000))
	testing.expect_value(t, len(diff.added_plugins), 1)
	testing.expect_value(t, diff.added_plugins[0], "tween")
	testing.expect_value(t, len(diff.removed_plugins), 1)
	testing.expect_value(t, diff.removed_plugins[0], "physics2d")
	testing.expect_value(t, len(diff.file_deltas), 3)
}

@(test)
test_extract_uuids_from_text :: proc(t: ^testing.T) {
	src := `{"a": "045643aa-2c30-4146-8589-b130f5b9787f", "dup": "045643aa-2c30-4146-8589-b130f5b9787f", "bad": "045643aa-2c30-4146-8589-b130f5b9787fz", "b": "1e2d0da1-9df6-4668-9f86-f76351378394"}`
	out := make([dynamic]uuid.Identifier, context.temp_allocator)
	dg.extract_uuids_from_text(src, &out)
	testing.expect_value(t, len(out), 2)
}

@(test)
test_graph_transitive_reduce :: proc(t: ^testing.T) {
	g: dg.Dep_Graph
	defer dg.graph_destroy(&g)

	a := dg.graph_add_node(&g, "app", "app", "", "plugin", 0, dg.COL_CENTER)
	b := dg.graph_add_node(&g, "physics2d", "physics2d", "", "plugin", 1, dg.COL_USES)
	c := dg.graph_add_node(&g, "engine", "engine", "", "plugin", 2, dg.COL_USES)
	dg.graph_add_edge(&g, a, b, .Compile)
	dg.graph_add_edge(&g, b, c, .Compile)
	dg.graph_add_edge(&g, a, c, .Compile) // redundant shortcut

	dg.graph_transitive_reduce(&g)
	testing.expect_value(t, len(g.edges), 2)
	for e in g.edges {
		testing.expect(t, !(e.from == a && e.to == c), "redundant shortcut edge a->c should be removed")
	}
}

@(test)
test_graph_apply_filters_preserves_positions :: proc(t: ^testing.T) {
	deps := []inspector.Plugin_Dep{
		{plugin = "app", needs = "physics2d", compile = true},
		{plugin = "app", needs = "engine", compile = true}, // redundant shortcut via physics2d
		{plugin = "physics2d", needs = "engine", compile = true},
		{plugin = "physics2d", needs = "test_only_pkg", tests = true},
		{plugin = "engine", needs = "deep_pkg", compile = true},
	}

	g := dg.build_plugin_graph("app", 4, true, deps, hide_engine = false, minimal = false)
	defer dg.graph_destroy(&g)

	// Snapshot initial frozen positions.
	orig_pos := make([][2]f32, len(g.nodes), context.temp_allocator)
	for n, i in g.nodes do orig_pos[i] = n.pos

	// Toggle Depth=1, Minimal=true, Hide engine=true, Tests=false.
	dg.graph_apply_filters(&g, 1, true, true, false)

	// Positions must remain completely unchanged.
	for n, i in g.nodes {
		testing.expect_value(t, n.pos, orig_pos[i])
	}

	// Verify visibility of specific nodes.
	for n in g.nodes {
		switch n.id {
		case "app", "physics2d": testing.expect(t, !n.hidden, "app and physics2d should stay visible")
		case "engine":           testing.expect(t, n.hidden, "engine should be hidden when hide_engine=true")
		case "test_only_pkg":    testing.expect(t, n.hidden, "test_only_pkg should be hidden when show_tests=false")
		case "deep_pkg":         testing.expect(t, n.hidden, "deep_pkg should be hidden at depth=1")
		}
	}

	// Toggle Minimal on/off with all nodes visible: shortcut app -> engine hides/unhides in place.
	dg.graph_apply_filters(&g, 4, true, false, true)
	for e in g.edges {
		if g.nodes[e.from].id == "app" && g.nodes[e.to].id == "engine" {
			testing.expect(t, e.redundant && e.hidden, "app->engine shortcut should be hidden when minimal=true")
		}
	}
	dg.graph_apply_filters(&g, 4, false, false, true)
	for e in g.edges {
		if g.nodes[e.from].id == "app" && g.nodes[e.to].id == "engine" {
			testing.expect(t, !e.hidden, "app->engine shortcut should reappear when minimal=false")
		}
	}
}

@(test)
test_graph_cycle_does_not_blow_up_layers :: proc(t: ^testing.T) {
	g: dg.Dep_Graph
	defer dg.graph_destroy(&g)

	enemy := dg.graph_add_node(&g, "enemy.scene", "enemy.scene", "", "asset", 0, dg.COL_CENTER)
	level_a := dg.graph_add_node(&g, "level_a.scene", "level_a.scene", "", "asset", -1, dg.COL_USED_BY)
	level_b := dg.graph_add_node(&g, "level_b.scene", "level_b.scene", "", "asset", -1, dg.COL_USED_BY)
	g.center_idx = enemy

	// Mutual cycle level_a <-> level_b, both referencing enemy.
	dg.graph_add_edge(&g, level_a, enemy, .Asset)
	dg.graph_add_edge(&g, level_b, enemy, .Asset)
	dg.graph_add_edge(&g, level_a, level_b, .Asset)
	dg.graph_add_edge(&g, level_b, level_a, .Asset)

	dg.graph_mark_redundant_edges(&g)

	testing.expect_value(t, g.nodes[level_a].layer, -1)
	testing.expect_value(t, g.nodes[level_b].layer, -1)
	// Neither direct edge to enemy should be falsely dropped by the cycle.
	for e in g.edges {
		if e.to == enemy {
			testing.expect(t, !e.redundant, "direct edge from cyclic pair to center must stay non-redundant")
		}
	}
}
