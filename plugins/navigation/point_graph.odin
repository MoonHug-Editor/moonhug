package navigation

// `Point_Graph`: sparse 3D waypoint graph built from `NavPoint` components (or
// direct child Transforms of a `NavSurface`). Connects pairs within `max_distance`
// with optional triangle-mesh line-of-sight checks, supports `NavModifierVolume`
// tags/unwalkable regions, `NavLink` off-mesh edges, ref-counted `NavObstacle`
// blockers, and A* pathfinding.

import "base:runtime"
import "core:math"
import "core:math/linalg"
import engine "moonhug:packages/engine"

Point_Edge :: struct {
	to:         i32,
	cost:       f32,
	is_link:    bool,
	link_kind:  Nav_Link_Kind,
	arc_height: f32,
}

Point_Node :: struct {
	position:      [3]f32,
	walkable:      bool,
	tag:           u8,
	blocker_count: u16 `json:"-"`,
	edges:         [dynamic]Point_Edge,
}

Point_Graph :: struct {
	nodes:        [dynamic]Point_Node,
	max_distance: f32,
}

Point_Input :: struct {
	position: [3]f32,
	walkable: bool,
	tag:      u8,
}

point_graph_destroy :: proc(pg: ^Point_Graph) {
	if pg == nil do return
	for &n in pg.nodes {
		delete(n.edges)
	}
	delete(pg.nodes)
	pg^ = {}
}

point_node_passable :: proc(n: Point_Node, filter: Path_Filter) -> bool {
	if !n.walkable || n.blocker_count > 0 do return false
	mask := filter.tag_mask if filter.tag_mask != 0 else ~u32(0)
	return (mask & (u32(1) << (n.tag & 31))) != 0
}

// Möller–Trumbore ray-triangle intersection for segment `p0 -> p1` (t in (eps, 1-eps)).
@(private = "file")
_segment_hits_tri :: proc(p0, p1: [3]f32, tri: Nav_Triangle) -> bool {
	dir := p1 - p0
	e1 := tri.b - tri.a
	e2 := tri.c - tri.a
	h := linalg.cross(dir, e2)
	a := linalg.dot(e1, h)
	if abs(a) < 1e-6 do return false
	f := 1.0 / a
	s := p0 - tri.a
	u := f * linalg.dot(s, h)
	if u < 0.0 || u > 1.0 do return false
	q := linalg.cross(s, e1)
	v := f * linalg.dot(dir, q)
	if v < 0.0 || u + v > 1.0 do return false
	t := f * linalg.dot(e2, q)
	return t > 1e-4 && t < 1.0 - 1e-4
}

@(private = "file")
_segment_blocked :: proc(p0, p1: [3]f32, tris: []Nav_Triangle) -> bool {
	smin := [3]f32{min(p0.x, p1.x), min(p0.y, p1.y), min(p0.z, p1.z)}
	smax := [3]f32{max(p0.x, p1.x), max(p0.y, p1.y), max(p0.z, p1.z)}
	for tri in tris {
		tmin_x := min(tri.a.x, min(tri.b.x, tri.c.x))
		tmax_x := max(tri.a.x, max(tri.b.x, tri.c.x))
		if tmax_x < smin.x || tmin_x > smax.x do continue
		tmin_z := min(tri.a.z, min(tri.b.z, tri.c.z))
		tmax_z := max(tri.a.z, max(tri.b.z, tri.c.z))
		if tmax_z < smin.z || tmin_z > smax.z do continue
		tmin_y := min(tri.a.y, min(tri.b.y, tri.c.y))
		tmax_y := max(tri.a.y, max(tri.b.y, tri.c.y))
		if tmax_y < smin.y || tmin_y > smax.y do continue
		if _segment_hits_tri(p0, p1, tri) do return true
	}
	return false
}

