package navigation

// Built-in `@(nav_path_modifier)` steps:
// - order 10: Raycast Simplify — removes redundant grid waypoints whenever a
//   straight line stays on passable cells of equal or lower penalty.
// - order 20: Smooth — Chaikin corner-cutting subdivision constrained to
//   passable cells so curves never clip into walls.

import "core:math"
import "core:math/linalg"

// Checks whether the corridor `a -> b` stays strictly on passable cells with
// penalty <= `max_penalty`, without corner-cutting, grazing blocked obstacles,
// or stepping across elevation cliffs larger than `step_height`.
@(private = "file")
_grid_line_of_sight :: proc(
	g: ^Grid_Graph,
	a, b: [3]f32,
	filter: Path_Filter,
	max_penalty: f32,
	step_height: f32,
) -> bool {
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

	check_pt :: proc(
		g: ^Grid_Graph,
		p: [3]f32,
		filter: Path_Filter,
		max_penalty: f32,
		ref_elev: f32,
		has_ref_elev: bool,
		step_height: f32,
	) -> (gx, gy: i32, elev: f32, ok: bool) {
		gx, gy, ok = grid_world_to_cell(g, p)
		if !ok do return 0, 0, 0, false
		c, cok := grid_cell_get(g, gx, gy)
		if !cok || !grid_cell_passable(c, filter) do return 0, 0, 0, false
		if filter.tag_penalties[c.tag & 31] > max_penalty + 1e-4 do return 0, 0, 0, false
		if g.plane == .XZ_3D && has_ref_elev && abs(c.elevation - ref_elev) > step_height + 1e-4 {
			return 0, 0, 0, false
		}
		return gx, gy, c.elevation, true
	}

	step := max(g.cell_size * 0.15, f32(0.05))
	steps := max(int(math.ceil(dist / step)), 1)
	prev_x, prev_y: i32
	prev_elev := a.y
	has_prev := false

	for i in 0 ..= steps {
		t := f32(i) / f32(steps)
		p := linalg.lerp(a, b, t)
		gx, gy, elev, ok := check_pt(g, p, filter, max_penalty, prev_elev, has_prev, step_height)
		if !ok do return false

		// Check left/right corridor edges so the line never grazes an obstacle wall or cliff.
		if _, _, _, lok := check_pt(g, p + perp * margin, filter, max_penalty, elev, true, step_height); !lok do return false
		if _, _, _, rok := check_pt(g, p - perp * margin, filter, max_penalty, elev, true, step_height); !rok do return false

		// Supercover corner-cut guard on square grids: if both X and Y changed,
		// both orthogonal bridge cells must also be passable and within step_height.
		if has_prev && g.layout == .Square && gx != prev_x && gy != prev_y {
			c1, ok1 := grid_cell_get(g, gx, prev_y)
			c2, ok2 := grid_cell_get(g, prev_x, gy)
			if !ok1 || !ok2 || !grid_cell_passable(c1, filter) || !grid_cell_passable(c2, filter) do return false
			if filter.tag_penalties[c1.tag & 31] > max_penalty + 1e-4 ||
			   filter.tag_penalties[c2.tag & 31] > max_penalty + 1e-4 {
				return false
			}
			if g.plane == .XZ_3D &&
			   (abs(c1.elevation - prev_elev) > step_height + 1e-4 ||
			    abs(c2.elevation - prev_elev) > step_height + 1e-4) {
				return false
			}
		}
		prev_x, prev_y = gx, gy
		prev_elev = elev
		has_prev = true
	}
	return true
}

@(private = "file")
_find_link_span_at :: proc(spans: []Path_Link_Span, wp_idx: int) -> (Path_Link_Span, bool) {
	for sp in spans {
		if sp.waypoint_index == wp_idx do return sp, true
	}
	return {}, false
}

@(private = "file")
_range_crosses_link :: proc(spans: []Path_Link_Span, lo, hi: int) -> bool {
	for sp in spans {
		if sp.waypoint_index >= lo && sp.waypoint_index < hi do return true
	}
	return false
}

@(private = "file")
_waypoint_touches_link :: proc(spans: []Path_Link_Span, wp_idx: int) -> bool {
	for sp in spans {
		if wp_idx == sp.waypoint_index || wp_idx == sp.waypoint_index + 1 do return true
	}
	return false
}

