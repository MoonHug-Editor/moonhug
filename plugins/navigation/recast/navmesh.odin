package navigation_recast

// Stage 6: Tiled `Nav_Mesh` builder with per-tile FNV-1a input hashing,
// cross-tile portal stitching along +/-X and +/-Z tile borders, and
// off-mesh `NavLink` portal attachment.

import "base:runtime"
import "core:math"
import "core:math/linalg"

@(private = "file")
_fnv1a_bytes :: proc(h: u64, data: []byte) -> u64 {
	res := h
	for b in data {
		res ~= u64(b)
		res *= 1099511628211
	}
	return res
}

@(private = "file")
_fnv1a_val :: proc(h: u64, v: $T) -> u64 {
	val := v
	bytes := ([^]byte)(&val)[:size_of(T)]
	return _fnv1a_bytes(h, bytes)
}

// Maps a Recast area id (WALKABLE_AREA = 63 default, 1..31 custom tags) to
// MoonHug's 0..31 navigation tag space.
recast_area_to_tag :: proc(area: u8) -> u8 {
	if area == WALKABLE_AREA || area == NULL_AREA do return 0
	return area & 31
}

// Maps a MoonHug 0..31 navigation tag to a Recast walkable area id.
tag_to_recast_area :: proc(tag: u8) -> u8 {
	t := tag & 31
	if t == 0 do return WALKABLE_AREA
	return t
}

