package navigation_recast

// Real-time 2D polygon Navmesh Cutting (no tile re-voxelization):
// - Every baked `Nav_Tile` keeps an uncut snapshot (`base_verts`, `base_polys`).
// - When `Nav_Cut` obstacles move, rotate, or toggle, only overlapping tiles are
//   re-cut from their base snapshot by exact convex half-plane splitting
//   (preserving exact 3D vertex Y elevations and polygon area tags).
// - Intra-tile adjacency handles both exact shared edges (`neis`) and T-junctions
//   (via clipped `Nav_Portal`s) so corridors and funneling stay seamless.

import "core:math"
import "core:math/linalg"

CUT_MAX_VERTS :: 12

Nav_Cut :: struct {
	verts:       [CUT_MAX_VERTS][2]f32, // CCW 2D XZ convex polygon
	vert_count:  i32,
	ymin, ymax:  f32,
	bmin, bmax:  [3]f32,
	is_dual:     bool, // if true, split along border without removing interior
	dual_area:   u8,   // optional area tag override when is_dual == true (255 = keep original)
}

// Builds a 2D XZ convex quad `Nav_Cut` from an oriented 3D box (center, half-extents, yaw or rotation matrix).
nav_cut_from_box :: proc(
	center: [3]f32,
	local_half: [3]f32,
	rot: matrix[3, 3]f32,
	pad_xz: f32 = 0,
	is_dual: bool = false,
	dual_area: u8 = 255,
) -> (c: Nav_Cut) {
	// Project the 4 horizontal corners (expanded by pad_xz) into XZ.
	hx := local_half.x + pad_xz
	hz := local_half.z + pad_xz
	// Local corners in CCW order when viewed from +Y (in right-handed Y-up: (-x,-z) -> (-x,+z) -> (+x,+z) -> (+x,-z)).
	local_corners := [4][3]f32{
		{-hx, 0, -hz},
		{-hx, 0,  hz},
		{ hx, 0,  hz},
		{ hx, 0, -hz},
	}
	c.vert_count = 4
	bmin := [3]f32{1e30, 1e30, 1e30}
	bmax := [3]f32{-1e30, -1e30, -1e30}
	for lc, i in local_corners {
		w := center + rot * lc
		c.verts[i] = {w.x, w.z}
		bmin.x = min(bmin.x, w.x)
		bmax.x = max(bmax.x, w.x)
		bmin.z = min(bmin.z, w.z)
		bmax.z = max(bmax.z, w.z)
	}
	hy := abs(rot[1, 0]) * local_half.x + abs(rot[1, 1]) * local_half.y + abs(rot[1, 2]) * local_half.z
	c.ymin = center.y - hy
	c.ymax = center.y + hy
	bmin.y = c.ymin
	bmax.y = c.ymax
	c.bmin = bmin
	c.bmax = bmax
	c.is_dual = is_dual
	c.dual_area = dual_area

	// Ensure consistent CCW winding in XZ (signed area < 0 with `_cross2d`).
	_ensure_cut_winding(&c)
	return c
}

// Builds an 8-gon 2D XZ convex `Nav_Cut` from a cylinder (center, radius, height).
nav_cut_from_cylinder :: proc(
	center: [3]f32,
	radius, height: f32,
	pad_xz: f32 = 0,
	is_dual: bool = false,
	dual_area: u8 = 255,
) -> (c: Nav_Cut) {
	SEGS :: 8
	r := max(radius + pad_xz, f32(0.05))
	hy := max(height, f32(0.1)) * 0.5
	c.vert_count = SEGS
	for i in 0 ..< SEGS {
		// Negative angle steps give CCW in right-handed XZ (viewed from +Y).
		ang := -f32(i) * (2.0 * math.PI / f32(SEGS))
		c.verts[i] = {center.x + math.cos(ang) * r, center.z + math.sin(ang) * r}
	}
	c.ymin = center.y - hy
	c.ymax = center.y + hy
	c.bmin = {center.x - r, c.ymin, center.z - r}
	c.bmax = {center.x + r, c.ymax, center.z + r}
	c.is_dual = is_dual
	c.dual_area = dual_area
	_ensure_cut_winding(&c)
	return c
}

