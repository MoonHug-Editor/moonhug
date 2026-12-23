package navigation_editor

// Scene-view overlay gizmos for `plugins/navigation`:
// - Draws `NavSurface`'s bounding volume box.
// - Draws baked `Grid_Graph` cells: green (or tag-colored) walkable quads and
//   optional red blocked quads so the user can visually verify every bake.

import "core:math"
import "core:math/linalg"
import "moonhug:editor/handles"
import "moonhug:editor/undo"
import "moonhug:libs/gizmos"
import "moonhug:packages/engine"
import nav "moonhug:packages/navigation"
import rc "moonhug:packages/navigation/recast"

@(private = "file")
_nav_edit: undo.Edit_Session

SURFACE_BOUNDS_COLOR :: [4]f32{0.35, 0.72, 0.95, 0.65}
CELL_BLOCKED_COLOR   :: [4]f32{0.90, 0.25, 0.22, 0.26}
CELL_WIRE_COLOR      :: [4]f32{0.28, 0.62, 0.95, 0.48}

@(private = "file")
_tag_color :: proc(tag: u8) -> [4]f32 {
	return nav.nav_tag_color(tag)
}

@(comp_on_draw_gizmos={component=NavPoint})
comp_on_draw_gizmos_NavPoint :: proc(p: ^nav.NavPoint, ctx: handles.Gizmo_Context) {
	if p == nil || !p.enabled do return
	selected := .In_Selection in ctx.state
	pos := engine.transform_world(engine.Transform_Handle(p.owner)).position
	col: [4]f32
	if !p.walkable {
		col = {0.90, 0.25, 0.22, 0.9}
	} else if selected {
		col = {0.98, 0.88, 0.20, 1.0}
	} else {
		col = _tag_color(p.tag)
		col.a = 0.85
	}
	r := max(p.radius, f32(0.08))
	gizmos.in_world_space()
	gizmos.with_color(col)
	gizmos.wire_circle(pos + {0, 0.05, 0}, {0, 1, 0}, r, 16)
	gizmos.line(pos - {r, 0, 0}, pos + {r, 0, 0})
	gizmos.line(pos - {0, 0, r}, pos + {0, 0, r})
}