// Builds a single `Nav_Tile` at `(tx, tz)` from world-space triangles and area boxes.
build_tile :: proc(
	cfg: Config,
	tx, tz: i32,
	tile_bmin, tile_bmax: [3]f32,
	tris: []Triangle,
	area_boxes: []Area_Box,
	out_tile: ^Nav_Tile,
) -> bool {
	nav_tile_destroy(out_tile)
	out_tile.tx = tx
	out_tile.tz = tz
	out_tile.bmin = tile_bmin
	out_tile.bmax = tile_bmax

	cs := max(cfg.cell_size, f32(0.05))
	ch := max(cfg.cell_height, f32(0.05))
	walkable_height := max(i32(math.ceil(cfg.agent_height / ch)), 1)
	walkable_climb := max(i32(math.floor(cfg.max_climb / ch)), 0)
	walkable_radius := max(i32(math.ceil(cfg.agent_radius / cs)), 0)
	border_size := walkable_radius + 3

	pad := f32(border_size) * cs
	ebmin := [3]f32{tile_bmin.x - pad, tile_bmin.y, tile_bmin.z - pad}
	ebmax := [3]f32{tile_bmax.x + pad, tile_bmax.y, tile_bmax.z + pad}

	w := max(i32(math.round((ebmax.x - ebmin.x) / cs)), border_size * 2 + 1)
	h := max(i32(math.round((ebmax.z - ebmin.z) / cs)), border_size * 2 + 1)

	// Filter triangles overlapping expanded tile bounds & compute deterministic input hash.
	tile_tris := make([dynamic]Triangle, 0, 128, context.temp_allocator)
	hash := u64(14695981039346656037)
	hash = _fnv1a_val(hash, cfg)
	for tri in tris {
		tmin := linalg.min(tri.a, linalg.min(tri.b, tri.c))
		tmax := linalg.max(tri.a, linalg.max(tri.b, tri.c))
		if tmax.x < ebmin.x || tmin.x > ebmax.x ||
		   tmax.y < ebmin.y || tmin.y > ebmax.y ||
		   tmax.z < ebmin.z || tmin.z > ebmax.z {
			continue
		}
		append(&tile_tris, tri)
		hash = _fnv1a_val(hash, tri)
	}
	for ab in area_boxes {
		if ab.bmax.x < ebmin.x || ab.bmin.x > ebmax.x ||
		   ab.bmax.y < ebmin.y || ab.bmin.y > ebmax.y ||
		   ab.bmax.z < ebmin.z || ab.bmin.z > ebmax.z {
			continue
		}
		hash = _fnv1a_val(hash, ab)
	}
	out_tile.input_hash = hash

	if len(tile_tris) == 0 do return false

	hf: Heightfield
	defer heightfield_destroy(&hf)
	heightfield_init(&hf, w, h, ebmin, ebmax, cs, ch)
	rasterize_triangles(&hf, tile_tris[:], cfg.max_slope_deg, walkable_climb)
	filter_low_hanging_walkable_obstacles(&hf, walkable_climb)
	filter_ledge_spans(&hf, walkable_height, walkable_climb)
	filter_walkable_low_height_spans(&hf, walkable_height)

	chf: Compact_Heightfield
	defer compact_heightfield_destroy(&chf)
	if !build_compact_heightfield(&hf, walkable_height, walkable_climb, &chf) do return false
	erode_walkable_area(&chf, walkable_radius)

	for ab in area_boxes {
		mark_box_area(&chf, ab.bmin, ab.bmax, ab.area)
	}

	if !build_regions_monotone(&chf, border_size, cfg.min_region_area, cfg.merge_region_area) do return false

	cset: Contour_Set
	defer contour_set_destroy(&cset)
	max_edge_vox := i32(cfg.max_edge_len / cs) if cfg.max_edge_len > 0 else i32(0)
	if !build_contours(&chf, cfg.max_simplification_err, max_edge_vox, &cset) do return false
	if len(cset.conts) == 0 do return false

	pm: Poly_Mesh
	defer poly_mesh_destroy(&pm)
	nvp := clamp(int(cfg.max_verts_per_poly), 3, POLY_MAX_VERTS)
	if !build_poly_mesh(&cset, nvp, &pm) do return false

	// Convert Poly_Mesh into world-space Nav_Tile.
	out_tile.verts = make([dynamic][3]f32, len(pm.verts), runtime.default_allocator())
	for v, i in pm.verts {
		out_tile.verts[i] = {
			pm.bmin.x + f32(v.x) * cs,
			pm.bmin.y + f32(v.y) * ch,
			pm.bmin.z + f32(v.z) * cs,
		}
	}

	out_tile.polys = make([dynamic]Nav_Poly, pm.npolys, runtime.default_allocator())
	stride := pm.nvp * 2
	for pi in 0 ..< pm.npolys {
		base := pi * stride
		np: Nav_Poly
		for k in 0 ..< POLY_MAX_VERTS {
			np.verts[k] = NULL_NEI
			np.neis[k] = NULL_NEI
		}
		vc := 0
		pmin := [3]f32{1e30, 1e30, 1e30}
		pmax := [3]f32{-1e30, -1e30, -1e30}
		sum := [3]f32{}
		for k in 0 ..< pm.nvp {
			vi := pm.polys[base + k]
			if vi == NULL_NEI do break
			np.verts[k] = vi
			np.neis[k] = pm.polys[base + pm.nvp + k]
			p := out_tile.verts[vi]
			pmin = linalg.min(pmin, p)
			pmax = linalg.max(pmax, p)
			sum += p
			vc += 1
		}
		np.vert_count = u8(vc)
		np.area = recast_area_to_tag(pm.areas[pi])
		np.bmin = pmin
		np.bmax = pmax
		if vc > 0 do np.center = sum / f32(vc)
		out_tile.polys[pi] = np
	}

	// Snapshot uncut tile geometry for fast real-time 2D Navmesh Cutting.
	out_tile.base_verts = make([dynamic][3]f32, len(out_tile.verts), runtime.default_allocator())
	copy(out_tile.base_verts[:], out_tile.verts[:])
	out_tile.base_polys = make([dynamic]Nav_Poly, len(out_tile.polys), runtime.default_allocator())
	copy(out_tile.base_polys[:], out_tile.polys[:])
	return true
}

@(private = "file")
_Edge_Seg :: struct {
	poly_idx: i32,
	edge_idx: u8,
	t0, t1:   f32, // tangential span along the border axis
	y0, y1:   f32, // endpoint elevations
}

