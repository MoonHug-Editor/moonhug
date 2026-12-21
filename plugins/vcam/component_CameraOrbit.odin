package vcam

import "core:math"
import "core:math/linalg"
import engine "moonhug:packages/engine"

// 3D third-person spherical orbit boom around `target`. Input-agnostic:
// gameplay code or an input helper updates `yaw`, `pitch`, and `distance`.
@(component={max=32, menu="Camera/CameraOrbit", icon="VIDEOCAM"})
@(typ_guid={guid = "c1a9f402-6e83-4b17-8d24-9f5c2e7a1b38"})
CameraOrbit :: struct {
	using base:    engine.CompData `inspect:"-"`,
	target:        engine.Ref_Local `ref:"Transform"`,
	target_offset: [3]f32,
	distance:      f32 `decor:min(0.1)`,
	yaw_deg:       f32,
	pitch_deg:     f32,
	pitch_min_deg: f32,
	pitch_max_deg: f32,
	damping:       f32 `decor:min(0)`,

	_initialized:  bool `json:"-" inspect:"-"`,
	_cur_focus:    [3]f32 `json:"-" inspect:"-"`,
	_cur_yaw:      f32 `json:"-" inspect:"-"`,
	_cur_pitch:    f32 `json:"-" inspect:"-"`,
	_cur_distance: f32 `json:"-" inspect:"-"`,
}

type_reset_CameraOrbit :: proc(o: ^CameraOrbit) {
	o.target_offset = {0, 1.5, 0}
	o.distance = 6.0
	o.yaw_deg = 0
	o.pitch_deg = 15
	o.pitch_min_deg = -60
	o.pitch_max_deg = 80
	o.damping = 12.0
	o._initialized = false
}

type_cleanup_CameraOrbit :: proc(o: ^CameraOrbit) {
	engine.comp_zero(o)
}

// Helper for gameplay input to add yaw/pitch deltas (in degrees) with clamping.
camera_orbit_rotate :: proc(o: ^CameraOrbit, dyaw_deg, dpitch_deg: f32) {
	if o == nil do return
	o.yaw_deg += dyaw_deg
	o.pitch_deg = clamp(o.pitch_deg + dpitch_deg, o.pitch_min_deg, o.pitch_max_deg)
}

@(comp_late_update={component=CameraOrbit, order=110})
comp_late_update_CameraOrbit :: proc(dt: f32, o: ^CameraOrbit) {
	target_tH, ok := ref_to_transform(o.target)
	if !ok do return
	tr := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(o.owner))
	if tr == nil do return

	o.pitch_deg = clamp(o.pitch_deg, o.pitch_min_deg, o.pitch_max_deg)
	o.distance = max(o.distance, 0.1)
	want_focus := engine.transform_world(target_tH).position + o.target_offset

	if !o._initialized || o.damping <= 0 || dt <= 0 {
		o._cur_focus = want_focus
		o._cur_yaw = o.yaw_deg
		o._cur_pitch = o.pitch_deg
		o._cur_distance = o.distance
		o._initialized = true
	} else {
		a := 1 - math.exp(-dt * o.damping)
		o._cur_focus = linalg.lerp(o._cur_focus, want_focus, a)
		o._cur_yaw = math.lerp(o._cur_yaw, o.yaw_deg, a)
		o._cur_pitch = math.lerp(o._cur_pitch, o.pitch_deg, a)
		o._cur_distance = math.lerp(o._cur_distance, o.distance, a)
	}

	yaw := math.to_radians(o._cur_yaw)
	pitch := math.to_radians(o._cur_pitch)
	cp := math.cos(pitch)
	// Camera sits behind focus along (+sin(yaw)*cp, +sin(pitch), +cos(yaw)*cp)
	// and looks back at focus (MoonHug forward is -Z).
	dir := [3]f32{
		math.sin(yaw) * cp,
		math.sin(pitch),
		math.cos(yaw) * cp,
	}
	pos := o._cur_focus + dir * o._cur_distance
	tr.position = pos
	tr.rotation = _look_rotation(o._cur_focus - pos, {0, 1, 0})
}

// Builds a [4]f32 quaternion (x, y, z, w) whose local -Z axis points along `forward`.
@(private = "package")
_look_rotation :: proc(forward, up_hint: [3]f32) -> [4]f32 {
	f := linalg.normalize0(forward)
	if linalg.length2(f) < 1e-8 do return {0, 0, 0, 1}
	z := -f // local +Z is opposite of look direction (-Z)
	u := linalg.normalize0(up_hint)
	if abs(linalg.dot(z, u)) > 0.999 {
		u = {0, 0, 1} if abs(z.y) > 0.9 else {0, 1, 0}
	}
	x := linalg.normalize0(linalg.cross(u, z))
	y := linalg.cross(z, x)
	m := matrix[3, 3]f32{
		x.x, y.x, z.x,
		x.y, y.y, z.y,
		x.z, y.z, z.z,
	}
	q := linalg.quaternion_from_matrix3(m)
	return {q.x, q.y, q.z, q.w}
}
