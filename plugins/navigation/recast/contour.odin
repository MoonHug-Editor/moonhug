package navigation_recast

// Stage 4: Region contour tracing (`build_contours`) and Douglas-Peucker
// simplification preserving region-change portals and area borders.

import "base:runtime"

@(private = "file")
_get_corner_height :: proc(
	x, z, i, dir: i32,
	chf: ^Compact_Heightfield,
	is_border_vertex: ^bool,
) -> i32 {
	w := chf.width
	s := chf.spans[i]
	ch := i32(s.y)
	dirp := (dir + 1) & 3

	regs: [4]u32
	regs[0] = u32(s.reg) | (u32(chf.areas[i]) << 16)

	if con := compact_get_con(s, int(dir)); con != int(NOT_CONNECTED) {
		ax := x + DIR_OFFSET_X[dir]
		az := z + DIR_OFFSET_Z[dir]
		ai := chf.cells[int(ax + az * w)].index + i32(con)
		as := chf.spans[ai]
		ch = max(ch, i32(as.y))
		regs[1] = u32(as.reg) | (u32(chf.areas[ai]) << 16)
		if con2 := compact_get_con(as, int(dirp)); con2 != int(NOT_CONNECTED) {
			ax2 := ax + DIR_OFFSET_X[dirp]
			az2 := az + DIR_OFFSET_Z[dirp]
			ai2 := chf.cells[int(ax2 + az2 * w)].index + i32(con2)
			as2 := chf.spans[ai2]
			ch = max(ch, i32(as2.y))
			regs[2] = u32(as2.reg) | (u32(chf.areas[ai2]) << 16)
		}
	}
	if con := compact_get_con(s, int(dirp)); con != int(NOT_CONNECTED) {
		ax := x + DIR_OFFSET_X[dirp]
		az := z + DIR_OFFSET_Z[dirp]
		ai := chf.cells[int(ax + az * w)].index + i32(con)
		as := chf.spans[ai]
		ch = max(ch, i32(as.y))
		regs[3] = u32(as.reg) | (u32(chf.areas[ai]) << 16)
		if con2 := compact_get_con(as, int(dir)); con2 != int(NOT_CONNECTED) {
			ax2 := ax + DIR_OFFSET_X[dir]
			az2 := az + DIR_OFFSET_Z[dir]
			ai2 := chf.cells[int(ax2 + az2 * w)].index + i32(con2)
			as2 := chf.spans[ai2]
			ch = max(ch, i32(as2.y))
			regs[2] = u32(as2.reg) | (u32(chf.areas[ai2]) << 16)
		}
	}

	// Check if this vertex sits on a tile border corner.
	for j in 0 ..< 4 {
		a := j
		b := (j + 1) & 3
		c := (j + 2) & 3
		d := (j + 3) & 3
		two_same_exts := (regs[a] & regs[b] & u32(BORDER_REG)) != 0 && regs[a] == regs[b]
		two_ints := ((regs[c] | regs[d]) & u32(BORDER_REG)) == 0
		ints_same_area := (regs[c] >> 16) == (regs[d] >> 16)
		no_zeros := regs[a] != 0 && regs[b] != 0 && regs[c] != 0 && regs[d] != 0
		if two_same_exts && two_ints && ints_same_area && no_zeros {
			is_border_vertex^ = true
			break
		}
	}
	return ch
}