// Builds a `Point_Graph` from `inputs`, connecting pairs within `max_distance`
// (or all pairs when `max_distance <= 0`) that pass optional line-of-sight checks.
point_graph_bake :: proc(
	pg: ^Point_Graph,
	inputs: []Point_Input,
	tris: []Nav_Triangle,
	max_distance: f32,
	check_los: bool,
	los_height: f32 = 0.5,
) -> bool {
	if pg == nil do return false
	point_graph_destroy(pg)

	pg.max_distance = max_distance
	if len(inputs) == 0 do return true

	pg.nodes = make([dynamic]Point_Node, len(inputs), runtime.default_allocator())
	for inp, i in inputs {
		pg.nodes[i] = Point_Node{
			position = inp.position,
			walkable = inp.walkable,
			tag      = inp.tag & 31,
		}
	}

	max_d2 := max_distance * max_distance
	lift := [3]f32{0, max(los_height, f32(0.05)), 0}

	for i in 0 ..< len(pg.nodes) {
		if !pg.nodes[i].walkable do continue
		for j := i + 1; j < len(pg.nodes); j += 1 {
			if !pg.nodes[j].walkable do continue
			d := pg.nodes[j].position - pg.nodes[i].position
			d2 := linalg.dot(d, d)
			if d2 < 1e-6 do continue
			if max_distance > 0 && d2 > max_d2 do continue
			if check_los && len(tris) > 0 {
				if _segment_blocked(pg.nodes[i].position + lift, pg.nodes[j].position + lift, tris) {
					continue
				}
			}
			dist := math.sqrt(d2)
			append(&pg.nodes[i].edges, Point_Edge{to = i32(j), cost = dist})
			append(&pg.nodes[j].edges, Point_Edge{to = i32(i), cost = dist})
		}
	}
	return true
}

// Applies active `NavModifierVolume` components in `w` to `pg` nodes.
point_graph_apply_modifiers :: proc(pg: ^Point_Graph, w: ^engine.World) {
	if pg == nil || w == nil || len(pg.nodes) == 0 do return
	pool := pool_get_NavModifierVolume(w)
	if pool == nil || pool.count == 0 do return

	it := engine.pool_iterator(pool)
	for mod, _ in engine.pool_next(&it) {
		if !mod.enabled do continue
		tH := engine.Transform_Handle(mod.owner)
		if !engine.transform_active_in_hierarchy(tH) do continue
		tw := engine.transform_world(tH)
		half := [3]f32{
			abs(mod.size.x * tw.scale.x) * 0.5,
			abs(mod.size.y * tw.scale.y) * 0.5,
			abs(mod.size.z * tw.scale.z) * 0.5,
		}
		bmin := tw.position - half
		bmax := tw.position + half
		for &n in pg.nodes {
			if n.position.x < bmin.x || n.position.x > bmax.x do continue
			if n.position.y < bmin.y || n.position.y > bmax.y do continue
			if n.position.z < bmin.z || n.position.z > bmax.z do continue
			switch mod.mode {
			case .Not_Walkable:
				n.walkable = false
			case .Set_Tag:
				n.tag = mod.tag & 31
			}
		}
	}
}

// Connects active `NavLink` components in `w` as off-mesh edges between nearest walkable nodes.
point_graph_apply_nav_links :: proc(pg: ^Point_Graph, w: ^engine.World) {
	if pg == nil || w == nil || len(pg.nodes) == 0 do return
	pool := pool_get_NavLink(w)
	if pool == nil || pool.count == 0 do return

	it := engine.pool_iterator(pool)
	for link, _ in engine.pool_next(&it) {
		if !link.enabled do continue
		tH := engine.Transform_Handle(link.owner)
		if !engine.transform_active_in_hierarchy(tH) do continue
		p_start, p_end := nav_link_world_endpoints(link)
		a_idx, a_ok := point_graph_find_nearest(pg, p_start, 3.0, path_filter_default())
		b_idx, b_ok := point_graph_find_nearest(pg, p_end, 3.0, path_filter_default())
		if !a_ok || !b_ok || a_idx == b_idx do continue

		base_dist := max(linalg.length(p_end - p_start), f32(0.1))
		edge_cost := base_dist * max(link.cost_multiplier, f32(0.05))
		append(&pg.nodes[a_idx].edges, Point_Edge{
			to         = b_idx,
			cost       = edge_cost,
			is_link    = true,
			link_kind  = link.kind,
			arc_height = link.arc_height,
		})
		if link.bidirectional {
			append(&pg.nodes[b_idx].edges, Point_Edge{
				to         = a_idx,
				cost       = edge_cost,
				is_link    = true,
				link_kind  = link.kind,
				arc_height = link.arc_height,
			})
		}
	}
}