// Rebuilds all cross-tile portals and off-mesh links for `nm`.
nav_mesh_rebuild_portals :: proc(nm: ^Nav_Mesh) {
	if nm == nil || len(nm.tiles) == 0 do return

	cs := max(nm.cfg.cell_size, f32(0.05))
	ch := max(nm.cfg.cell_height, f32(0.05))
	max_y_diff := nm.cfg.max_climb + ch * 2.0
	eps := cs * 0.55
	min_overlap := cs * 0.25

	// Per-tile, per-poly dynamic portal buckets.
	tile_count := len(nm.tiles)
	buckets := make([][][dynamic]Nav_Portal, tile_count, context.temp_allocator)
	for ti in 0 ..< tile_count {
		np := len(nm.tiles[ti].polys)
		buckets[ti] = make([][dynamic]Nav_Portal, np, context.temp_allocator)
		for pi in 0 ..< np {
			buckets[ti][pi] = make([dynamic]Nav_Portal, 0, 2, context.temp_allocator)
		}
	}

	stitch_pair :: proc(
		nm: ^Nav_Mesh,
		buckets: [][][dynamic]Nav_Portal,
		ti_a, ti_b: i32,
		axis_x: bool,
		plane_coord, eps, min_overlap, max_y_diff: f32,
	) {
		ta := &nm.tiles[ti_a]
		tb := &nm.tiles[ti_b]
		if len(ta.polys) == 0 || len(tb.polys) == 0 do return

		edges_a := make([dynamic]_Edge_Seg, 0, 32, context.temp_allocator)
		edges_b := make([dynamic]_Edge_Seg, 0, 32, context.temp_allocator)

		for p, pi in ta.polys {
			vc := int(p.vert_count)
			for ei in 0 ..< vc {
				if p.neis[ei] != NULL_NEI do continue
				va := ta.verts[p.verts[ei]]
				vb := ta.verts[p.verts[(ei + 1) % vc]]
				ca := va.x if axis_x else va.z
				cb := vb.x if axis_x else vb.z
				if abs(ca - plane_coord) > eps || abs(cb - plane_coord) > eps do continue
				t0 := min(va.z if axis_x else va.x, vb.z if axis_x else vb.x)
				t1 := max(va.z if axis_x else va.x, vb.z if axis_x else vb.x)
				if t1 - t0 < 1e-4 do continue
				append(&edges_a, _Edge_Seg{poly_idx = i32(pi), edge_idx = u8(ei), t0 = t0, t1 = t1, y0 = va.y, y1 = vb.y})
			}
		}
		for p, pi in tb.polys {
			vc := int(p.vert_count)
			for ei in 0 ..< vc {
				if p.neis[ei] != NULL_NEI do continue
				va := tb.verts[p.verts[ei]]
				vb := tb.verts[p.verts[(ei + 1) % vc]]
				ca := va.x if axis_x else va.z
				cb := vb.x if axis_x else vb.z
				if abs(ca - plane_coord) > eps || abs(cb - plane_coord) > eps do continue
				t0 := min(va.z if axis_x else va.x, vb.z if axis_x else vb.x)
				t1 := max(va.z if axis_x else va.x, vb.z if axis_x else vb.x)
				if t1 - t0 < 1e-4 do continue
				append(&edges_b, _Edge_Seg{poly_idx = i32(pi), edge_idx = u8(ei), t0 = t0, t1 = t1, y0 = va.y, y1 = vb.y})
			}
		}

		for ea in edges_a {
			ya := (ea.y0 + ea.y1) * 0.5
			for eb in edges_b {
				ov0 := max(ea.t0, eb.t0)
				ov1 := min(ea.t1, eb.t1)
				if ov1 - ov0 < min_overlap do continue
				yb := (eb.y0 + eb.y1) * 0.5
				if abs(ya - yb) > max_y_diff do continue
				ym := (ya + yb) * 0.5
				p0 := [3]f32{plane_coord, ym, ov0} if axis_x else [3]f32{ov0, ym, plane_coord}
				p1 := [3]f32{plane_coord, ym, ov1} if axis_x else [3]f32{ov1, ym, plane_coord}
				append(&buckets[ti_a][ea.poly_idx], Nav_Portal{
					target    = Poly_Ref{tile = ti_b, poly = eb.poly_idx},
					edge      = ea.edge_idx,
					start_pos = p0,
					end_pos   = p1,
				})
				append(&buckets[ti_b][eb.poly_idx], Nav_Portal{
					target    = Poly_Ref{tile = ti_a, poly = ea.poly_idx},
					edge      = eb.edge_idx,
					start_pos = p0,
					end_pos   = p1,
				})
			}
		}
	}

	// Merge intra-tile T-junction portals produced by 2D polygon Navmesh Cutting.
	for ti in 0 ..< tile_count {
		tile := &nm.tiles[ti]
		for pt in tile.cut_intra_portals {
			src_pi := pt.target.tile
			dst_pi := pt.target.poly
			if src_pi < 0 || int(src_pi) >= len(tile.polys) || dst_pi < 0 || int(dst_pi) >= len(tile.polys) do continue
			append(&buckets[ti][src_pi], Nav_Portal{
				target    = Poly_Ref{tile = i32(ti), poly = dst_pi},
				edge      = pt.edge,
				start_pos = pt.start_pos,
				end_pos   = pt.end_pos,
			})
		}
	}

	// Stitch +X and +Z tile neighbors.
	for tz in 0 ..< nm.tiles_z {
		for tx in 0 ..< nm.tiles_x {
			ti := tz * nm.tiles_x + tx
			if tx + 1 < nm.tiles_x {
				ti_x := tz * nm.tiles_x + (tx + 1)
				stitch_pair(nm, buckets, ti, ti_x, true, nm.tiles[ti].bmax.x, eps, min_overlap, max_y_diff)
			}
			if tz + 1 < nm.tiles_z {
				ti_z := (tz + 1) * nm.tiles_x + tx
				stitch_pair(nm, buckets, ti, ti_z, false, nm.tiles[ti].bmax.z, eps, min_overlap, max_y_diff)
			}
		}
	}

	// Attach off-mesh NavLinks.
	all_filter := Query_Filter{tag_mask = ~u32(0)}
	for lk in nm.off_mesh_links {
		r := max(lk.radius, cs * 4.0)
		ext := [3]f32{r, max(r, f32(2.0)), r}
		s_ref, s_pt, s_ok := nav_mesh_find_nearest_poly(nm, lk.start, ext, all_filter)
		e_ref, e_pt, e_ok := nav_mesh_find_nearest_poly(nm, lk.end, ext, all_filter)
		if !s_ok || !e_ok || s_ref == e_ref do continue
		append(&buckets[s_ref.tile][s_ref.poly], Nav_Portal{
			target          = e_ref,
			edge            = 255,
			is_off_mesh     = true,
			link_kind       = lk.kind,
			arc_height      = lk.arc_height,
			cost_multiplier = max(lk.cost_multiplier, f32(0.01)),
			area            = lk.area & 31,
			start_pos       = s_pt,
			end_pos         = e_pt,
		})
		if lk.bidirectional {
			append(&buckets[e_ref.tile][e_ref.poly], Nav_Portal{
				target          = s_ref,
				edge            = 255,
				is_off_mesh     = true,
				link_kind       = lk.kind,
				arc_height      = lk.arc_height,
				cost_multiplier = max(lk.cost_multiplier, f32(0.01)),
				area            = lk.area & 31,
				start_pos       = e_pt,
				end_pos         = s_pt,
			})
		}
	}

	// Flatten per-poly portal buckets into each tile's contiguous arrays.
	for ti in 0 ..< tile_count {
		tile := &nm.tiles[ti]
		clear(&tile.portals)
		resize(&tile.poly_portal_start, len(tile.polys))
		resize(&tile.poly_portal_count, len(tile.polys))
		for pi in 0 ..< len(tile.polys) {
			tile.poly_portal_start[pi] = i32(len(tile.portals))
			tile.poly_portal_count[pi] = i32(len(buckets[ti][pi]))
			for pt in buckets[ti][pi] {
				append(&tile.portals, pt)
			}
		}
	}
}

