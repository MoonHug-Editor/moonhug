package navigation

// Stateless graph-search queries over any baked `NavSurface` (`Grid` or `Recast`):
// - `nav_surface_sample_point`:       snaps a world point to the nearest walkable position.
// - `nav_surface_is_path_possible`:   fast reachability check between two points.
// - `nav_surface_find_multi_target`:  shortest path to the closest of N targets in one search.
// - `nav_surface_find_reachable`:     `Constant` / flood-range query returning all reachable points within `max_cost`.
// - `nav_surface_find_flee_path`:     shortest path to a reachable point moving away from `threat`.
// - `nav_surface_find_random_path`:   shortest path to a random reachable point around `target_distance`.

import "core:math/linalg"
import rc "moonhug:packages/navigation/recast"

@(private = "file")
_eff_filter :: proc(f: Path_Filter) -> Path_Filter {
	out := f
	if out.tag_mask == 0 do out.tag_mask = ~u32(0)
	return out
}

// Snaps `pos` to the nearest walkable point on `s` within `max_dist`.
nav_surface_sample_point :: proc(
	s: ^NavSurface,
	pos: [3]f32,
	max_dist: f32 = 4.0,
	filter := Path_Filter{},
) -> (snapped: [3]f32, ok: bool) {
	if s == nil || !s.baked do return pos, false
	ef := _eff_filter(filter)
	r := max(max_dist, f32(0.1))

	if _, is_point := s.graph.(NavGraph_Point); is_point {
		idx, pok := point_graph_find_nearest(&s.point, pos, r, ef)
		if !pok do return pos, false
		return s.point.nodes[idx].position, true
	}

	if _, is_recast := s.graph.(NavGraph_Recast); is_recast {
		qf := rc.Query_Filter{tag_mask = ef.tag_mask, tag_penalties = ef.tag_penalties}
		_, pt, rok := rc.nav_mesh_find_nearest_poly(&s.navmesh, pos, {r, max(r, s.agent_height * 2.0), r}, qf)
		return pt, rok
	}

	g := &s.grid
	if g.width <= 0 || g.height <= 0 || len(g.cells) == 0 do return pos, false
	best_d2 := r * r
	found := false
	best_pt := pos
	for gy in 0 ..< g.height {
		for gx in 0 ..< g.width {
			c, cok := grid_cell_get(g, gx, gy)
			if !cok || !grid_cell_passable(c, ef) do continue
			p := grid_cell_center(g, gx, gy)
			d := p - pos
			if g.plane == .XZ_3D do d.y = 0
			else do d.z = 0
			d2 := linalg.dot(d, d)
			if d2 <= best_d2 {
				best_d2 = d2
				best_pt = p
				found = true
			}
		}
	}
	return best_pt, found
}

// Returns true if a complete path exists from `start` to `end` on `s` under `filter`.
nav_surface_is_path_possible :: proc(
	s: ^NavSurface,
	start, end: [3]f32,
	filter := Path_Filter{},
) -> bool {
	if s == nil || !s.baked do return false
	res: Path_Result
	defer path_result_destroy(&res)
	req := Path_Request{kind = .AB, start = start, end = end, filter = _eff_filter(filter)}
	return nav_surface_find_path(s, req, &res, false, false, false) == .Complete
}

@(private = "file")
_Flood_Node :: struct {
	key:  i32,
	cost: f32,
}

@(private = "file")
_fheap_push :: proc(h: ^[dynamic]_Flood_Node, item: _Flood_Node) {
	append(h, item)
	i := len(h) - 1
	for i > 0 {
		p := (i - 1) / 2
		if h[p].cost <= h[i].cost do break
		h[p], h[i] = h[i], h[p]
		i = p
	}
}

@(private = "file")
_fheap_pop :: proc(h: ^[dynamic]_Flood_Node) -> _Flood_Node {
	top := h[0]
	last := len(h) - 1
	h[0] = h[last]
	resize(h, last)
	i := 0
	for {
		l := 2 * i + 1
		r := 2 * i + 2
		sm := i
		if l < len(h) && h[l].cost < h[sm].cost do sm = l
		if r < len(h) && h[r].cost < h[sm].cost do sm = r
		if sm == i do break
		h[i], h[sm] = h[sm], h[i]
		i = sm
	}
	return top
}