@(comp_on_draw_gizmos={component=NavSurface})
comp_on_draw_gizmos_NavSurface :: proc(s: ^nav.NavSurface, ctx: handles.Gizmo_Context) {
	selected := .In_Selection in ctx.state
	draw_overlay := s.show_overlay == .Always || (s.show_overlay == .Selected && selected)
	if !selected && !draw_overlay do return

	center := engine.transform_world(engine.Transform_Handle(s.owner)).position
	gizmos.in_world_space()
	if selected {
		gizmos.with_color(SURFACE_BOUNDS_COLOR)
		gizmos.wire_box(center, s.size)
	}

	if !s.baked && !engine.asset_guid_is_empty(s.graph_asset) {
		nav.nav_surface_load_asset(s)
	}
	if !s.baked do return

	gkind := nav.nav_surface_graph_kind(s)
	if draw_overlay {
		if gkind == .Point {
			POINT_EDGE_COLOR :: [4]f32{0.32, 0.72, 0.96, 0.78}
			POINT_LINK_COLOR :: [4]f32{1.0, 0.65, 0.15, 0.95}
			lift :: f32(0.08)
			for &n, ni in s.point.nodes {
				p := n.position + {0, lift, 0}
				passable := n.walkable && n.blocker_count == 0
				if passable {
					col := _tag_color(n.tag)
					col.a = 0.9
					gizmos.with_color(col)
					gizmos.wire_circle(p, {0, 1, 0}, 0.24, 16)
				} else {
					gizmos.with_color(CELL_BLOCKED_COLOR)
					gizmos.wire_circle(p, {0, 1, 0}, 0.28, 12)
				}
				for e in n.edges {
					if e.to < 0 || int(e.to) >= len(s.point.nodes) do continue
					// Draw undirected regular edges once; draw off-mesh links always.
					if !e.is_link && int(e.to) < ni do continue
					q := s.point.nodes[e.to].position + {0, lift, 0}
					if e.is_link {
						gizmos.with_color(POINT_LINK_COLOR)
					} else {
						gizmos.with_color(POINT_EDGE_COLOR)
					}
					gizmos.line(p, q)
				}
			}
		} else if gkind == .Recast {
			TILE_BORDER_COLOR :: [4]f32{0.35, 0.72, 0.95, 0.35}
			recast_lift :: f32(0.04)
			for &tile in s.navmesh.tiles {
				if len(tile.polys) == 0 do continue
				for &poly in tile.polys {
					n := int(poly.vert_count)
					if n < 3 || n > rc.POLY_MAX_VERTS do continue
					pts: [rc.POLY_MAX_VERTS][3]f32
					for k in 0 ..< n {
						v := tile.verts[poly.verts[k]]
						pts[k] = {v.x, v.y + recast_lift, v.z}
					}
					tag := rc.recast_area_to_tag(poly.area)
					gizmos.with_color(_tag_color(tag))
					gizmos.solid_polygon(pts[:n])
					gizmos.with_color(CELL_WIRE_COLOR)
					gizmos.wire_polygon(pts[:n])
				}
				if s.navmesh.tiles_x > 1 || s.navmesh.tiles_z > 1 {
					ty := tile.bmin.y + 0.02
					corners := [4][3]f32{
						{tile.bmin.x, ty, tile.bmin.z},
						{tile.bmax.x, ty, tile.bmin.z},
						{tile.bmax.x, ty, tile.bmax.z},
						{tile.bmin.x, ty, tile.bmax.z},
					}
					gizmos.with_color(TILE_BORDER_COLOR)
					gizmos.wire_quad(corners)
				}
			}
		} else {
			g := &s.grid
			gcfg, _ := s.graph.(nav.NavGraph_Grid)
			if g.width > 0 && g.height > 0 && len(g.cells) > 0 {
				inset := g.cell_size * 0.46
				hex_r := g.cell_size * 0.54
				lift :: f32(0.03)

				for gy in 0 ..< g.height {
					for gx in 0 ..< g.width {
						cell, ok := nav.grid_cell_get(g, gx, gy)
						if !ok do continue
						passable := cell.walkable && cell.blocked_count == 0
						if !passable && !gcfg.show_blocked do continue

						c := nav.grid_cell_center(g, gx, gy)
						if g.layout == .Hex {
							pts: [6][3]f32
							for k in 0 ..< 6 {
								ang := math.to_radians(f32(60 * k - 30))
								du := math.cos(ang) * hex_r
								dv := math.sin(ang) * hex_r
								if g.plane == .XZ_3D {
									pts[k] = {c.x + du, c.y + lift, c.z + dv}
								} else {
									pts[k] = {c.x + du, c.y + dv, c.z + lift}
								}
							}
							if passable {
								gizmos.with_color(_tag_color(cell.tag))
								gizmos.solid_polygon(pts[:])
								gizmos.with_color(CELL_WIRE_COLOR)
								gizmos.wire_polygon(pts[:])
							} else {
								gizmos.with_color(CELL_BLOCKED_COLOR)
								gizmos.solid_polygon(pts[:])
							}
						} else {
							corners: [4][3]f32
							switch g.plane {
							case .XZ_3D:
								y := c.y + lift
								corners = {
									{c.x - inset, y, c.z - inset},
									{c.x + inset, y, c.z - inset},
									{c.x + inset, y, c.z + inset},
									{c.x - inset, y, c.z + inset},
								}
							case .XY_2D:
								z := c.z + lift
								corners = {
									{c.x - inset, c.y - inset, z},
									{c.x + inset, c.y - inset, z},
									{c.x + inset, c.y + inset, z},
									{c.x - inset, c.y + inset, z},
								}
							}

							if passable {
								gizmos.with_color(_tag_color(cell.tag))
								gizmos.solid_quad(corners)
								gizmos.with_color(CELL_WIRE_COLOR)
								gizmos.wire_quad(corners)
							} else {
								gizmos.with_color(CELL_BLOCKED_COLOR)
								gizmos.solid_quad(corners)
							}
						}
					}
				}
			}
		}
	}

	// Edit-mode Path Test path visualization (interactive handles live in comp_on_scene_handles_NavSurface).
	if selected && s.test_path {
		is_xz := gkind == .Recast || gkind == .Point || s.grid.plane == .XZ_3D
		plane_normal := [3]f32{0, 1, 0} if is_xz else [3]f32{0, 0, 1}
		PATH_COLOR  :: [4]f32{1.0, 0.92, 0.20, 1.0}
		RAW_COLOR   :: [4]f32{1.0, 1.0, 1.0, 0.35}
		PARTIAL_COL :: [4]f32{1.0, 0.45, 0.20, 1.0}
		START_COLOR :: [4]f32{0.15, 0.85, 1.0, 1.0}
		END_COLOR   :: [4]f32{1.0, 0.82, 0.15, 1.0}

		gizmos.with_color(START_COLOR)
		gizmos.wire_circle(s.test_start + plane_normal * 0.08, plane_normal, 0.35)
		gizmos.with_color(END_COLOR)
		gizmos.wire_circle(s.test_end + plane_normal * 0.08, plane_normal, 0.35)

		filter := nav.path_filter_default()
		if s.test_penalty_cost > 0 {
			filter.tag_penalties[s.test_penalty_tag & 31] = s.test_penalty_cost
		}
		req := nav.Path_Request{
			kind   = .AB,
			start  = s.test_start,
			end    = s.test_end,
			filter = filter,
		}

		// Optional faint raw path behind simplified/smoothed Grid path for visual comparison.
		if gkind == .Grid && (s.test_simplify || s.test_smooth) {
			raw: nav.Path_Result
			defer nav.path_result_destroy(&raw)
			if nav.grid_find_path(&s.grid, req, &raw, s.step_height, false, false, false) != .Unreachable && len(raw.waypoints) >= 2 {
				gizmos.with_color(RAW_COLOR)
				for i in 0 ..< len(raw.waypoints) - 1 {
					a := raw.waypoints[i] + plane_normal * 0.08
					b := raw.waypoints[i + 1] + plane_normal * 0.08
					gizmos.line(a, b)
				}
			}
		}

		res: nav.Path_Result
		defer nav.path_result_destroy(&res)
		status := nav.nav_surface_find_path(s, req, &res, s.test_simplify, s.test_smooth, true)
		if status != .Unreachable && len(res.waypoints) >= 2 {
			col := PATH_COLOR if status == .Complete else PARTIAL_COL
			cross_sz := f32(0.22) if gkind != .Grid else s.grid.cell_size * 0.22
			gizmos.with_color(col)
			for i in 0 ..< len(res.waypoints) - 1 {
				a := res.waypoints[i] + plane_normal * 0.14
				b := res.waypoints[i + 1] + plane_normal * 0.14
				gizmos.line(a, b)
			}
			for wp in res.waypoints {
				gizmos.line_cross(wp + plane_normal * 0.14, cross_sz)
			}
		}
	}
}