@(private = "file")
_cross2d :: proc(a, b, c: [2]f32) -> f32 {
	return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
}

@(private = "file")
_ensure_cut_winding :: proc(c: ^Nav_Cut) {
	// We want interior points to satisfy `_cross2d(v[i], v[i+1], p) <= 0`
	// (signed area < 0, matching `polymesh.odin`'s `_left` convention).
	area := f32(0)
	n := int(c.vert_count)
	for i in 0 ..< n {
		a := c.verts[i]
		b := c.verts[(i + 1) % n]
		area += a.x * b.y - b.x * a.y
	}
	if area > 0 {
		for i in 0 ..< n / 2 {
			c.verts[i], c.verts[n - 1 - i] = c.verts[n - 1 - i], c.verts[i]
		}
	}
}

@(private = "file")
_Cut_Poly :: struct {
	verts: [16][3]f32,
	count: int,
	area:  u8,
}

@(private = "file")
_cut_poly_area_xz :: proc(p: ^_Cut_Poly) -> f32 {
	if p.count < 3 do return 0
	s := f32(0)
	for i in 0 ..< p.count {
		a := p.verts[i]
		b := p.verts[(i + 1) % p.count]
		s += a.x * b.z - b.x * a.z
	}
	return abs(s) * 0.5
}

// Splits a convex 3D polygon `in_poly` by the directed 2D line `(la -> lb)` in XZ:
// - `inside`  receives the side where `_cross2d(la, lb, pt) <= 0` (cut interior side)
// - `outside` receives the side where `_cross2d(la, lb, pt) >= 0` (surviving exterior side)
@(private = "file")
_split_poly_by_line :: proc(in_poly: ^_Cut_Poly, la, lb: [2]f32) -> (inside, outside: _Cut_Poly) {
	inside.area = in_poly.area
	outside.area = in_poly.area
	n := in_poly.count
	if n < 3 do return

	EPS :: f32(1e-5)
	dists: [16]f32
	for i in 0 ..< n {
		dists[i] = _cross2d(la, lb, {in_poly.verts[i].x, in_poly.verts[i].z})
	}

	add_vert :: proc(dst: ^_Cut_Poly, v: [3]f32) {
		if dst.count >= len(dst.verts) do return
		if dst.count > 0 {
			prev := dst.verts[dst.count - 1]
			if abs(prev.x - v.x) < 1e-4 && abs(prev.z - v.z) < 1e-4 do return
		}
		dst.verts[dst.count] = v
		dst.count += 1
	}

	for i in 0 ..< n {
		j := (i + 1) % n
		va := in_poly.verts[i]
		vb := in_poly.verts[j]
		da := dists[i]
		db := dists[j]

		a_in := da <= EPS
		a_out := da >= -EPS
		if a_in do add_vert(&inside, va)
		if a_out do add_vert(&outside, va)

		// Edge strictly crosses the splitting line.
		if (da < -EPS && db > EPS) || (da > EPS && db < -EPS) {
			t := da / (da - db)
			ip := linalg.lerp(va, vb, clamp(t, 0, 1))
			add_vert(&inside, ip)
			add_vert(&outside, ip)
		}
	}

	// Clean closing duplicate if first == last.
	if inside.count > 1 {
		f0 := inside.verts[0]
		fl := inside.verts[inside.count - 1]
		if abs(f0.x - fl.x) < 1e-4 && abs(f0.z - fl.z) < 1e-4 {
			inside.count -= 1
		}
	}
	if outside.count > 1 {
		f0 := outside.verts[0]
		fl := outside.verts[outside.count - 1]
		if abs(f0.x - fl.x) < 1e-4 && abs(f0.z - fl.z) < 1e-4 {
			outside.count -= 1
		}
	}
	if inside.count < 3 || _cut_poly_area_xz(&inside) < 1e-4 do inside.count = 0
	if outside.count < 3 || _cut_poly_area_xz(&outside) < 1e-4 do outside.count = 0
	return
}

