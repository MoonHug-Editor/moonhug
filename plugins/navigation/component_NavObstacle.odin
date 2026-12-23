package navigation

// `NavObstacle`: dynamic runtime obstacle that carves into both `Grid` (ref-counted
// cell blockers) and `Recast` (dirty-tile rebake) `NavSurface`s whenever it is enabled,
// moved, resized, or toggled.

import "core:math"
import "core:math/linalg"
import engine "moonhug:packages/engine"
import rc "moonhug:packages/navigation/recast"

Nav_Obstacle_Shape :: enum u8 {
	Box,
	Cylinder,
}

Nav_Obstacle_Mode :: enum u8 {
	Carve_Always,          // Continuously cuts overlapping NavSurfaces as it moves/rotates
	Carve_When_Stationary, // ORCA avoidance while moving; cuts NavSurfaces once stopped
	Avoid_Only,            // ORCA avoidance only; never cuts NavSurfaces
}

@(component={max=256, menu="Navigation/NavObstacle", icon="LOCK"})
@(typ_guid={guid = "3c9e5b41-8a2d-4f60-b174-9d2a6c8e4f12"})
NavObstacle :: struct {
	using base:           engine.CompData `inspect:"-"`,
	shape:                Nav_Obstacle_Shape `decor:header(text="Shape") decor:tooltip(desc="Obstacle footprint shape.")`,
	size:                 [3]f32 `show_if:"shape=Box" decor:tooltip(desc="Local-space box dimensions (scaled by Transform.scale).")`,
	radius:               f32 `show_if:"shape=Cylinder" decor:min(0.05) decor:tooltip(desc="Cylinder radius in world units.")`,
	height:               f32 `show_if:"shape=Cylinder" decor:min(0.1) decor:tooltip(desc="Cylinder height in world units.")`,
	mode:                 Nav_Obstacle_Mode `decor:header(text="Behavior") decor:tooltip(desc="Carve_Always: cuts navmesh live.\nCarve_When_Stationary: ORCA while moving, cuts when stopped.\nAvoid_Only: ORCA only, never cuts navmesh.")`,
	stationary_time:      f32 `show_if:"mode=Carve_When_Stationary" decor:min(0.05) decor:tooltip(desc="Seconds the obstacle must stay still before carving.")`,
	move_threshold:       f32 `decor:min(0) decor:tooltip(desc="Minimum world-space displacement before triggering a dynamic NavSurface cut.")`,
	rotate_threshold_deg: f32 `decor:min(0) decor:tooltip(desc="Minimum rotation change in degrees before triggering a dynamic NavSurface cut.")`,

	// Cached runtime carving state so moving/disabling/destroying cleanly restores old cells/tiles.
	applied:              bool `json:"-" inspect:"-"`,
	applied_bmin:         [3]f32 `json:"-" inspect:"-"`,
	applied_bmax:         [3]f32 `json:"-" inspect:"-"`,
	applied_pos:          [3]f32 `json:"-" inspect:"-"`,
	applied_rot:          [4]f32 `json:"-" inspect:"-"`,
	applied_scale:        [3]f32 `json:"-" inspect:"-"`,
	last_seen_pos:        [3]f32 `json:"-" inspect:"-"`,
	est_velocity:         [3]f32 `json:"-" inspect:"-"`,
	stationary_timer:     f32 `json:"-" inspect:"-"`,
	has_seen_pos:         bool `json:"-" inspect:"-"`,
}

type_reset_NavObstacle :: proc(o: ^NavObstacle) {
	o.shape = .Box
	o.size = {2, 2, 2}
	o.radius = 1.0
	o.height = 2.0
	o.mode = .Carve_Always
	o.stationary_time = 0.3
	o.move_threshold = 0.15
	o.rotate_threshold_deg = 10.0
	o.applied = false
	o.applied_bmin = {}
	o.applied_bmax = {}
	o.applied_pos = {}
	o.applied_rot = {0, 0, 0, 1}
	o.applied_scale = {}
	o.last_seen_pos = {}
	o.est_velocity = {}
	o.stationary_timer = 0
	o.has_seen_pos = false
}

nav_obstacle_can_carve :: proc(o: ^NavObstacle) -> bool {
	if o == nil do return false
	return o.mode != .Avoid_Only
}

