package vcam

// Channel-based camera selection, smooth view blending, and phase-ordered
// output into `engine.render_set_channel_view`.

import "base:runtime"
import "core:math"
import "core:math/linalg"
import "core:slice"
import "core:strings"
import engine "moonhug:packages/engine"

Ease_Kind :: enum u8 {
	Linear,
	SmoothStep,
	EaseIn,
	EaseOut,
	EaseInOut,
}

ease_eval :: proc(kind: Ease_Kind, t: f32) -> f32 {
	x := clamp(t, 0, 1)
	switch kind {
	case .Linear:     return x
	case .SmoothStep: return x * x * (3 - 2 * x)
	case .EaseIn:     return x * x * x
	case .EaseOut:    u := 1 - x; return 1 - u * u * u
	case .EaseInOut:
		if x < 0.5 do return 4 * x * x * x
		u := -2 * x + 2
		return 1 - (u * u * u) * 0.5
	}
	return x
}

// Shortest-path spherical/normalized linear blend between two [4]f32 quaternions (x, y, z, w).
quat_slerp_v4 :: proc(a, b: [4]f32, t: f32) -> [4]f32 {
	qa := a
	qb := b
	dot := qa.x * qb.x + qa.y * qb.y + qa.z * qb.z + qa.w * qb.w
	if dot < 0 {
		qb = -qb
		dot = -dot
	}
	if dot > 0.9995 {
		r := qa + (qb - qa) * t
		l := math.sqrt(r.x * r.x + r.y * r.y + r.z * r.z + r.w * r.w)
		return r / l if l > 1e-6 else [4]f32{0, 0, 0, 1}
	}
	theta0 := math.acos(clamp(dot, -1, 1))
	sin0 := math.sin(theta0)
	theta := theta0 * t
	s0 := math.cos(theta) - dot * math.sin(theta) / sin0
	s1 := math.sin(theta) / sin0
	return qa * s0 + qb * s1
}

// Smoothly interpolates two `Camera_Snapshot` values.
camera_snapshot_lerp :: proc(a, b: engine.Camera_Snapshot, t: f32) -> engine.Camera_Snapshot {
	out := b
	out.position = linalg.lerp(a.position, b.position, t)
	out.rotation = quat_slerp_v4(a.rotation, b.rotation, t)
	out.fov = math.lerp(a.fov, b.fov, t)
	out.orthographic_size = math.lerp(a.orthographic_size, b.orthographic_size, t)
	out.near_clip = math.lerp(a.near_clip, b.near_clip, t)
	out.far_clip = math.lerp(a.far_clip, b.far_clip, t)
	return out
}

// Debug entry for inspecting active candidate cameras on a render_feed.
Channel_Candidate :: struct {
	owner:         engine.Transform_Handle,
	layer:         Camera_Layer,
	order:         i8,
	activated_seq: u64,
}

@(private = "package")
_Channel_State :: struct {
	default_blend_time: f32,
	default_blend_ease: Ease_Kind,

	active_owner:       engine.Transform_Handle,
	switched_owner:     engine.Transform_Handle,
	last_feed_camera:   engine.Transform_Handle,
	has_last_view:      bool,
	last_view:          engine.Camera_Snapshot,

	blending:           bool,
	from_view:          engine.Camera_Snapshot,
	blend_elapsed:      f32,
	blend_duration:     f32,
	blend_ease:         Ease_Kind,

	// Optional pending transition requested explicitly from code/Timeline.
	has_pending_blend:  bool,
	pending_duration:   f32,
	pending_ease:       Ease_Kind,

	// Optional timeline-provided snapshot on `.Timeline` layer (from vcam/sequencer).
	has_timeline_snap:  bool,
	timeline_order:     i8,
	timeline_snap:      engine.Camera_Snapshot,

	has_tie_warning:    bool,
	candidates:         [dynamic]Channel_Candidate,
}

@(private = "file")
_channels: map[string]^_Channel_State

@(private = "file")
_activation_counter: u64 = 1