// Emits `p` into `out`, fan-splitting into convex pieces of at most `POLY_MAX_VERTS` (6) vertices.
@(private = "file")
_emit_capped_poly :: proc(p: ^_Cut_Poly, out: ^[dynamic]_Cut_Poly) {
	if p.count < 3 || _cut_poly_area_xz(p) < 1e-4 do return
	if p.count <= POLY_MAX_VERTS {
		append(out, p^)
		return
	}
	// Fan-split from vertex 0 into chunks of POLY_MAX_VERTS.
	step := POLY_MAX_VERTS - 2
	idx := 1
	for idx + 1 < p.count {
		end := min(idx + step, p.count - 1)
		sub: _Cut_Poly
		sub.area = p.area
		sub.verts[0] = p.verts[0]
		sub.count = 1
		for k := idx; k <= end; k += 1 {
			sub.verts[sub.count] = p.verts[k]
			sub.count += 1
		}
		if sub.count >= 3 && _cut_poly_area_xz(&sub) >= 1e-4 {
			append(out, sub)
		}
		idx = end
	}
}

// Subtracts convex 2D `cut` from convex 3D polygon `poly` using exact half-plane splitting.
@(private = "file")
_subtract_cut_from_poly :: proc(poly: ^_Cut_Poly, cut: ^Nav_Cut, out: ^[dynamic]_Cut_Poly) {
	// Quick 3D AABB reject.
	pmin := poly.verts[0]
	pmax := poly.verts[0]
	for i in 1 ..< poly.count {
		pmin = linalg.min(pmin, poly.verts[i])
		pmax = linalg.max(pmax, poly.verts[i])
	}
	if pmax.x < cut.bmin.x || pmin.x > cut.bmax.x ||
	   pmax.y < cut.bmin.y || pmin.y > cut.bmax.y ||
	   pmax.z < cut.bmin.z || pmin.z > cut.bmax.z {
		append(out, poly^)
		return
	}

	rem := poly^
	outside_pieces := make([dynamic]_Cut_Poly, 0, 8, context.temp_allocator)
	n := int(cut.vert_count)
	for i in 0 ..< n {
		la := cut.verts[i]
		lb := cut.verts[(i + 1) % n]
		ins, outs := _split_poly_by_line(&rem, la, lb)
		if outs.count >= 3 {
			append(&outside_pieces, outs)
		}
		if ins.count < 3 {
			// Original polygon lies completely outside this half-plane -> untouched!
			append(out, poly^)
			return
		}
		rem = ins
	}

	// Polygon actually intersected the cut: emit all surviving exterior pieces.
	for &op in outside_pieces {
		_emit_capped_poly(&op, out)
	}
	// Dual mode: keep the interior piece too (with optional area override).
	if cut.is_dual && rem.count >= 3 {
		if cut.dual_area != 255 {
			rem.area = cut.dual_area & 31
		}
		_emit_capped_poly(&rem, out)
	}
}