type_cleanup_NavObstacle :: proc(o: ^NavObstacle) {
	if o != nil && o.applied {
		nav_obstacle_unapply(o)
	}
	engine.comp_zero(o)
}

// Computes the world-space AABB of `o` (accounting for Transform position, rotation, and scale).
nav_obstacle_world_bounds :: proc(o: ^NavObstacle) -> (bmin, bmax: [3]f32) {
	if o == nil do return {}, {}
	tw := engine.transform_world(engine.Transform_Handle(o.owner))
	half: [3]f32
	switch o.shape {
	case .Box:
		local_half := [3]f32{
			abs(o.size.x * tw.scale.x) * 0.5,
			abs(o.size.y * tw.scale.y) * 0.5,
			abs(o.size.z * tw.scale.z) * 0.5,
		}
		rot := engine.quat_to_matrix3(tw.rotation)
		// Tight world AABB of the oriented box.
		half = {
			abs(rot[0, 0]) * local_half.x + abs(rot[0, 1]) * local_half.y + abs(rot[0, 2]) * local_half.z,
			abs(rot[1, 0]) * local_half.x + abs(rot[1, 1]) * local_half.y + abs(rot[1, 2]) * local_half.z,
			abs(rot[2, 0]) * local_half.x + abs(rot[2, 1]) * local_half.y + abs(rot[2, 2]) * local_half.z,
		}
	case .Cylinder:
		r := max(o.radius * max(abs(tw.scale.x), abs(tw.scale.z)), f32(0.05))
		h := max(o.height * abs(tw.scale.y), f32(0.1)) * 0.5
		half = {r, h, r}
	}
	return tw.position - half, tw.position + half
}

// Builds a 2D convex `rc.Nav_Cut` (exact oriented Box or 8-gon Cylinder) for fast Recast polygon cutting.
nav_obstacle_to_recast_cut :: proc(o: ^NavObstacle, pad_xz: f32 = 0) -> rc.Nav_Cut {
	if o == nil do return {}
	tw := engine.transform_world(engine.Transform_Handle(o.owner))
	switch o.shape {
	case .Box:
		local_half := [3]f32{
			abs(o.size.x * tw.scale.x) * 0.5,
			abs(o.size.y * tw.scale.y) * 0.5,
			abs(o.size.z * tw.scale.z) * 0.5,
		}
		rot := engine.quat_to_matrix3(tw.rotation)
		return rc.nav_cut_from_box(tw.position, local_half, rot, pad_xz, false)
	case .Cylinder:
		r := max(o.radius * max(abs(tw.scale.x), abs(tw.scale.z)), f32(0.05))
		h := max(o.height * abs(tw.scale.y), f32(0.1))
		return rc.nav_cut_from_cylinder(tw.position, r, h, pad_xz, false)
	}
	return {}
}

@(private = "file")
_apply_to_surfaces :: proc(bmin, bmax: [3]f32, add: bool) {
	w := engine.ctx_world()
	if w == nil do return
	pool := pool_get_NavSurface(w)
	if pool == nil || pool.count == 0 do return

	it := engine.pool_iterator(pool)
	for s, _ in engine.pool_next(&it) {
		if !s.enabled || !s.baked do continue
		center := engine.transform_world(engine.Transform_Handle(s.owner)).position
		shalf := s.size * 0.5
		smin := center - shalf
		smax := center + shalf
		if bmax.x < smin.x || bmin.x > smax.x ||
		   bmax.y < smin.y || bmin.y > smax.y ||
		   bmax.z < smin.z || bmin.z > smax.z {
			continue
		}
		if s.graph_kind == .Grid {
			pad := [3]f32{s.agent_radius, 0, s.agent_radius} if s.grid.plane == .XZ_3D else [3]f32{s.agent_radius, s.agent_radius, 0}
			if add {
				grid_blocker_box_add(&s.grid, bmin - pad, bmax + pad)
			} else {
				grid_blocker_box_remove(&s.grid, bmin - pad, bmax + pad)
			}
			nav_surface_notify_agents_in_bounds(s, bmin - pad, bmax + pad)
		} else if s.graph_kind == .Recast {
			pad := [3]f32{s.agent_radius, 0, s.agent_radius}
			nav_surface_mark_dirty_bounds(s, bmin - pad, bmax + pad)
		} else if s.graph_kind == .Point {
			pad := [3]f32{s.agent_radius, 0.5, s.agent_radius}
			point_graph_apply_box_blocker(&s.point, bmin - pad, bmax + pad, 1 if add else -1)
			nav_surface_notify_agents_in_bounds(s, bmin - pad, bmax + pad)
		}
	}
}

