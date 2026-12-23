package navigation

// `NavAgent`: path-following agent component that queries a `NavSurface`,
// computes `desired_velocity` and `next_waypoint`, and drives movement using
// its `mover` union (`NavMover_Steer`, `NavMover_Exact`, or `NavMover_Manual`).

import "core:math"
import "core:math/linalg"
import engine "moonhug:packages/engine"
import rc "moonhug:packages/navigation/recast"

@(typ_guid={guid = "4f8c2a19-7d3e-4b60-9e51-2a8d6c4f1b10"})
NavMover_Steer :: struct {
	acceleration:       f32 `decor:min(0) decor:tooltip(desc="Forward acceleration toward target speed (units/s^2). 0 snaps immediately.")`,
	angular_speed_deg:  f32 `decor:min(0) decor:tooltip(desc="Maximum turn rate in degrees per second when update_rotation is enabled.")`,
	auto_braking:       bool `decor:tooltip(desc="Smoothly decelerate when approaching the destination.")`,
	corner_slowdown:    f32 `decor:range(0, 1) decor:tooltip(desc="How much to slow down before sharp corners (0 = full speed, 1 = strongest braking).")`,
	turn_grip:          f32 `decor:min(0.5) decor:tooltip(desc="Lateral damping multiplier on turns. Lower values drift; higher values pivot sharply.")`,
	pick_next_distance: f32 `decor:min(0) decor:tooltip(desc="Distance to advance to the next waypoint (0 = automatic from radius and cell size).")`,
	update_rotation:    bool `decor:tooltip(desc="Rotate the owner Transform to face the movement direction.")`,
}

type_reset_NavMover_Steer :: proc(m: ^NavMover_Steer) {
	m.acceleration = 16.0
	m.angular_speed_deg = 360.0
	m.auto_braking = true
	m.corner_slowdown = 0.8
	m.turn_grip = 3.0
	m.pick_next_distance = 0.0
	m.update_rotation = true
}

@(typ_guid={guid = "4f8c2a19-7d3e-4b60-9e51-2a8d6c4f1b11"})
NavMover_Exact :: struct {
	angular_speed_deg: f32 `decor:min(0) decor:tooltip(desc="Maximum turn rate in degrees per second when update_rotation is enabled.")`,
	update_rotation:   bool `decor:tooltip(desc="Rotate the owner Transform to face the movement direction.")`,
}

type_reset_NavMover_Exact :: proc(m: ^NavMover_Exact) {
	m.angular_speed_deg = 360.0
	m.update_rotation = true
}

@(typ_guid={guid = "4f8c2a19-7d3e-4b60-9e51-2a8d6c4f1b12"})
NavMover_Manual :: struct {}

NavMover :: union #no_nil {
	NavMover_Steer,
	NavMover_Exact,
	NavMover_Manual,
}

@(component={max=256, menu="Navigation/NavAgent", icon="DIRECTIONS_RUN"})
@(typ_guid={guid = "4f8c2a19-7d3e-4b60-9e51-2a8d6c4f1b09"})
NavAgent :: struct {
	using base:        engine.CompData `inspect:"-"`,
	surface:           engine.Ref_Local `ref:"Transform" decor:header(text="Surface") decor:tooltip(desc="Optional NavSurface transform. If empty, automatically uses the nearest baked NavSurface.")`,
	speed:             f32 `decor:header(text="Movement") decor:min(0) decor:tooltip(desc="Maximum movement speed in world units per second.")`,
	stopping_distance: f32 `decor:min(0) decor:tooltip(desc="Distance from the destination at which the agent considers itself arrived.")`,
	mover:             NavMover `decor:tooltip(desc="How the agent follows its path:\nSteer: acceleration, corner braking, and local avoidance.\nExact: follows path segments at exact speed with zero drift.\nManual: computes desired_velocity only for a custom mover.")`,
	radius:            f32 `decor:header(text="Local Avoidance") decor:min(0.05) decor:tooltip(desc="Agent footprint radius used for gizmos and local avoidance.")`,
	avoidance:         bool `decor:tooltip(desc="Enable ORCA local avoidance against other NavAgents.")`,
	avoidance_horizon: f32 `show_if:"avoidance=true" decor:min(0.1) decor:tooltip(desc="Look-ahead time horizon (seconds) for ORCA collision avoidance.")`,
	simplify_path:     bool `decor:header(text="Pathfinding") decor:tooltip(desc="Run Raycast Simplify modifier on computed paths.")`,
	smooth_path:       bool `decor:tooltip(desc="Run Smooth modifier on computed paths.")`,
	repath_interval:   f32 `decor:min(0) decor:tooltip(desc="Seconds between automatic repaths while moving (0 disables periodic repathing).")`,
	show_gizmos:       Nav_Gizmo_Mode `decor:header(text="Debug") decor:tooltip(desc="When to draw this agent's radius ring, active path, and destination in the Scene window.")`,

	// Per-agent traversal filter (accessible via code or helper procs).
	tag_mask:          u32 `inspect:"-"`,
	tag_penalties:     [NAV_MAX_TAGS]f32 `inspect:"-"`,

	// Runtime navigation state.
	destination:         [3]f32 `json:"-" inspect:"-"`,
	has_destination:     bool `json:"-" inspect:"-"`,
	path:                Path_Result `json:"-" inspect:"-"`,
	waypoint_index:      int `json:"-" inspect:"-"`,
	next_waypoint:       [3]f32 `json:"-" inspect:"-"`,
	desired_velocity:    [3]f32 `json:"-" inspect:"-"`,
	velocity:            [3]f32 `json:"-" inspect:"-"`,
	remaining_distance:  f32 `json:"-" inspect:"-"`,
	reached_destination: bool `json:"-" inspect:"-"`,
	repath_timer:        f32 `json:"-" inspect:"-"`,
	on_link:             bool `json:"-" inspect:"-"`,
	link_progress:       f32 `json:"-" inspect:"-"`,
	link_start:          [3]f32 `json:"-" inspect:"-"`,
	link_end:            [3]f32 `json:"-" inspect:"-"`,
	link_kind:           Nav_Link_Kind `json:"-" inspect:"-"`,
	link_arc_height:     f32 `json:"-" inspect:"-"`,
}

