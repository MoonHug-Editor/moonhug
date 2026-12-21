package vcam

// Generic ordered post-view modifier pipeline per channel, plus a built-in
// trauma-based Camera Shake modifier implemented purely on top of it.

import "base:runtime"
import "core:math"
import "core:math/linalg"
import "core:slice"
import "core:strings"
import engine "moonhug:packages/engine"

// Any post-snapshot modifier operates non-destructively on the final resolved
// `Camera_Snapshot` (never mutating any `Camera`'s `Transform`).
Camera_Snapshot_Modifier :: proc(snap: ^engine.Camera_Snapshot, dt: f32, user_data: rawptr)

@(private = "file")
_Modifier_Entry :: struct {
	id:        u64,
	channel:   string, // empty = all channels
	order:     i32,
	cb:        Camera_Snapshot_Modifier,
	user_data: rawptr,
}

@(private = "file")
_modifiers: [dynamic]_Modifier_Entry

@(private = "file")
_next_mod_id: u64 = 1

// Registers a post-snapshot modifier on `channel` (empty = runs on all channels),
// ordered ascending by `order`. Returns an id for `vcam_remove_modifier`.
vcam_add_modifier :: proc(channel: string, order: i32, cb: Camera_Snapshot_Modifier, user_data: rawptr = nil) -> u64 {
	if cb == nil do return 0
	alloc := runtime.default_allocator()
	if _modifiers == nil {
		_modifiers = make([dynamic]_Modifier_Entry, 0, 8, alloc)
	}
	id := _next_mod_id
	_next_mod_id += 1
	ch := strings.clone(engine.camera_render_feed(channel), alloc) if channel != "" else ""
	append(&_modifiers, _Modifier_Entry{
		id        = id,
		channel   = ch,
		order     = order,
		cb        = cb,
		user_data = user_data,
	})
	slice.cold_sort_by(_modifiers[:], proc(a, b: _Modifier_Entry) -> bool {
		if a.order != b.order do return a.order < b.order
		return a.id < b.id
	})
	return id
}

// Unregisters a previously added post-view modifier.
vcam_remove_modifier :: proc(id: u64) {
	if id == 0 || _modifiers == nil do return
	alloc := runtime.default_allocator()
	for m, i in _modifiers {
		if m.id == id {
			delete(m.channel, alloc)
			ordered_remove(&_modifiers, i)
			return
		}
	}
}

@(private)
_has_channel_modifiers :: proc(channel: string) -> bool {
	if len(_modifiers) == 0 do return false
	want := engine.camera_render_feed(channel)
	for m in _modifiers {
		if m.channel == "" || m.channel == want do return true
	}
	return false
}

@(private)
_has_global_modifiers :: proc() -> bool {
	for m in _modifiers {
		if m.channel == "" do return true
	}
	return false
}

@(private)
_collect_modifier_channels :: proc(seen: ^map[string]bool) {
	for m in _modifiers {
		if m.channel != "" {
			seen[m.channel] = true
		}
	}
}

@(private = "package")
_apply_channel_modifiers :: proc(channel: string, snap: ^engine.Camera_Snapshot, dt: f32) {
	if len(_modifiers) == 0 do return
	want := engine.camera_render_feed(channel)
	for m in _modifiers {
		if m.channel != "" && m.channel != want do continue
		m.cb(snap, dt, m.user_data)
	}
}

@(private = "package")
_modifiers_reset :: proc() {
	if _modifiers == nil do return
	alloc := runtime.default_allocator()
	for m in _modifiers do delete(m.channel, alloc)
	delete(_modifiers)
	_modifiers = nil
	_next_mod_id = 1
}

// --- Built-in Trauma Shake modifier (one example of Camera_View_Modifier) ---

Camera_Shake :: struct {
	trauma:        f32, // 0..1, squared for punchy falloff
	decay:         f32, // trauma lost per second (default 1.5)
	frequency:     f32, // noise speed in Hz (default 20)
	max_offset_2d: [2]f32, // max XY translation in 2D ortho (default 0.35, 0.35)
	max_roll_deg:  f32, // max roll angle in degrees (default 3.0)
	max_angle_3d:  [3]f32, // max pitch/yaw/roll in degrees for 3D perspective (default 2.5, 2.5, 2.0)
	time:          f32,
	modifier_id:   u64,
}