@(private = "file")
_get_or_create_channel :: proc(channel: string) -> ^_Channel_State {
	alloc := runtime.default_allocator()
	if _channels == nil {
		_channels = make(map[string]^_Channel_State, 4, alloc)
	}
	key := engine.camera_render_feed(channel)
	if st, ok := _channels[key]; ok do return st
	st := new(_Channel_State, alloc)
	st.default_blend_time = 0.5
	st.default_blend_ease = .SmoothStep
	st.candidates = make([dynamic]Channel_Candidate, 0, 8, alloc)
	_channels[strings.clone(key, alloc)] = st
	return st
}

// Resolves a serialized `Ref_Local` (`ref:"Transform"`) to a live `Transform_Handle`.
ref_to_transform :: proc(r: engine.Ref_Local) -> (engine.Transform_Handle, bool) {
	if r.handle == {} do return {}, false
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(r.handle)) do return {}, false
	return engine.Transform_Handle(r.handle), true
}

// Builds a `Ref_Local` pointing to a live `Transform_Handle` (for code/tests).
transform_to_ref :: proc(tH: engine.Transform_Handle) -> engine.Ref_Local {
	return engine.Ref_Local{handle = engine.Handle(tH)}
}

// Configures the fallback blend duration & ease for automatic/data-driven
// switches on `channel` (default: 0.5s SmoothStep).
vcam_set_channel_default_blend :: proc(channel: string, duration: f32, ease := Ease_Kind.SmoothStep) {
	st := _get_or_create_channel(channel)
	st.default_blend_time = max(duration, 0)
	st.default_blend_ease = ease
}

// Switches to `cam_owner`'s `Camera` on `render_feed` (default "Main") with an
// explicit transition duration (`0` = instant cut, `< 0` = feed fallback default).
// Never mutates `Camera.enabled` — all cameras can remain enabled in the scene.
vcam_switch :: proc(cam_owner: engine.Transform_Handle, duration: f32 = -1, ease := Ease_Kind.SmoothStep, render_feed := engine.MAIN_LANE) {
	_, cam := engine.transform_get_comp(cam_owner, engine.Camera)
	if cam == nil do return
	_activation_counter += 1
	if _, cl := engine.transform_get_comp(cam_owner, CameraLayer); cl != nil && cl.enabled {
		cl.activated_seq = _activation_counter
		cl._was_active = true
	}
	st := _get_or_create_channel(render_feed)
	st.switched_owner = cam_owner
	st.has_pending_blend = true
	st.pending_duration = duration
	st.pending_ease = ease
}

// Clears any explicit `vcam_switch` target on `render_feed`, returning to
// automatic layer/priority resolution.
vcam_clear_switch :: proc(render_feed := engine.MAIN_LANE, duration: f32 = -1, ease := Ease_Kind.SmoothStep) {
	if _channels == nil do return
	st, ok := _channels[engine.camera_render_feed(render_feed)]
	if !ok do return
	st.switched_owner = {}
	st.has_pending_blend = true
	st.pending_duration = duration
	st.pending_ease = ease
}

// Submits a resolved `Camera_Snapshot` on the `.Timeline` layer for `channel`
// (used by `plugins/vcam/sequencer`'s `TrackCamera`). Competes normally with
// other layers so `.Override` can still take over above `.Timeline`.
vcam_set_timeline_snapshot :: proc(channel: string, order: i8, snap: engine.Camera_Snapshot) {
	st := _get_or_create_channel(channel)
	st.has_timeline_snap = true
	st.timeline_order = order
	st.timeline_snap = snap
}

// Clears any active timeline snapshot on `channel` (when leaving all clips or
// ending Sequencer preview).
vcam_clear_timeline_snapshot :: proc(channel: string) {
	if _channels == nil do return
	st, ok := _channels[engine.camera_render_feed(channel)]
	if !ok do return
	st.has_timeline_snap = false
}

// Returns the sorted candidate stack and tie-warning flag for `channel`
// (for editor debugging / inspector).
vcam_channel_candidates :: proc(channel := engine.MAIN_LANE) -> (candidates: []Channel_Candidate, tie_warning: bool) {
	if _channels == nil do return nil, false
	st, ok := _channels[engine.camera_render_feed(channel)]
	if !ok do return nil, false
	return st.candidates[:], st.has_tie_warning
}

