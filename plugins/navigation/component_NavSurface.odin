package navigation

// `NavSurface`: defines a navigation volume and bakes a `Grid_Graph` (and later
// a tiled 3D Recast NavMesh) from scene geometry collected via `@(nav_geometry_collector)`.

import "core:encoding/uuid"
import "moonhug:libs/log"
import engine "moonhug:packages/engine"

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
	cell_size:         f32 `decor:min(0.1) decor:tooltip(desc="Width of each grid cell in world units.")`,
	agent_radius:      f32 `decor:min(0) decor:tooltip(desc="Clearance radius around obstacles for agents.")`,
	agent_height:      f32 `show_if:"plane=XZ_3D" decor:min(0.1) decor:tooltip(desc="Minimum vertical headroom required above walkable floors.")`,
	max_slope_deg:     f32 `show_if:"plane=XZ_3D" decor:range(0, 89) decor:tooltip(desc="Maximum walkable floor slope angle in degrees.")`,
	step_height:       f32 `show_if:"plane=XZ_3D" decor:min(0) decor:tooltip(desc="Maximum vertical step an agent can climb over without being blocked.")`,
	show_overlay:      bool `decor:header(text="Overlay") decor:tooltip(desc="Draw the baked navigation overlay in the Scene window when selected.")`,
	show_blocked:      bool `show_if:"show_overlay=true" decor:tooltip(desc="Also draw blocked (non-walkable) cells in red.")`,

	// Edit-mode Path Test tool (drag Start/End handles in Scene window with the Handles tool).
	test_path:         bool `decor:header(text="Path Test") decor:tooltip(desc="Show draggable Start/End handles in the Scene window (use the Handles tool) to test live A* pathfinding and modifiers.")`,
	test_start:        [3]f32 `show_if:"test_path=true" decor:tooltip(desc="Start position for the edit-mode Path Test.")`,
	test_end:          [3]f32 `show_if:"test_path=true" decor:tooltip(desc="End position for the edit-mode Path Test.")`,
	test_simplify:     bool `show_if:"test_path=true" decor:tooltip(desc="Run Raycast Simplify modifier on the test path.")`,
	test_smooth:       bool `show_if:"test_path=true" decor:tooltip(desc="Run Smooth modifier on the test path.")`,
	test_penalty_tag:  u8 `show_if:"test_path=true" decor:range(0, 31) decor:tooltip(desc="Tag index (0..31) to apply test_penalty_cost to (e.g. tag 2 for Mud).")`,
	test_penalty_cost: f32 `show_if:"test_path=true" decor:min(0) decor:tooltip(desc="Extra cost multiplier on test_penalty_tag cells (0 = no penalty, 5 = strong detour).")`,

	grid:              Grid_Graph `json:"-" inspect:"-"`,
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
	s.agent_radius = 0.4
	s.agent_height = 1.8
	s.max_slope_deg = 45.0
	s.step_height = 0.4
	s.show_overlay = true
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
	engine.comp_zero(s)
}

// Loads baked graph data from `s.graph_asset` if assigned.
nav_surface_load_asset :: proc(s: ^NavSurface) -> bool {
	if s == nil || engine.asset_guid_is_empty(s.graph_asset) do return false
	a, ok := engine.asset_load_as(s.graph_asset, Nav_Graph_Asset)
	if !ok do return false
	defer type_cleanup_Nav_Graph_Asset(&a)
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

nav_surface_clear :: proc(s: ^NavSurface) {
	if s == nil do return
	grid_graph_destroy(&s.grid)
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
