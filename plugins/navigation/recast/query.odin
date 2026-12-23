package navigation_recast

// Stage 7: 3D NavMesh spatial queries, multi-tile A* polygon corridor search,
// and Simple Stupid Funnel Algorithm (SSFA) straight-path string pulling.

import "core:math"
import "core:math/linalg"

Query_Filter :: struct {
	tag_mask:      u32,
	tag_penalties: [32]f32,
}

query_filter_default :: proc() -> Query_Filter {
	return Query_Filter{tag_mask = ~u32(0)}
}

Corridor_Step :: struct {
	ref:             Poly_Ref,
	via_off_mesh:    bool,
	link_kind:       u8,
	arc_height:      f32,
	link_start_pos:  [3]f32,
	link_end_pos:    [3]f32,
}

Straight_Link_Span :: struct {
	waypoint_index: int,
	kind:           u8,
	arc_height:     f32,
}

Query_Status :: enum u8 {
	Unreachable,
	Complete,
	Partial,
}

poly_passable :: proc(area: u8, filter: Query_Filter) -> bool {
	mask := filter.tag_mask
	if mask == 0 do mask = ~u32(0)
	return (mask & (u32(1) << (area & 31))) != 0
}

// Computes the closest point on a convex polygon `p` to `pos` in XZ and
// interpolates its Y elevation on the polygon's vertices.
@(private = "file")
_closest_point_on_poly :: proc(tile: ^Nav_Tile, p: Nav_Poly, pos: [3]f32) -> (closest: [3]f32, inside: bool) {
	vc := int(p.vert_count)
	if vc < 3 do return p.center, false

	// Point-in-polygon check in XZ (works for either CW or CCW convex polygons).
	pos_sign := 0
	neg_sign := 0
	for i in 0 ..< vc {
		a := tile.verts[p.verts[i]]
		b := tile.verts[p.verts[(i + 1) % vc]]
		cross := (b.x - a.x) * (pos.z - a.z) - (b.z - a.z) * (pos.x - a.x)
		if cross > 1e-5 do pos_sign += 1
		else if cross < -1e-5 do neg_sign += 1
	}

	if pos_sign == 0 || neg_sign == 0 {
		// Inside polygon in XZ: exact barycentric Y interpolation on the triangle fan.
		v0 := tile.verts[p.verts[0]]
		for k in 1 ..< vc - 1 {
			v1 := tile.verts[p.verts[k]]
			v2 := tile.verts[p.verts[k + 1]]
			denom := (v1.z - v2.z) * (v0.x - v2.x) + (v2.x - v1.x) * (v0.z - v2.z)
			if abs(denom) < 1e-6 do continue
			w0 := ((v1.z - v2.z) * (pos.x - v2.x) + (v2.x - v1.x) * (pos.z - v2.z)) / denom
			w1 := ((v2.z - v0.z) * (pos.x - v2.x) + (v0.x - v2.x) * (pos.z - v2.z)) / denom
			w2 := 1.0 - w0 - w1
			if w0 >= -1e-3 && w1 >= -1e-3 && w2 >= -1e-3 {
				y := w0 * v0.y + w1 * v1.y + w2 * v2.y
				return {pos.x, y, pos.z}, true
			}
		}
		return {pos.x, p.center.y, pos.z}, true
	}

	// Outside polygon: project onto closest boundary edge in XZ.
	best_d2 := f32(1e30)
	best_pt := p.center
	for i in 0 ..< vc {
		a := tile.verts[p.verts[i]]
		b := tile.verts[p.verts[(i + 1) % vc]]
		abx := b.x - a.x
		abz := b.z - a.z
		len2 := abx * abx + abz * abz
		t := f32(0)
		if len2 > 1e-6 {
			t = clamp(((pos.x - a.x) * abx + (pos.z - a.z) * abz) / len2, 0, 1)
		}
		px := a.x + abx * t
		pz := a.z + abz * t
		py := a.y + (b.y - a.y) * t
		dx := pos.x - px
		dz := pos.z - pz
		d2 := dx * dx + dz * dz
		if d2 < best_d2 {
			best_d2 = d2
			best_pt = {px, py, pz}
		}
	}
	return best_pt, false
}