// Restores `tile` from its uncut base snapshot (`base_verts`, `base_polys`), applies all
// overlapping `cuts` in 2D polygon space, and rebuilds intra-tile adjacency (exact edges + T-junctions).
nav_tile_apply_cuts :: proc(tile: ^Nav_Tile, cuts: []Nav_Cut, max_climb: f32) -> [dynamic]Nav_Portal {
	intra_portals := make([dynamic]Nav_Portal, 0, 16, context.temp_allocator)
	if tile == nil || len(tile.base_polys) == 0 do return intra_portals

	// Gather only cuts overlapping this tile's 3D bounds.
	active_cuts := make([dynamic]Nav_Cut, 0, len(cuts), context.temp_allocator)
	for c in cuts {
		if c.vert_count < 3 do continue
		if c.bmax.x < tile.bmin.x || c.bmin.x > tile.bmax.x ||
		   c.bmax.z < tile.bmin.z || c.bmin.z > tile.bmax.z {
			continue
		}
		append(&active_cuts, c)
	}

	// Fast path: no cuts overlap this tile -> restore directly from base snapshot!
	if len(active_cuts) == 0 {
		resize(&tile.verts, len(tile.base_verts))
		copy(tile.verts[:], tile.base_verts[:])
		resize(&tile.polys, len(tile.base_polys))
		copy(tile.polys[:], tile.base_polys[:])
		return intra_portals
	}

	// Start from base polygons.
	work_a := make([dynamic]_Cut_Poly, 0, len(tile.base_polys) * 2, context.temp_allocator)
	work_b := make([dynamic]_Cut_Poly, 0, len(tile.base_polys) * 2, context.temp_allocator)
	for &bp in tile.base_polys {
		cp: _Cut_Poly
		cp.count = int(bp.vert_count)
		cp.area = bp.area
		for k in 0 ..< cp.count {
			cp.verts[k] = tile.base_verts[bp.verts[k]]
		}
		append(&work_a, cp)
	}

	for &cut in active_cuts {
		clear(&work_b)
		for &poly in work_a {
			_subtract_cut_from_poly(&poly, &cut, &work_b)
		}
		work_a, work_b = work_b, work_a
		if len(work_a) == 0 do break
	}

	// Weld vertices (quantized to 1 mm) and write `tile.verts` + `tile.polys`.
	clear(&tile.verts)
	clear(&tile.polys)
	vert_map := make(map[u64]u16, len(work_a) * 4, context.temp_allocator)
	add_welded_vert :: proc(verts: ^[dynamic][3]f32, vmap: ^map[u64]u16, p: [3]f32) -> u16 {
		qx := u64(i64(math.round(p.x * 1000.0)) & 0x1FFFFF)
		qy := u64(i64(math.round(p.y * 1000.0)) & 0x1FFFFF)
		qz := u64(i64(math.round(p.z * 1000.0)) & 0x1FFFFF)
		key := (qx << 42) | (qy << 21) | qz
		if idx, ok := vmap[key]; ok do return idx
		idx := u16(len(verts))
		append(verts, p)
		vmap[key] = idx
		return idx
	}

	for &cp in work_a {
		if cp.count < 3 || cp.count > POLY_MAX_VERTS do continue
		np: Nav_Poly
		for k in 0 ..< POLY_MAX_VERTS {
			np.verts[k] = NULL_NEI
			np.neis[k] = NULL_NEI
		}
		pmin := [3]f32{1e30, 1e30, 1e30}
		pmax := [3]f32{-1e30, -1e30, -1e30}
		sum := [3]f32{}
		for k in 0 ..< cp.count {
			vi := add_welded_vert(&tile.verts, &vert_map, cp.verts[k])
			np.verts[k] = vi
			v := tile.verts[vi]
			pmin = linalg.min(pmin, v)
			pmax = linalg.max(pmax, v)
			sum += v
		}
		np.vert_count = u8(cp.count)
		np.area = cp.area
		np.bmin = pmin
		np.bmax = pmax
		np.center = sum / f32(cp.count)
		append(&tile.polys, np)
	}

	// Rebuild intra-tile adjacency:
	// 1. Exact shared opposite edges -> `poly.neis[ei]`
	// 2. Collinear overlapping edges (T-junctions from cuts) -> `intra_portals` (handled seamlessly by A* & funnel!).
	y_tol := max(max_climb, f32(0.25)) + 0.15
	np_count := len(tile.polys)
	for i in 0 ..< np_count {
		pa := &tile.polys[i]
		vca := int(pa.vert_count)
		for j := i + 1; j < np_count; j += 1 {
			pb := &tile.polys[j]
			if pa.bmax.x + 0.02 < pb.bmin.x || pa.bmin.x - 0.02 > pb.bmax.x ||
			   pa.bmax.z + 0.02 < pb.bmin.z || pa.bmin.z - 0.02 > pb.bmax.z ||
			   pa.bmax.y + y_tol < pb.bmin.y || pa.bmin.y - y_tol > pb.bmax.y {
				continue
			}
			vcb := int(pb.vert_count)
			for ea in 0 ..< vca {
				va0_i := pa.verts[ea]
				va1_i := pa.verts[(ea + 1) % vca]
				va0 := tile.verts[va0_i]
				va1 := tile.verts[va1_i]
				for eb in 0 ..< vcb {
					vb0_i := pb.verts[eb]
					vb1_i := pb.verts[(eb + 1) % vcb]
					if va0_i == vb1_i && va1_i == vb0_i {
						pa.neis[ea] = u16(j)
						pb.neis[eb] = u16(i)
						continue
					}
					// Check collinear opposite-direction overlap (T-junction).
					vb0 := tile.verts[vb0_i]
					vb1 := tile.verts[vb1_i]
					ax := va1.x - va0.x
					az := va1.z - va0.z
					alen2 := ax * ax + az * az
					if alen2 < 1e-5 do continue
					alen := math.sqrt(alen2)
					dx := ax / alen
					dz := az / alen

					// Distance of vb0 and vb1 from line (va0 -> va1) in XZ.
					d0 := abs((vb0.x - va0.x) * (-dz) + (vb0.z - va0.z) * dx)
					d1 := abs((vb1.x - va0.x) * (-dz) + (vb1.z - va0.z) * dx)
					if d0 > 0.02 || d1 > 0.02 do continue

					// Project vb0, vb1 onto ray (va0 -> va1).
					t0 := (vb0.x - va0.x) * dx + (vb0.z - va0.z) * dz
					t1 := (vb1.x - va0.x) * dx + (vb1.z - va0.z) * dz
					ov0 := max(f32(0), min(t0, t1))
					ov1 := min(alen, max(t0, t1))
					if ov1 - ov0 < 0.03 do continue

					// Check Y alignment at overlap midpoint.
					tm := (ov0 + ov1) * 0.5
					ya := linalg.lerp(va0.y, va1.y, clamp(tm / alen, 0, 1))
					blen := max(abs(t1 - t0), f32(1e-4))
					yb := linalg.lerp(vb0.y, vb1.y, clamp(abs(tm - t0) / blen, 0, 1))
					if abs(ya - yb) > y_tol do continue

					p0 := linalg.lerp(va0, va1, clamp(ov0 / alen, 0, 1))
					p1 := linalg.lerp(va0, va1, clamp(ov1 / alen, 0, 1))
					// Encode source poly index in `link_kind` temporarily (consumed by `nav_mesh_apply_cuts`).
					// Actually store both directions in a clean pair via `area` / `target`:
					// We attach intra-tile T-junction portals via `tile.cut_portals` below!
					append(&intra_portals, Nav_Portal{
						target    = Poly_Ref{tile = i32(i), poly = i32(j)}, // from poly i -> poly j
						edge      = u8(ea),
						start_pos = p0,
						end_pos   = p1,
					})
					append(&intra_portals, Nav_Portal{
						target    = Poly_Ref{tile = i32(j), poly = i32(i)}, // from poly j -> poly i
						edge      = u8(eb),
						start_pos = p0,
						end_pos   = p1,
					})
				}
			}
		}
	}
	return intra_portals
}