@(comp_on_scene_handles={component=NavSurface})
comp_on_scene_handles_NavSurface :: proc(s: ^nav.NavSurface, ctx: handles.Gizmo_Context) {
	if ctx.tool != .Handles do return
	if .In_Selection not_in ctx.state do return
	if !s.baked || !s.test_path do return
	h, ok := engine.comp_handle_of(&s.base)
	if !ok do return

	gkind := nav.nav_surface_graph_kind(s)
	is_xz := gkind == .Recast || gkind == .Point || s.grid.plane == .XZ_3D
	plane_normal := [3]f32{0, 1, 0} if is_xz else [3]f32{0, 0, 1}
	START_COLOR :: [4]f32{0.15, 0.85, 1.0, 1.0}
	END_COLOR   :: [4]f32{1.0, 0.82, 0.15, 1.0}

	gizmos.in_world_space()
	ds := handles.dot(handles.id_of(h, 1), s.test_start, plane_normal, 10, START_COLOR)
	de := handles.dot(handles.id_of(h, 2), s.test_end, plane_normal, 10, END_COLOR)
	if ds.started || de.started {
		targets := [?]undo.Edit_Target{
			undo.edit_target_pooled(h, &s.test_start, typeid_of([3]f32)),
			undo.edit_target_pooled(h, &s.test_end, typeid_of([3]f32)),
		}
		_nav_edit = undo.edit_session_begin(targets[:], "Edit NavSurface Path Test")
		handles.on_drag_lost(proc(_: rawptr) { undo.edit_session_end(&_nav_edit) })
	}
	if ds.dragging || ds.released {
		if gkind == .Recast {
			ray := handles.frame().ray
			if hit, _, hok := rc.nav_mesh_raycast(&s.navmesh, ray.origin, ray.direction); hok {
				s.test_start = hit
			} else {
				s.test_start = ds.point
			}
		} else {
			s.test_start = ds.point
		}
	}
	if de.dragging || de.released {
		if gkind == .Recast {
			ray := handles.frame().ray
			if hit, _, hok := rc.nav_mesh_raycast(&s.navmesh, ray.origin, ray.direction); hok {
				s.test_end = hit
			} else {
				s.test_end = de.point
			}
		} else {
			s.test_end = de.point
		}
	}
	if ds.released || de.released {
		undo.edit_session_end(&_nav_edit)
	}
}