type_reset_NavAgent :: proc(a: ^NavAgent) {
	a.surface = {}
	a.speed = 4.5
	a.stopping_distance = 0.25
	steer: NavMover_Steer
	type_reset_NavMover_Steer(&steer)
	a.mover = steer
	a.radius = 0.4
	a.avoidance = true
	a.avoidance_horizon = 1.5
	a.simplify_path = true
	a.smooth_path = false
	a.repath_interval = 0.5
	a.show_gizmos = .Selected
	a.tag_mask = ~u32(0)
	a.tag_penalties = {}
	a.destination = {}
	a.has_destination = false
	a.waypoint_index = 0
	a.next_waypoint = {}
	a.desired_velocity = {}
	a.velocity = {}
	a.remaining_distance = 0
	a.reached_destination = false
	a.repath_timer = 0
	a.on_link = false
	a.link_progress = 0
	a.link_start = {}
	a.link_end = {}
}

type_cleanup_NavAgent :: proc(a: ^NavAgent) {
	path_result_destroy(&a.path)
	engine.comp_zero(a)
}

nav_agent_filter :: proc(a: ^NavAgent) -> Path_Filter {
	if a == nil do return path_filter_default()
	mask := a.tag_mask
	if mask == 0 do mask = ~u32(0)
	return Path_Filter{
		tag_mask      = mask,
		tag_penalties = a.tag_penalties,
	}
}

nav_agent_set_tag_penalty :: proc(a: ^NavAgent, tag: u8, penalty: f32) {
	if a == nil do return
	a.tag_penalties[tag & 31] = max(penalty, f32(0))
}

nav_agent_set_tag_walkable :: proc(a: ^NavAgent, tag: u8, walkable: bool) {
	if a == nil do return
	bit := u32(1) << (tag & 31)
	if walkable {
		a.tag_mask |= bit
	} else {
		a.tag_mask &= ~bit
	}
}

nav_agent_has_path :: proc(a: ^NavAgent) -> bool {
	if a == nil do return false
	return a.path.status != .Unreachable && a.path.status != .None && len(a.path.waypoints) > 0
}

nav_agent_remaining_distance :: proc(a: ^NavAgent) -> f32 {
	if a == nil do return 0
	return a.remaining_distance
}

nav_agent_stop :: proc(a: ^NavAgent) {
	if a == nil do return
	a.has_destination = false
	a.reached_destination = false
	a.waypoint_index = 0
	a.desired_velocity = {}
	a.velocity = {}
	a.remaining_distance = 0
	a.on_link = false
	a.link_progress = 0
	clear(&a.path.nodes)
	clear(&a.path.waypoints)
	clear(&a.path.link_spans)
	a.path.status = .None
}

// Resolves the `NavSurface` for `a`: uses `a.surface` if assigned, otherwise
// picks the nearest baked `NavSurface` in the active world.
nav_agent_resolve_surface :: proc(a: ^NavAgent) -> ^NavSurface {
	if a == nil do return nil
	w := engine.ctx_world()
	if w == nil do return nil

	if a.surface.handle != {} && engine.pool_valid(&w.transforms, engine.Handle(a.surface.handle)) {
		_, s := get_comp(engine.Transform_Handle(a.surface.handle), NavSurface)
		if s != nil do return s
	}

	pos := engine.transform_world(engine.Transform_Handle(a.owner)).position
	pool := pool_get_NavSurface(w)
	if pool == nil || pool.count == 0 do return nil

	best: ^NavSurface
	best_d2 := f32(1e30)
	it := engine.pool_iterator(pool)
	for s, _ in engine.pool_next(&it) {
		if !s.enabled || !s.baked do continue
		center := engine.transform_world(engine.Transform_Handle(s.owner)).position
		half := s.size * 0.5
		// Prefer a surface whose volume contains the agent.
		if abs(pos.x - center.x) <= half.x && abs(pos.y - center.y) <= half.y && abs(pos.z - center.z) <= half.z {
			return s
		}
		d := pos - center
		d2 := linalg.dot(d, d)
		if d2 < best_d2 {
			best_d2 = d2
			best = s
		}
	}
	return best
}

// Sets a new world-space destination and immediately computes a path if a baked
// `NavSurface` is available.
nav_agent_set_destination :: proc(a: ^NavAgent, target: [3]f32) -> bool {
	if a == nil do return false
	a.destination = target
	a.has_destination = true
	a.reached_destination = false
	a.repath_timer = a.repath_interval
	status := nav_agent_repath(a)
	return status == .Complete || status == .Partial
}

