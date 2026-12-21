package vcam

import "core:math"
import "core:math/linalg"
import engine "moonhug:packages/engine"

// Follows a target Transform in 2D or 3D with offset, frame-rate-independent
// exponential damping, optional local-XY deadzone, and velocity look-ahead.
@(component={max=64, menu="Camera/CameraFollow", icon="VIDEOCAM"})
@(typ_guid={guid = "8f3c2a10-4e7b-4d92-9c51-6a8e1b3d0f24"})
CameraFollow :: struct {
	using base:          engine.CompData `inspect:"-"`,
	target:              engine.Ref_Local `ref:"Transform"`,
	offset:              [3]f32,
	// Per-axis exponential damping speed (0 = instant snap, higher = tighter).
	damping:             [3]f32,
	// Optional deadzone half-extents in camera-local X/Y (0 = disabled).
	deadzone_size:       [2]f32,
	// Look-ahead time in seconds (scaled by target velocity). 0 = disabled.
	look_ahead_time:     f32 `decor:min(0)`,
	look_ahead_max:      f32 `decor:min(0)`,
	look_ahead_damping:  f32 `decor:min(0)`,

	_has_prev_target:    bool `json:"-" inspect:"-"`,
	_prev_target_pos:    [3]f32 `json:"-" inspect:"-"`,
	_look_ahead_current: [3]f32 `json:"-" inspect:"-"`,
}

type_reset_CameraFollow :: proc(f: ^CameraFollow) {
	f.offset = {0, 0, 10}
	f.damping = {8, 8, 8}
	f.deadzone_size = {0, 0}
	f.look_ahead_time = 0
	f.look_ahead_max = 3.0
	f.look_ahead_damping = 6.0
	f._has_prev_target = false
	f._look_ahead_current = {}
}

type_cleanup_CameraFollow :: proc(f: ^CameraFollow) {
	engine.comp_zero(f)
}

@(comp_late_update={component=CameraFollow, order=110})
comp_late_update_CameraFollow :: proc(dt: f32, f: ^CameraFollow) {
	target_tH, ok := ref_to_transform(f.target)
	if !ok do return
	tr := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(f.owner))
	if tr == nil do return

	target_pos := engine.transform_world(target_tH).position

	// Velocity-based look-ahead (computed from target delta; no physics dependency).
	if f.look_ahead_time > 0 && f._has_prev_target && dt > 1e-5 {
		vel := (target_pos - f._prev_target_pos) / dt
		want_la := vel * f.look_ahead_time
		if f.look_ahead_max > 0 {
			len_la := linalg.length(want_la)
			if len_la > f.look_ahead_max do want_la = want_la * (f.look_ahead_max / len_la)
		}
		if f.look_ahead_damping > 0 {
			a := 1 - math.exp(-dt * f.look_ahead_damping)
			f._look_ahead_current = linalg.lerp(f._look_ahead_current, want_la, a)
		} else {
			f._look_ahead_current = want_la
		}
	} else if f.look_ahead_time <= 0 {
		f._look_ahead_current = {}
	}
	f._prev_target_pos = target_pos
	f._has_prev_target = true

	desired := target_pos + f.offset + f._look_ahead_current

	// Optional deadzone: if target + offset is within deadzone_size around current
	// position along X/Y, keep current position on that axis.
	cur := tr.position
	if f.deadzone_size.x > 0 {
		dx := desired.x - cur.x
		if abs(dx) <= f.deadzone_size.x {
			desired.x = cur.x
		} else if dx > 0 {
			desired.x -= f.deadzone_size.x
		} else {
			desired.x += f.deadzone_size.x
		}
	}
	if f.deadzone_size.y > 0 {
		dy := desired.y - cur.y
		if abs(dy) <= f.deadzone_size.y {
			desired.y = cur.y
		} else if dy > 0 {
			desired.y -= f.deadzone_size.y
		} else {
			desired.y += f.deadzone_size.y
		}
	}

	// Frame-rate-independent exponential damping per axis.
	out := desired
	if dt > 0 {
		if f.damping.x > 0 do out.x = math.lerp(cur.x, desired.x, 1 - math.exp(-dt * f.damping.x))
		if f.damping.y > 0 do out.y = math.lerp(cur.y, desired.y, 1 - math.exp(-dt * f.damping.y))
		if f.damping.z > 0 do out.z = math.lerp(cur.z, desired.z, 1 - math.exp(-dt * f.damping.z))
	}
	tr.position = out
}