// Evaluates all camera channels, runs smooth blends and generic post-view
// modifiers, and writes each channel's final `Camera_View` into `engine`.
@(late_update={order=150})
vcam_step :: proc(dt: f32) {
	world := engine.ctx_world()
	if world == nil do return

	// 1. Update activation timestamps on CameraLayer transitions.
	cl_it := engine.pool_iterator(pool_get_CameraLayer(world))
	for cl, _ in engine.pool_next(&cl_it) {
		now_active := cl.enabled && engine.transform_active_in_hierarchy(cl.owner)
		if now_active && !cl._was_active {
			_activation_counter += 1
			cl.activated_seq = _activation_counter
		}
		cl._was_active = now_active
	}

	// 2. Group enabled Cameras by render_feed and sync RenderFeed.camera (default/Inspector-editable).
	seen_channels := make(map[string]bool, context.temp_allocator)
	for ch, st in _channels {
		clear(&st.candidates)
		st.has_tie_warning = false
		seen_channels[ch] = true
	}

	feed_default_cam := make(map[string]engine.Transform_Handle, context.temp_allocator)
	rf_it := engine.pool_iterator(engine.pool_get_RenderFeed(world))
	for rf, _ in engine.pool_next(&rf_it) {
		if !rf.enabled || !engine.transform_active_in_hierarchy(rf.owner) do continue
		ch := engine.camera_render_feed(rf.render_feed)
		if cam := engine.render_ref_to_camera(rf.camera); cam != nil {
			cam_owner := engine.Transform_Handle(cam.owner)
			feed_default_cam[ch] = cam_owner
			st := _get_or_create_channel(ch)
			seen_channels[ch] = true
			// If RenderFeed.camera was changed in the Inspector (or code), switch to it.
			if st.last_feed_camera != {} && cam_owner != st.last_feed_camera {
				st.switched_owner = cam_owner
			}
			st.last_feed_camera = cam_owner
		}
	}

	cam_it := engine.pool_iterator(engine.pool_get_Camera(world))
	for cam, _ in engine.pool_next(&cam_it) {
		if !cam.enabled do continue
		if !engine.transform_active_in_hierarchy(cam.owner) do continue
		ch := engine.MAIN_LANE
		st := _get_or_create_channel(ch)
		seen_channels[ch] = true

		cand := Channel_Candidate{
			owner = engine.Transform_Handle(cam.owner),
			layer = .Base,
			order = 0,
		}
		if _, cl := engine.transform_get_comp(cand.owner, CameraLayer); cl != nil && cl.enabled {
			cand.layer = cl.layer
			cand.order = cl.order
			cand.activated_seq = cl.activated_seq
		}
		append(&st.candidates, cand)
	}

	// For non-Main feeds driven via vcam_switch or RenderFeed.camera, ensure their
	// target camera is available as a candidate on that feed too.
	for ch, st in _channels {
		if ch == engine.MAIN_LANE do continue
		target := st.switched_owner
		if target == {} do target = feed_default_cam[ch]
		if target == {} do continue
		if _, cam := engine.transform_get_comp(target, engine.Camera); cam != nil && cam.enabled && engine.transform_active_in_hierarchy(cam.owner) {
			append(&st.candidates, Channel_Candidate{owner = target, layer = .Base})
		}
	}

	// 3. Pick winner per render_feed, advance blend, apply modifiers, publish view.
	for ch, _ in seen_channels {
		st, ok := _channels[ch]
		if !ok || (len(st.candidates) == 0 && !st.has_timeline_snap) {
			if ok {
				st.active_owner = {}
				st.blending = false
				st.has_last_view = false
			}
			continue
		}

		// Highest (layer, order, activated_seq) first.
		slice.cold_sort_by(st.candidates[:], proc(a, b: Channel_Candidate) -> bool {
			if a.layer != b.layer do return a.layer > b.layer
			if a.order != b.order do return a.order > b.order
			return a.activated_seq > b.activated_seq
		})

		if len(st.candidates) >= 2 {
			a, b := st.candidates[0], st.candidates[1]
			st.has_tie_warning = (a.layer == b.layer && a.order == b.order && a.activated_seq == b.activated_seq)
		}

		// Pick winning camera candidate:
		// 1. Explicit `vcam_switch` target (unless a strictly higher CameraLayer is active)
		// 2. Otherwise `RenderFeed.camera` default (unless a strictly higher CameraLayer is active)
		// 3. Otherwise top candidate by (layer, order, activated_seq)
		best_cand: Channel_Candidate
		has_best_cand := len(st.candidates) > 0
		if has_best_cand {
			best_cand = st.candidates[0]
			preferred := st.switched_owner
			if preferred == {} {
				preferred = feed_default_cam[ch]
			}
			if preferred != {} {
				for c in st.candidates {
					if c.owner == preferred {
						if best_cand.layer <= c.layer {
							best_cand = c
						}
						break
					}
				}
			}
		}

		// Decide whether a Timeline track view beats the top Camera candidate
		// (only `.Override` or a higher-order `.Timeline` camera beats it).
		use_timeline := false
		if st.has_timeline_snap {
			if !has_best_cand {
				use_timeline = true
			} else if best_cand.layer < .Timeline || (best_cand.layer == .Timeline && best_cand.order <= st.timeline_order) {
				use_timeline = true
			}
		}

		target_view: engine.Camera_Snapshot
		winner: engine.Transform_Handle
		if use_timeline {
			target_view = st.timeline_snap
			// Sentinel handle so transitioning into/out of timeline triggers blend.
			winner = target_view.camera if target_view.camera != {} else engine.Transform_Handle{index = max(u32) - 1}
		} else {
			winner = best_cand.owner
			_, cam := engine.transform_get_comp(winner, engine.Camera)
			if cam == nil do continue
			target_view = engine.camera_snapshot(cam)
		}

		// Detect active camera change and start blend (snapshotting last_view
		// so mid-blend interruptions never pop).
		if winner != st.active_owner {
			if st.has_last_view {
				dur := st.default_blend_time
				ease := st.default_blend_ease
				if st.has_pending_blend {
					if st.pending_duration >= 0 do dur = st.pending_duration
					ease = st.pending_ease
				}
				if dur > 0 {
					st.blending = true
					st.from_view = st.last_view
					st.blend_elapsed = 0
					st.blend_duration = dur
					st.blend_ease = ease
				} else {
					st.blending = false
				}
			} else {
				st.blending = false
			}
			st.active_owner = winner
		}
		st.has_pending_blend = false

		resolved := target_view
		if st.blending {
			st.blend_elapsed += max(dt, 0)
			if st.blend_elapsed >= st.blend_duration || st.blend_duration <= 0 {
				st.blending = false
				resolved = target_view
			} else {
				alpha := ease_eval(st.blend_ease, st.blend_elapsed / st.blend_duration)
				resolved = camera_snapshot_lerp(st.from_view, target_view, alpha)
			}
		}

		// Save pre-modifier blended view so post-modifiers (like shake) never
		// bake into subsequent blend snapshots.
		st.last_view = resolved
		st.has_last_view = true

		// Run generic post-snapshot modifiers on the final Camera_Snapshot.
		_apply_channel_modifiers(ch, &resolved, dt)

		engine.render_set_feed_snapshot(ch, resolved)

		// Reflect the live active camera back into any matching RenderFeed.camera
		// so the Inspector displays the live camera while staying editable.
		if resolved.camera != {} {
			if cam_h, _ := engine.transform_get_comp(resolved.camera, engine.Camera); cam_h.handle != {} {
				sync_it := engine.pool_iterator(engine.pool_get_RenderFeed(world))
				for rf, _ in engine.pool_next(&sync_it) {
					if !rf.enabled || !engine.transform_active_in_hierarchy(rf.owner) do continue
					if engine.camera_render_feed(rf.render_feed) != ch do continue
					rf.camera = engine.Ref_Local{handle = cam_h.handle}
				}
				st.last_feed_camera = resolved.camera
			}
		}
	}
}

// Clears all runtime channel & modifier state (for tests and shutdown).
vcam_reset :: proc() {
	alloc := runtime.default_allocator()
	if _channels != nil {
		for k, st in _channels {
			delete(k, alloc)
			delete(st.candidates)
			free(st, alloc)
		}
		delete(_channels)
		_channels = nil
	}
	_modifiers_reset()
	_activation_counter = 1
}

@(phase={key=ExitingPlayMode, order=20})
_vcam_exiting_play_mode :: proc() {
	vcam_reset()
}

@(phase={key=EngineShutdown, order=24})
_vcam_shutdown :: proc() {
	vcam_reset()
}
