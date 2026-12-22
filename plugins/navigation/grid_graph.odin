package navigation

// Square Grid Graph builder (2D XY and 3D XZ).
//
// 3D XZ mode:
//   - Samples the highest walkable floor triangle under each cell center whose
//     surface normal satisfies `normal.y >= cos(max_slope_deg)`.
//   - Marks the cell blocked if no floor is found, or if any triangle (wall,
//     obstacle box, low ceiling) intrudes into `(floor_y + step_height, floor_y + agent_height)`
//     within the cell's `agent_radius` footprint.
//
// 2D XY mode:
//   - Cells default to walkable on the surface's Z plane; any triangle overlapping
//     a cell's XY footprint (expanded by `agent_radius`) marks the cell blocked.

import "base:runtime"
import "core:math"
import "core:math/linalg"

Grid_Layout :: enum u8 {
	Square, // Regular 4/8-neighbor grid
	Hex,    // Pointy-top 6-neighbor hexagonal grid (odd rows offset +0.5 cell)
}

Grid_Cell :: struct {
	walkable:      bool,
	tag:           u8,
	elevation:     f32, // 3D XZ: floor Y; 2D XY: surface Z
	// Runtime turn-based / dynamic blocker refcount (0 = unblocked).
	blocked_count: u16 `json:"-"`,
}

Grid_Off_Mesh_Link :: struct {
	from_idx:        i32,
	to_idx:          i32,
	start_pos:       [3]f32,
	end_pos:         [3]f32,
	cost_multiplier: f32,
	tag:             u8,
	kind:            Nav_Link_Kind,
	arc_height:      f32,
	bidirectional:   bool,
}

Grid_Graph :: struct {
	plane:          Nav_Plane,
	layout:         Grid_Layout,
	origin:         [3]f32, // minimum corner of cell (0, 0)
	cell_size:      f32,
	width:          i32,
	height:         i32,
	cells:          [dynamic]Grid_Cell,
	off_mesh_links: [dynamic]Grid_Off_Mesh_Link,
}

Grid_Build_Config :: struct {
	plane:         Nav_Plane,
	layout:        Grid_Layout,
	center:        [3]f32,
	size:          [3]f32,
	cell_size:     f32,
	agent_radius:  f32,
	agent_height:  f32,
	max_slope_deg: f32,
	step_height:   f32,
}

HEX_ROW_RATIO :: f32(0.86602540378) // sqrt(3) / 2

grid_graph_destroy :: proc(g: ^Grid_Graph) {
	if g == nil do return
	delete(g.cells)
	delete(g.off_mesh_links)
	g^ = {}
}

grid_add_off_mesh_link :: proc(g: ^Grid_Graph, link: Grid_Off_Mesh_Link) {
	if g == nil do return
	if g.off_mesh_links.allocator.procedure == nil {
		g.off_mesh_links = make([dynamic]Grid_Off_Mesh_Link, 0, 8, runtime.default_allocator())
	}
	append(&g.off_mesh_links, link)
}

grid_clear_off_mesh_links :: proc(g: ^Grid_Graph) {
	if g == nil do return
	clear(&g.off_mesh_links)
}

grid_cell_index :: proc(g: ^Grid_Graph, x, y: i32) -> (int, bool) {
	if g == nil || x < 0 || y < 0 || x >= g.width || y >= g.height do return -1, false
	return int(y * g.width + x), true
}

grid_cell_get :: proc(g: ^Grid_Graph, x, y: i32) -> (Grid_Cell, bool) {
	idx, ok := grid_cell_index(g, x, y)
	if !ok || idx >= len(g.cells) do return {}, false
	return g.cells[idx], true
}

