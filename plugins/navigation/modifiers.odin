package navigation

// Built-in `@(nav_path_modifier)` steps:
// - order 10: Raycast Simplify — removes redundant grid waypoints whenever a
//   straight line stays on passable cells of equal or lower penalty.
// - order 20: Smooth — Chaikin corner-cutting subdivision constrained to
//   passable cells so curves never clip into walls.

import "core:math"
import "core:math/linalg"

// Checks whether the corridor `a -> b` stays strictly on passable cells with
// penalty <= `max_penalty`, without corner-cutting or grazing blocked obstacles.
@(private = "file")
_grid_line_of_sight :: proc(g: ^Grid_Graph, a, b: [3]f32, filter: Path_Filter, max_penalty: f32) -> bool {
	if g == nil || g.cell_size <= 0 do return false
	d := b - a
	dist := linalg.length(d)
	if dist < 1e-5 do return true

	// Perpendicular vector in the grid plane for corridor thickness check.
	perp: [3]f32
	if g.plane == .XZ_3D {
		len2 := math.sqrt(d.x * d.x + d.z * d.z)
		if len2 > 1e-5 do perp = {-d.z / len2, 0, d.x / len2}
	} else {
		len2 := math.sqrt(d.x * d.x + d.y * d.y)
		if len2 > 1e-5 do perp = {-d.y / len2, d.x / len2, 0}
	}
	margin := g.cell_size * 0.28

	check_pt :: proc(g: ^Grid_Graph, p: [3]f32, filter: Path_Filter, max_penalty: f32) -> (gx, gy: i32, ok: bool) {
		gx, gy, ok = grid_world_to_cell(g, p)
		if !ok do return 0, 0, false
		c, cok := grid_cell_get(g, gx, gy)
		if !cok || !grid_cell_passable(c, filter) do return 0, 0, false
		if filter.tag_penalties[c.tag & 31] > max_penalty + 1e-4 do return 0, 0, false
		return gx, gy, true
	}

	step := max(g.cell_size * 0.15, f32(0.05))
	steps := max(int(math.ceil(dist / step)), 1)
	prev_x, prev_y: i32
	has_prev := false

	for i in 0 ..= steps {
		t := f32(i) / f32(steps)
		p := linalg.lerp(a, b, t)
		gx, gy, ok := check_pt(g, p, filter, max_penalty)
		if !ok do return false

		// Check left/right corridor edges so the line never grazes an obstacle wall.
		if _, _, lok := check_pt(g, p + perp * margin, filter, max_penalty); !lok do return false
		if _, _, rok := check_pt(g, p - perp * margin, filter, max_penalty); !rok do return false

		// Supercover corner-cut guard on square grids: if both X and Y changed,
		// both orthogonal bridge cells must also be passable.
		if has_prev && g.layout == .Square && gx != prev_x && gy != prev_y {
			c1, ok1 := grid_cell_get(g, gx, prev_y)
			c2, ok2 := grid_cell_get(g, prev_x, gy)
			if !ok1 || !ok2 || !grid_cell_passable(c1, filter) || !grid_cell_passable(c2, filter) do return false
			if filter.tag_penalties[c1.tag & 31] > max_penalty + 1e-4 ||
			   filter.tag_penalties[c2.tag & 31] > max_penalty + 1e-4 {
				return false
			}
		}
		prev_x, prev_y = gx, gy
		has_prev = true
	}
	return true
}

@(nav_path_modifier={order=10})
nav_modifier_raycast_simplify :: proc(result: ^Path_Result) {
	if result == nil || !result.do_simplify || result.grid == nil do return
	if len(result.waypoints) <= 2 do return

	g := result.grid
	filter := result.filter
	pts := result.waypoints[:]

	out := make([dynamic][3]f32, 0, len(pts), context.temp_allocator)
	append(&out, pts[0])

	anchor := 0
	for anchor < len(pts) - 1 {
		// Greedily pick the farthest visible waypoint from `anchor`.
		far := anchor + 1
		// Use max penalty along the original sub-path so we don't shortcut through Mud.
		max_pen := f32(0)
		if ax, ay, aok := grid_world_to_cell(g, pts[anchor]); aok {
			if ac, cok := grid_cell_get(g, ax, ay); cok {
				max_pen = max(max_pen, filter.tag_penalties[ac.tag & 31])
			}
		}
		for cand := len(pts) - 1; cand > anchor + 1; cand -= 1 {
			cand_pen := max_pen
			if cx, cy, cok := grid_world_to_cell(g, pts[cand]); cok {
				if cc, ccok := grid_cell_get(g, cx, cy); ccok {
					cand_pen = max(cand_pen, filter.tag_penalties[cc.tag & 31])
				}
			}
			if _grid_line_of_sight(g, pts[anchor], pts[cand], filter, cand_pen) {
				far = cand
				break
			}
		}
		append(&out, pts[far])
		anchor = far
	}

	clear(&result.waypoints)
	for p in out do append(&result.waypoints, p)
}

@(nav_path_modifier={order=20})
nav_modifier_smooth :: proc(result: ^Path_Result) {
	if result == nil || !result.do_smooth || result.grid == nil do return
	if len(result.waypoints) <= 2 do return

	g := result.grid
	filter := result.filter

	// Two Chaikin corner-cutting passes, clamping any point that would enter a blocked cell.
	for _ in 0 ..< 2 {
		n := len(result.waypoints)
		if n <= 2 do break
		next := make([dynamic][3]f32, 0, n * 2, context.temp_allocator)
		append(&next, result.waypoints[0])
		for i in 0 ..< n - 1 {
			a := result.waypoints[i]
			b := result.waypoints[i + 1]
			q := linalg.lerp(a, b, f32(0.25))
			r := linalg.lerp(a, b, f32(0.75))
			if qx, qy, qok := grid_world_to_cell(g, q); qok {
				if qc, cok := grid_cell_get(g, qx, qy); cok && grid_cell_passable(qc, filter) {
					if g.plane == .XZ_3D do q.y = qc.elevation
					append(&next, q)
				}
			}
			if rx, ry, rok := grid_world_to_cell(g, r); rok {
				if rc, cok := grid_cell_get(g, rx, ry); cok && grid_cell_passable(rc, filter) {
					if g.plane == .XZ_3D do r.y = rc.elevation
					append(&next, r)
				}
			}
		}
		append(&next, result.waypoints[n - 1])
		clear(&result.waypoints)
		for p in next do append(&result.waypoints, p)
	}
}