// Recomputes the agent's path from its current world position to `a.destination`.
nav_agent_repath :: proc(a: ^NavAgent) -> Path_Status {
	if a == nil || !a.has_destination do return .Unreachable
	s := nav_agent_resolve_surface(a)
	if s == nil || !s.baked do return .Unreachable

	pos := engine.transform_world(engine.Transform_Handle(a.owner)).position
	req := Path_Request{
		kind   = .AB,
		start  = pos,
		end    = a.destination,
		filter = nav_agent_filter(a),
	}
	status := nav_surface_find_path(s, req, &a.path, a.simplify_path, a.smooth_path, true)
	a.on_link = false
	a.link_progress = 0
	a.waypoint_index = 0
	if len(a.path.waypoints) > 1 {
		gkind := nav_surface_graph_kind(s)
		plane := Nav_Plane.XZ_3D if (gkind == .Recast || gkind == .Point || s.grid.plane == .XZ_3D) else Nav_Plane.XY_2D
		if gkind == .Point {
			// On a sparse PointGraph, waypoint 0 may be ahead of `pos`; only skip it
			// if we are already at it or strictly on the outgoing edge `0 -> 1`.
			tight := max(a.stopping_distance, a.radius * 0.5)
			if !_is_link_start(a.path.link_spans[:], 0) &&
			   (linalg.length(_planar_delta(plane, pos, a.path.waypoints[0])) <= tight ||
			    _waypoint_passed(plane, pos, a.path.waypoints[0], a.path.waypoints[1], max(a.radius, f32(0.25)))) {
				a.waypoint_index = 1
			}
		} else {
			pass_margin := max(a.radius * 2.5, s.grid.cell_size if gkind == .Grid else f32(0.8))
			// Skip waypoint 0 (start cell center) and any initial smoothed waypoints already
			// behind `pos` along the path, stopping before any off-mesh link start.
			for a.waypoint_index < len(a.path.waypoints) - 1 {
				if _is_link_start(a.path.link_spans[:], a.waypoint_index) do break
				if a.waypoint_index == 0 ||
				   _waypoint_passed(plane, pos, a.path.waypoints[a.waypoint_index], a.path.waypoints[a.waypoint_index + 1], pass_margin) {
					a.waypoint_index += 1
				} else {
					break
				}
			}
		}
	}
	if len(a.path.waypoints) > 0 {
		idx := min(a.waypoint_index, len(a.path.waypoints) - 1)
		a.next_waypoint = a.path.waypoints[idx]
	}
	return status
}

@(private = "file")
_is_link_start :: proc(spans: []Path_Link_Span, idx: int) -> bool {
	for sp in spans {
		if sp.waypoint_index == idx do return true
	}
	return false
}

// Returns true when `pos` has crossed the corner bisector plane at `wp` between
// `prev_wp -> wp` and `wp -> next_wp`, within `pass_margin`. Prevents an agent
// that slightly rounded a corner from being pulled backwards to `wp`.
@(private = "file")
_corner_passed :: proc(plane: Nav_Plane, pos, prev_wp, wp, next_wp: [3]f32, pass_margin: f32) -> bool {
	if linalg.length(_planar_delta(plane, wp, pos)) > pass_margin do return false
	in_seg := _planar_delta(plane, prev_wp, wp)
	out_seg := _planar_delta(plane, wp, next_wp)
	in_len := linalg.length(in_seg)
	out_len := linalg.length(out_seg)
	if in_len < 1e-4 || out_len < 1e-4 do return false
	bisector := in_seg / in_len + out_seg / out_len
	b_len := linalg.length(bisector)
	if b_len < 1e-4 do return false
	return linalg.dot(_planar_delta(plane, wp, pos), bisector / b_len) >= 0
}

// Returns true when `pos` has already progressed past `wp` along the outgoing segment
// `wp -> next_wp` within `pass_margin`, preventing agents from turning back to a
// slightly missed intermediate waypoint on smoothed curves or periodic repaths.
@(private = "file")
_waypoint_passed :: proc(plane: Nav_Plane, pos, wp, next_wp: [3]f32, pass_margin: f32) -> bool {
	seg := _planar_delta(plane, wp, next_wp)
	seg_len := linalg.length(seg)
	if seg_len < 1e-4 do return true
	dir := seg / seg_len
	to_pos := _planar_delta(plane, wp, pos)
	along := linalg.dot(to_pos, dir)
	if along < 0 do return false
	proj := wp + dir * clamp(along, 0, seg_len)
	perp := linalg.length(_planar_delta(plane, proj, pos))
	return perp <= pass_margin
}

@(private = "file")
_planar_delta :: proc(plane: Nav_Plane, from, to: [3]f32) -> [3]f32 {
	d := to - from
	if plane == .XZ_3D {
		d.y = 0
	} else {
		d.z = 0
	}
	return d
}

@(private = "file")
_compute_remaining_distance :: proc(plane: Nav_Plane, pos: [3]f32, wps: [][3]f32, idx: int) -> f32 {
	if idx < 0 || idx >= len(wps) do return 0
	dist := linalg.length(_planar_delta(plane, pos, wps[idx]))
	for i := idx; i + 1 < len(wps); i += 1 {
		dist += linalg.length(_planar_delta(plane, wps[i], wps[i + 1]))
	}
	return dist
}

@(private = "file")
_wrap_angle_rad :: proc(a: f32) -> f32 {
	r := a
	for r > math.PI do r -= 2.0 * math.PI
	for r < -math.PI do r += 2.0 * math.PI
	return r
}