@(private = "file")
_Reachable_Item :: struct {
	pos:  [3]f32,
	cost: f32,
}

// Runs a bounded Dijkstra flood from `start` up to `max_cost` on `s` (Grid or Recast),
// collecting all reachable node positions and their graph costs.
@(private = "file")
_flood_surface :: proc(
	s: ^NavSurface,
	start: [3]f32,
	max_cost: f32,
	ef: Path_Filter,
	out_items: ^[dynamic]_Reachable_Item,
) {
	clear(out_items)
	if s == nil || !s.baked || max_cost < 0 do return

	if _, is_point := s.graph.(NavGraph_Point); is_point {
		pg := &s.point
		if len(pg.nodes) == 0 do return
		sidx, sok := point_graph_find_nearest(pg, start, 0, ef)
		if !sok do return

		N := len(pg.nodes)
		dist := make([]f32, N, context.temp_allocator)
		closed := make([]bool, N, context.temp_allocator)
		for i in 0 ..< N do dist[i] = 1e30

		dist[sidx] = 0
		heap := make([dynamic]_Flood_Node, 0, 64, context.temp_allocator)
		_fheap_push(&heap, _Flood_Node{key = sidx, cost = 0})

		for len(heap) > 0 {
			cur := _fheap_pop(&heap)
			ci := cur.key
			if closed[ci] do continue
			closed[ci] = true
			if cur.cost > max_cost do continue

			append(out_items, _Reachable_Item{pos = pg.nodes[ci].position, cost = cur.cost})
			for edge in pg.nodes[ci].edges {
				ni := edge.to
				if ni < 0 || int(ni) >= N || closed[ni] do continue
				nnode := pg.nodes[ni]
				if !point_node_passable(nnode, ef) do continue
				pen := max(ef.tag_penalties[nnode.tag & 31], f32(0))
				nc := cur.cost + edge.cost * (1.0 + pen)
				if nc <= max_cost && nc < dist[ni] {
					dist[ni] = nc
					_fheap_push(&heap, _Flood_Node{key = ni, cost = nc})
				}
			}
		}
		return
	}

	if _, is_recast := s.graph.(NavGraph_Recast); is_recast {
		nm := &s.navmesh
		if rc.nav_mesh_poly_count(nm) == 0 do return
		qf := rc.Query_Filter{tag_mask = ef.tag_mask, tag_penalties = ef.tag_penalties}
		ext := [3]f32{max(s.agent_radius * 6.0, f32(2.5)), max(s.agent_height * 2.0, f32(3.0)), max(s.agent_radius * 6.0, f32(2.5))}
		sref, _, sok := rc.nav_mesh_find_nearest_poly(nm, start, ext, qf)
		if !sok do return

		tile_offsets := make([]i32, len(nm.tiles), context.temp_allocator)
		total_polys := i32(0)
		for t, ti in nm.tiles {
			tile_offsets[ti] = total_polys
			total_polys += i32(len(t.polys))
		}
		if total_polys == 0 do return

		flat_to_ref :: proc(nm: ^rc.Nav_Mesh, tile_offsets: []i32, idx: i32) -> rc.Poly_Ref {
			for ti := len(nm.tiles) - 1; ti >= 0; ti -= 1 {
				if idx >= tile_offsets[ti] {
					return rc.Poly_Ref{tile = i32(ti), poly = idx - tile_offsets[ti]}
				}
			}
			return rc.POLY_REF_INVALID
		}

		dist := make([]f32, total_polys, context.temp_allocator)
		closed := make([]bool, total_polys, context.temp_allocator)
		for i in 0 ..< total_polys do dist[i] = 1e30

		start_idx := tile_offsets[sref.tile] + sref.poly
		dist[start_idx] = 0
		heap := make([dynamic]_Flood_Node, 0, 64, context.temp_allocator)
		_fheap_push(&heap, _Flood_Node{key = start_idx, cost = 0})

		for len(heap) > 0 {
			cur := _fheap_pop(&heap)
			ci := cur.key
			if closed[ci] do continue
			closed[ci] = true
			if cur.cost > max_cost do continue

			cref := flat_to_ref(nm, tile_offsets, ci)
			ctile := &nm.tiles[cref.tile]
			cpoly := ctile.polys[cref.poly]
			append(out_items, _Reachable_Item{pos = cpoly.center, cost = cur.cost})

			// Intra-tile edges.
			for ei in 0 ..< int(cpoly.vert_count) {
				nei := cpoly.neis[ei]
				if nei == rc.NULL_NEI do continue
				ni := tile_offsets[cref.tile] + i32(nei)
				if closed[ni] do continue
				npoly := ctile.polys[nei]
				if !rc.poly_passable(npoly.area, qf) do continue
				pen := max(qf.tag_penalties[npoly.area & 31], f32(0))
				nc := cur.cost + linalg.length(npoly.center - cpoly.center) * (1.0 + pen)
				if nc <= max_cost && nc < dist[ni] {
					dist[ni] = nc
					_fheap_push(&heap, _Flood_Node{key = ni, cost = nc})
				}
			}

			// Cross-tile, T-junction & off-mesh portals.
			if int(cref.poly) < len(ctile.poly_portal_start) {
				pstart := ctile.poly_portal_start[cref.poly]
				pcount := ctile.poly_portal_count[cref.poly]
				for pk := pstart; pk < pstart + pcount; pk += 1 {
					pt := ctile.portals[pk]
					ni := tile_offsets[pt.target.tile] + pt.target.poly
					if closed[ni] do continue
					npoly := nm.tiles[pt.target.tile].polys[pt.target.poly]
					if !rc.poly_passable(npoly.area, qf) do continue
					if pt.is_off_mesh && !rc.poly_passable(pt.area, qf) do continue
					step: f32
					if pt.is_off_mesh {
						pen := max(qf.tag_penalties[pt.area & 31], f32(0))
						step = max(linalg.length(pt.end_pos - pt.start_pos), f32(0.1)) * pt.cost_multiplier * (1.0 + pen)
					} else {
						pen := max(qf.tag_penalties[npoly.area & 31], f32(0))
						step = linalg.length(npoly.center - cpoly.center) * (1.0 + pen)
					}
					nc := cur.cost + step
					if nc <= max_cost && nc < dist[ni] {
						dist[ni] = nc
						_fheap_push(&heap, _Flood_Node{key = ni, cost = nc})
					}
				}
			}
		}
		return
	}

	// Grid_Graph Dijkstra flood.
	g := &s.grid
	total := int(g.width * g.height)
	if total <= 0 || len(g.cells) != total do return

	sx, sy, sok := grid_world_to_cell(g, start)
	if !sok do return
	sidx, _ := grid_cell_index(g, sx, sy)
	if !grid_cell_passable(g.cells[sidx], ef) do return

	dist := make([]f32, total, context.temp_allocator)
	closed := make([]bool, total, context.temp_allocator)
	for i in 0 ..< total do dist[i] = 1e30

	dist[sidx] = 0
	heap := make([dynamic]_Flood_Node, 0, 64, context.temp_allocator)
	_fheap_push(&heap, _Flood_Node{key = i32(sidx), cost = 0})

	SQRT2 :: f32(1.41421356)
	sq_dirs := [8][2]i32{{1, 0}, {-1, 0}, {0, 1}, {0, -1}, {1, 1}, {1, -1}, {-1, 1}, {-1, -1}}
	hex_even := [6][2]i32{{1, 0}, {-1, 0}, {0, 1}, {-1, 1}, {0, -1}, {-1, -1}}
	hex_odd := [6][2]i32{{1, 0}, {-1, 0}, {1, 1}, {0, 1}, {1, -1}, {0, -1}}

	for len(heap) > 0 {
		cur := _fheap_pop(&heap)
		ci := int(cur.key)
		if closed[ci] do continue
		closed[ci] = true
		if cur.cost > max_cost do continue

		cx := i32(ci) % g.width
		cy := i32(ci) / g.width
		c_cell := g.cells[ci]
		append(out_items, _Reachable_Item{pos = grid_cell_center(g, cx, cy), cost = cur.cost})

		if g.layout == .Hex {
			dirs := hex_odd if (cy & 1) == 1 else hex_even
			for d in dirs {
				nx, ny := cx + d[0], cy + d[1]
				nidx, nok := grid_cell_index(g, nx, ny)
				if !nok || closed[nidx] do continue
				ncell := g.cells[nidx]
				if !grid_cell_passable(ncell, ef) do continue
				if g.plane == .XZ_3D && s.step_height > 0 && abs(ncell.elevation - c_cell.elevation) > s.step_height + 1e-3 do continue
				pen := max(ef.tag_penalties[ncell.tag & 31], f32(0))
				nc := cur.cost + g.cell_size * (1.0 + pen)
				if nc <= max_cost && nc < dist[nidx] {
					dist[nidx] = nc
					_fheap_push(&heap, _Flood_Node{key = i32(nidx), cost = nc})
				}
			}
		} else {
			for d, di in sq_dirs {
				nx, ny := cx + d[0], cy + d[1]
				nidx, nok := grid_cell_index(g, nx, ny)
				if !nok || closed[nidx] do continue
				ncell := g.cells[nidx]
				if !grid_cell_passable(ncell, ef) do continue
				if g.plane == .XZ_3D && s.step_height > 0 && abs(ncell.elevation - c_cell.elevation) > s.step_height + 1e-3 do continue
				if di >= 4 {
					// Prevent diagonal corner cutting.
					c1, ok1 := grid_cell_get(g, cx + d[0], cy)
					c2, ok2 := grid_cell_get(g, cx, cy + d[1])
					if !ok1 || !ok2 || !grid_cell_passable(c1, ef) || !grid_cell_passable(c2, ef) do continue
				}
				base_step := g.cell_size * (SQRT2 if di >= 4 else 1.0)
				pen := max(ef.tag_penalties[ncell.tag & 31], f32(0))
				nc := cur.cost + base_step * (1.0 + pen)
				if nc <= max_cost && nc < dist[nidx] {
					dist[nidx] = nc
					_fheap_push(&heap, _Flood_Node{key = i32(nidx), cost = nc})
				}
			}
		}

		// Grid off-mesh links from `ci`.
		for lk in g.off_mesh_links {
			nidx := -1
			if int(lk.from_idx) == ci {
				nidx = int(lk.to_idx)
			} else if lk.bidirectional && int(lk.to_idx) == ci {
				nidx = int(lk.from_idx)
			}
			if nidx < 0 || nidx >= total || closed[nidx] do continue
			if !grid_cell_passable(g.cells[nidx], ef) do continue
			if (ef.tag_mask & (u32(1) << (lk.tag & 31))) == 0 do continue
			pen := max(ef.tag_penalties[lk.tag & 31], f32(0))
			step := max(linalg.length(lk.end_pos - lk.start_pos), f32(0.1)) * max(lk.cost_multiplier, f32(0.01))
			nc := cur.cost + step * (1.0 + pen)
			if nc <= max_cost && nc < dist[nidx] {
				dist[nidx] = nc
				_fheap_push(&heap, _Flood_Node{key = i32(nidx), cost = nc})
			}
		}
	}
}

