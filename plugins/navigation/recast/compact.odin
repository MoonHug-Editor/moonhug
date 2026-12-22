package navigation_recast

// Stage 2: Compact Heightfield construction, 4-neighbor connectivity,
// agent-radius erosion, and box area marking (`NavModifierVolume` support).

import "base:runtime"
import "core:math"

// Builds a `Compact_Heightfield` of open air spaces above walkable solid spans
// in `hf`, and links 4-connected walkable neighbors respecting `walkable_height`
// and `walkable_climb`.
build_compact_heightfield :: proc(
	hf: ^Heightfield,
	walkable_height, walkable_climb: i32,
	chf: ^Compact_Heightfield,
) -> bool {
	compact_heightfield_destroy(chf)
	if hf == nil || hf.width <= 0 || hf.height <= 0 do return false

	w := hf.width
	h := hf.height
	total_cols := int(w) * int(h)

	// Count walkable spans.
	span_count := 0
	for col in 0 ..< total_cols {
		cur := hf.columns[col]
		for cur != -1 {
			if hf.spans[cur].area != NULL_AREA {
				span_count += 1
			}
			cur = hf.spans[cur].next
		}
	}

	chf.width = w
	chf.height = h
	chf.walkable_height = walkable_height
	chf.walkable_climb = walkable_climb
	chf.bmin = hf.bmin
	chf.bmax = hf.bmax
	chf.bmax.y += f32(walkable_height) * hf.ch
	chf.cs = hf.cs
	chf.ch = hf.ch

	chf.cells = make([dynamic]Compact_Cell, total_cols, runtime.default_allocator())
	chf.spans = make([dynamic]Compact_Span, span_count, runtime.default_allocator())
	chf.areas = make([dynamic]u8, span_count, runtime.default_allocator())

	MAX_H :: i32(0xFFFF)
	idx := i32(0)
	for z in 0 ..< h {
		for x in 0 ..< w {
			col := int(x + z * w)
			cur := hf.columns[col]
			if cur == -1 do continue
			c := &chf.cells[col]
			c.index = idx
			c.count = 0
			for cur != -1 {
				s := hf.spans[cur]
				if s.area != NULL_AREA {
					bot := i32(s.smax)
					top := i32(hf.spans[s.next].smin) if s.next != -1 else MAX_H
					chf.spans[idx] = Compact_Span{
						y   = u16(clamp(bot, 0, MAX_H)),
						h   = u16(clamp(top - bot, 0, MAX_H)),
						reg = 0,
						con = 0xFFFFFF, // all 4 dirs = NOT_CONNECTED (63)
					}
					chf.areas[idx] = s.area
					idx += 1
					c.count += 1
				}
				cur = s.next
			}
		}
	}

	// Build 4-neighbor connectivity.
	for z in 0 ..< h {
		for x in 0 ..< w {
			c := chf.cells[int(x + z * w)]
			for i := c.index; i < c.index + c.count; i += 1 {
				s := &chf.spans[i]
				for dir in 0 ..< 4 {
					compact_set_con(s, dir, int(NOT_CONNECTED))
					nx := x + DIR_OFFSET_X[dir]
					nz := z + DIR_OFFSET_Z[dir]
					if nx < 0 || nz < 0 || nx >= w || nz >= h do continue
					nc := chf.cells[int(nx + nz * w)]
					for k in 0 ..< int(nc.count) {
						if k >= int(NOT_CONNECTED) do break
						ns := chf.spans[nc.index + i32(k)]
						bot := max(i32(s.y), i32(ns.y))
						top := min(i32(s.y) + i32(s.h), i32(ns.y) + i32(ns.h))
						if (top - bot) >= walkable_height && abs(i32(ns.y) - i32(s.y)) <= walkable_climb {
							compact_set_con(s, dir, k)
							break
						}
					}
				}
			}
		}
	}
	return true
}

