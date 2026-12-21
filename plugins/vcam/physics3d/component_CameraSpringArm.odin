package vcam_physics3d

// Optional physics3d sub-plugin for `vcam`: pulls a 3D camera toward its focus
// target when geometry on `layers` blocks the line of sight, without forcing
// 2D games using `vcam` to depend on `physics3d`.

import "core:math"
import "core:math/linalg"
import "moonhug:packages/engine"
import physics3d "moonhug:packages/physics3d"
import vcam "moonhug:packages/vcam"

@(component={max=32, menu="Camera/CameraSpringArm", icon="VIDEOCAM"})
@(typ_guid={guid = "9c2f5b84-1d63-4e0a-8a74-5f1e9c2b6d03"})
CameraSpringArm :: struct {
	using base:       engine.CompData `inspect:"-"`,
	// Focus target to cast from. If empty, uses sibling `CameraOrbit.target`
	// or `CameraFollow.target` automatically.
	target:           engine.Ref_Local `ref:"Transform"`,
	target_offset:    [3]f32,
	// Physics3D layers that block the camera.
	layers:           u32 `decor:layers(domain="physics3d")`,
	// Sphere-cast radius in world units (keeps near-plane corners out of walls; 0 = raycast).
	probe_radius:     f32 `decor:min(0)`,
	// Extra padding in front of the hit surface.
	probe_padding:    f32 `decor:min(0)`,
	min_distance:     f32 `decor:min(0.05)`,
	// Pull-in speed when hitting a wall (0 = instant snap).
	pull_in_damping:  f32 `decor:min(0)`,
	// Push-out speed when the wall clears (0 = instant snap).
	push_out_damping: f32 `decor:min(0)`,

	_initialized:     bool `json:"-" inspect:"-"`,
	_cur_distance:    f32 `json:"-" inspect:"-"`,
}

type_reset_CameraSpringArm :: proc(s: ^CameraSpringArm) {
	s.layers = ~u32(0)
	s.probe_radius = 0.3
	s.probe_padding = 0.05
	s.min_distance = 0.5
	s.pull_in_damping = 0 // instant snap in to avoid wall clipping
	s.push_out_damping = 8.0
	s._initialized = false
	s._cur_distance = 0
}

type_cleanup_CameraSpringArm :: proc(s: ^CameraSpringArm) {
	engine.comp_zero(s)
}

@(inspector_button={label="Snap Pose", row=-1, tooltip="Evaluate all enabled camera handlers on this object and snap to steady-state pose."})
camera_spring_arm_snap_pose :: proc(s: ^CameraSpringArm) {
	if s != nil do vcam.vcam_snap_handlers(engine.Transform_Handle(s.owner))
}

@(private = "file")
_snap_spring_arm :: proc(owner: engine.Transform_Handle) {
	if _, s := get_comp(owner, CameraSpringArm); s != nil && s.enabled {
		comp_late_update_CameraSpringArm(0, s)
	}
}

@(phase={key=ImportersInit, order=5})
_vcam_spring_arm_init :: proc() {
	vcam.vcam_register_handler_snap(130, _snap_spring_arm)
}

@(comp_late_update={component=CameraSpringArm, order=130})
comp_late_update_CameraSpringArm :: proc(dt: f32, s: ^CameraSpringArm) {
	tr := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(s.owner))
	if tr == nil do return

	focus_tH, has_focus := vcam.ref_to_transform(s.target)
	offset := s.target_offset
	if !has_focus {
		if _, orb := engine.transform_get_comp(engine.Transform_Handle(s.owner), vcam.CameraOrbit); orb != nil {
			focus_tH, has_focus = vcam.ref_to_transform(orb.target)
			offset = orb.target_offset
		} else if _, fol := engine.transform_get_comp(engine.Transform_Handle(s.owner), vcam.CameraFollow); fol != nil {
			focus_tH, has_focus = vcam.ref_to_transform(fol.target)
		}
	}
	if !has_focus do return

	origin := engine.transform_world(focus_tH).position + offset
	to_cam := tr.position - origin
	full_dist := linalg.length(to_cam)
	if full_dist < 1e-4 do return
	dir := to_cam / full_dist

	want_dist := full_dist
	hit: physics3d.Raycast_Hit
	hit_ok: bool
	if s.probe_radius > 0 {
		hit, hit_ok = physics3d.sphere_cast(origin, s.probe_radius, dir, full_dist, s.layers, ignore = focus_tH)
	} else {
		hit, hit_ok = physics3d.raycast(origin, dir, full_dist, s.layers, ignore = focus_tH)
	}
	if hit_ok {
		if hit.object != engine.Transform_Handle(s.owner) && !engine.transform_is_under(hit.object, focus_tH) {
			want_dist = max(hit.distance - s.probe_padding, s.min_distance)
		}
	}

	if !s._initialized || dt <= 0 {
		s._cur_distance = want_dist
		s._initialized = true
	} else {
		damp := s.pull_in_damping if want_dist < s._cur_distance else s.push_out_damping
		if damp <= 0 {
			s._cur_distance = want_dist
		} else {
			a := 1 - math.exp(-dt * damp)
			s._cur_distance = math.lerp(s._cur_distance, want_dist, a)
		}
	}

	tr.position = origin + dir * s._cur_distance
}