// `Constant` / flood-range query: appends all reachable node centers within `max_cost`
// from `start` into `out_points`, returning the count found.
nav_surface_find_reachable :: proc(
	s: ^NavSurface,
	start: [3]f32,
	max_cost: f32,
	out_points: ^[dynamic][3]f32,
	filter := Path_Filter{},
) -> int {
	clear(out_points)
	items := make([dynamic]_Reachable_Item, 0, 64, context.temp_allocator)
	_flood_surface(s, start, max_cost, _eff_filter(filter), &items)
	for it in items {
		append(out_points, it.pos)
	}
	return len(out_points)
}

// `MultiTarget` query: finds the shortest path from `start` to whichever target in `targets`
// has the lowest path cost, returning its index and path status.
nav_surface_find_multi_target :: proc(
	s: ^NavSurface,
	start: [3]f32,
	targets: [][3]f32,
	out: ^Path_Result,
	filter := Path_Filter{},
	do_simplify := true,
	do_smooth := false,
) -> (best_target_index: int, status: Path_Status) {
	if s == nil || !s.baked || out == nil || len(targets) == 0 do return -1, .Unreachable
	ef := _eff_filter(filter)

	best_idx := -1
	best_cost := f32(1e30)
	cand: Path_Result
	defer path_result_destroy(&cand)

	for target, i in targets {
		req := Path_Request{kind = .AB, start = start, end = target, filter = ef}
		st := nav_surface_find_path(s, req, &cand, false, false, false)
		if st == .Complete && cand.total_cost < best_cost {
			best_cost = cand.total_cost
			best_idx = i
		}
	}
	if best_idx == -1 do return -1, .Unreachable

	req := Path_Request{kind = .AB, start = start, end = targets[best_idx], filter = ef}
	status = nav_surface_find_path(s, req, out, do_simplify, do_smooth, true)
	return best_idx, status
}