@(comp_on_draw_gizmos={component=NavModifierVolume})
comp_on_draw_gizmos_NavModifierVolume :: proc(v: ^nav.NavModifierVolume, ctx: handles.Gizmo_Context) {
	if .In_Selection not_in ctx.state do return
	tw := engine.transform_world(engine.Transform_Handle(v.owner))
	sz := [3]f32{abs(v.size.x * tw.scale.x), abs(v.size.y * tw.scale.y), abs(v.size.z * tw.scale.z)}

	col := [4]f32{0.95, 0.28, 0.24, 0.85} if v.mode == .Not_Walkable else _tag_color(v.tag)
	col.a = 0.85
	gizmos.in_world_space()
	gizmos.with_color(col)
	gizmos.wire_box(tw.position, sz)
}

@(comp_on_draw_gizmos={component=NavObstacle})
comp_on_draw_gizmos_NavObstacle :: proc(o: ^nav.NavObstacle, ctx: handles.Gizmo_Context) {
	selected := .In_Selection in ctx.state
	carving := nav.nav_obstacle_can_carve(o)
	if !selected && !carving do return

	OBSTACLE_ACTIVE_COL   :: [4]f32{0.98, 0.36, 0.22, 0.90}
	OBSTACLE_AVOID_COL    :: [4]f32{0.98, 0.78, 0.22, 0.85}
	col := OBSTACLE_ACTIVE_COL if carving else OBSTACLE_AVOID_COL
	if !selected do col.a = 0.45

	bmin, bmax := nav.nav_obstacle_world_bounds(o)
	center := (bmin + bmax) * 0.5
	sz := bmax - bmin

	gizmos.in_world_space()
	gizmos.with_color(col)
	switch o.shape {
	case .Box:
		gizmos.wire_box(center, sz)
	case .Cylinder:
		r := max(sz.x, sz.z) * 0.5
		hy := sz.y * 0.5
		top := center + {0, hy, 0}
		bot := center - {0, hy, 0}
		gizmos.wire_circle(top, {0, 1, 0}, r)
		gizmos.wire_circle(bot, {0, 1, 0}, r)
		gizmos.line(bot + {r, 0, 0}, top + {r, 0, 0})
		gizmos.line(bot - {r, 0, 0}, top - {r, 0, 0})
		gizmos.line(bot + {0, 0, r}, top + {0, 0, r})
		gizmos.line(bot - {0, 0, r}, top - {0, 0, r})
	}
}

