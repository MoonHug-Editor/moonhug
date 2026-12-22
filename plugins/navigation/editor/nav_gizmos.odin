package navigation_editor

// Scene-view overlay gizmos for `plugins/navigation`:
// - Draws `NavSurface`'s bounding volume box.
// - Draws baked `Grid_Graph` cells: green (or tag-colored) walkable quads and
//   optional red blocked quads so the user can visually verify every bake.

import "moonhug:editor/handles"
import "moonhug:libs/gizmos"
import "moonhug:packages/engine"
import nav "moonhug:packages/navigation"

SURFACE_BOUNDS_COLOR :: [4]f32{0.35, 0.72, 0.95, 0.65}
CELL_BLOCKED_COLOR   :: [4]f32{0.90, 0.25, 0.22, 0.26}
CELL_WIRE_COLOR      :: [4]f32{0.15, 0.85, 0.45, 0.45}

@(private = "file")
_tag_color :: proc(tag: u8) -> [4]f32 {
	palette := [8][4]f32{
		{0.20, 0.82, 0.42, 0.34}, // 0: Default walkable (green)
		{0.25, 0.65, 0.95, 0.36}, // 1: Water / Road (blue)
		{0.85, 0.60, 0.22, 0.36}, // 2: Mud / Rough (amber)
		{0.75, 0.38, 0.90, 0.36}, // 3: Special (purple)
		{0.92, 0.85, 0.25, 0.36}, // 4: Sand (yellow)
		{0.30, 0.85, 0.82, 0.36}, // 5: Ice (cyan)
		{0.92, 0.48, 0.65, 0.36}, // 6: Hazard (pink)
		{0.65, 0.82, 0.30, 0.36}, // 7: Grass (lime)
	}
	return palette[int(tag) % len(palette)]
}

@(comp_on_draw_gizmos={component=NavSurface})
comp_on_draw_gizmos_NavSurface :: proc(s: ^nav.NavSurface, ctx: handles.Gizmo_Context) {
	if .In_Selection not_in ctx.state do return

	center := engine.transform_world(engine.Transform_Handle(s.owner)).position
	gizmos.in_world_space()
	gizmos.with_color(SURFACE_BOUNDS_COLOR)
	gizmos.wire_box(center, s.size)

	if !s.show_overlay || !s.baked do return
	g := &s.grid
	if g.width <= 0 || g.height <= 0 || len(g.cells) == 0 do return

	inset := g.cell_size * 0.46
	lift :: f32(0.03)

	for gy in 0 ..< g.height {
		for gx in 0 ..< g.width {
			cell, ok := nav.grid_cell_get(g, gx, gy)
			if !ok do continue
			if !cell.walkable && !s.show_blocked do continue

			c := nav.grid_cell_center(g, gx, gy)
			corners: [4][3]f32
			switch g.plane {
			case .XZ_3D:
				y := c.y + lift
				corners = {
					{c.x - inset, y, c.z - inset},
					{c.x + inset, y, c.z - inset},
					{c.x + inset, y, c.z + inset},
					{c.x - inset, y, c.z + inset},
				}
			case .XY_2D:
				z := c.z + lift
				corners = {
					{c.x - inset, c.y - inset, z},
					{c.x + inset, c.y - inset, z},
					{c.x + inset, c.y + inset, z},
					{c.x - inset, c.y + inset, z},
				}
			}

			if cell.walkable {
				gizmos.with_color(_tag_color(cell.tag))
				gizmos.solid_quad(corners)
				gizmos.with_color(CELL_WIRE_COLOR)
				gizmos.wire_quad(corners)
			} else {
				gizmos.with_color(CELL_BLOCKED_COLOR)
				gizmos.solid_quad(corners)
			}
		}
	}
}