// Applies a ref-counted dynamic box blocker (`delta = +1` to block, `-1` to unblock).
point_graph_apply_box_blocker :: proc(pg: ^Point_Graph, bmin, bmax: [3]f32, delta: i32) {
	if pg == nil || delta == 0 || len(pg.nodes) == 0 do return
	for &n in pg.nodes {
		if n.position.x < bmin.x || n.position.x > bmax.x do continue
		if n.position.y < bmin.y || n.position.y > bmax.y do continue
		if n.position.z < bmin.z || n.position.z > bmax.z do continue
		if delta > 0 {
			n.blocker_count += u16(delta)
		} else {
			dec := u16(-delta)
			n.blocker_count = n.blocker_count - dec if n.blocker_count > dec else 0
		}
	}
}

// Finds the nearest passable node to `pos` within `max_dist` (<= 0 means unlimited).
point_graph_find_nearest :: proc(
	pg: ^Point_Graph,
	pos: [3]f32,
	max_dist: f32 = 0,
	filter := Path_Filter{},
) -> (idx: i32, ok: bool) {
	if pg == nil || len(pg.nodes) == 0 do return -1, false
	ef := filter
	if ef.tag_mask == 0 do ef.tag_mask = ~u32(0)

	best_d2 := max_dist * max_dist if max_dist > 0 else f32(1e30)
	best_idx := i32(-1)
	for n, i in pg.nodes {
		if !point_node_passable(n, ef) do continue
		d := n.position - pos
		d2 := linalg.dot(d, d)
		if d2 <= best_d2 {
			best_d2 = d2
			best_idx = i32(i)
		}
	}
	return best_idx, best_idx >= 0
}

