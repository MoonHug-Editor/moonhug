package navigation_recast

// Stage 3: Monotone Region Partitioning (`build_regions_monotone`) and small
// region filtering. Produces simple (hole-free) regions guaranteed to have
// clean outer contours, even across multi-level bridges and ramps.

@(private = "file")
_Sweep_Span :: struct {
	rid: u16, // row id
	id:  u16, // region id
	ns:  i32, // number of samples
	nei: u16, // neighbor id
}

@(private = "file")
_paint_rect_region :: proc(
	minx, maxx, minz, maxz: i32,
	reg_id: u16,
	chf: ^Compact_Heightfield,
	src_reg: []u16,
) {
	w := chf.width
	for z := minz; z < maxz; z += 1 {
		for x := minx; x < maxx; x += 1 {
			c := chf.cells[int(x + z * w)]
			for i := c.index; i < c.index + c.count; i += 1 {
				if chf.areas[i] != NULL_AREA {
					src_reg[i] = reg_id
				}
			}
		}
	}
}

// Partitions walkable spans in `chf` into monotone (hole-free) regions and
// filters out tiny isolated islands below `min_region_area`.
build_regions_monotone :: proc(
	chf: ^Compact_Heightfield,
	border_size, min_region_area, merge_region_area: i32,
) -> bool {
	if chf == nil || len(chf.spans) == 0 do return false
	w := chf.width
	h := chf.height
	chf.border_size = border_size

	src_reg := make([]u16, len(chf.spans), context.temp_allocator)
	sweeps := make([]_Sweep_Span, max(int(w), int(h)) + 4, context.temp_allocator)
	prev := make([]i32, 256, context.temp_allocator)

	id := u16(1)

	// Mark tile border regions so cross-tile edges remain preserved.
	if border_size > 0 {
		bw := min(border_size, w)
		bh := min(border_size, h)
		_paint_rect_region(0, bw, 0, h, id | BORDER_REG, chf, src_reg); id += 1
		_paint_rect_region(w - bw, w, 0, h, id | BORDER_REG, chf, src_reg); id += 1
		_paint_rect_region(0, w, 0, bh, id | BORDER_REG, chf, src_reg); id += 1
		_paint_rect_region(0, w, h - bh, h, id | BORDER_REG, chf, src_reg); id += 1
	}

	// Sweep along Z rows, grouping horizontally contiguous spans of the same area.
	for z := border_size; z < h - border_size; z += 1 {
		for k in 0 ..< len(prev) do prev[k] = 0
		rid := u16(1)

		for x := border_size; x < w - border_size; x += 1 {
			c := chf.cells[int(x + z * w)]
			for i := c.index; i < c.index + c.count; i += 1 {
				s := chf.spans[i]
				if chf.areas[i] == NULL_AREA do continue

				// Check -X neighbor (dir 0).
				prev_id := u16(0)
				if con0 := compact_get_con(s, 0); con0 != int(NOT_CONNECTED) {
					ax := x + DIR_OFFSET_X[0]
					az := z + DIR_OFFSET_Z[0]
					ai := chf.cells[int(ax + az * w)].index + i32(con0)
					if (src_reg[ai] & BORDER_REG) == 0 && chf.areas[ai] == chf.areas[i] {
						prev_id = src_reg[ai]
					}
				}

				if prev_id == 0 {
					prev_id = rid
					if int(rid) >= len(sweeps) {
						// Fallback: cap row runs safely.
						prev_id = u16(len(sweeps) - 1)
					} else {
						sweeps[rid].rid = rid
						sweeps[rid].ns = 0
						sweeps[rid].nei = 0
						rid += 1
					}
				}

				// Check -Z neighbor (dir 3) to see if we can continue an existing region.
				if con3 := compact_get_con(s, 3); con3 != int(NOT_CONNECTED) {
					ax := x + DIR_OFFSET_X[3]
					az := z + DIR_OFFSET_Z[3]
					ai := chf.cells[int(ax + az * w)].index + i32(con3)
					nr := src_reg[ai]
					if nr != 0 && (nr & BORDER_REG) == 0 && chf.areas[ai] == chf.areas[i] {
						if sweeps[prev_id].nei == 0 || sweeps[prev_id].nei == nr {
							sweeps[prev_id].nei = nr
							sweeps[prev_id].ns += 1
							if int(nr) >= len(prev) {
								new_prev := make([]i32, int(nr) * 2 + 64, context.temp_allocator)
								copy(new_prev, prev)
								prev = new_prev
							}
							prev[nr] += 1
						} else {
							sweeps[prev_id].nei = 0xFFFF // ambiguous (touches multiple regions above)
						}
					}
				}

				src_reg[i] = prev_id
			}
		}

		// Assign final region IDs for each run in this row.
		for r := u16(1); r < rid; r += 1 {
			nei := sweeps[r].nei
			if nei != 0 && nei != 0xFFFF && int(nei) < len(prev) && prev[nei] == sweeps[r].ns {
				sweeps[r].id = nei
			} else {
				sweeps[r].id = id
				id += 1
			}
		}

		// Remap row spans to their assigned region IDs.
		for x := border_size; x < w - border_size; x += 1 {
			c := chf.cells[int(x + z * w)]
			for i := c.index; i < c.index + c.count; i += 1 {
				if src_reg[i] > 0 && src_reg[i] < rid {
					src_reg[i] = sweeps[src_reg[i]].id
				}
			}
		}
	}

	// Count span count per region and remove isolated tiny regions below `min_region_area`.
	max_reg := int(id)
	reg_counts := make([]i32, max_reg + 1, context.temp_allocator)
	reg_has_nei := make([]bool, max_reg + 1, context.temp_allocator)

	for z in 0 ..< h {
		for x in 0 ..< w {
			c := chf.cells[int(x + z * w)]
			for i := c.index; i < c.index + c.count; i += 1 {
				r := src_reg[i]
				if r == 0 || (r & BORDER_REG) != 0 do continue
				if int(r) < len(reg_counts) {
					reg_counts[r] += 1
					s := chf.spans[i]
					for dir in 0 ..< 4 {
						if con := compact_get_con(s, dir); con != int(NOT_CONNECTED) {
							nx := x + DIR_OFFSET_X[dir]
							nz := z + DIR_OFFSET_Z[dir]
							ni := chf.cells[int(nx + nz * w)].index + i32(con)
							nr := src_reg[ni]
							if nr != 0 && nr != r && chf.areas[ni] == chf.areas[i] {
								reg_has_nei[r] = true
							}
						}
					}
				}
			}
		}
	}

	_ = merge_region_area
	for i in 0 ..< len(chf.spans) {
		r := src_reg[i]
		if r != 0 && (r & BORDER_REG) == 0 && int(r) < len(reg_counts) {
			if !reg_has_nei[r] && reg_counts[r] < min_region_area {
				r = 0
			}
		}
		chf.spans[i].reg = r
	}

	chf.max_regions = id
	return true
}
