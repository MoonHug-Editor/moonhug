package navigation_recast

// Stage 1: Voxelization / Rasterization of world-space triangles into a 3D `Heightfield`
// plus Recast's standard walkable-span filters (low-hanging obstacles, ledge drops,
// and low-height ceilings).

import "base:runtime"
import "core:math"
import "core:math/linalg"

HEIGHTFIELD_MAX_HEIGHT :: u16(0xFFFE)

heightfield_init :: proc(hf: ^Heightfield, width, height: i32, bmin, bmax: [3]f32, cs, ch: f32) {
	heightfield_destroy(hf)
	hf.width = width
	hf.height = height
	hf.bmin = bmin
	hf.bmax = bmax
	hf.cs = cs
	hf.ch = ch
	total := int(width) * int(height)
	hf.columns = make([dynamic]i32, total, runtime.default_allocator())
	for i in 0 ..< total {
		hf.columns[i] = -1
	}
	hf.spans = make([dynamic]Span, 0, total * 2, runtime.default_allocator())
}

// Inserts a solid voxel span `[smin, smax]` with `area` into column `(x, z)`,
// merging any overlapping spans and preserving walkable flags within `flag_merge_thr`.
heightfield_add_span :: proc(hf: ^Heightfield, x, z: i32, smin, smax: u16, area: u8, flag_merge_thr: i32) {
	if x < 0 || z < 0 || x >= hf.width || z >= hf.height do return
	col_idx := int(x + z * hf.width)

	ns := Span{
		smin = smin,
		smax = smax,
		area = area,
		next = -1,
	}

	cur := hf.columns[col_idx]
	prev := i32(-1)

	for cur != -1 {
		cs := hf.spans[cur]
		if cs.smin > ns.smax {
			// Current span is strictly above new span; insert before `cur`.
			break
		} else if cs.smax < ns.smin {
			// Current span is strictly below new span; advance.
			prev = cur
			cur = cs.next
		} else {
			// Overlapping spans: merge into `ns` and unlink `cur`.
			if cs.smin < ns.smin do ns.smin = cs.smin
			if cs.smax > ns.smax {
				ns.smax = cs.smax
				ns.area = cs.area
			} else if cs.smax == ns.smax || abs(i32(ns.smax) - i32(cs.smax)) <= flag_merge_thr {
				if cs.area > ns.area do ns.area = cs.area
			}
			next_cur := cs.next
			if prev != -1 {
				hf.spans[prev].next = next_cur
			} else {
				hf.columns[col_idx] = next_cur
			}
			cur = next_cur
		}
	}

	ns.next = cur
	new_idx := i32(len(hf.spans))
	append(&hf.spans, ns)
	if prev != -1 {
		hf.spans[prev].next = new_idx
	} else {
		hf.columns[col_idx] = new_idx
	}
}

// Clips a convex polygon against an axis-aligned plane `p[axis] <= clip_val` (when `keep_less`)
// or `p[axis] >= clip_val` (when `!keep_less`). Returns output vertex count.
@(private = "file")
_clip_poly_axis :: proc(in_pts: [][3]f32, out_pts: [][3]f32, axis: int, clip_val: f32, keep_less: bool) -> int {
	n := len(in_pts)
	if n == 0 do return 0
	out_n := 0
	for i in 0 ..< n {
		j := (i + 1) % n
		a := in_pts[i]
		b := in_pts[j]
		da := (clip_val - a[axis]) if keep_less else (a[axis] - clip_val)
		db := (clip_val - b[axis]) if keep_less else (b[axis] - clip_val)
		a_in := da >= 0
		b_in := db >= 0
		if a_in && b_in {
			out_pts[out_n] = b
			out_n += 1
		} else if a_in && !b_in {
			denom := da - db
			t := da / denom if abs(denom) > 1e-8 else f32(0)
			out_pts[out_n] = a + (b - a) * clamp(t, 0, 1)
			out_n += 1
		} else if !a_in && b_in {
			denom := da - db
			t := da / denom if abs(denom) > 1e-8 else f32(0)
			out_pts[out_n] = a + (b - a) * clamp(t, 0, 1)
			out_n += 1
			out_pts[out_n] = b
			out_n += 1
		}
	}
	return out_n
}

