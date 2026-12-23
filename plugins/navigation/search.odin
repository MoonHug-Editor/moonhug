package navigation

// Core A* pathfinding over `Grid_Graph` (8-directional with corner-cutting
// prevention, step-height checks, per-agent tag masks, and per-tag penalties).

import "core:math"
import "core:math/linalg"

@(private = "file")
_Heap_Item :: struct {
	idx: i32,
	f:   f32,
}

@(private = "file")
_heap_push :: proc(h: ^[dynamic]_Heap_Item, item: _Heap_Item) {
	append(h, item)
	i := len(h) - 1
	for i > 0 {
		p := (i - 1) / 2
		if h[p].f <= h[i].f do break
		h[p], h[i] = h[i], h[p]
		i = p
	}
}

@(private = "file")
_heap_pop :: proc(h: ^[dynamic]_Heap_Item) -> _Heap_Item {
	top := h[0]
	last := len(h) - 1
	h[0] = h[last]
	resize(h, last)
	i := 0
	for {
		l := 2 * i + 1
		r := 2 * i + 2
		smallest := i
		if l < len(h) && h[l].f < h[smallest].f do smallest = l
		if r < len(h) && h[r].f < h[smallest].f do smallest = r
		if smallest == i do break
		h[i], h[smallest] = h[smallest], h[i]
		i = smallest
	}
	return top
}

grid_cell_passable :: proc(c: Grid_Cell, filter: Path_Filter) -> bool {
	if !c.walkable || c.blocked_count > 0 do return false
	bit := u32(1) << (c.tag & 31)
	return (filter.tag_mask & bit) != 0
}

// Finds the nearest passable cell to `world_pos` within `max_radius_cells`.
grid_nearest_walkable :: proc(g: ^Grid_Graph, world_pos: [3]f32, filter: Path_Filter, max_radius_cells: i32 = 8) -> (x, y: i32, ok: bool) {
	if g == nil || g.width <= 0 || g.height <= 0 || g.cell_size <= 0 do return 0, 0, false

	fx := (world_pos.x - g.origin.x) / g.cell_size
	fy := (world_pos.z - g.origin.z) / g.cell_size if g.plane == .XZ_3D else (world_pos.y - g.origin.y) / g.cell_size
	cx := clamp(i32(math.floor(fx)), 0, g.width - 1)
	cy := clamp(i32(math.floor(fy)), 0, g.height - 1)

	if c, cok := grid_cell_get(g, cx, cy); cok && grid_cell_passable(c, filter) {
		return cx, cy, true
	}

	best_d2 := f32(1e30)
	best_x, best_y: i32
	found := false
	for r in i32(1) ..= max_radius_cells {
		for dy in -r ..= r {
			for dx in -r ..= r {
				if abs(dx) != r && abs(dy) != r do continue
				nx, ny := cx + dx, cy + dy
				c, cok := grid_cell_get(g, nx, ny)
				if !cok || !grid_cell_passable(c, filter) do continue
				p := grid_cell_center(g, nx, ny)
				diff := p - world_pos
				d2 := linalg.dot(diff, diff)
				if d2 < best_d2 {
					best_d2 = d2
					best_x, best_y = nx, ny
					found = true
				}
			}
		}
		if found do return best_x, best_y, true
	}
	return 0, 0, false
}