@(comp_on_draw_gizmos={component=NavAgent})
comp_on_draw_gizmos_NavAgent :: proc(a: ^nav.NavAgent, ctx: handles.Gizmo_Context) {
	selected := .In_Selection in ctx.state
	if a.show_gizmos == .None || (a.show_gizmos == .Selected && !selected) do return

	tw := engine.transform_world(engine.Transform_Handle(a.owner))
	AGENT_RING_COLOR :: [4]f32{0.20, 0.88, 1.0, 0.90}
	AGENT_PATH_COLOR :: [4]f32{1.0, 0.92, 0.20, 1.0}
	AGENT_DEST_COLOR :: [4]f32{1.0, 0.80, 0.18, 1.0}

	s := nav.nav_agent_resolve_surface(a)
	is_2d := false
	if s != nil {
		if gcfg, ok_g := s.graph.(nav.NavGraph_Grid); ok_g && gcfg.plane == .XY_2D do is_2d = true
	}
	normal := [3]f32{0, 0, 1} if is_2d else [3]f32{0, 1, 0}

	gizmos.in_world_space()
	gizmos.with_color(AGENT_RING_COLOR)
	gizmos.wire_circle(tw.position + normal * 0.05, normal, a.radius)

	if nav.nav_agent_has_path(a) {
		wps := a.path.waypoints[:]
		gizmos.with_depth_test(false)
		gizmos.with_color(AGENT_PATH_COLOR)
		if a.waypoint_index < len(wps) {
			gizmos.line(tw.position + normal * 0.16, wps[a.waypoint_index] + normal * 0.16)
			for i := a.waypoint_index; i + 1 < len(wps); i += 1 {
				gizmos.line(wps[i] + normal * 0.16, wps[i + 1] + normal * 0.16)
				gizmos.line_cross(wps[i] + normal * 0.16, 0.14)
			}
		}
		gizmos.with_color(AGENT_DEST_COLOR)
		gizmos.line_cross(a.destination + normal * 0.16, max(a.radius * 0.6, f32(0.25)))
	}
}

@(private = "file")
_link_color :: proc(kind: nav.Nav_Link_Kind) -> [4]f32 {
	switch kind {
	case .Jump:     return {0.98, 0.55, 0.15, 0.95} // orange
	case .Drop:     return {0.98, 0.85, 0.20, 0.95} // yellow
	case .Ladder:   return {0.25, 0.92, 0.45, 0.95} // green
	case .Teleport: return {0.78, 0.38, 0.98, 0.95} // purple
	}
	return {0.98, 0.55, 0.15, 0.95}
}