@(nav_path_modifier={order=10})
nav_modifier_raycast_simplify :: proc(result: ^Path_Result) {
	if result == nil || !result.do_simplify || result.grid == nil do return
	if len(result.waypoints) <= 2 do return

	g := result.grid
	filter := result.filter
	step_h := result.step_height
	pts := result.waypoints[:]
	old_spans := result.link_spans[:]

	out := make([dynamic][3]f32, 0, len(pts), context.temp_allocator)
	new_spans := make([dynamic]Path_Link_Span, 0, len(old_spans), context.temp_allocator)
	append(&out, pts[0])

	anchor := 0
	for anchor < len(pts) - 1 {
		// Preserve off-mesh link segments verbatim (never simplify across a jump/drop/teleport).
		if sp, is_link := _find_link_span_at(old_spans, anchor); is_link {
			sp.waypoint_index = len(out) - 1
			append(&new_spans, sp)
			append(&out, pts[anchor + 1])
			anchor += 1
			continue
		}

		// Greedily pick the farthest visible waypoint from `anchor` without crossing any link.
		far := anchor + 1
		max_pen := f32(0)
		if ax, ay, aok := grid_world_to_cell(g, pts[anchor]); aok {
			if ac, cok := grid_cell_get(g, ax, ay); cok {
				max_pen = max(max_pen, filter.tag_penalties[ac.tag & 31])
			}
		}
		for cand := len(pts) - 1; cand > anchor + 1; cand -= 1 {
			if _range_crosses_link(old_spans, anchor, cand) do continue
			cand_pen := max_pen
			if cx, cy, cok := grid_world_to_cell(g, pts[cand]); cok {
				if cc, ccok := grid_cell_get(g, cx, cy); ccok {
					cand_pen = max(cand_pen, filter.tag_penalties[cc.tag & 31])
				}
			}
			if _grid_line_of_sight(g, pts[anchor], pts[cand], filter, cand_pen, step_h) {
				far = cand
				break
			}
		}
		append(&out, pts[far])
		anchor = far
	}

	clear(&result.waypoints)
	for p in out do append(&result.waypoints, p)
	clear(&result.link_spans)
	for sp in new_spans do append(&result.link_spans, sp)
}

@(nav_path_modifier={order=20})
nav_modifier_smooth :: proc(result: ^Path_Result) {
	if result == nil || !result.do_smooth || result.grid == nil do return
	if len(result.waypoints) <= 2 do return

	g := result.grid
	filter := result.filter
	step_h := result.step_height

	// Two constrained corner-cutting passes: only round a corner `prev -> curr -> next`
	// when the new chord `q -> r` has full line-of-sight (passable, within step_height,
	// and without cutting across higher-penalty terrain, obstacles, or off-mesh links).
	for _ in 0 ..< 2 {
		n := len(result.waypoints)
		if n <= 2 do break
		old_spans := result.link_spans[:]
		next := make([dynamic][3]f32, 0, n * 2, context.temp_allocator)
		old_to_new := make([]int, n, context.temp_allocator)

		old_to_new[0] = 0
		append(&next, result.waypoints[0])
		for i in 1 ..< n - 1 {
			prev_p := result.waypoints[i - 1]
			curr_p := result.waypoints[i]
			next_p := result.waypoints[i + 1]

			if _waypoint_touches_link(old_spans, i) {
				old_to_new[i] = len(next)
				append(&next, curr_p)
				continue
			}

			q := linalg.lerp(curr_p, prev_p, f32(0.25))
			r := linalg.lerp(curr_p, next_p, f32(0.25))

			curr_pen := f32(0)
			if cx, cy, cok := grid_world_to_cell(g, curr_p); cok {
				if cc, ccok := grid_cell_get(g, cx, cy); ccok {
					curr_pen = filter.tag_penalties[cc.tag & 31]
				}
			}

			can_cut := false
			if qx, qy, qok := grid_world_to_cell(g, q); qok {
				if rx, ry, rok := grid_world_to_cell(g, r); rok {
					qc, qcok := grid_cell_get(g, qx, qy)
					rc, rcok := grid_cell_get(g, rx, ry)
					if qcok && rcok && grid_cell_passable(qc, filter) && grid_cell_passable(rc, filter) {
						elev_ok := true
						if g.plane == .XZ_3D {
							if abs(qc.elevation - curr_p.y) > step_h + 1e-4 ||
							   abs(rc.elevation - curr_p.y) > step_h + 1e-4 {
								elev_ok = false
							} else {
								q.y = qc.elevation
								r.y = rc.elevation
							}
						}
						if elev_ok {
							pen := max(curr_pen, max(filter.tag_penalties[qc.tag & 31], filter.tag_penalties[rc.tag & 31]))
							can_cut = _grid_line_of_sight(g, q, r, filter, pen, step_h)
						}
					}
				}
			}

			old_to_new[i] = len(next)
			if can_cut {
				append(&next, q)
				append(&next, r)
			} else {
				append(&next, curr_p)
			}
		}
		old_to_new[n - 1] = len(next)
		append(&next, result.waypoints[n - 1])

		for &sp in result.link_spans {
			if sp.waypoint_index >= 0 && sp.waypoint_index < n {
				sp.waypoint_index = old_to_new[sp.waypoint_index]
			}
		}
		clear(&result.waypoints)
		for p in next do append(&result.waypoints, p)
	}
}
