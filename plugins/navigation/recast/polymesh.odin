package navigation_recast

// Stage 5: Contour ear-clipping triangulation + greedy convex polygon merging
// (up to `POLY_MAX_VERTS = 6`) + intra-tile polygon adjacency.

import "base:runtime"

@(private = "file")
_area2 :: proc(a, b, c: Contour_Vert) -> i32 {
	return (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
}

@(private = "file")
_left :: proc(a, b, c: Contour_Vert) -> bool {
	return _area2(a, b, c) < 0
}

@(private = "file")
_left_on :: proc(a, b, c: Contour_Vert) -> bool {
	return _area2(a, b, c) <= 0
}

@(private = "file")
_collinear :: proc(a, b, c: Contour_Vert) -> bool {
	return _area2(a, b, c) == 0
}

@(private = "file")
_between :: proc(a, b, c: Contour_Vert) -> bool {
	if !_collinear(a, b, c) do return false
	if a.x != b.x {
		return (a.x <= c.x && c.x <= b.x) || (a.x >= c.x && c.x >= b.x)
	}
	return (a.z <= c.z && c.z <= b.z) || (a.z >= c.z && c.z >= b.z)
}

@(private = "file")
_intersect_prop :: proc(a, b, c, d: Contour_Vert) -> bool {
	if _collinear(a, b, c) || _collinear(a, b, d) || _collinear(c, d, a) || _collinear(c, d, b) {
		return false
	}
	return (_left(a, b, c) != _left(a, b, d)) && (_left(c, d, a) != _left(c, d, b))
}

@(private = "file")
_intersect :: proc(a, b, c, d: Contour_Vert) -> bool {
	if _intersect_prop(a, b, c, d) do return true
	if _between(a, b, c) || _between(a, b, d) || _between(c, d, a) || _between(c, d, b) do return true
	return false
}

@(private = "file")
_veq :: proc(a, b: Contour_Vert) -> bool {
	return a.x == b.x && a.z == b.z
}

@(private = "file")
_in_cone :: proc(i, j: int, verts: []Contour_Vert, indices: []int) -> bool {
	n := len(indices)
	pi := verts[indices[i]]
	pj := verts[indices[j]]
	pi1 := verts[indices[(i + 1) % n]]
	pin1 := verts[indices[(i + n - 1) % n]]
	if _left_on(pin1, pi, pi1) {
		return _left(pi, pj, pin1) && _left(pj, pi, pi1)
	}
	return !(_left_on(pi, pj, pi1) && _left_on(pj, pi, pin1))
}

@(private = "file")
_diagonal_ie :: proc(i, j: int, verts: []Contour_Vert, indices: []int) -> bool {
	n := len(indices)
	d0 := verts[indices[i]]
	d1 := verts[indices[j]]
	for k in 0 ..< n {
		k1 := (k + 1) % n
		if k == i || k1 == i || k == j || k1 == j do continue
		p0 := verts[indices[k]]
		p1 := verts[indices[k1]]
		if _veq(d0, p0) || _veq(d1, p0) || _veq(d0, p1) || _veq(d1, p1) do continue
		if _intersect(d0, d1, p0, p1) do return false
	}
	return true
}

@(private = "file")
_is_diagonal :: proc(i, j: int, verts: []Contour_Vert, indices: []int) -> bool {
	return _in_cone(i, j, verts, indices) && _in_cone(j, i, verts, indices) && _diagonal_ie(i, j, verts, indices)
}

@(private = "file")
_triangulate_contour :: proc(verts: []Contour_Vert, out_tris: ^[dynamic][3]int) -> bool {
	n := len(verts)
	if n < 3 do return false

	// Ensure winding matches Recast's `_left` convention (signed area < 0).
	signed_area := i64(0)
	for i in 0 ..< n {
		a := verts[i]
		b := verts[(i + 1) % n]
		signed_area += i64(a.x) * i64(b.z) - i64(b.x) * i64(a.z)
	}

	indices := make([dynamic]int, n, context.temp_allocator)
	if signed_area < 0 {
		for i in 0 ..< n do indices[i] = i
	} else {
		for i in 0 ..< n do indices[i] = n - 1 - i
	}

	for len(indices) > 3 {
		m := len(indices)
		best_i := -1
		best_len := i32(0x7FFFFFFF)
		for i in 0 ..< m {
			i1 := (i + 1) % m
			i2 := (i + 2) % m
			p0 := verts[indices[i]]
			p1 := verts[indices[i1]]
			p2 := verts[indices[i2]]
			// Never clip a zero-area (2D-collinear) sliver ear along a straight ramp/bridge edge.
			if _area2(p0, p1, p2) >= 0 do continue
			if _is_diagonal(i, i2, verts, indices[:]) {
				dx := p2.x - p0.x
				dz := p2.z - p0.z
				d2 := dx * dx + dz * dz
				if d2 < best_len {
					best_len = d2
					best_i = i
				}
			}
		}
		if best_i == -1 {
			// Relaxed fallback: pick the shortest non-collinear ear with strictly negative area.
			for i in 0 ..< m {
				i1 := (i + 1) % m
				i2 := (i + 2) % m
				p0 := verts[indices[i]]
				p1 := verts[indices[i1]]
				p2 := verts[indices[i2]]
				if _area2(p0, p1, p2) < 0 {
					dx := p2.x - p0.x
					dz := p2.z - p0.z
					d2 := dx * dx + dz * dz
					if d2 < best_len {
						best_len = d2
						best_i = i
					}
				}
			}
		}
		if best_i == -1 {
			// All remaining vertices are collinear in XZ; stop without emitting degenerate slivers.
			break
		}
		i1 := (best_i + 1) % m
		i2 := (best_i + 2) % m
		append(out_tris, [3]int{indices[best_i], indices[i1], indices[i2]})
		ordered_remove(&indices, i1)
	}

	if len(indices) == 3 {
		if _area2(verts[indices[0]], verts[indices[1]], verts[indices[2]]) < 0 {
			append(out_tris, [3]int{indices[0], indices[1], indices[2]})
		}
	}
	return len(out_tris) > 0
}

@(private = "file")
_poly_vert_count :: proc(p: []u16, nvp: int) -> int {
	for i in 0 ..< nvp {
		if p[i] == NULL_NEI do return i
	}
	return nvp
}

@(private = "file")
_can_merge_polys :: proc(
	pa, pb: []u16,
	nvp: int,
	verts: [][3]u16,
) -> (ea, eb: int, ok: bool) {
	na := _poly_vert_count(pa, nvp)
	nb := _poly_vert_count(pb, nvp)
	if na + nb - 2 > nvp do return -1, -1, false

	// Find shared edge (opposite winding: pa[i]->pa[i+1] == pb[j+1]->pb[j]).
	ea, eb = -1, -1
	for i in 0 ..< na {
		va0 := pa[i]
		va1 := pa[(i + 1) % na]
		for j in 0 ..< nb {
			vb0 := pb[j]
			vb1 := pb[(j + 1) % nb]
			if va0 == vb1 && va1 == vb0 {
				ea = i
				eb = j
				break
			}
		}
		if ea != -1 do break
	}
	if ea == -1 do return -1, -1, false

	// Check convexity at the two merged junctions.
	va_prev := verts[pa[(ea + na - 1) % na]]
	va_curr := verts[pa[ea]]
	vb_next := verts[pb[(eb + 2) % nb]]

	vb_prev := verts[pb[(eb + nb - 1) % nb]]
	vb_curr := verts[pb[eb]]
	va_next := verts[pa[(ea + 2) % na]]

	c_left :: proc(a, b, c: [3]u16) -> bool {
		return (i32(b.x) - i32(a.x)) * (i32(c.z) - i32(a.z)) -
		       (i32(c.x) - i32(a.x)) * (i32(b.z) - i32(a.z)) < 0
	}

	if !c_left(va_prev, va_curr, vb_next) do return -1, -1, false
	if !c_left(vb_prev, vb_curr, va_next) do return -1, -1, false

	// Prevent merging non-coplanar polygons (e.g. a sloped ramp with a flat bridge deck).
	p0 := verts[pa[0]]
	p1 := verts[pa[1]]
	p2 := verts[pa[2]]
	e1x := f32(i32(p1.x) - i32(p0.x))
	e1y := f32(i32(p1.y) - i32(p0.y))
	e1z := f32(i32(p1.z) - i32(p0.z))
	e2x := f32(i32(p2.x) - i32(p0.x))
	e2y := f32(i32(p2.y) - i32(p0.y))
	e2z := f32(i32(p2.z) - i32(p0.z))
	nx := e1y * e2z - e1z * e2y
	ny := e1z * e2x - e1x * e2z
	nz := e1x * e2y - e1y * e2x
	if abs(ny) > 1e-4 {
		for j in 0 ..< nb {
			v := verts[pb[j]]
			dx := f32(i32(v.x) - i32(p0.x))
			dz := f32(i32(v.z) - i32(p0.z))
			plane_y := f32(p0.y) - (nx * dx + nz * dz) / ny
			if abs(f32(v.y) - plane_y) > 1.25 do return -1, -1, false
		}
	}
	return ea, eb, true
}

@(private = "file")
_merge_polys :: proc(pa, pb: []u16, ea, eb, nvp: int) {
	na := _poly_vert_count(pa, nvp)
	nb := _poly_vert_count(pb, nvp)
	tmp: [POLY_MAX_VERTS]u16
	for k in 0 ..< POLY_MAX_VERTS do tmp[k] = NULL_NEI
	n := 0
	for i in 0 ..< na - 1 {
		tmp[n] = pa[(ea + 1 + i) % na]
		n += 1
	}
	for i in 0 ..< nb - 1 {
		tmp[n] = pb[(eb + 1 + i) % nb]
		n += 1
	}
	for k in 0 ..< nvp do pa[k] = tmp[k]
}

// Builds a convex `Poly_Mesh` with intra-tile adjacency from `cset`.
build_poly_mesh :: proc(cset: ^Contour_Set, nvp_in: int, pm: ^Poly_Mesh) -> bool {
	poly_mesh_destroy(pm)
	if cset == nil || len(cset.conts) == 0 do return false

	nvp := clamp(nvp_in, 3, POLY_MAX_VERTS)
	pm.bmin = cset.bmin
	pm.bmax = cset.bmax
	pm.cs = cset.cs
	pm.ch = cset.ch
	pm.border_size = cset.border_size
	pm.nvp = nvp
	pm.verts = make([dynamic][3]u16, 0, 128, runtime.default_allocator())
	pm.polys = make([dynamic]u16, 0, 256, runtime.default_allocator())
	pm.regs = make([dynamic]u16, 0, 64, runtime.default_allocator())
	pm.areas = make([dynamic]u8, 0, 64, runtime.default_allocator())

	// Vertex deduplication map: packed (x, y, z) -> vertex index.
	vert_map := make(map[u64]u16, 256, context.temp_allocator)
	add_vert :: proc(pm: ^Poly_Mesh, vert_map: ^map[u64]u16, x, y, z: i32) -> u16 {
		vx := u16(clamp(x, 0, 0xFFFF))
		vy := u16(clamp(y, 0, 0xFFFF))
		vz := u16(clamp(z, 0, 0xFFFF))
		key := (u64(vx) << 32) | (u64(vy) << 16) | u64(vz)
		if idx, ok := vert_map[key]; ok do return idx
		idx := u16(len(pm.verts))
		append(&pm.verts, [3]u16{vx, vy, vz})
		vert_map[key] = idx
		return idx
	}

	tris := make([dynamic][3]int, 0, 64, context.temp_allocator)
	region_polys := make([dynamic][POLY_MAX_VERTS]u16, 0, 64, context.temp_allocator)

	for cont in cset.conts {
		if len(cont.verts) < 3 do continue
		clear(&tris)
		if !_triangulate_contour(cont.verts[:], &tris) do continue

		clear(&region_polys)
		for tri in tris {
			p: [POLY_MAX_VERTS]u16
			for k in 0 ..< POLY_MAX_VERTS do p[k] = NULL_NEI
			v0 := cont.verts[tri[0]]
			v1 := cont.verts[tri[1]]
			v2 := cont.verts[tri[2]]
			p[0] = add_vert(pm, &vert_map, v0.x, v0.y, v0.z)
			p[1] = add_vert(pm, &vert_map, v1.x, v1.y, v1.z)
			p[2] = add_vert(pm, &vert_map, v2.x, v2.y, v2.z)
			if p[0] == p[1] || p[1] == p[2] || p[2] == p[0] do continue
			append(&region_polys, p)
		}

		// Greedily merge triangles into convex polygons up to `nvp` vertices.
		if nvp > 3 {
			for {
				merged := false
				outer: for i := 0; i < len(region_polys); i += 1 {
					for j := i + 1; j < len(region_polys); j += 1 {
						if ea, eb, ok := _can_merge_polys(region_polys[i][:], region_polys[j][:], nvp, pm.verts[:]); ok {
							_merge_polys(region_polys[i][:], region_polys[j][:], ea, eb, nvp)
							ordered_remove(&region_polys, j)
							merged = true
							break outer
						}
					}
				}
				if !merged do break
			}
		}

		for rp in region_polys {
			for k in 0 ..< nvp do append(&pm.polys, rp[k])
			for _ in 0 ..< nvp do append(&pm.polys, NULL_NEI)
			append(&pm.regs, cont.reg)
			append(&pm.areas, cont.area)
			pm.npolys += 1
		}
	}

	// Build intra-tile adjacency by matching undirected edges.
	Edge_Owner :: struct {
		poly: int,
		edge: int,
	}
	edge_map := make(map[u64]Edge_Owner, pm.npolys * nvp, context.temp_allocator)
	stride := nvp * 2
	for pi in 0 ..< pm.npolys {
		base := pi * stride
		vc := _poly_vert_count(pm.polys[base:base + nvp], nvp)
		for ei in 0 ..< vc {
			v0 := pm.polys[base + ei]
			v1 := pm.polys[base + ((ei + 1) % vc)]
			lo := min(v0, v1)
			hi := max(v0, v1)
			key := (u64(lo) << 16) | u64(hi)
			if prev, exists := edge_map[key]; exists {
				pm.polys[base + nvp + ei] = u16(prev.poly)
				pm.polys[prev.poly * stride + nvp + prev.edge] = u16(pi)
			} else {
				edge_map[key] = Edge_Owner{poly = pi, edge = ei}
			}
		}
	}
	return pm.npolys > 0
}