// Runs A* (`AB` path) on `g`, writing nodes and world-space waypoints into `out`.
// Automatically runs registered `@(nav_path_modifier)` procs when `run_modifiers` is true.
grid_find_path :: proc(
	g: ^Grid_Graph,
	req: Path_Request,
	out: ^Path_Result,
	step_height: f32 = 0.5,
	do_simplify := true,
	do_smooth := false,
	run_modifiers := true,
) -> Path_Status {
	if out == nil do return .Unreachable
	clear(&out.nodes)
	clear(&out.waypoints)
	clear(&out.link_spans)
	out.status = .Unreachable
	out.total_cost = 0
	out.grid = g
	out.filter = req.filter
	out.step_height = step_height
	out.do_simplify = do_simplify
	out.do_smooth = do_smooth

	if g == nil || g.width <= 0 || g.height <= 0 || len(g.cells) == 0 do return .Unreachable

	filter := req.filter
	if filter.tag_mask == 0 do filter.tag_mask = ~u32(0)
	out.filter = filter

	sx, sy, s_ok := grid_nearest_walkable(g, req.start, filter)
	ex, ey, e_ok := grid_nearest_walkable(g, req.end, filter)
	if !s_ok || !e_ok do return .Unreachable

	total := int(g.width) * int(g.height)
	start_idx := i32(sy * g.width + sx)
	end_idx := i32(ey * g.width + ex)

	if start_idx == end_idx {
		append(&out.nodes, Node_Ref{graph_id = 0, node_index = u32(start_idx)})
		append(&out.waypoints, grid_cell_center(g, sx, sy))
		out.status = .Complete
		return .Complete
	}

	g_score := make([]f32, total, context.temp_allocator)
	came_from := make([]i32, total, context.temp_allocator)
	used_link := make([]i32, total, context.temp_allocator)
	closed := make([]bool, total, context.temp_allocator)
	for i in 0 ..< total {
		g_score[i] = 1e30
		came_from[i] = -1
		used_link[i] = -1
	}

	cs := g.cell_size
	SQRT2 :: f32(1.41421356)
	heuristic :: proc(g: ^Grid_Graph, ax, ay, bx, by, sx, sy: i32) -> f32 {
		if g.layout == .Hex {
			pa := grid_cell_center(g, ax, ay)
			pb := grid_cell_center(g, bx, by)
			d := pb - pa
			return linalg.length([2]f32{d.x, d.z}) if g.plane == .XZ_3D else linalg.length([2]f32{d.x, d.y})
		}
		dx := f32(abs(ax - bx))
		dy := f32(abs(ay - by))
		oct := (max(dx, dy) + (SQRT2 - 1.0) * min(dx, dy)) * g.cell_size
		// Tiny cross-product tie-breaker prefers cells closest to the straight line start -> end,
		// preventing arbitrary stair-step flip-flopping among equal-cost grid paths.
		dx1 := f32(ax - bx)
		dy1 := f32(ay - by)
		dx2 := f32(sx - bx)
		dy2 := f32(sy - by)
		cross := abs(dx1 * dy2 - dx2 * dy1)
		return oct + cross * (0.0005 * g.cell_size)
	}

	heap := make([dynamic]_Heap_Item, 0, 128, context.temp_allocator)
	g_score[start_idx] = 0
	start_h := heuristic(g, sx, sy, ex, ey, sx, sy)
	_heap_push(&heap, _Heap_Item{idx = start_idx, f = start_h})

	best_idx := start_idx
	best_h := start_h
	reached := false

	SQUARE_DIRS :: [8][2]i32{
		{ 1,  0}, {-1,  0}, { 0,  1}, { 0, -1},
		{ 1,  1}, { 1, -1}, {-1,  1}, {-1, -1},
	}
	// Pointy-top odd-r hex neighbor offsets (6 neighbors).
	HEX_EVEN_DIRS :: [6][2]i32{
		{ 1,  0}, {-1,  0}, { 0, -1}, {-1, -1}, { 0,  1}, {-1,  1},
	}
	HEX_ODD_DIRS :: [6][2]i32{
		{ 1,  0}, {-1,  0}, { 1, -1}, { 0, -1}, { 1,  1}, { 0,  1},
	}

	for len(heap) > 0 {
		cur := _heap_pop(&heap)
		ci := cur.idx
		if closed[ci] do continue
		closed[ci] = true

		if ci == end_idx {
			reached = true
			best_idx = ci
			break
		}

		cx := ci % g.width
		cy := ci / g.width
		cur_cell := g.cells[ci]

		ch := heuristic(g, cx, cy, ex, ey, sx, sy)
		if ch < best_h {
			best_h = ch
			best_idx = ci
		}

		sq_dirs := SQUARE_DIRS
		he_dirs := HEX_EVEN_DIRS
		ho_dirs := HEX_ODD_DIRS
		dirs: [][2]i32
		if g.layout == .Hex {
			dirs = ho_dirs[:] if (cy & 1) == 1 else he_dirs[:]
		} else {
			dirs = sq_dirs[:]
		}

		for d in dirs {
			nx := cx + d.x
			ny := cy + d.y
			if nx < 0 || ny < 0 || nx >= g.width || ny >= g.height do continue
			ni := ny * g.width + nx
			if closed[ni] do continue

			nc := g.cells[ni]
			if !grid_cell_passable(nc, filter) do continue
			if g.plane == .XZ_3D && step_height > 0 && abs(nc.elevation - cur_cell.elevation) > step_height + 1e-3 do continue

			// Prevent diagonal corner cutting on square grids.
			is_diag := g.layout == .Square && d.x != 0 && d.y != 0
			if is_diag {
				c1 := g.cells[cy * g.width + nx]
				c2 := g.cells[ny * g.width + cx]
				if !grid_cell_passable(c1, filter) || !grid_cell_passable(c2, filter) do continue
				if g.plane == .XZ_3D && step_height > 0 {
					if abs(c1.elevation - cur_cell.elevation) > step_height + 1e-3 ||
					   abs(c2.elevation - cur_cell.elevation) > step_height + 1e-3 {
						continue
					}
				}
			}

			step_dist := (SQRT2 if is_diag else f32(1.0)) * cs
			penalty := max(filter.tag_penalties[nc.tag & 31], f32(0))
			tentative := g_score[ci] + step_dist * (1.0 + penalty)
			if req.max_cost > 0 && tentative > req.max_cost do continue

			if tentative < g_score[ni] {
				g_score[ni] = tentative
				came_from[ni] = ci
				used_link[ni] = -1
				f := tentative + heuristic(g, nx, ny, ex, ey, sx, sy)
				_heap_push(&heap, _Heap_Item{idx = ni, f = f})
			}
		}

		// Expand off-mesh NavLinks starting (or bidirectionally ending) at `ci`.
		for link, li in g.off_mesh_links {
			ni := i32(-1)
			if link.from_idx == ci {
				ni = link.to_idx
			} else if link.bidirectional && link.to_idx == ci {
				ni = link.from_idx
			}
			if ni < 0 || int(ni) >= total || closed[ni] do continue
			bit := u32(1) << (link.tag & 31)
			if (filter.tag_mask & bit) == 0 do continue
			if !grid_cell_passable(g.cells[ni], filter) do continue

			link_dist := max(linalg.length(link.end_pos - link.start_pos), cs)
			penalty := max(filter.tag_penalties[link.tag & 31], f32(0))
			tentative := g_score[ci] + link_dist * max(link.cost_multiplier, f32(0.01)) * (1.0 + penalty)
			if req.max_cost > 0 && tentative > req.max_cost do continue

			if tentative < g_score[ni] {
				g_score[ni] = tentative
				came_from[ni] = ci
				used_link[ni] = i32(li)
				f := tentative + heuristic(g, ni % g.width, ni / g.width, ex, ey, sx, sy)
				_heap_push(&heap, _Heap_Item{idx = ni, f = f})
			}
		}
	}

	if !reached && best_idx == start_idx {
		return .Unreachable
	}

	// Reconstruct reversed path from `best_idx` back to `start_idx`.
	rev := make([dynamic]i32, 0, 64, context.temp_allocator)
	for cur := best_idx; cur != -1; cur = came_from[cur] {
		append(&rev, cur)
	}
	for i := len(rev) - 1; i >= 0; i -= 1 {
		ni := rev[i]
		wp_idx := len(out.waypoints)
		append(&out.nodes, Node_Ref{graph_id = 0, node_index = u32(ni)})
		append(&out.waypoints, grid_cell_center(g, ni % g.width, ni / g.width))
		if i > 0 {
			next_ni := rev[i - 1]
			if li := used_link[next_ni]; li >= 0 && int(li) < len(g.off_mesh_links) {
				lk := g.off_mesh_links[li]
				append(&out.link_spans, Path_Link_Span{
					waypoint_index = wp_idx,
					kind           = lk.kind,
					arc_height     = lk.arc_height,
				})
			}
		}
	}
	out.total_cost = g_score[best_idx]
	out.status = .Complete if reached else .Partial

	if run_modifiers {
		nav_run_path_modifiers(out)
	}
	return out.status
}