// Builds a complete tiled `Nav_Mesh` from `cfg`, triangles, area boxes, and off-mesh links.
nav_mesh_build :: proc(
	nm: ^Nav_Mesh,
	cfg: Config,
	tris: []Triangle,
	area_boxes: []Area_Box = nil,
	off_mesh_links: []Off_Mesh_Connection = nil,
) -> bool {
	nav_mesh_destroy(nm)
	if nm == nil do return false

	cs := max(cfg.cell_size, f32(0.05))
	span_x := max(cfg.bmax.x - cfg.bmin.x, cs)
	span_z := max(cfg.bmax.z - cfg.bmin.z, cs)

	tile_w := f32(cfg.tile_size) * cs if cfg.tile_size > 0 else span_x
	tile_h := f32(cfg.tile_size) * cs if cfg.tile_size > 0 else span_z
	tiles_x := max(i32(math.ceil(span_x / tile_w)), 1)
	tiles_z := max(i32(math.ceil(span_z / tile_h)), 1)

	nm.cfg = cfg
	nm.origin = cfg.bmin
	nm.tile_width = tile_w
	nm.tile_height = tile_h
	nm.tiles_x = tiles_x
	nm.tiles_z = tiles_z

	total_tiles := int(tiles_x) * int(tiles_z)
	nm.tiles = make([dynamic]Nav_Tile, total_tiles, runtime.default_allocator())

	total_polys := 0
	for tz in 0 ..< tiles_z {
		for tx in 0 ..< tiles_x {
			ti := int(tz * tiles_x + tx)
			tbmin := [3]f32{
				nm.origin.x + f32(tx) * tile_w,
				cfg.bmin.y,
				nm.origin.z + f32(tz) * tile_h,
			}
			tbmax := [3]f32{
				min(tbmin.x + tile_w, cfg.bmax.x),
				cfg.bmax.y,
				min(tbmin.z + tile_h, cfg.bmax.z),
			}
			if build_tile(cfg, tx, tz, tbmin, tbmax, tris, area_boxes, &nm.tiles[ti]) {
				total_polys += len(nm.tiles[ti].polys)
			}
		}
	}

	if len(off_mesh_links) > 0 {
		nm.off_mesh_links = make([dynamic]Off_Mesh_Connection, len(off_mesh_links), runtime.default_allocator())
		copy(nm.off_mesh_links[:], off_mesh_links)
	}

	nav_mesh_rebuild_portals(nm)
	return total_polys > 0
}