// Conservatively rasterizes a single triangle into `hf`.
rasterize_triangle :: proc(hf: ^Heightfield, tri: Triangle, area: u8, flag_merge_thr: i32) {
	tmin := linalg.min(tri.a, linalg.min(tri.b, tri.c))
	tmax := linalg.max(tri.a, linalg.max(tri.b, tri.c))
	if tmax.x < hf.bmin.x || tmin.x > hf.bmax.x ||
	   tmax.y < hf.bmin.y || tmin.y > hf.bmax.y ||
	   tmax.z < hf.bmin.z || tmin.z > hf.bmax.z {
		return
	}

	ics := 1.0 / hf.cs
	ich := 1.0 / hf.ch
	by := hf.bmax.y - hf.bmin.y

	EPS :: f32(1e-5)
	z0 := clamp(i32(math.floor((tmin.z - hf.bmin.z - EPS) * ics)), 0, hf.height - 1)
	z1 := clamp(i32(math.floor((tmax.z - hf.bmin.z + EPS) * ics)), 0, hf.height - 1)

	buf0: [12][3]f32
	buf1: [12][3]f32
	buf2: [12][3]f32
	buf3: [12][3]f32
	buf4: [12][3]f32

	for z := z0; z <= z1; z += 1 {
		cz_min := hf.bmin.z + f32(z) * hf.cs - EPS
		cz_max := hf.bmin.z + f32(z + 1) * hf.cs + EPS

		buf0[0], buf0[1], buf0[2] = tri.a, tri.b, tri.c
		n1 := _clip_poly_axis(buf0[:3], buf1[:], 2, cz_min, false)
		if n1 < 3 do continue
		n2 := _clip_poly_axis(buf1[:n1], buf2[:], 2, cz_max, true)
		if n2 < 3 do continue

		min_x := buf2[0].x
		max_x := buf2[0].x
		for i in 1 ..< n2 {
			min_x = min(min_x, buf2[i].x)
			max_x = max(max_x, buf2[i].x)
		}
		x0 := clamp(i32(math.floor((min_x - hf.bmin.x - EPS) * ics)), 0, hf.width - 1)
		x1 := clamp(i32(math.floor((max_x - hf.bmin.x + EPS) * ics)), 0, hf.width - 1)

		for x := x0; x <= x1; x += 1 {
			cx_min := hf.bmin.x + f32(x) * hf.cs - EPS
			cx_max := hf.bmin.x + f32(x + 1) * hf.cs + EPS

			n3 := _clip_poly_axis(buf2[:n2], buf3[:], 0, cx_min, false)
			if n3 < 3 do continue
			n4 := _clip_poly_axis(buf3[:n3], buf4[:], 0, cx_max, true)
			if n4 < 3 do continue

			ymin := buf4[0].y
			ymax := buf4[0].y
			for i in 1 ..< n4 {
				ymin = min(ymin, buf4[i].y)
				ymax = max(ymax, buf4[i].y)
			}
			ymin -= hf.bmin.y
			ymax -= hf.bmin.y
			if ymax < 0 || ymin > by do continue
			if ymin < 0 do ymin = 0
			if ymax > by do ymax = by

			ismin := u16(clamp(i32(math.floor(ymin * ich)), 0, i32(HEIGHTFIELD_MAX_HEIGHT)))
			ismax := u16(clamp(i32(math.ceil(ymax * ich)), i32(ismin) + 1, i32(HEIGHTFIELD_MAX_HEIGHT)))
			heightfield_add_span(hf, x, z, ismin, ismax, area, flag_merge_thr)
		}
	}
}