// Runs A* over `pg` from `req.start` to `req.end`, populating `out_res`.
point_graph_find_path :: proc(
	pg: ^Point_Graph,
	req: Path_Request,
	out_res: ^Path_Result,
	smooth := false,
) -> Path_Status {
	if out_res == nil do return .Unreachable
	clear(&out_res.nodes)
	clear(&out_res.waypoints)
	clear(&out_res.link_spans)
	out_res.total_cost = 0
	out_res.status = .Unreachable

	if pg == nil || len(pg.nodes) == 0 do return .Unreachable
	ef := req.filter
	if ef.tag_mask == 0 do ef.tag_mask = ~u32(0)

	start_idx, s_ok := point_graph_find_nearest(pg, req.start, 0, ef)
	end_idx, e_ok := point_graph_find_nearest(pg, req.end, 0, ef)
	if !s_ok || !e_ok do return .Unreachable

	if start_idx == end_idx {
		append(&out_res.nodes, Node_Ref{graph_id = 0, node_index = u32(start_idx)})
		append(&out_res.waypoints, pg.nodes[start_idx].position)
		out_res.status = .Complete
		return .Complete
	}

	N := len(pg.nodes)
	g_score := make([]f32, N, context.temp_allocator)
	parent := make([]i32, N, context.temp_allocator)
	parent_edge := make([]i32, N, context.temp_allocator)
	closed := make([]bool, N, context.temp_allocator)
	for i in 0 ..< N {
		g_score[i] = 1e30
		parent[i] = -1
		parent_edge[i] = -1
	}

	_PHeap_Item :: struct {
		idx: i32,
		f:   f32,
	}
	heap_push :: proc(h: ^[dynamic]_PHeap_Item, it: _PHeap_Item) {
		append(h, it)
		i := len(h) - 1
		for i > 0 {
			p := (i - 1) / 2
			if h[p].f <= h[i].f do break
			h[p], h[i] = h[i], h[p]
			i = p
		}
	}
	heap_pop :: proc(h: ^[dynamic]_PHeap_Item) -> _PHeap_Item {
		top := h[0]
		last := len(h) - 1
		h[0] = h[last]
		resize(h, last)
		i := 0
		for {
			l := 2 * i + 1
			r := l + 1
			sm := i
			if l < len(h) && h[l].f < h[sm].f do sm = l
			if r < len(h) && h[r].f < h[sm].f do sm = r
			if sm == i do break
			h[i], h[sm] = h[sm], h[i]
			i = sm
		}
		return top
	}

	open := make([dynamic]_PHeap_Item, 0, min(N, 64), context.temp_allocator)
	goal_pos := pg.nodes[end_idx].position
	g_score[start_idx] = 0
	heap_push(&open, _PHeap_Item{idx = start_idx, f = linalg.length(goal_pos - pg.nodes[start_idx].position)})

	best_partial := start_idx
	best_partial_h := linalg.length(goal_pos - pg.nodes[start_idx].position)
	found := false

	for len(open) > 0 {
		cur := heap_pop(&open)
		if closed[cur.idx] do continue
		closed[cur.idx] = true

		if cur.idx == end_idx {
			found = true
			break
		}

		h_cur := linalg.length(goal_pos - pg.nodes[cur.idx].position)
		if h_cur < best_partial_h {
			best_partial_h = h_cur
			best_partial = cur.idx
		}

		for edge, ei in pg.nodes[cur.idx].edges {
			nb := edge.to
			if nb < 0 || int(nb) >= N || closed[nb] do continue
			nb_node := pg.nodes[nb]
			if !point_node_passable(nb_node, ef) do continue

			pen := max(ef.tag_penalties[nb_node.tag & 31], f32(0))
			step_cost := edge.cost * (1.0 + pen)
			tentative := g_score[cur.idx] + step_cost
			if tentative < g_score[nb] {
				g_score[nb] = tentative
				parent[nb] = cur.idx
				parent_edge[nb] = i32(ei)
				h := linalg.length(goal_pos - nb_node.position)
				heap_push(&open, _PHeap_Item{idx = nb, f = tentative + h})
			}
		}
	}

	target := end_idx if found else best_partial
	if !found && target == start_idx {
		return .Unreachable
	}

	rev_nodes := make([dynamic]i32, 0, 32, context.temp_allocator)
	rev_edges := make([dynamic]i32, 0, 32, context.temp_allocator)
	for cur := target; cur != -1; cur = parent[cur] {
		append(&rev_nodes, cur)
		append(&rev_edges, parent_edge[cur])
	}

	count := len(rev_nodes)
	for k := count - 1; k >= 0; k -= 1 {
		ni := rev_nodes[k]
		wp_idx := len(out_res.waypoints)
		append(&out_res.nodes, Node_Ref{graph_id = 0, node_index = u32(ni)})
		append(&out_res.waypoints, pg.nodes[ni].position)
		if k > 0 {
			next_ei := rev_edges[k - 1]
			if next_ei >= 0 && int(next_ei) < len(pg.nodes[ni].edges) {
				e := pg.nodes[ni].edges[next_ei]
				if e.is_link {
					append(&out_res.link_spans, Path_Link_Span{
						waypoint_index = wp_idx,
						kind           = e.link_kind,
						arc_height     = e.arc_height,
					})
				}
			}
		}
	}

	if smooth && len(out_res.waypoints) > 2 {
		nav_modifier_smooth(out_res)
	}

	out_res.total_cost = g_score[target]
	out_res.status = .Complete if found else .Partial
	return out_res.status
}