@(comp_on_draw_gizmos={component=NavLink})
comp_on_draw_gizmos_NavLink :: proc(l: ^nav.NavLink, ctx: handles.Gizmo_Context) {
	_ = ctx
	// Draw all enabled NavLinks faintly even when unselected so links are easy to spot;
	// draw brighter with endpoint rings when selected.
	selected := .In_Selection in ctx.state
	s_pos, e_pos := nav.nav_link_world_endpoints(l)
	link_col := _link_color(l.kind)
	if !selected do link_col.a = 0.55

	START_COLOR :: [4]f32{0.20, 0.90, 1.0, 0.95}
	END_COLOR   :: [4]f32{1.0, 0.85, 0.20, 0.95}

	gizmos.in_world_space()
	if selected {
		gizmos.with_color(START_COLOR)
		gizmos.wire_circle(s_pos + {0, 0.05, 0}, {0, 1, 0}, 0.35)
		gizmos.with_color(END_COLOR)
		gizmos.wire_circle(e_pos + {0, 0.05, 0}, {0, 1, 0}, 0.35)
	}

	gizmos.with_color(link_col)
	switch l.kind {
	case .Jump:
		SEGMENTS :: 16
		prev := s_pos
		for i in 1 ..= SEGMENTS {
			t := f32(i) / f32(SEGMENTS)
			p := s_pos + (e_pos - s_pos) * t
			p.y += math.sin(t * math.PI) * l.arc_height
			gizmos.line(prev, p)
			prev = p
		}
	case .Drop:
		SEGMENTS :: 12
		prev := s_pos
		for i in 1 ..= SEGMENTS {
			t := f32(i) / f32(SEGMENTS)
			p := [3]f32{
				linalg.lerp(s_pos.x, e_pos.x, t),
				linalg.lerp(s_pos.y, e_pos.y, t * t),
				linalg.lerp(s_pos.z, e_pos.z, t),
			}
			gizmos.line(prev, p)
			prev = p
		}
	case .Ladder:
		gizmos.line(s_pos, e_pos)
		// Draw horizontal rungs along the ladder chord.
		chord := e_pos - s_pos
		side := linalg.cross(chord, [3]f32{0, 1, 0})
		if linalg.length(side) < 1e-4 do side = {1, 0, 0}
		side = linalg.normalize(side) * 0.28
		gizmos.line(s_pos - side, e_pos - side)
		gizmos.line(s_pos + side, e_pos + side)
		RUNGS :: 6
		for i in 1 ..< RUNGS {
			t := f32(i) / f32(RUNGS)
			p := linalg.lerp(s_pos, e_pos, t)
			gizmos.line(p - side, p + side)
		}
	case .Teleport:
		// Dashed straight line + twin vertical rings.
		DASHES :: 8
		for i in 0 ..< DASHES {
			if (i & 1) == 1 do continue
			t0 := f32(i) / f32(DASHES)
			t1 := f32(i + 1) / f32(DASHES)
			gizmos.line(linalg.lerp(s_pos, e_pos, t0), linalg.lerp(s_pos, e_pos, t1))
		}
		gizmos.wire_circle(s_pos + {0, 0.35, 0}, {0, 1, 0}, 0.42)
		gizmos.wire_circle(e_pos + {0, 0.35, 0}, {0, 1, 0}, 0.42)
	}
}

@(comp_on_scene_handles={component=NavLink})
comp_on_scene_handles_NavLink :: proc(l: ^nav.NavLink, ctx: handles.Gizmo_Context) {
	if ctx.tool != .Handles do return
	if .In_Selection not_in ctx.state do return
	h, ok := engine.comp_handle_of(&l.base)
	if !ok do return

	s_pos, e_pos := nav.nav_link_world_endpoints(l)
	START_COLOR :: [4]f32{0.20, 0.90, 1.0, 1.0}
	END_COLOR   :: [4]f32{1.0, 0.85, 0.20, 1.0}
	plane_normal := [3]f32{0, 1, 0}

	gizmos.in_world_space()
	ds := handles.dot(handles.id_of(h, 1), s_pos, plane_normal, 10, START_COLOR)
	de := handles.dot(handles.id_of(h, 2), e_pos, plane_normal, 10, END_COLOR)
	if ds.started || de.started {
		targets := [?]undo.Edit_Target{
			undo.edit_target_pooled(h, &l.start_offset, typeid_of([3]f32)),
			undo.edit_target_pooled(h, &l.end_offset, typeid_of([3]f32)),
		}
		_nav_edit = undo.edit_session_begin(targets[:], "Edit NavLink")
		handles.on_drag_lost(proc(_: rawptr) { undo.edit_session_end(&_nav_edit) })
	}
	if ds.dragging || ds.released {
		l.start_offset = nav.nav_link_world_to_local(l, ds.point)
	}
	if de.dragging || de.released {
		l.end_offset = nav.nav_link_world_to_local(l, de.point)
	}
	if ds.released || de.released {
		undo.edit_session_end(&_nav_edit)
	}
}