// Raycasts a 3D ray `(origin, dir)` against all polygons in `nm`, returning the
// closest hit point and polygon reference (used by 3D click-to-move and multi-level
// Scene-view Path Test handles).
nav_mesh_raycast :: proc(
	nm: ^Nav_Mesh,
	origin, dir: [3]f32,
) -> (hit: [3]f32, hit_ref: Poly_Ref, ok: bool) {
	hit_ref = POLY_REF_INVALID
	if nm == nil do return {}, hit_ref, false
	best_t := f32(1e30)
	EPS :: f32(1e-6)
	for &tile, ti in nm.tiles {
		for &poly, pi in tile.polys {
			n := int(poly.vert_count)
			if n < 3 do continue
			v0 := tile.verts[poly.verts[0]]
			for k in 1 ..< n - 1 {
				v1 := tile.verts[poly.verts[k]]
				v2 := tile.verts[poly.verts[k + 1]]
				e1 := v1 - v0
				e2 := v2 - v0
				h := linalg.cross(dir, e2)
				a := linalg.dot(e1, h)
				if abs(a) < EPS do continue
				f := 1.0 / a
				s := origin - v0
				u := f * linalg.dot(s, h)
				if u < 0 || u > 1 do continue
				q := linalg.cross(s, e1)
				v := f * linalg.dot(dir, q)
				if v < 0 || u + v > 1 do continue
				t := f * linalg.dot(e2, q)
				if t > EPS && t < best_t {
					best_t = t
					hit = origin + dir * t
					hit_ref = Poly_Ref{tile = i32(ti), poly = i32(pi)}
					ok = true
				}
			}
		}
	}
	return hit, hit_ref, ok
}

// Finds the closest walkable polygon in `nm` to `pos` within `half_extents`.
nav_mesh_find_nearest_poly :: proc(
	nm: ^Nav_Mesh,
	pos: [3]f32,
	half_extents: [3]f32,
	filter: Query_Filter,
) -> (best_ref: Poly_Ref, best_pt: [3]f32, ok: bool) {
	best_ref = POLY_REF_INVALID
	if nm == nil || len(nm.tiles) == 0 do return best_ref, pos, false

	qmin := pos - half_extents
	qmax := pos + half_extents
	tx0 := clamp(i32(math.floor((qmin.x - nm.origin.x) / nm.tile_width)), 0, nm.tiles_x - 1)
	tx1 := clamp(i32(math.floor((qmax.x - nm.origin.x) / nm.tile_width)), 0, nm.tiles_x - 1)
	tz0 := clamp(i32(math.floor((qmin.z - nm.origin.z) / nm.tile_height)), 0, nm.tiles_z - 1)
	tz1 := clamp(i32(math.floor((qmax.z - nm.origin.z) / nm.tile_height)), 0, nm.tiles_z - 1)

	best_score := f32(1e30)
	for tz := tz0; tz <= tz1; tz += 1 {
		for tx := tx0; tx <= tx1; tx += 1 {
			ti := tz * nm.tiles_x + tx
			tile := &nm.tiles[ti]
			for p, pi in tile.polys {
				if !poly_passable(p.area, filter) do continue
				if p.bmax.x < qmin.x || p.bmin.x > qmax.x ||
				   p.bmax.y < qmin.y || p.bmin.y > qmax.y ||
				   p.bmax.z < qmin.z || p.bmin.z > qmax.z {
					continue
				}
				cp, _ := _closest_point_on_poly(tile, p, pos)
				dx := cp.x - pos.x
				dy := cp.y - pos.y
				dz := cp.z - pos.z
				// Weight vertical difference slightly so multi-level floors select the right story.
				score := dx * dx + dz * dz + dy * dy * 1.5
				if score < best_score {
					best_score = score
					best_ref = Poly_Ref{tile = ti, poly = i32(pi)}
					best_pt = cp
					ok = true
				}
			}
		}
	}
	return best_ref, best_pt, ok
}

@(private = "file")
_AStar_Node :: struct {
	key: i32,
	f:   f32,
}