// World-space center of cell `(x, y)` (using its baked elevation).
grid_cell_center :: proc(g: ^Grid_Graph, x, y: i32) -> [3]f32 {
	cs := g.cell_size
	row_step := cs * HEX_ROW_RATIO if g.layout == .Hex else cs
	x_off := cs * 0.5 if (g.layout == .Hex && (y & 1) == 1) else f32(0)
	u := g.origin.x + (f32(x) + 0.5) * cs + x_off
	v_coord := (f32(y) + 0.5) * row_step
	cell, _ := grid_cell_get(g, x, y)
	switch g.plane {
	case .XZ_3D:
		return {u, cell.elevation, g.origin.z + v_coord}
	case .XY_2D:
		return {u, g.origin.y + v_coord, cell.elevation}
	}
	return {}
}

grid_world_to_cell :: proc(g: ^Grid_Graph, p: [3]f32) -> (x, y: i32, ok: bool) {
	if g == nil || g.cell_size <= 0 || g.width <= 0 || g.height <= 0 do return 0, 0, false
	cs := g.cell_size
	pv := p.z - g.origin.z if g.plane == .XZ_3D else p.y - g.origin.y
	if g.layout == .Square {
		cx := i32(math.floor((p.x - g.origin.x) / cs))
		cy := i32(math.floor(pv / cs))
		if cx < 0 || cy < 0 || cx >= g.width || cy >= g.height do return 0, 0, false
		return cx, cy, true
	}
	// Pointy-top Hex: find approximate row/col, then pick the closest of the 3x3 neighborhood.
	row_step := cs * HEX_ROW_RATIO
	approx_y := i32(math.floor(pv / row_step))
	x_off := cs * 0.5 if (approx_y & 1) == 1 else f32(0)
	approx_x := i32(math.floor((p.x - g.origin.x - x_off) / cs))

	best_d2 := f32(1e30)
	best_x, best_y: i32
	found := false
	for dy in i32(-1) ..= 1 {
		ny := approx_y + dy
		if ny < 0 || ny >= g.height do continue
		for dx in i32(-1) ..= 1 {
			nx := approx_x + dx
			if nx < 0 || nx >= g.width do continue
			c := grid_cell_center(g, nx, ny)
			du := p.x - c.x
			dv := (p.z - c.z) if g.plane == .XZ_3D else (p.y - c.y)
			d2 := du * du + dv * dv
			if d2 < best_d2 {
				best_d2 = d2
				best_x, best_y = nx, ny
				found = true
			}
		}
	}
	if !found || best_d2 > cs * cs * 0.5 do return 0, 0, false
	return best_x, best_y, true
}

// Fast runtime region update: sets walkability on all cells whose center falls in `[bmin, bmax]`.
grid_update_region_walkable :: proc(g: ^Grid_Graph, bmin, bmax: [3]f32, walkable: bool) -> int {
	if g == nil || len(g.cells) == 0 do return 0
	count := 0
	for gy in 0 ..< g.height {
		for gx in 0 ..< g.width {
			p := grid_cell_center(g, gx, gy)
			if p.x < bmin.x || p.x > bmax.x || p.y < bmin.y || p.y > bmax.y || p.z < bmin.z || p.z > bmax.z do continue
			idx := int(gy * g.width + gx)
			g.cells[idx].walkable = walkable
			count += 1
		}
	}
	return count
}

// Fast runtime region update: sets `tag` (0..31) on all walkable cells inside `[bmin, bmax]`.
grid_update_region_tag :: proc(g: ^Grid_Graph, bmin, bmax: [3]f32, tag: u8) -> int {
	if g == nil || len(g.cells) == 0 do return 0
	count := 0
	t := tag & 31
	for gy in 0 ..< g.height {
		for gx in 0 ..< g.width {
			p := grid_cell_center(g, gx, gy)
			if p.x < bmin.x || p.x > bmax.x || p.y < bmin.y || p.y > bmax.y || p.z < bmin.z || p.z > bmax.z do continue
			idx := int(gy * g.width + gx)
			if g.cells[idx].walkable {
				g.cells[idx].tag = t
				count += 1
			}
		}
	}
	return count
}