// Fast-path obstacle push-out for standing/idle agents: O(active obstacles) with early AABB reject
// so thousands of idle agents pay virtually zero cost while never getting run over by moving obstacles.
@(private = "file")
_step_aside_from_obstacles :: proc(a: ^NavAgent, tH: engine.Transform_Handle, dt: f32) {
	if _, is_steer := a.mover.(NavMover_Steer); !is_steer do return
	if !a.avoidance || a.speed <= 0 do return
	w := engine.ctx_world()
	if w == nil do return
	opool := pool_get_NavObstacle(w)
	if opool == nil || opool.count == 0 do return

	pos := engine.transform_world(tH).position
	push := [3]f32{}
	pushed := false
	margin := a.radius + 0.12

	oit := engine.pool_iterator(opool)
	for ob, _ in engine.pool_next(&oit) {
		if !ob.enabled do continue
		otH := engine.Transform_Handle(ob.owner)
		if !engine.transform_active_in_hierarchy(otH) do continue
		obmin, obmax := nav_obstacle_world_bounds(ob)
		if pos.y + 1.8 < obmin.y || pos.y > obmax.y do continue
		if pos.x + margin < obmin.x || pos.x - margin > obmax.x ||
		   pos.z + margin < obmin.z || pos.z - margin > obmax.z {
			continue
		}
		// Compute closest point on obstacle XZ AABB and push agent radially outward.
		cx := clamp(pos.x, obmin.x, obmax.x)
		cz := clamp(pos.z, obmin.z, obmax.z)
		dx := pos.x - cx
		dz := pos.z - cz
		d2 := dx * dx + dz * dz
		if d2 > margin * margin do continue
		if d2 < 1e-6 {
			// Agent center is inside the obstacle: push out along the shortest axis.
			center := (obmin + obmax) * 0.5
			ox := (obmax.x - obmin.x) * 0.5 - abs(pos.x - center.x)
			oz := (obmax.z - obmin.z) * 0.5 - abs(pos.z - center.z)
			if ox < oz {
				dx = 1.0 if pos.x >= center.x else -1.0
				dz = 0
			} else {
				dx = 0
				dz = 1.0 if pos.z >= center.z else -1.0
			}
			push += {dx, 0, dz} * (min(ox, oz) + margin)
		} else {
			d := math.sqrt(d2)
			pen := margin - d
			push += {dx / d, 0, dz / d} * pen
		}
		pushed = true
	}

	if !pushed do return
	plen := linalg.length(push)
	max_step := max(a.speed * 1.5, f32(2.0)) * dt
	if plen > max_step {
		push = (push / plen) * max_step
	}
	next_pos := pos + push
	if s := nav_agent_resolve_surface(a); s != nil && s.baked && nav_surface_graph_kind(s) == .Recast {
		qf := rc.Query_Filter{tag_mask = a.tag_mask if a.tag_mask != 0 else ~u32(0), tag_penalties = a.tag_penalties}
		if _, clamped, cok := rc.nav_mesh_find_nearest_poly(&s.navmesh, next_pos, {1.0, 1.0, 1.0}, qf); cok {
			next_pos = clamped
		}
	}
	engine.transform_set_world_position(tH, next_pos)
}

@(private = "file")
_apply_agent_rotation :: proc(tH: engine.Transform_Handle, tw: engine.Transform_World, plane: Nav_Plane, vel: [3]f32, angular_speed_deg, dt: f32) {
	if angular_speed_deg <= 0 do return
	spd := linalg.length(vel)
	if spd <= 0.05 do return
	max_turn := math.to_radians(angular_speed_deg) * dt
	if plane == .XZ_3D {
		target_yaw := math.atan2(vel.x, vel.z)
		cur_q := engine.quat_to_native(tw.rotation)
		fwd := linalg.quaternion128_mul_vector3(cur_q, [3]f32{0, 0, 1})
		cur_yaw := math.atan2(fwd.x, fwd.z)
		diff := _wrap_angle_rad(target_yaw - cur_yaw)
		new_yaw := cur_yaw + clamp(diff, -max_turn, max_turn)
		q := linalg.quaternion_angle_axis_f32(new_yaw, [3]f32{0, 1, 0})
		engine.transform_set_world_rotation(tH, engine.quat_from_native(q))
	} else {
		target_ang := math.atan2(vel.y, vel.x)
		cur_q := engine.quat_to_native(tw.rotation)
		right := linalg.quaternion128_mul_vector3(cur_q, [3]f32{1, 0, 0})
		cur_ang := math.atan2(right.y, right.x)
		diff := _wrap_angle_rad(target_ang - cur_ang)
		new_ang := cur_ang + clamp(diff, -max_turn, max_turn)
		q := linalg.quaternion_angle_axis_f32(new_ang, [3]f32{0, 0, 1})
		engine.transform_set_world_rotation(tH, engine.quat_from_native(q))
	}
}