@(private = "file")
_walk_contour :: proc(
	x0, z0, i0: i32,
	chf: ^Compact_Heightfield,
	flags: []u8,
	points: ^[dynamic]Contour_Vert,
) {
	w := chf.width
	dir := i32(0)
	for (flags[i0] & (u8(1) << u32(dir))) == 0 {
		dir += 1
		if dir >= 4 do return
	}

	start_dir := dir
	start_i := i0
	area := chf.areas[i0]
	x, z, i := x0, z0, i0

	iter := 0
	for iter < 40000 {
		iter += 1
		if (flags[i] & (u8(1) << u32(dir))) != 0 {
			// Emit corner vertex.
			is_border := false
			is_area_border := false
			px := x
			pz := z
			py := _get_corner_height(x, z, i, dir, chf, &is_border)
			switch dir {
			case 0: pz += 1
			case 1: px += 1; pz += 1
			case 2: px += 1
			}

			r := u32(0)
			s := chf.spans[i]
			if con := compact_get_con(s, int(dir)); con != int(NOT_CONNECTED) {
				ax := x + DIR_OFFSET_X[dir]
				az := z + DIR_OFFSET_Z[dir]
				ai := chf.cells[int(ax + az * w)].index + i32(con)
				r = u32(chf.spans[ai].reg)
				if area != chf.areas[ai] {
					is_area_border = true
				}
			}
			if is_border do r |= BORDER_VERTEX
			if is_area_border do r |= AREA_BORDER
			append(points, Contour_Vert{x = px, y = py, z = pz, reg = r})

			flags[i] &= ~(u8(1) << u32(dir))
			dir = (dir + 1) & 3
		} else {
			ni := i32(-1)
			nx := x + DIR_OFFSET_X[dir]
			nz := z + DIR_OFFSET_Z[dir]
			s := chf.spans[i]
			if con := compact_get_con(s, int(dir)); con != int(NOT_CONNECTED) {
				nc := chf.cells[int(nx + nz * w)]
				ni = nc.index + i32(con)
			}
			if ni == -1 do return
			x, z, i = nx, nz, ni
			dir = (dir + 3) & 3
		}
		if i == start_i && dir == start_dir do break
	}
}

@(private = "file")
_dist_pt_seg_3d_err :: proc(x, y, z, px, py, pz, qx, qy, qz: i32) -> (xz_sq: f32, y_err: f32) {
	pqx := f32(qx - px)
	pqz := f32(qz - pz)
	dx := f32(x - px)
	dz := f32(z - pz)
	d := pqx * pqx + pqz * pqz
	t := pqx * dx + pqz * dz
	if d > 0 do t /= d
	t = clamp(t, 0, 1)
	ex := f32(px) + t * pqx - f32(x)
	ez := f32(pz) + t * pqz - f32(z)
	ey := f32(py) + t * f32(qy - py) - f32(y)
	return ex * ex + ez * ez, abs(ey)
}

@(private = "file")
_simplify_contour :: proc(
	raw: []Contour_Vert,
	simplified: ^[dynamic]Contour_Vert,
	max_error: f32,
	max_edge_len: i32,
) {
	n := len(raw)
	if n < 3 do return

	has_connections := false
	for p in raw {
		if (p.reg & CONTOUR_REG_MASK) != 0 {
			has_connections = true
			break
		}
	}

	// Store indices into `raw` as the simplified ring.
	idxs := make([dynamic]int, 0, n, context.temp_allocator)

	if has_connections {
		for i in 0 ..< n {
			ii := (i + 1) % n
			diff_reg := (raw[i].reg & CONTOUR_REG_MASK) != (raw[ii].reg & CONTOUR_REG_MASK)
			area_bord := (raw[i].reg & AREA_BORDER) != (raw[ii].reg & AREA_BORDER)
			if diff_reg || area_bord {
				append(&idxs, i)
			}
		}
	}

	if len(idxs) == 0 {
		// Isolated region: seed with lower-left and upper-right vertices.
		ll := 0
		ur := 0
		for i in 1 ..< n {
			p := raw[i]
			if p.x < raw[ll].x || (p.x == raw[ll].x && p.z < raw[ll].z) do ll = i
			if p.x > raw[ur].x || (p.x == raw[ur].x && p.z > raw[ur].z) do ur = i
		}
		append(&idxs, ll)
		if ur != ll do append(&idxs, ur)
	}

	// Douglas-Peucker refinement against `max_error` in XZ and slope/height changes in Y.
	max_err_sq := max_error * max_error
	max_y_err := f32(1.0)
	i := 0
	for i < len(idxs) {
		ii := (i + 1) % len(idxs)
		ai := idxs[i]
		bi := idxs[ii]
		a := raw[ai]
		b := raw[bi]

		maxd := f32(0)
		maxi := -1
		ci := (ai + 1) % n
		for ci != bi {
			d_xz, d_y := _dist_pt_seg_3d_err(raw[ci].x, raw[ci].y, raw[ci].z, a.x, a.y, a.z, b.x, b.y, b.z)
			score := max(d_xz, d_y * d_y * max_err_sq / (max_y_err * max_y_err))
			if (d_xz > max_err_sq || d_y > max_y_err) && score > maxd {
				maxd = score
				maxi = ci
			}
			ci = (ci + 1) % n
		}

		if maxi != -1 {
			inject_at(&idxs, i + 1, maxi)
		} else {
			i += 1
		}
	}

	// Split overly long solid wall edges so triangles stay well-shaped.
	if max_edge_len > 0 {
		i = 0
		for i < len(idxs) {
			ii := (i + 1) % len(idxs)
			ai := idxs[i]
			bi := idxs[ii]
			a := raw[ai]
			b := raw[bi]

			// Only subdivide wall edges (no portal neighbor).
			if (a.reg & CONTOUR_REG_MASK) == 0 {
				dx := b.x - a.x
				dz := b.z - a.z
				if dx * dx + dz * dz > max_edge_len * max_edge_len {
					dist := (bi - ai + n) % n
					if dist > 1 {
						mid := (ai + dist / 2) % n
						inject_at(&idxs, i + 1, mid)
						continue
					}
				}
			}
			i += 1
		}
	}

	// Emit simplified vertices and drop collinear duplicates.
	for k in 0 ..< len(idxs) {
		p := raw[idxs[k]]
		next_p := raw[idxs[(k + 1) % len(idxs)]]
		if p.x == next_p.x && p.z == next_p.z do continue
		append(simplified, p)
	}
}