// Turn-based / dynamic single-node blocker (ref-counted so overlapping units never clobber).
grid_blocker_add :: proc(g: ^Grid_Graph, x, y: i32) -> bool {
	idx, ok := grid_cell_index(g, x, y)
	if !ok do return false
	if g.cells[idx].blocked_count < max(u16) {
		g.cells[idx].blocked_count += 1
	}
	return true
}

grid_blocker_remove :: proc(g: ^Grid_Graph, x, y: i32) -> bool {
	idx, ok := grid_cell_index(g, x, y)
	if !ok do return false
	if g.cells[idx].blocked_count > 0 {
		g.cells[idx].blocked_count -= 1
	}
	return true
}

grid_blocker_add_world :: proc(g: ^Grid_Graph, world_pos: [3]f32) -> bool {
	x, y, ok := grid_world_to_cell(g, world_pos)
	return ok && grid_blocker_add(g, x, y)
}

grid_blocker_remove_world :: proc(g: ^Grid_Graph, world_pos: [3]f32) -> bool {
	x, y, ok := grid_world_to_cell(g, world_pos)
	return ok && grid_blocker_remove(g, x, y)
}

// Ref-counted dynamic obstacle box blocker on Grid_Graph (O(cells in AABB), safe with overlapping obstacles).
grid_blocker_box_add :: proc(g: ^Grid_Graph, bmin, bmax: [3]f32) -> int {
	if g == nil || len(g.cells) == 0 do return 0
	count := 0
	for gy in 0 ..< g.height {
		for gx in 0 ..< g.width {
			p := grid_cell_center(g, gx, gy)
			if p.x < bmin.x || p.x > bmax.x || p.y < bmin.y || p.y > bmax.y || p.z < bmin.z || p.z > bmax.z do continue
			idx := int(gy * g.width + gx)
			if g.cells[idx].blocked_count < max(u16) {
				g.cells[idx].blocked_count += 1
			}
			count += 1
		}
	}
	return count
}

grid_blocker_box_remove :: proc(g: ^Grid_Graph, bmin, bmax: [3]f32) -> int {
	if g == nil || len(g.cells) == 0 do return 0
	count := 0
	for gy in 0 ..< g.height {
		for gx in 0 ..< g.width {
			p := grid_cell_center(g, gx, gy)
			if p.x < bmin.x || p.x > bmax.x || p.y < bmin.y || p.y > bmax.y || p.z < bmin.z || p.z > bmax.z do continue
			idx := int(gy * g.width + gx)
			if g.cells[idx].blocked_count > 0 {
				g.cells[idx].blocked_count -= 1
			}
			count += 1
		}
	}
	return count
}

grid_walkable_count :: proc(g: ^Grid_Graph) -> (walkable, blocked: int) {
	if g == nil do return 0, 0
	for c in g.cells {
		if c.walkable {
			walkable += 1
		} else {
			blocked += 1
		}
	}
	return
}

// Tests whether a vertical ray at `(px, pz)` hits triangle `(a, b, c)` in XZ
// and returns the hit Y coordinate.
@(private = "file")
_tri_sample_y_xz :: proc(a, b, c: [3]f32, px, pz: f32) -> (y: f32, hit: bool) {
	v0x, v0z := c.x - a.x, c.z - a.z
	v1x, v1z := b.x - a.x, b.z - a.z
	v2x, v2z := px - a.x, pz - a.z

	dot00 := v0x * v0x + v0z * v0z
	dot01 := v0x * v1x + v0z * v1z
	dot02 := v0x * v2x + v0z * v2z
	dot11 := v1x * v1x + v1z * v1z
	dot12 := v1x * v2x + v1z * v2z

	denom := dot00 * dot11 - dot01 * dot01
	if abs(denom) < 1e-10 do return 0, false
	inv := 1.0 / denom
	u := (dot11 * dot02 - dot01 * dot12) * inv
	v := (dot00 * dot12 - dot01 * dot02) * inv
	eps :: f32(1e-4)
	if u < -eps || v < -eps || (u + v) > 1.0 + eps do return 0, false
	w := 1.0 - u - v
	return w * a.y + v * b.y + u * c.y, true
}