nav_obstacle_apply :: proc(o: ^NavObstacle) {
	if o == nil || o.applied do return
	bmin, bmax := nav_obstacle_world_bounds(o)
	tw := engine.transform_world(engine.Transform_Handle(o.owner))
	o.applied = true
	o.applied_bmin = bmin
	o.applied_bmax = bmax
	o.applied_pos = tw.position
	o.applied_rot = tw.rotation
	o.applied_scale = tw.scale
	_apply_to_surfaces(bmin, bmax, true)
}

nav_obstacle_unapply :: proc(o: ^NavObstacle) {
	if o == nil || !o.applied do return
	old_min := o.applied_bmin
	old_max := o.applied_bmax
	o.applied = false
	_apply_to_surfaces(old_min, old_max, false)
}

// Synchronizes `o`'s carved footprint with its current Transform and `carving`/`enabled` state.
nav_obstacle_sync :: proc(o: ^NavObstacle) {
	if o == nil do return
	tH := engine.Transform_Handle(o.owner)
	active := o.enabled && nav_obstacle_can_carve(o) && engine.transform_active_in_hierarchy(tH)
	if !active {
		if o.applied {
			nav_obstacle_unapply(o)
		}
		return
	}
	if !o.applied {
		nav_obstacle_apply(o)
		return
	}
	tw := engine.transform_world(tH)
	thr := max(o.move_threshold, f32(0.001))
	rot_dot := abs(
		tw.rotation.x * o.applied_rot.x +
		tw.rotation.y * o.applied_rot.y +
		tw.rotation.z * o.applied_rot.z +
		tw.rotation.w * o.applied_rot.w,
	)
	rot_angle_deg := math.to_degrees(2.0 * math.acos(clamp(rot_dot, f32(0), f32(1))))
	moved := linalg.length(tw.position - o.applied_pos) >= thr ||
	         linalg.length(tw.scale - o.applied_scale) >= 0.01 ||
	         (o.rotate_threshold_deg > 0 && rot_angle_deg >= o.rotate_threshold_deg)
	if moved {
		nav_obstacle_unapply(o)
		nav_obstacle_apply(o)
	}
}

@(comp_awake={component=NavObstacle})
comp_awake_NavObstacle :: proc(o: ^NavObstacle) {
	nav_obstacle_sync(o)
}

@(comp_on_enable={component=NavObstacle})
comp_on_enable_NavObstacle :: proc(o: ^NavObstacle) {
	nav_obstacle_sync(o)
}

@(comp_on_disable={component=NavObstacle})
comp_on_disable_NavObstacle :: proc(o: ^NavObstacle) {
	nav_obstacle_unapply(o)
}

@(comp_on_destroy={component=NavObstacle})
comp_on_destroy_NavObstacle :: proc(o: ^NavObstacle) {
	nav_obstacle_unapply(o)
}

@(comp_update={component=NavObstacle})
comp_update_NavObstacle :: proc(dt: f32, o: ^NavObstacle) {
	if o == nil do return
	tH := engine.Transform_Handle(o.owner)
	tw := engine.transform_world(tH)

	if o.has_seen_pos && dt > 1e-5 {
		disp := tw.position - o.last_seen_pos
		o.est_velocity = disp / dt
		if linalg.length(disp) > 1e-3 {
			o.stationary_timer = 0
		} else {
			o.stationary_timer += dt
		}
	} else {
		o.est_velocity = {}
		o.stationary_timer = max(o.stationary_time, f32(0.05))
		o.has_seen_pos = true
	}
	o.last_seen_pos = tw.position

	if o.mode == .Carve_When_Stationary {
		if o.stationary_timer < max(o.stationary_time, f32(0.05)) {
			// Moving: uncarve so agents avoid it via ORCA instead of re-cutting every frame.
			if o.applied {
				nav_obstacle_unapply(o)
			}
			return
		}
	}
	nav_obstacle_sync(o)
}