// Erodes walkable area inward by `radius` voxels using Chamfer 2/3 distance transform.
erode_walkable_area :: proc(chf: ^Compact_Heightfield, radius: i32) {
	if chf == nil || radius <= 0 || len(chf.spans) == 0 do return
	w := chf.width
	h := chf.height
	n := len(chf.spans)

	dist := make([]u8, n, context.temp_allocator)
	for i in 0 ..< n do dist[i] = 0xFF

	// Mark boundary spans (any missing neighbor or non-walkable neighbor).
	for z in 0 ..< h {
		for x in 0 ..< w {
			c := chf.cells[int(x + z * w)]
			for i := c.index; i < c.index + c.count; i += 1 {
				if chf.areas[i] == NULL_AREA {
					dist[i] = 0
					continue
				}
				s := chf.spans[i]
				nc := 0
				for dir in 0 ..< 4 {
					con := compact_get_con(s, dir)
					if con != int(NOT_CONNECTED) {
						nx := x + DIR_OFFSET_X[dir]
						nz := z + DIR_OFFSET_Z[dir]
						ni := chf.cells[int(nx + nz * w)].index + i32(con)
						if chf.areas[ni] != NULL_AREA do nc += 1
					}
				}
				if nc != 4 do dist[i] = 0
			}
		}
	}

	// Pass 1: forward sweep (-X, -Z, and diagonals).
	for z in 0 ..< h {
		for x in 0 ..< w {
			c := chf.cells[int(x + z * w)]
			for i := c.index; i < c.index + c.count; i += 1 {
				s := chf.spans[i]
				if con0 := compact_get_con(s, 0); con0 != int(NOT_CONNECTED) {
					ax := x + DIR_OFFSET_X[0]
					az := z + DIR_OFFSET_Z[0]
					ai := chf.cells[int(ax + az * w)].index + i32(con0)
					nd := u8(min(int(dist[ai]) + 2, 255))
					if nd < dist[i] do dist[i] = nd

					as := chf.spans[ai]
					if con3 := compact_get_con(as, 3); con3 != int(NOT_CONNECTED) {
						bx := ax + DIR_OFFSET_X[3]
						bz := az + DIR_OFFSET_Z[3]
						bi := chf.cells[int(bx + bz * w)].index + i32(con3)
						nd2 := u8(min(int(dist[bi]) + 3, 255))
						if nd2 < dist[i] do dist[i] = nd2
					}
				}
				if con3 := compact_get_con(s, 3); con3 != int(NOT_CONNECTED) {
					ax := x + DIR_OFFSET_X[3]
					az := z + DIR_OFFSET_Z[3]
					ai := chf.cells[int(ax + az * w)].index + i32(con3)
					nd := u8(min(int(dist[ai]) + 2, 255))
					if nd < dist[i] do dist[i] = nd

					as := chf.spans[ai]
					if con2 := compact_get_con(as, 2); con2 != int(NOT_CONNECTED) {
						bx := ax + DIR_OFFSET_X[2]
						bz := az + DIR_OFFSET_Z[2]
						bi := chf.cells[int(bx + bz * w)].index + i32(con2)
						nd2 := u8(min(int(dist[bi]) + 3, 255))
						if nd2 < dist[i] do dist[i] = nd2
					}
				}
			}
		}
	}

	// Pass 2: backward sweep (+X, +Z, and diagonals).
	for z := h - 1; z >= 0; z -= 1 {
		for x := w - 1; x >= 0; x -= 1 {
			c := chf.cells[int(x + z * w)]
			for i := c.index; i < c.index + c.count; i += 1 {
				s := chf.spans[i]
				if con2 := compact_get_con(s, 2); con2 != int(NOT_CONNECTED) {
					ax := x + DIR_OFFSET_X[2]
					az := z + DIR_OFFSET_Z[2]
					ai := chf.cells[int(ax + az * w)].index + i32(con2)
					nd := u8(min(int(dist[ai]) + 2, 255))
					if nd < dist[i] do dist[i] = nd

					as := chf.spans[ai]
					if con1 := compact_get_con(as, 1); con1 != int(NOT_CONNECTED) {
						bx := ax + DIR_OFFSET_X[1]
						bz := az + DIR_OFFSET_Z[1]
						bi := chf.cells[int(bx + bz * w)].index + i32(con1)
						nd2 := u8(min(int(dist[bi]) + 3, 255))
						if nd2 < dist[i] do dist[i] = nd2
					}
				}
				if con1 := compact_get_con(s, 1); con1 != int(NOT_CONNECTED) {
					ax := x + DIR_OFFSET_X[1]
					az := z + DIR_OFFSET_Z[1]
					ai := chf.cells[int(ax + az * w)].index + i32(con1)
					nd := u8(min(int(dist[ai]) + 2, 255))
					if nd < dist[i] do dist[i] = nd

					as := chf.spans[ai]
					if con0 := compact_get_con(as, 0); con0 != int(NOT_CONNECTED) {
						bx := ax + DIR_OFFSET_X[0]
						bz := az + DIR_OFFSET_Z[0]
						bi := chf.cells[int(bx + bz * w)].index + i32(con0)
						nd2 := u8(min(int(dist[bi]) + 3, 255))
						if nd2 < dist[i] do dist[i] = nd2
					}
				}
			}
		}
	}

	thr := u8(min(int(radius) * 2, 255))
	for i in 0 ..< n {
		if dist[i] < thr {
			chf.areas[i] = NULL_AREA
		}
	}
}

// Marks all compact spans whose world-space floor point falls inside `[bmin, bmax]`
// with `area` (`NULL_AREA` blocks them; 1..63 assigns a walkable area/tag).
mark_box_area :: proc(chf: ^Compact_Heightfield, bmin, bmax: [3]f32, area: u8) {
	if chf == nil || len(chf.spans) == 0 do return
	minx := i32(math.floor((bmin.x - chf.bmin.x) / chf.cs))
	miny := i32(math.floor((bmin.y - chf.bmin.y) / chf.ch))
	minz := i32(math.floor((bmin.z - chf.bmin.z) / chf.cs))
	maxx := i32(math.floor((bmax.x - chf.bmin.x) / chf.cs))
	maxy := i32(math.floor((bmax.y - chf.bmin.y) / chf.ch))
	maxz := i32(math.floor((bmax.z - chf.bmin.z) / chf.cs))

	if maxx < 0 || minx >= chf.width || maxz < 0 || minz >= chf.height do return
	minx = max(minx, 0)
	maxx = min(maxx, chf.width - 1)
	minz = max(minz, 0)
	maxz = min(maxz, chf.height - 1)

	for z := minz; z <= maxz; z += 1 {
		for x := minx; x <= maxx; x += 1 {
			c := chf.cells[int(x + z * chf.width)]
			for i := c.index; i < c.index + c.count; i += 1 {
				if chf.areas[i] == NULL_AREA do continue
				sy := i32(chf.spans[i].y)
				if sy >= miny && sy <= maxy {
					chf.areas[i] = area
				}
			}
		}
	}
}