@(private = "file")
_heap_push :: proc(h: ^[dynamic]_AStar_Node, item: _AStar_Node) {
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
_heap_pop :: proc(h: ^[dynamic]_AStar_Node) -> _AStar_Node {
	top := h[0]
	last := len(h) - 1
	h[0] = h[last]
	resize(h, last)
	i := 0
	for {
		l := 2 * i + 1
		r := 2 * i + 2
		s := i
		if l < len(h) && h[l].f < h[s].f do s = l
		if r < len(h) && h[r].f < h[s].f do s = r
		if s == i do break
		h[i], h[s] = h[s], h[i]
		i = s
	}
	return top
}

// Runs A* over the tiled polygon graph from `start_ref` to `end_ref`,
// writing the sequence of `Corridor_Step`s into `out_corridor`.
nav_mesh_find_corridor :: proc(
	nm: ^Nav_Mesh,
	start_ref, end_ref: Poly_Ref,
	start_pos, end_pos: [3]f32,
	filter: Query_Filter,
	out_corridor: ^[dynamic]Corridor_Step,
) -> (status: Query_Status, total_cost: f32) {
	clear(out_corridor)
	if nm == nil || start_ref == POLY_REF_INVALID || end_ref == POLY_REF_INVALID {
		return .Unreachable, 0
	}

	// Build flat poly-offset table across tiles so A* uses compact dense arrays.
	tile_offsets := make([]i32, len(nm.tiles), context.temp_allocator)
	total_polys := i32(0)
	for t, ti in nm.tiles {
		tile_offsets[ti] = total_polys
		total_polys += i32(len(t.polys))
	}
	if total_polys == 0 do return .Unreachable, 0

	flat_to_ref :: proc(nm: ^Nav_Mesh, tile_offsets: []i32, idx: i32) -> Poly_Ref {
		for ti := len(nm.tiles) - 1; ti >= 0; ti -= 1 {
			if idx >= tile_offsets[ti] {
				return Poly_Ref{tile = i32(ti), poly = idx - tile_offsets[ti]}
			}
		}
		return POLY_REF_INVALID
	}

	start_idx := tile_offsets[start_ref.tile] + start_ref.poly
	end_idx := tile_offsets[end_ref.tile] + end_ref.poly

	if start_idx == end_idx {
		append(out_corridor, Corridor_Step{ref = start_ref})
		return .Complete, linalg.length(end_pos - start_pos)
	}

	g_score := make([]f32, total_polys, context.temp_allocator)
	came_from := make([]i32, total_polys, context.temp_allocator)
	came_portal := make([]i32, total_polys, context.temp_allocator) // -1 = intra-tile edge, >=0 = portal idx in prev tile
	closed := make([]bool, total_polys, context.temp_allocator)
	for i in 0 ..< total_polys {
		g_score[i] = 1e30
		came_from[i] = -1
		came_portal[i] = -1
	}

	heap := make([dynamic]_AStar_Node, 0, 128, context.temp_allocator)
	g_score[start_idx] = 0
	_heap_push(&heap, _AStar_Node{key = start_idx, f = linalg.length(end_pos - start_pos)})

	reached := false
	best_idx := start_idx
	best_h := linalg.length(end_pos - start_pos)

	for len(heap) > 0 {
		cur := _heap_pop(&heap)
		ci := cur.key
		if closed[ci] do continue
		closed[ci] = true

		if ci == end_idx {
			reached = true
			best_idx = ci
			break
		}

		cref := flat_to_ref(nm, tile_offsets, ci)
		ctile := &nm.tiles[cref.tile]
		cpoly := ctile.polys[cref.poly]

		ch := linalg.length(end_pos - cpoly.center)
		if ch < best_h {
			best_h = ch
			best_idx = ci
		}

		// 1. Expand intra-tile neighbors.
		vc := int(cpoly.vert_count)
		for ei in 0 ..< vc {
			nei := cpoly.neis[ei]
			if nei == NULL_NEI do continue
			ni := tile_offsets[cref.tile] + i32(nei)
			if closed[ni] do continue
			npoly := ctile.polys[nei]
			if !poly_passable(npoly.area, filter) do continue
			pen := max(filter.tag_penalties[npoly.area & 31], f32(0))
			step_cost := linalg.length(npoly.center - cpoly.center) * (1.0 + pen)
			tentative := g_score[ci] + step_cost
			if tentative < g_score[ni] {
				g_score[ni] = tentative
				came_from[ni] = ci
				came_portal[ni] = -1
				_heap_push(&heap, _AStar_Node{key = ni, f = tentative + linalg.length(end_pos - npoly.center)})
			}
		}

		// 2. Expand cross-tile and off-mesh portals.
		if int(cref.poly) < len(ctile.poly_portal_start) {
			pstart := ctile.poly_portal_start[cref.poly]
			pcount := ctile.poly_portal_count[cref.poly]
			for pk := pstart; pk < pstart + pcount; pk += 1 {
				pt := ctile.portals[pk]
				ni := tile_offsets[pt.target.tile] + pt.target.poly
				if closed[ni] do continue
				npoly := nm.tiles[pt.target.tile].polys[pt.target.poly]
				if !poly_passable(npoly.area, filter) do continue
				if pt.is_off_mesh && !poly_passable(pt.area, filter) do continue

				step_cost: f32
				if pt.is_off_mesh {
					pen := max(filter.tag_penalties[pt.area & 31], f32(0))
					step_cost = max(linalg.length(pt.end_pos - pt.start_pos), f32(0.1)) * pt.cost_multiplier * (1.0 + pen)
				} else {
					pen := max(filter.tag_penalties[npoly.area & 31], f32(0))
					step_cost = linalg.length(npoly.center - cpoly.center) * (1.0 + pen)
				}
				tentative := g_score[ci] + step_cost
				if tentative < g_score[ni] {
					g_score[ni] = tentative
					came_from[ni] = ci
					came_portal[ni] = pk
					_heap_push(&heap, _AStar_Node{key = ni, f = tentative + linalg.length(end_pos - npoly.center)})
				}
			}
		}
	}

	if !reached && best_idx == start_idx {
		return .Unreachable, 0
	}

	rev := make([dynamic]i32, 0, 64, context.temp_allocator)
	for cur := best_idx; cur != -1; cur = came_from[cur] {
		append(&rev, cur)
	}
	for i := len(rev) - 1; i >= 0; i -= 1 {
		idx := rev[i]
		ref := flat_to_ref(nm, tile_offsets, idx)
		step := Corridor_Step{ref = ref}
		if i < len(rev) - 1 {
			prev_idx := rev[i + 1]
			pk := came_portal[idx]
			if pk >= 0 {
				prev_ref := flat_to_ref(nm, tile_offsets, prev_idx)
				pt := nm.tiles[prev_ref.tile].portals[pk]
				if pt.is_off_mesh {
					step.via_off_mesh = true
					step.link_kind = pt.link_kind
					step.arc_height = pt.arc_height
					step.link_start_pos = pt.start_pos
					step.link_end_pos = pt.end_pos
				}
			}
		}
		append(out_corridor, step)
	}
	return (.Complete if reached else .Partial), g_score[best_idx]
}

@(private = "file")
_tri_area_2d :: proc(a, b, c: [3]f32) -> f32 {
	return (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
}

@(private = "file")
_veq_2d :: proc(a, b: [3]f32) -> bool {
	dx := a.x - b.x
	dz := a.z - b.z
	return dx * dx + dz * dz < 1e-6
}

// Finds the portal segment `(left, right)` shared by consecutive corridor polygons `a -> b`.
@(private = "file")
_get_portal_points :: proc(nm: ^Nav_Mesh, a, b: Poly_Ref) -> (left, right: [3]f32, ok: bool) {
	ta := &nm.tiles[a.tile]
	pa := ta.polys[a.poly]
	vc := int(pa.vert_count)

	if a.tile == b.tile {
		for ei in 0 ..< vc {
			if pa.neis[ei] == u16(b.poly) {
				v0 := ta.verts[pa.verts[ei]]
				v1 := ta.verts[pa.verts[(ei + 1) % vc]]
				// Orient (left, right) so `_tri_area_2d(pa.center, left, right) >= 0`
				// as required by `_funnel_segment`.
				if _tri_area_2d(pa.center, v0, v1) >= 0 {
					return v0, v1, true
				}
				return v1, v0, true
			}
		}
		// Check intra-tile T-junction portals (from 2D Navmesh Cutting).
		if int(a.poly) < len(ta.poly_portal_start) {
			pstart := ta.poly_portal_start[a.poly]
			pcount := ta.poly_portal_count[a.poly]
			for pk := pstart; pk < pstart + pcount; pk += 1 {
				pt := ta.portals[pk]
				if pt.target == b && !pt.is_off_mesh {
					v0 := pt.start_pos
					v1 := pt.end_pos
					if _tri_area_2d(pa.center, v0, v1) >= 0 {
						return v0, v1, true
					}
					return v1, v0, true
				}
			}
		}
	} else {
		pstart := ta.poly_portal_start[a.poly]
		pcount := ta.poly_portal_count[a.poly]
		for pk := pstart; pk < pstart + pcount; pk += 1 {
			pt := ta.portals[pk]
			if pt.target == b && !pt.is_off_mesh {
				v0 := pt.start_pos
				v1 := pt.end_pos
				if _veq_2d(v0, v1) && int(pt.edge) < vc {
					v0 = ta.verts[pa.verts[pt.edge]]
					v1 = ta.verts[pa.verts[(int(pt.edge) + 1) % vc]]
				}
				if _tri_area_2d(pa.center, v0, v1) >= 0 {
					return v0, v1, true
				}
				return v1, v0, true
			}
		}
	}
	return {}, {}, false
}

// Intersects 2D XZ segment (p0 -> p1) with portal segment (a -> b).
// Returns parameters `t` along (p0 -> p1) and `u` along (a -> b) when they cross.
@(private = "file")
_seg_intersect_2d :: proc(p0, p1, a, b: [3]f32) -> (t, u: f32, ok: bool) {
	rx := p1.x - p0.x
	rz := p1.z - p0.z
	sx := b.x - a.x
	sz := b.z - a.z
	denom := rx * sz - rz * sx
	if abs(denom) < 1e-6 do return 0, 0, false
	qpx := a.x - p0.x
	qpz := a.z - p0.z
	t = (qpx * sz - qpz * sx) / denom
	u = (qpx * rz - qpz * rx) / denom
	if t > 0.01 && t < 0.99 && u >= -0.02 && u <= 1.02 {
		return t, clamp(u, 0, 1), true
	}
	return 0, 0, false
}

// Emits `p1` after inserting any intermediate portal crossings where the 3D surface
// elevation bends (e.g., floor -> ramp -> bridge) so the straight path hugs 3D geometry.
@(private = "file")
_emit_3d_segment :: proc(
	p0, p1: [3]f32,
	portals_l, portals_r: [][3]f32,
	from_portal, to_portal: int,
	out_waypoints: ^[dynamic][3]f32,
) {
	Crossing :: struct {
		t:  f32,
		pt: [3]f32,
	}
	crossings := make([dynamic]Crossing, 0, 16, context.temp_allocator)
	lo := max(from_portal, 1)
	hi := min(to_portal, len(portals_l) - 2)
	for pi := lo; pi <= hi; pi += 1 {
		l := portals_l[pi]
		r := portals_r[pi]
		if t, u, ok := _seg_intersect_2d(p0, p1, l, r); ok {
			append(&crossings, Crossing{t = t, pt = linalg.lerp(l, r, u)})
		}
	}

	// Insertion-sort crossings by `t` (small slice, typically 0..12 elements).
	for i := 1; i < len(crossings); i += 1 {
		key := crossings[i]
		j := i - 1
		for j >= 0 && crossings[j].t > key.t {
			crossings[j + 1] = crossings[j]
			j -= 1
		}
		crossings[j + 1] = key
	}

	// Build chain [p0, crossings..., p1] and emit only slope-change points (> 5 cm Y bend).
	chain := make([dynamic][3]f32, 0, len(crossings) + 2, context.temp_allocator)
	append(&chain, p0)
	for c in crossings {
		if !_veq_2d(chain[len(chain) - 1], c.pt) {
			append(&chain, c.pt)
		}
	}
	if !_veq_2d(chain[len(chain) - 1], p1) {
		append(&chain, p1)
	}

	if len(chain) <= 2 {
		if !_veq_2d(out_waypoints[len(out_waypoints) - 1], p1) {
			append(out_waypoints, p1)
		}
		return
	}

	// Keep intermediate points where Y deviates from the straight line between the last
	// emitted point and the next point (Douglas-Peucker in 1D height along the segment).
	last_emitted := chain[0]
	for idx := 1; idx < len(chain) - 1; idx += 1 {
		cur := chain[idx]
		nxt := chain[idx + 1]
		d_prev := math.hypot(cur.x - last_emitted.x, cur.z - last_emitted.z)
		d_next := math.hypot(nxt.x - cur.x, nxt.z - cur.z)
		if d_prev + d_next < 1e-4 do continue
		frac := d_prev / (d_prev + d_next)
		interp_y := last_emitted.y + (nxt.y - last_emitted.y) * frac
		if abs(cur.y - interp_y) > 0.05 {
			append(out_waypoints, cur)
			last_emitted = cur
		}
	}
	if !_veq_2d(out_waypoints[len(out_waypoints) - 1], p1) {
		append(out_waypoints, p1)
	}
}

@(private = "file")
_funnel_segment :: proc(
	nm: ^Nav_Mesh,
	start_pt, end_pt: [3]f32,
	corridor: []Corridor_Step,
	out_waypoints: ^[dynamic][3]f32,
) {
	if len(out_waypoints) == 0 || !_veq_2d(out_waypoints[len(out_waypoints) - 1], start_pt) {
		append(out_waypoints, start_pt)
	}
	if len(corridor) <= 1 {
		if !_veq_2d(start_pt, end_pt) {
			append(out_waypoints, end_pt)
		}
		return
	}

	portals_l := make([dynamic][3]f32, 0, len(corridor) + 1, context.temp_allocator)
	portals_r := make([dynamic][3]f32, 0, len(corridor) + 1, context.temp_allocator)
	append(&portals_l, start_pt)
	append(&portals_r, start_pt)

	for i in 0 ..< len(corridor) - 1 {
		l, r, ok := _get_portal_points(nm, corridor[i].ref, corridor[i + 1].ref)
		if !ok do continue
		append(&portals_l, l)
		append(&portals_r, r)
	}
	append(&portals_l, end_pt)
	append(&portals_r, end_pt)

	portal_apex := portals_l[0]
	portal_left := portals_l[0]
	portal_right := portals_r[0]
	apex_idx := 0
	left_idx := 0
	right_idx := 0

	for i := 1; i < len(portals_l); i += 1 {
		left := portals_l[i]
		right := portals_r[i]

		// Update right vertex.
		if _tri_area_2d(portal_apex, portal_right, right) <= 0 {
			if _veq_2d(portal_apex, portal_right) || _tri_area_2d(portal_apex, portal_left, right) > 0 {
				portal_right = right
				right_idx = i
			} else {
				// Right crossed over left: emit left as new apex and restart from left_idx.
				_emit_3d_segment(portal_apex, portal_left, portals_l[:], portals_r[:], apex_idx, left_idx, out_waypoints)
				portal_apex = portal_left
				apex_idx = left_idx
				portal_left = portal_apex
				portal_right = portal_apex
				left_idx = apex_idx
				right_idx = apex_idx
				i = apex_idx
				continue
			}
		}

		// Update left vertex.
		if _tri_area_2d(portal_apex, portal_left, left) >= 0 {
			if _veq_2d(portal_apex, portal_left) || _tri_area_2d(portal_apex, portal_right, left) < 0 {
				portal_left = left
				left_idx = i
			} else {
				// Left crossed over right: emit right as new apex and restart from right_idx.
				_emit_3d_segment(portal_apex, portal_right, portals_l[:], portals_r[:], apex_idx, right_idx, out_waypoints)
				portal_apex = portal_right
				apex_idx = right_idx
				portal_left = portal_apex
				portal_right = portal_apex
				left_idx = apex_idx
				right_idx = apex_idx
				i = apex_idx
				continue
			}
		}
	}

	_emit_3d_segment(portal_apex, end_pt, portals_l[:], portals_r[:], apex_idx, len(portals_l) - 1, out_waypoints)
}

// String-pulls a polygon corridor into a smooth 3D straight path using the
// Simple Stupid Funnel Algorithm, preserving off-mesh link spans verbatim.
nav_mesh_find_straight_path :: proc(
	nm: ^Nav_Mesh,
	start_pt, end_pt: [3]f32,
	corridor: []Corridor_Step,
	out_waypoints: ^[dynamic][3]f32,
	out_link_spans: ^[dynamic]Straight_Link_Span,
) {
	clear(out_waypoints)
	clear(out_link_spans)
	if nm == nil || len(corridor) == 0 do return

	seg_start_idx := 0
	seg_start_pt := start_pt

	for i := 1; i < len(corridor); i += 1 {
		if corridor[i].via_off_mesh {
			_funnel_segment(nm, seg_start_pt, corridor[i].link_start_pos, corridor[seg_start_idx:i], out_waypoints)
			span_wp_idx := max(len(out_waypoints) - 1, 0)
			append(out_link_spans, Straight_Link_Span{
				waypoint_index = span_wp_idx,
				kind           = corridor[i].link_kind,
				arc_height     = corridor[i].arc_height,
			})
			append(out_waypoints, corridor[i].link_end_pos)
			seg_start_idx = i
			seg_start_pt = corridor[i].link_end_pos
		}
	}
	_funnel_segment(nm, seg_start_pt, end_pt, corridor[seg_start_idx:], out_waypoints)
}