@(comp_update={component=NavAgent})
comp_update_NavAgent :: proc(dt: f32, a: ^NavAgent) {
	if a == nil || dt <= 0 do return

	tH := engine.Transform_Handle(a.owner)
	if !a.has_destination {
		a.desired_velocity = {}
		a.remaining_distance = 0
		if linalg.length(a.velocity) > 1e-4 {
			accel: f32 = 16.0
			if st, ok := a.mover.(NavMover_Steer); ok {
				accel = st.acceleration
			}
			decel := max(accel, f32(1.0)) * dt
			spd := linalg.length(a.velocity)
			if spd <= decel {
				a.velocity = {}
			} else {
				a.velocity -= linalg.normalize(a.velocity) * decel
			}
		} else {
			a.velocity = {}
		}
		_step_aside_from_obstacles(a, tH, dt)
		return
	}

	s := nav_agent_resolve_surface(a)
	if s == nil || !s.baked {
		a.desired_velocity = {}
		return
	}
	rcfg, is_recast := s.graph.(NavGraph_Recast)
	_, is_point := s.graph.(NavGraph_Point)
	plane := Nav_Plane.XZ_3D if (is_recast || is_point) else s.grid.plane
	cell_sz := max(rcfg.voxel_size, f32(0.25)) if is_recast else (f32(0.5) if is_point else s.grid.cell_size)
	g := &s.grid
	tw := engine.transform_world(tH)
	pos := tw.position

	// Active off-mesh NavLink traversal (Jump arc, Drop, Ladder, Teleport).
	if a.on_link {
		chord := a.link_end - a.link_start
		dist := max(linalg.length(chord), f32(0.05))
		spd := max(a.speed, f32(0.5))
		if a.link_kind == .Teleport {
			a.link_progress = 1.0
		} else {
			a.link_progress = min(a.link_progress + (spd / dist) * dt, f32(1.0))
		}
		next_pos := linalg.lerp(a.link_start, a.link_end, a.link_progress)
		if a.link_kind == .Jump && plane == .XZ_3D {
			next_pos.y += math.sin(a.link_progress * math.PI) * a.link_arc_height
		}
		a.desired_velocity = (chord / dist) * spd
		a.velocity = a.desired_velocity
		if _, is_manual := a.mover.(NavMover_Manual); !is_manual {
			engine.transform_set_world_position(tH, next_pos)
		}
		if a.link_progress >= 1.0 {
			a.on_link = false
			a.link_progress = 0
			if a.waypoint_index < len(a.path.waypoints) - 1 {
				a.waypoint_index += 1
			}
		}
		return
	}

	// Periodic repath while moving toward a destination.
	// On Grid graphs, keep the current path unless it became blocked or a significantly
	// shorter route (>10% improvement) opened up — prevents mid-walk flip-flopping
	// between equal-cost stair-step routes.
	if !a.reached_destination {
		if !nav_agent_has_path(a) {
			nav_agent_repath(a)
		} else if a.repath_interval > 0 {
			a.repath_timer -= dt
			if a.repath_timer <= 0 {
				a.repath_timer = a.repath_interval
				if is_recast {
					nav_agent_repath(a)
				} else if is_point {
					filter := nav_agent_filter(a)
					path_blocked := false
					for ni := a.waypoint_index; ni < len(a.path.nodes); ni += 1 {
						idx := int(a.path.nodes[ni].node_index)
						if idx < 0 || idx >= len(s.point.nodes) || !point_node_passable(s.point.nodes[idx], filter) {
							path_blocked = true
							break
						}
					}
					if path_blocked || a.path.status != .Complete {
						nav_agent_repath(a)
					}
				} else {
					filter := nav_agent_filter(a)
					path_blocked := false
					for wi := a.waypoint_index; wi < len(a.path.waypoints); wi += 1 {
						gx, gy, gok := grid_world_to_cell(g, a.path.waypoints[wi])
						if !gok {
							path_blocked = true
							break
						}
						if c, cok := grid_cell_get(g, gx, gy); !cok || !grid_cell_passable(c, filter) {
							path_blocked = true
							break
						}
					}
					if path_blocked || a.path.status != .Complete {
						nav_agent_repath(a)
					} else {
						cur_rem := _compute_remaining_distance(plane, pos, a.path.waypoints[:], a.waypoint_index)
						cand: Path_Result
						defer path_result_destroy(&cand)
						req := Path_Request{kind = .AB, start = pos, end = a.destination, filter = filter}
						if grid_find_path(g, req, &cand, s.step_height, a.simplify_path, a.smooth_path, true) == .Complete {
							new_rem := _compute_remaining_distance(plane, pos, cand.waypoints[:], 0)
							if new_rem < cur_rem * 0.90 {
								nav_agent_repath(a)
							}
						}
					}
				}
			}
		}
	}

	if !nav_agent_has_path(a) {
		a.desired_velocity = {}
		a.velocity = {}
		a.remaining_distance = 0
		return
	}

	wps := a.path.waypoints[:]
	stop_dist := max(a.stopping_distance, f32(0.05))

	// Exact polyline movement: follow path segments at exact speed with zero drift/overshoot.
	if exact, is_exact := a.mover.(NavMover_Exact); is_exact {
		a.waypoint_index = clamp(a.waypoint_index, 0, len(wps) - 1)
		step_rem := max(a.speed, f32(0)) * dt
		cur_pos := pos
		move_dir := [3]f32{}
		for step_rem > 1e-6 && a.waypoint_index < len(wps) {
			target := wps[a.waypoint_index]
			delta := _planar_delta(plane, cur_pos, target)
			dist := linalg.length(delta)
			is_last := a.waypoint_index == len(wps) - 1
			if is_last && dist <= stop_dist {
				a.reached_destination = true
				a.desired_velocity = {}
				a.velocity = {}
				a.remaining_distance = 0
				a.next_waypoint = target
				engine.transform_set_world_position(tH, cur_pos)
				return
			}
			if dist <= step_rem + 1e-5 {
				if dist > 1e-5 do move_dir = delta / dist
				cur_pos = target
				step_rem = max(step_rem - dist, f32(0))
				if is_last {
					a.reached_destination = true
					a.desired_velocity = {}
					a.velocity = {}
					a.remaining_distance = 0
					a.next_waypoint = target
					engine.transform_set_world_position(tH, cur_pos)
					return
				}
				if _is_link_start(a.path.link_spans[:], a.waypoint_index) {
					for sp in a.path.link_spans {
						if sp.waypoint_index == a.waypoint_index {
							a.on_link = true
							a.link_progress = 0
							a.link_start = cur_pos
							a.link_end = wps[a.waypoint_index + 1]
							a.link_kind = sp.kind
							a.link_arc_height = sp.arc_height
							a.waypoint_index += 1
							engine.transform_set_world_position(tH, cur_pos)
							return
						}
					}
				}
				a.waypoint_index += 1
			} else {
				frac := step_rem / dist
				move_dir = delta / dist
				cur_pos = linalg.lerp(cur_pos, target, frac)
				step_rem = 0
			}
		}
		a.waypoint_index = clamp(a.waypoint_index, 0, len(wps) - 1)
		a.next_waypoint = wps[a.waypoint_index]
		a.remaining_distance = _compute_remaining_distance(plane, cur_pos, wps, a.waypoint_index)
		a.reached_destination = a.waypoint_index == len(wps) - 1 && a.remaining_distance <= stop_dist
		if a.reached_destination {
			a.desired_velocity = {}
			a.velocity = {}
			a.remaining_distance = 0
		} else {
			a.desired_velocity = move_dir * a.speed
			a.velocity = a.desired_velocity
		}
		engine.transform_set_world_position(tH, cur_pos)
		if exact.update_rotation {
			_apply_agent_rotation(tH, tw, plane, a.velocity, exact.angular_speed_deg, dt)
		}
		return
	}

	steer, is_steer := a.mover.(NavMover_Steer)
	default_reach := max(stop_dist, a.radius * 0.5) if is_point else max(stop_dist, a.radius * 0.75, cell_sz * 0.35)
	wp_reach := steer.pick_next_distance if (is_steer && steer.pick_next_distance > 0) else default_reach

	// Advance past reached or passed intermediate waypoints; enter off-mesh NavLink when reaching its start.
	pass_margin := max(wp_reach * 2.5, a.radius * 2.0)
	for a.waypoint_index < len(wps) - 1 {
		d := _planar_delta(plane, pos, wps[a.waypoint_index])
		is_link := _is_link_start(a.path.link_spans[:], a.waypoint_index)
		reached := linalg.length(d) <= wp_reach
		passed := !is_point && !is_link && _waypoint_passed(plane, pos, wps[a.waypoint_index], wps[a.waypoint_index + 1], pass_margin)
		if !passed && !is_point && !is_link && a.waypoint_index > 0 {
			passed = _corner_passed(plane, pos, wps[a.waypoint_index - 1], wps[a.waypoint_index], wps[a.waypoint_index + 1], pass_margin)
		}
		if reached || passed {
			// Check if segment `waypoint_index -> waypoint_index + 1` is an off-mesh link.
			if is_link {
				for sp in a.path.link_spans {
					if sp.waypoint_index == a.waypoint_index {
						a.on_link = true
						a.link_progress = 0
						a.link_start = pos
						a.link_end = wps[a.waypoint_index + 1]
						a.link_kind = sp.kind
						a.link_arc_height = sp.arc_height
						a.waypoint_index += 1
						return
					}
				}
			}
			a.waypoint_index += 1
		} else {
			break
		}
	}

	a.waypoint_index = clamp(a.waypoint_index, 0, len(wps) - 1)
	a.next_waypoint = wps[a.waypoint_index]
	a.remaining_distance = _compute_remaining_distance(plane, pos, wps, a.waypoint_index)

	if a.waypoint_index == len(wps) - 1 && a.remaining_distance <= stop_dist {
		a.reached_destination = true
		a.desired_velocity = {}
		a.velocity = {}
		a.remaining_distance = 0
		_step_aside_from_obstacles(a, tH, dt)
		return
	}
	a.reached_destination = false

	to_wp := _planar_delta(plane, pos, a.next_waypoint)
	dist_wp := linalg.length(to_wp)
	if dist_wp > 1e-5 {
		dir := to_wp / dist_wp
		target_speed := a.speed
		if is_steer && steer.auto_braking && steer.acceleration > 0 {
			// Slow down smoothly so we stop cleanly at `stopping_distance`.
			brake_dist := max(a.remaining_distance - stop_dist, f32(0))
			max_brake_speed := math.sqrt(2.0 * steer.acceleration * brake_dist)
			target_speed = min(target_speed, max(max_brake_speed, a.speed * 0.15))
		}
		// Slow down into sharp corners so momentum doesn't carry the agent past the waypoint.
		if is_steer && steer.corner_slowdown > 0 && steer.acceleration > 0 && a.waypoint_index < len(wps) - 1 && !_is_link_start(a.path.link_spans[:], a.waypoint_index) {
			next_seg := _planar_delta(plane, a.next_waypoint, wps[a.waypoint_index + 1])
			if next_len := linalg.length(next_seg); next_len > 1e-4 {
				cos_turn := linalg.dot(dir, next_seg / next_len)
				if cos_turn < 0.85 {
					base_factor := clamp((cos_turn + 1.0) * 0.5, f32(0.2), f32(1.0))
					corner_factor := linalg.lerp(f32(1.0), base_factor, clamp(steer.corner_slowdown, f32(0), f32(1)))
					corner_speed := a.speed * corner_factor
					turn_dist := max(dist_wp - wp_reach, f32(0))
					max_turn_speed := math.sqrt(corner_speed * corner_speed + 2.0 * steer.acceleration * turn_dist)
					target_speed = min(target_speed, max_turn_speed)
				}
			}
		}
		a.desired_velocity = dir * target_speed
	} else {
		a.desired_velocity = {}
	}

	// Optional ORCA local avoidance against nearby NavAgents and non-carved NavObstacles.
	steer_vel := a.desired_velocity
	if a.avoidance && a.speed > 0 {
		if w := engine.ctx_world(); w != nil {
			pool := pool_get_NavAgent(w)
			opool := pool_get_NavObstacle(w)
			has_agents := pool != nil && pool.count > 1
			has_obs := opool != nil && opool.count > 0
			if has_agents || has_obs {
				to_2d :: proc(plane: Nav_Plane, v: [3]f32) -> [2]f32 {
					return {v.x, v.z} if plane == .XZ_3D else {v.x, v.y}
				}
				neighbors := make([dynamic]ORCA_Agent, 0, 16, context.temp_allocator)
				self_2d := to_2d(plane, pos)
				search_r := a.radius * 2.0 + a.speed * max(a.avoidance_horizon, f32(0.5)) + 1.0
				search_r_sq := search_r * search_r

				if has_agents {
					it := engine.pool_iterator(pool)
					for other, _ in engine.pool_next(&it) {
						if other == a || !other.enabled || other.on_link do continue
						if !engine.transform_active_in_hierarchy(engine.Transform_Handle(other.owner)) do continue
						opos := engine.transform_world(engine.Transform_Handle(other.owner)).position
						// On multi-level 3D surfaces, ignore agents on other floors.
						if plane == .XZ_3D && abs(opos.y - pos.y) > max(s.agent_height, f32(1.5)) do continue
						o2d := to_2d(plane, opos)
						diff := o2d - self_2d
						if linalg.dot(diff, diff) > search_r_sq do continue
						append(&neighbors, ORCA_Agent{
							position      = o2d,
							velocity      = to_2d(plane, other.velocity),
							pref_velocity = to_2d(plane, other.desired_velocity),
							radius        = other.radius,
							max_speed     = other.speed,
							time_horizon  = other.avoidance_horizon,
						})
					}
				}

				// Active non-carved NavObstacles (e.g. moving obstacles with carve_only_stationary = true)
				// participate in ORCA avoidance so agents steer smoothly around them at ~0ms cost.
				if has_obs {
					oit := engine.pool_iterator(opool)
					for ob, _ in engine.pool_next(&oit) {
						if !ob.enabled || ob.applied do continue
						otH := engine.Transform_Handle(ob.owner)
						if !engine.transform_active_in_hierarchy(otH) do continue
						obmin, obmax := nav_obstacle_world_bounds(ob)
						if plane == .XZ_3D && (pos.y + s.agent_height < obmin.y || pos.y > obmax.y) do continue
						oc := (obmin + obmax) * 0.5
						orad := max(obmax.x - obmin.x, obmax.z - obmin.z) * 0.5 if plane == .XZ_3D else max(obmax.x - obmin.x, obmax.y - obmin.y) * 0.5
						o2d := to_2d(plane, oc)
						diff := o2d - self_2d
						r_lim := search_r + orad
						if linalg.dot(diff, diff) > r_lim * r_lim do continue
						ov2 := to_2d(plane, ob.est_velocity)
						append(&neighbors, ORCA_Agent{
							position      = o2d,
							velocity      = ov2,
							pref_velocity = ov2,
							radius        = max(orad, f32(0.1)),
							max_speed     = linalg.length(ov2),
							time_horizon  = a.avoidance_horizon,
						})
					}
				}

				if len(neighbors) > 0 {
					self_orca := ORCA_Agent{
						position      = self_2d,
						velocity      = to_2d(plane, a.velocity),
						pref_velocity = to_2d(plane, a.desired_velocity),
						radius        = a.radius,
						max_speed     = a.speed,
						time_horizon  = a.avoidance_horizon,
					}
					v2 := orca_compute_velocity(self_orca, neighbors[:], dt)
					if plane == .XZ_3D {
						steer_vel = {v2.x, 0, v2.y}
					} else {
						steer_vel = {v2.x, v2.y, 0}
					}
				}
			}
		}
	}

	// Manual mode exposes avoidance-adjusted desired_velocity without moving the Transform.
	if !is_steer {
		a.desired_velocity = steer_vel
		a.velocity = steer_vel
		return
	}

	// Accelerate current velocity toward steer_vel with configurable lateral damping
	// so turning a corner doesn't slide sideways off the path.
	if steer.acceleration <= 0 {
		a.velocity = steer_vel
	} else if steer_spd := linalg.length(steer_vel); steer_spd > 1e-4 {
		steer_dir := steer_vel / steer_spd
		v_fwd := linalg.dot(a.velocity, steer_dir)
		v_lat := a.velocity - steer_dir * v_fwd

		// Forward component uses acceleration (slightly stronger when reversing).
		fwd_diff := steer_spd - v_fwd
		fwd_rate := steer.acceleration * (f32(2.0) if v_fwd < 0 else f32(1.0))
		max_fwd := fwd_rate * dt
		if abs(fwd_diff) <= max_fwd {
			v_fwd = steer_spd
		} else {
			v_fwd += math.sign(fwd_diff) * max_fwd
		}

		// Lateral component damps according to turn_grip to eliminate corner overshoot.
		grip := max(steer.turn_grip, f32(0.5))
		lat_len := linalg.length(v_lat)
		max_lat := max(steer.acceleration * grip, a.speed * (grip + 1.0)) * dt
		if lat_len <= max_lat {
			v_lat = {}
		} else {
			v_lat -= (v_lat / lat_len) * max_lat
		}
		a.velocity = steer_dir * v_fwd + v_lat
	} else {
		dv := steer_vel - a.velocity
		dv_len := linalg.length(dv)
		max_dv := steer.acceleration * dt
		if dv_len <= max_dv {
			a.velocity = steer_vel
		} else {
			a.velocity += (dv / dv_len) * max_dv
		}
	}

	{
		filter := nav_agent_filter(a)
		next_pos := pos + a.velocity * dt
		if is_point {
			step_len := linalg.length(_planar_delta(.XZ_3D, pos, next_pos))
			if dist_wp > 1e-4 {
				frac := clamp(step_len / dist_wp, 0, 1)
				next_pos.y = pos.y + (a.next_waypoint.y - pos.y) * frac
			}
			engine.transform_set_world_position(tH, next_pos)
		} else if is_recast {
			qf := rc.Query_Filter{tag_mask = filter.tag_mask, tag_penalties = filter.tag_penalties}
			step_len := linalg.length(_planar_delta(.XZ_3D, pos, next_pos))
			// Project expected Y smoothly toward the next waypoint so climbing ramps never snaps back to the lower floor.
			expected_y := pos.y
			if dist_wp > 1e-4 {
				frac := clamp(step_len / dist_wp, 0, 1)
				expected_y = pos.y + (a.next_waypoint.y - pos.y) * frac
			}
			query_pos := [3]f32{next_pos.x, expected_y, next_pos.z}
			ext := [3]f32{max(a.radius * 2.0, f32(0.8)), max(s.step_height * 2.0, f32(0.85)), max(a.radius * 2.0, f32(0.8))}
			if _, clamped, cok := rc.nav_mesh_find_nearest_poly(&s.navmesh, query_pos, ext, qf); cok {
				clamped_step := linalg.length(_planar_delta(.XZ_3D, pos, clamped))
				if step_len > 1e-4 && clamped_step < step_len * 0.25 {
					// Corner-slide fallback: avoid getting pinned on concave ramp/bridge corners.
					best_pos := clamped
					best_step := clamped_step
					try_x := [3]f32{next_pos.x, expected_y, pos.z}
					if _, cx, okx := rc.nav_mesh_find_nearest_poly(&s.navmesh, try_x, ext, qf); okx {
						if sx := linalg.length(_planar_delta(.XZ_3D, pos, cx)); sx > best_step {
							best_pos = cx
							best_step = sx
						}
					}
					try_z := [3]f32{pos.x, expected_y, next_pos.z}
					if _, cz, okz := rc.nav_mesh_find_nearest_poly(&s.navmesh, try_z, ext, qf); okz {
						if sz := linalg.length(_planar_delta(.XZ_3D, pos, cz)); sz > best_step {
							best_pos = cz
							best_step = sz
						}
					}
					engine.transform_set_world_position(tH, best_pos)
				} else {
					engine.transform_set_world_position(tH, clamped)
				}
			} else {
				engine.transform_set_world_position(tH, query_pos)
			}
		} else {
			can_stand :: proc(g: ^Grid_Graph, p: [3]f32, cur_y: f32, step_h: f32, filter: Path_Filter) -> (elev: f32, ok: bool) {
				gx, gy, gok := grid_world_to_cell(g, p)
				if !gok do return cur_y, false
				c, cok := grid_cell_get(g, gx, gy)
				if !cok || !grid_cell_passable(c, filter) do return cur_y, false
				if g.plane == .XZ_3D && step_h > 0 && abs(c.elevation - cur_y) > step_h + 1e-3 do return cur_y, false
				return c.elevation, true
			}

			if elev, ok := can_stand(g, next_pos, pos.y, s.step_height, filter); ok {
				if g.plane == .XZ_3D do next_pos.y = elev
				engine.transform_set_world_position(tH, next_pos)
			} else {
				// Border slide: try moving along each axis independently so ORCA never pushes into walls.
				try_x := [3]f32{next_pos.x, pos.y, pos.z}
				try_other := [3]f32{pos.x, pos.y, next_pos.z} if g.plane == .XZ_3D else [3]f32{pos.x, next_pos.y, pos.z}
				if ex, okx := can_stand(g, try_x, pos.y, s.step_height, filter); okx {
					if g.plane == .XZ_3D do try_x.y = ex
					engine.transform_set_world_position(tH, try_x)
				} else if eo, oko := can_stand(g, try_other, pos.y, s.step_height, filter); oko {
					if g.plane == .XZ_3D do try_other.y = eo
					engine.transform_set_world_position(tH, try_other)
				}
			}
		}
	}

	if steer.update_rotation {
		_apply_agent_rotation(tH, tw, plane, a.velocity, steer.angular_speed_deg, dt)
	}
}