// Applies real-time 2D polygon `cuts` to ONLY the tiles overlapping `[dirty_bmin, dirty_bmax]`
// (zero voxelization!) and re-stitches portals + off-mesh links.
// Returns the number of tiles updated.
nav_mesh_apply_cuts_in_bounds :: proc(
	nm: ^Nav_Mesh,
	dirty_bmin, dirty_bmax: [3]f32,
	cuts: []Nav_Cut,
) -> int {
	if nm == nil || len(nm.tiles) == 0 do return 0

	updated := 0
	for tz in 0 ..< nm.tiles_z {
		for tx in 0 ..< nm.tiles_x {
			ti := int(tz * nm.tiles_x + tx)
			tile := &nm.tiles[ti]
			if len(tile.base_polys) == 0 do continue
			if dirty_bmax.x < tile.bmin.x || dirty_bmin.x > tile.bmax.x ||
			   dirty_bmax.z < tile.bmin.z || dirty_bmin.z > tile.bmax.z {
				continue
			}
			intra := nav_tile_apply_cuts(tile, cuts, nm.cfg.max_climb)
			clear(&tile.cut_intra_portals)
			for pt in intra {
				append(&tile.cut_intra_portals, pt)
			}
			updated += 1
		}
	}
	if updated > 0 {
		nav_mesh_rebuild_portals(nm)
	}
	return updated
}