// Traces and simplifies region contours from `chf`.
build_contours :: proc(
	chf: ^Compact_Heightfield,
	max_error: f32,
	max_edge_len: i32,
	cset: ^Contour_Set,
) -> bool {
	contour_set_destroy(cset)
	if chf == nil || len(chf.spans) == 0 do return false

	w := chf.width
	h := chf.height
	border := chf.border_size

	cset.bmin = chf.bmin
	cset.bmax = chf.bmax
	if border > 0 {
		pad := f32(border) * chf.cs
		cset.bmin.x += pad
		cset.bmin.z += pad
		cset.bmax.x -= pad
		cset.bmax.z -= pad
	}
	cset.cs = chf.cs
	cset.ch = chf.ch
	cset.width = w - border * 2
	cset.height = h - border * 2
	cset.border_size = border
	cset.conts = make([dynamic]Contour, 0, max(int(chf.max_regions), 8), runtime.default_allocator())

	// Mark boundary edges on every span.
	flags := make([]u8, len(chf.spans), context.temp_allocator)
	for z in 0 ..< h {
		for x in 0 ..< w {
			c := chf.cells[int(x + z * w)]
			for i := c.index; i < c.index + c.count; i += 1 {
				s := chf.spans[i]
				if s.reg == 0 || (s.reg & BORDER_REG) != 0 {
					flags[i] = 0
					continue
				}
				res := u8(0)
				for dir in 0 ..< 4 {
					r := u16(0)
					if con := compact_get_con(s, dir); con != int(NOT_CONNECTED) {
						ax := x + DIR_OFFSET_X[dir]
						az := z + DIR_OFFSET_Z[dir]
						ai := chf.cells[int(ax + az * w)].index + i32(con)
						r = chf.spans[ai].reg
					}
					if r == s.reg {
						res |= u8(1) << u32(dir)
					}
				}
				// Invert: bit set means edge is a boundary (different neighbor region).
				flags[i] = res ~ 0x0F
			}
		}
	}

	raw := make([dynamic]Contour_Vert, 0, 128, context.temp_allocator)
	for z in 0 ..< h {
		for x in 0 ..< w {
			c := chf.cells[int(x + z * w)]
			for i := c.index; i < c.index + c.count; i += 1 {
				if flags[i] == 0 || flags[i] == 0x0F {
					flags[i] = 0
					continue
				}
				reg := chf.spans[i].reg
				if reg == 0 || (reg & BORDER_REG) != 0 do continue
				area := chf.areas[i]

				clear(&raw)
				_walk_contour(x, z, i, chf, flags, &raw)
				if len(raw) < 3 do continue

				simp := make([dynamic]Contour_Vert, 0, len(raw), runtime.default_allocator())
				_simplify_contour(raw[:], &simp, max_error, max_edge_len)
				if len(simp) < 3 {
					delete(simp)
					continue
				}

				// Shift voxel coordinates relative to tile inner origin (subtract border_size).
				for &v in simp {
					v.x -= border
					v.z -= border
				}

				append(&cset.conts, Contour{
					verts = simp,
					reg   = reg,
					area  = area,
				})
			}
		}
	}
	return true
}