// Rasterizes all triangles, marking triangles whose upward normal satisfies
// `normal.y >= cos(max_slope_deg)` as `WALKABLE_AREA`, and steeper triangles as `NULL_AREA`.
rasterize_triangles :: proc(hf: ^Heightfield, tris: []Triangle, max_slope_deg: f32, flag_merge_thr: i32) {
	walkable_thr := math.cos(math.to_radians(clamp(max_slope_deg, 0, 89.9)))
	for tri in tris {
		e0 := tri.b - tri.a
		e1 := tri.c - tri.a
		n := linalg.cross(e0, e1)
		nlen := linalg.length(n)
		if nlen < 1e-6 do continue
		ny := n.y / nlen
		// Match Recast's rcMarkWalkableTriangles: only upward-facing triangles
		// are walkable; downward-facing undersides/ceilings remain NULL_AREA.
		area := WALKABLE_AREA if ny >= walkable_thr else NULL_AREA
		rasterize_triangle(hf, tri, area, flag_merge_thr)
	}
}

// Marks non-walkable spans as walkable if the span directly below is walkable
// and within `walkable_climb` voxels (smooths out small curbs/steps).
filter_low_hanging_walkable_obstacles :: proc(hf: ^Heightfield, walkable_climb: i32) {
	for z in 0 ..< hf.height {
		for x in 0 ..< hf.width {
			prev_walkable := false
			prev_area := NULL_AREA
			prev_smax := i32(0)
			cur := hf.columns[int(x + z * hf.width)]
			for cur != -1 {
				s := &hf.spans[cur]
				walkable := s.area != NULL_AREA
				if !walkable && prev_walkable {
					if i32(s.smax) - prev_smax <= walkable_climb {
						s.area = prev_area
					}
				}
				prev_walkable = walkable
				prev_area = s.area
				prev_smax = i32(s.smax)
				cur = s.next
			}
		}
	}
}

// Marks spans as non-walkable if any neighbor column has a drop > `walkable_climb`
// or no accessible span within `walkable_height` (ledge filter).
filter_ledge_spans :: proc(hf: ^Heightfield, walkable_height, walkable_climb: i32) {
	MAX_H :: i32(0xFFFF)
	for z in 0 ..< hf.height {
		for x in 0 ..< hf.width {
			cur := hf.columns[int(x + z * hf.width)]
			for cur != -1 {
				s := &hf.spans[cur]
				if s.area != NULL_AREA {
					bot := i32(s.smax)
					top := i32(hf.spans[s.next].smin) if s.next != -1 else MAX_H

					minh := MAX_H
					asmin := bot
					asmax := bot

					for dir in 0 ..< 4 {
						nx := x + DIR_OFFSET_X[dir]
						nz := z + DIR_OFFSET_Z[dir]
						if nx < 0 || nz < 0 || nx >= hf.width || nz >= hf.height {
							minh = min(minh, -walkable_climb - bot)
							continue
						}
						ncur := hf.columns[int(nx + nz * hf.width)]
						nbot := -walkable_climb
						ntop := i32(hf.spans[ncur].smin) if ncur != -1 else MAX_H
						if min(top, ntop) - max(bot, nbot) > walkable_height {
							minh = min(minh, nbot - bot)
						}
						for ncur != -1 {
							ns := hf.spans[ncur]
							nbot = i32(ns.smax)
							ntop = i32(hf.spans[ns.next].smin) if ns.next != -1 else MAX_H
							if min(top, ntop) - max(bot, nbot) > walkable_height {
								minh = min(minh, nbot - bot)
								if abs(nbot - bot) <= walkable_climb {
									if nbot < asmin do asmin = nbot
									if nbot > asmax do asmax = nbot
								}
							}
							ncur = ns.next
						}
					}

					if minh < -walkable_climb || (asmax - asmin) > walkable_climb {
						s.area = NULL_AREA
					}
				}
				cur = s.next
			}
		}
	}
}

// Marks spans as non-walkable if the vertical clearance to the next solid span
// above is smaller than `walkable_height`.
filter_walkable_low_height_spans :: proc(hf: ^Heightfield, walkable_height: i32) {
	MAX_H :: i32(0xFFFF)
	for z in 0 ..< hf.height {
		for x in 0 ..< hf.width {
			cur := hf.columns[int(x + z * hf.width)]
			for cur != -1 {
				s := &hf.spans[cur]
				if s.area != NULL_AREA {
					bot := i32(s.smax)
					top := i32(hf.spans[s.next].smin) if s.next != -1 else MAX_H
					if top - bot < walkable_height {
						s.area = NULL_AREA
					}
				}
				cur = s.next
			}
		}
	}
}
