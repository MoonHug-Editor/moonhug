package navigation

// `NavSurface`: defines a navigation volume and bakes a `Grid_Graph` (and later
// a tiled 3D Recast NavMesh) from scene geometry collected via `@(nav_geometry_collector)`.

import "moonhug:libs/log"
import engine "moonhug:packages/engine"

@(component={max=16, menu="Navigation/NavSurface", icon="MAP"})
@(typ_guid={guid = "6a4d82f1-9e3c-4b75-8120-5f7c3d9a2e41"})
NavSurface :: struct {
	using base:        engine.CompData `inspect:"-"`,
	graph_kind:        Nav_Graph_Kind `decor:tooltip(desc="Graph type built for this surface (Grid in M1; Recast and Point in later milestones).")`,
	plane:             Nav_Plane `show_if:"graph_kind=Grid" decor:tooltip(desc="XZ_3D for 3D ground levels; XY_2D for 2D top-down/side levels.")`,
	render_layer_mask: u32 `decor:layers(domain="render") decor:tooltip(desc="Which object render layers contribute geometry to this bake.")`,
	size:              [3]f32 `decor:tooltip(desc="World-space baking volume size centered on this object's Transform.")`,
	cell_size:         f32 `decor:min(0.1) decor:tooltip(desc="Width of each grid cell in world units.")`,
	agent_radius:      f32 `decor:min(0) decor:tooltip(desc="Clearance radius around obstacles for agents.")`,
	agent_height:      f32 `show_if:"plane=XZ_3D" decor:min(0.1) decor:tooltip(desc="Minimum vertical headroom required above walkable floors.")`,
	max_slope_deg:     f32 `show_if:"plane=XZ_3D" decor:range(0, 89) decor:tooltip(desc="Maximum walkable floor slope angle in degrees.")`,
	step_height:       f32 `show_if:"plane=XZ_3D" decor:min(0) decor:tooltip(desc="Maximum vertical step an agent can climb over without being blocked.")`,
	show_overlay:      bool `decor:tooltip(desc="Draw the baked navigation overlay in the Scene window when selected.")`,
	show_blocked:      bool `show_if:"show_overlay=true" decor:tooltip(desc="Also draw blocked (non-walkable) cells in red.")`,

	grid:              Grid_Graph `json:"-" inspect:"-"`,
	baked:             bool `json:"-" inspect:"-"`,
}

type_reset_NavSurface :: proc(s: ^NavSurface) {
	s.graph_kind = .Grid
	s.plane = .XZ_3D
	s.render_layer_mask = ~u32(0)
	s.size = {20, 10, 20}
	s.cell_size = 1.0
	s.agent_radius = 0.4
	s.agent_height = 1.8
	s.max_slope_deg = 45.0
	s.step_height = 0.4
	s.show_overlay = true
	s.show_blocked = true
	s.baked = false
}

type_cleanup_NavSurface :: proc(s: ^NavSurface) {
	grid_graph_destroy(&s.grid)
	engine.comp_zero(s)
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
		center        = center,
		size          = s.size,
		cell_size     = s.cell_size,
		agent_radius  = s.agent_radius,
		agent_height  = s.agent_height,
		max_slope_deg = s.max_slope_deg,
		step_height   = s.step_height,
	}
	grid_graph_build_from_triangles(&s.grid, cfg, tris[:])
	s.baked = true
	walkable, blocked := grid_walkable_count(&s.grid)
	log.infof("[Navigation] Baked %dx%d grid (%d tris): %d walkable, %d blocked",
		s.grid.width, s.grid.height, len(tris), walkable, blocked)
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