nav_mesh_poly_count :: proc(nm: ^Nav_Mesh) -> int {
	if nm == nil do return 0
	total := 0
	for t in nm.tiles do total += len(t.polys)
	return total
}

// Rebuilds ONLY the Recast tiles whose expanded bounds overlap `[dirty_bmin, dirty_bmax]`,
// leaving all unaffected tiles intact, and re-stitches cross-tile portals + off-mesh links.
// Returns the number of tiles rebuilt.
nav_mesh_rebuild_tiles_in_bounds :: proc(
	nm: ^Nav_Mesh,
	dirty_bmin, dirty_bmax: [3]f32,
	tris: []Triangle,
	area_boxes: []Area_Box = nil,
) -> int {
	if nm == nil || len(nm.tiles) == 0 do return 0
	cs := max(nm.cfg.cell_size, f32(0.05))
	walkable_radius := max(i32(math.ceil(nm.cfg.agent_radius / cs)), 0)
	pad := f32(walkable_radius + 3) * cs

	rebuilt := 0
	for tz in 0 ..< nm.tiles_z {
		for tx in 0 ..< nm.tiles_x {
			ti := int(tz * nm.tiles_x + tx)
			tbmin := [3]f32{
				nm.origin.x + f32(tx) * nm.tile_width,
				nm.cfg.bmin.y,
				nm.origin.z + f32(tz) * nm.tile_height,
			}
			tbmax := [3]f32{
				min(tbmin.x + nm.tile_width, nm.cfg.bmax.x),
				nm.cfg.bmax.y,
				min(tbmin.z + nm.tile_height, nm.cfg.bmax.z),
			}
			if dirty_bmax.x < tbmin.x - pad || dirty_bmin.x > tbmax.x + pad ||
			   dirty_bmax.z < tbmin.z - pad || dirty_bmin.z > tbmax.z + pad {
				continue
			}
			build_tile(nm.cfg, tx, tz, tbmin, tbmax, tris, area_boxes, &nm.tiles[ti])
			rebuilt += 1
		}
	}
	if rebuilt > 0 {
		nav_mesh_rebuild_portals(nm)
	}
	return rebuilt
}