camera_shake_init :: proc(s: ^Camera_Shake, channel := engine.MAIN_LANE, order: i32 = 100) {
	s.decay = 1.5
	s.frequency = 20.0
	s.max_offset_2d = {0.35, 0.35}
	s.max_roll_deg = 3.0
	s.max_angle_3d = {2.5, 2.5, 2.0}
	s.modifier_id = vcam_add_modifier(channel, order, camera_shake_modifier, s)
}

camera_shake_destroy :: proc(s: ^Camera_Shake) {
	if s.modifier_id != 0 {
		vcam_remove_modifier(s.modifier_id)
		s.modifier_id = 0
	}
}

camera_shake_add_trauma :: proc(s: ^Camera_Shake, amount: f32) {
	if s == nil do return
	s.trauma = clamp(s.trauma + amount, 0, 1)
}

// Smooth deterministic 1D value noise in [-1, 1] for shake axes.
@(private = "file")
_shake_noise :: proc(x: f32, seed: u32) -> f32 {
	hash :: proc(n: i32, seed: u32) -> f32 {
		h := u32(n) * 374761393 + seed * 668265263
		h = (h ~ (h >> 13)) * 1274126177
		h = h ~ (h >> 16)
		return (f32(h & 0xFFFF) / 32767.5) - 1.0
	}
	i0 := i32(math.floor(x))
	f := x - f32(i0)
	u := f * f * (3 - 2 * f)
	return math.lerp(hash(i0, seed), hash(i0 + 1, seed), u)
}

@(private = "file")
_quat_mul_v4 :: proc(a, b: [4]f32) -> [4]f32 {
	return {
		a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
		a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
		a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
		a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
	}
}

@(private = "file")
_quat_from_euler_deg :: proc(pitch, yaw, roll: f32) -> [4]f32 {
	hp := math.to_radians(pitch) * 0.5
	hy := math.to_radians(yaw) * 0.5
	hr := math.to_radians(roll) * 0.5
	cp, sp := math.cos(hp), math.sin(hp)
	cy, sy := math.cos(hy), math.sin(hy)
	cr, sr := math.cos(hr), math.sin(hr)
	return {
		sp * cy * cr + cp * sy * sr,
		cp * sy * cr - sp * cy * sr,
		cp * cy * sr - sp * sy * cr,
		cp * cy * cr + sp * sy * sr,
	}
}

camera_shake_modifier :: proc(view: ^engine.Camera_Snapshot, dt: f32, user_data: rawptr) {
	s := cast(^Camera_Shake)user_data
	if s == nil || s.trauma <= 0 do return

	s.time += max(dt, 0) * s.frequency
	shake := s.trauma * s.trauma
	nx := _shake_noise(s.time, 11)
	ny := _shake_noise(s.time, 29)
	nz := _shake_noise(s.time, 53)

	switch view.projection {
	case .Orthographic:
		rot := engine.quat_to_matrix3(view.rotation)
		right := [3]f32{rot[0, 0], rot[1, 0], rot[2, 0]}
		up := [3]f32{rot[0, 1], rot[1, 1], rot[2, 1]}
		view.position += right * (nx * s.max_offset_2d.x * shake) + up * (ny * s.max_offset_2d.y * shake)
		delta_q := _quat_from_euler_deg(0, 0, nz * s.max_roll_deg * shake)
		view.rotation = _quat_mul_v4(view.rotation, delta_q)
	case .Perspective:
		delta_q := _quat_from_euler_deg(
			nx * s.max_angle_3d.x * shake,
			ny * s.max_angle_3d.y * shake,
			nz * s.max_angle_3d.z * shake,
		)
		view.rotation = _quat_mul_v4(view.rotation, delta_q)
	}

	// Keep rotation normalized.
	l := linalg.length(view.rotation)
	if l > 1e-6 do view.rotation /= l

	s.trauma = max(s.trauma - s.decay * max(dt, 0), 0)
}