// Conservative 2D AABB-triangle overlap test in the chosen plane.
@(private = "file")
_tri_aabb_overlaps_box :: proc(a, b, c, bmin, bmax: [3]f32) -> bool {
	tmin := linalg.min(a, linalg.min(b, c))
	tmax := linalg.max(a, linalg.max(b, c))
	return !(tmax.x < bmin.x || tmin.x > bmax.x ||
	         tmax.y < bmin.y || tmin.y > bmax.y ||
	         tmax.z < bmin.z || tmin.z > bmax.z)
}

grid_graph_build_from_triangles :: proc(g: ^Grid_Graph, cfg: Grid_Build_Config, tris: []Nav_Triangle) {
	if g == nil do return
	cs := max(cfg.cell_size, f32(0.1))
	sx := max(cfg.size.x, cs)
	sy := max(cfg.size.y, cs)
	sz := max(cfg.size.z, cs)

	row_step := cs * HEX_ROW_RATIO if cfg.layout == .Hex else cs
	w_cells, h_cells: i32
	origin: [3]f32
	switch cfg.plane {
	case .XZ_3D:
		w_cells = max(i32(math.ceil(sx / cs)), 1)
		h_cells = max(i32(math.ceil(sz / row_step)), 1)
		origin = {
			cfg.center.x - f32(w_cells) * cs * 0.5,
			cfg.center.y - sy * 0.5,
			cfg.center.z - f32(h_cells) * row_step * 0.5,
		}
	case .XY_2D:
		w_cells = max(i32(math.ceil(sx / cs)), 1)
		h_cells = max(i32(math.ceil(sy / row_step)), 1)
		origin = {
			cfg.center.x - f32(w_cells) * cs * 0.5,
			cfg.center.y - f32(h_cells) * row_step * 0.5,
			cfg.center.z,
		}
	}

	total := int(w_cells) * int(h_cells)
	if g.cells == nil {
		g.cells = make([dynamic]Grid_Cell, total, runtime.default_allocator())
	} else {
		resize(&g.cells, total)
	}
	g.plane = cfg.plane
	g.layout = cfg.layout
	g.origin = origin
	g.cell_size = cs
	g.width = w_cells
	g.height = h_cells

	min_ny := math.cos(math.to_radians(clamp(cfg.max_slope_deg, 0, 89)))
	min_y := cfg.center.y - sy * 0.5
	max_y := cfg.center.y + sy * 0.5
	min_z := cfg.center.z - sz * 0.5
	max_z := cfg.center.z + sz * 0.5
	step_h := max(cfg.step_height, f32(0.01))
	agent_h := max(cfg.agent_height, step_h + 0.1)
	pad := max(cfg.agent_radius, f32(0))

	// Precompute per-triangle AABB + walkability flag for fast inner loops.
	_Tri_Meta :: struct {
		tri:      Nav_Triangle,
		tmin:     [3]f32,
		tmax:     [3]f32,
		walkable: bool,
	}
	metas := make([dynamic]_Tri_Meta, 0, len(tris), context.temp_allocator)
	for t in tris {
		e1 := t.b - t.a
		e2 := t.c - t.a
		n := linalg.cross(e1, e2)
		nlen := linalg.length(n)
		if nlen < 1e-8 do continue
		ny := abs(n.y) / nlen
		append(&metas, _Tri_Meta{
			tri      = t,
			tmin     = linalg.min(t.a, linalg.min(t.b, t.c)),
			tmax     = linalg.max(t.a, linalg.max(t.b, t.c)),
			walkable = ny >= min_ny,
		})
	}

	switch cfg.plane {
	case .XZ_3D:
		for gz in 0 ..< h_cells {
			cz := origin.z + (f32(gz) + 0.5) * row_step
			x_off := cs * 0.5 if (cfg.layout == .Hex && (gz & 1) == 1) else f32(0)
			for gx in 0 ..< w_cells {
				cx := origin.x + (f32(gx) + 0.5) * cs + x_off
				idx := int(gz * w_cells + gx)

				// 1. Find highest walkable floor surface at (cx, cz) within [min_y, max_y].
				found_floor := false
				best_y := min_y - 1.0
				for m in metas {
					if !m.walkable do continue
					if cx < m.tmin.x - 1e-4 || cx > m.tmax.x + 1e-4 || cz < m.tmin.z - 1e-4 || cz > m.tmax.z + 1e-4 do continue
					if hy, ok := _tri_sample_y_xz(m.tri.a, m.tri.b, m.tri.c, cx, cz); ok {
						if hy >= min_y - 1e-3 && hy <= max_y + 1e-3 && (!found_floor || hy > best_y) {
							best_y = hy
							found_floor = true
						}
					}
				}

				if !found_floor {
					g.cells[idx] = Grid_Cell{walkable = false, tag = 0, elevation = cfg.center.y}
					continue
				}

				// 2. Solid-interior parity check: cast upward from `best_y + 1e-3`.
				// An odd number of surface crossings above the floor means the cell
				// sits inside a closed obstacle (e.g. the hollow interior of a pillar).
				// Deduplicate hits at the same Y (shared diagonal edge of a quad).
				above_hits := make([dynamic]f32, 0, 4, context.temp_allocator)
				for m in metas {
					if m.tmax.y <= best_y + 1e-3 do continue
					if cx < m.tmin.x - 1e-4 || cx > m.tmax.x + 1e-4 || cz < m.tmin.z - 1e-4 || cz > m.tmax.z + 1e-4 do continue
					if hy, ok := _tri_sample_y_xz(m.tri.a, m.tri.b, m.tri.c, cx, cz); ok {
						if hy <= best_y + 1e-3 do continue
						dup := false
						for prev_y in above_hits {
							if abs(prev_y - hy) < 1e-3 {
								dup = true
								break
							}
						}
						if !dup {
							append(&above_hits, hy)
						}
					}
				}
				blocked := (len(above_hits) % 2) == 1

				// 3. Headroom / obstacle clearance check in (best_y + step_h, best_y + agent_h).
				if !blocked {
					half_foot := max(pad, cs * 0.25)
					obs_min := [3]f32{cx - half_foot, best_y + step_h, cz - half_foot}
					obs_max := [3]f32{cx + half_foot, best_y + agent_h, cz + half_foot}
					for m in metas {
						if _tri_aabb_overlaps_box(m.tri.a, m.tri.b, m.tri.c, obs_min, obs_max) {
							// Ignore flat floor triangles strictly below step height.
							if m.tmax.y <= best_y + step_h do continue
							blocked = true
							break
						}
					}
				}

				g.cells[idx] = Grid_Cell{
					walkable  = !blocked,
					tag       = 0,
					elevation = best_y,
				}
			}
		}

	case .XY_2D:
		half_foot := cs * 0.5 + pad
		for gy in 0 ..< h_cells {
			cy := origin.y + (f32(gy) + 0.5) * row_step
			x_off := cs * 0.5 if (cfg.layout == .Hex && (gy & 1) == 1) else f32(0)
			for gx in 0 ..< w_cells {
				cx := origin.x + (f32(gx) + 0.5) * cs + x_off
				idx := int(gy * w_cells + gx)
				obs_min := [3]f32{cx - half_foot, cy - half_foot, min_z}
				obs_max := [3]f32{cx + half_foot, cy + half_foot, max_z}
				blocked := false
				for m in metas {
					if _tri_aabb_overlaps_box(m.tri.a, m.tri.b, m.tri.c, obs_min, obs_max) {
						blocked = true
						break
					}
				}
				g.cells[idx] = Grid_Cell{
					walkable  = !blocked,
					tag       = 0,
					elevation = cfg.center.z,
				}
			}
		}
	}
}