// `Flee` query: finds a reachable point moving away from `threat` up to `aim_distance`
// and computes the path to it.
nav_surface_find_flee_path :: proc(
	s: ^NavSurface,
	start, threat: [3]f32,
	aim_distance: f32,
	out: ^Path_Result,
	filter := Path_Filter{},
	do_simplify := true,
	do_smooth := false,
) -> Path_Status {
	if s == nil || !s.baked || out == nil do return .Unreachable
	ef := _eff_filter(filter)
	search_cost := max(aim_distance, f32(1.0)) * 1.5

	items := make([dynamic]_Reachable_Item, 0, 64, context.temp_allocator)
	_flood_surface(s, start, search_cost, ef, &items)
	if len(items) == 0 do return .Unreachable

	best_pt := items[0].pos
	best_score := f32(-1e30)
	for it in items {
		d_threat := linalg.length(it.pos - threat)
		// Prefer points farthest from `threat`, lightly tie-breaking toward shorter path cost.
		score := d_threat - it.cost * 0.05
		if score > best_score {
			best_score = score
			best_pt = it.pos
		}
	}

	req := Path_Request{kind = .AB, start = start, end = best_pt, filter = ef}
	return nav_surface_find_path(s, req, out, do_simplify, do_smooth, true)
}

// `Random` query: picks a random reachable point around `target_distance` from `start`
// (using a deterministic LCG `seed`) and computes the path to it.
nav_surface_find_random_path :: proc(
	s: ^NavSurface,
	start: [3]f32,
	target_distance: f32,
	out: ^Path_Result,
	seed: u64 = 1,
	filter := Path_Filter{},
	do_simplify := true,
	do_smooth := false,
) -> Path_Status {
	if s == nil || !s.baked || out == nil do return .Unreachable
	ef := _eff_filter(filter)
	td := max(target_distance, f32(0.5))

	items := make([dynamic]_Reachable_Item, 0, 64, context.temp_allocator)
	_flood_surface(s, start, td * 1.35, ef, &items)
	if len(items) == 0 do return .Unreachable

	// Prefer nodes in the outer band [0.65 * td, 1.35 * td]; fall back to all reachable nodes.
	band := make([dynamic][3]f32, 0, len(items), context.temp_allocator)
	min_c := td * 0.65
	for it in items {
		if it.cost >= min_c {
			append(&band, it.pos)
		}
	}
	state := seed * 6364136223846793005 + 1442695040888963407
	pick_pt: [3]f32
	if len(band) > 0 {
		pick_pt = band[int((state >> 16) % u64(len(band)))]
	} else {
		pick_pt = items[int((state >> 16) % u64(len(items)))].pos
	}

	req := Path_Request{kind = .AB, start = start, end = pick_pt, filter = ef}
	return nav_surface_find_path(s, req, out, do_simplify, do_smooth, true)
}
