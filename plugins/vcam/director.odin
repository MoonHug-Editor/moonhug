package vcam

// Per-feed camera blending, post-snapshot modifiers, and phase-ordered output
// into `engine.render_set_feed_snapshot`.
//
// Core `vcam` stays simple and imperative:
// - `vcam_set` (alias `vcam_switch`) switches the active camera on a feed.
// - `vcam_set_timeline_snapshot` accepts a blended snapshot from `TrackCamera`.
// - `CameraLayerManager` (`layer_manager.odin`, LateUpdate order 145) is a
//   separate data-driven layer that submits its winning `(owner, layer, priority)`
//   only when enabled `CameraLayer` components or `vcam_layer_set` entries exist.
// - `RenderFeed.camera` is used as the initial/default camera and is NEVER
//   overwritten at runtime.

import "base:runtime"
import "core:math"
import "core:math/linalg"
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

// Smoothly interpolates two `Camera_Snapshot` values (including Perspective <-> Orthographic).
camera_snapshot_lerp :: proc(a, b: engine.Camera_Snapshot, t: f32) -> engine.Camera_Snapshot {
	out := b
	out.position = linalg.lerp(a.position, b.position, t)
	out.rotation = quat_slerp_v4(a.rotation, b.rotation, t)
	out.near_clip = math.lerp(a.near_clip, b.near_clip, t)
	out.far_clip = math.lerp(a.far_clip, b.far_clip, t)

	a_ob := a.ortho_blend if (a.ortho_blend > 0 || a.projection == .Perspective) else 1.0
	b_ob := b.ortho_blend if (b.ortho_blend > 0 || b.projection == .Perspective) else 1.0
	out.ortho_blend = math.lerp(a_ob, b_ob, t)
	out.projection = .Orthographic if out.ortho_blend >= 0.5 else .Perspective

	// When blending Perspective <-> Orthographic, preserve each side's active
	// lens parameter instead of lerping toward the other camera's unused field.
	a_pure_ortho := a_ob >= 1.0 - 1e-5
	b_pure_ortho := b_ob >= 1.0 - 1e-5
	a_pure_persp := a_ob <= 1e-5
	b_pure_persp := b_ob <= 1e-5

	if a_pure_ortho && !b_pure_ortho {
		out.fov = b.fov
	} else if b_pure_ortho && !a_pure_ortho {
		out.fov = a.fov
	} else {
		out.fov = math.lerp(a.fov, b.fov, t)
	}

	if a_pure_persp && !b_pure_persp {
		out.orthographic_size = b.orthographic_size
	} else if b_pure_persp && !a_pure_persp {
		out.orthographic_size = a.orthographic_size
	} else {
		out.orthographic_size = math.lerp(a.orthographic_size, b.orthographic_size, t)
	}
	return out
}

@(private = "package")
_Channel_State :: struct {
	default_blend_time: f32,
	default_blend_ease: Ease_Kind,

	active_owner:       engine.Transform_Handle,
	switched_owner:     engine.Transform_Handle,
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

	// Optional winner submitted by CameraLayerManager for this frame.
	has_layer_winner:   bool,
	layer_winner:       engine.Transform_Handle,
	layer_tier:         Camera_Layer,
	layer_priority:     i8,

	// Optional timeline-provided snapshot on `.Timeline` layer (from vcam/sequencer).
	has_timeline_snap:  bool,
	timeline_order:     i8,
	timeline_snap:      engine.Camera_Snapshot,
}

@(private = "file")
_channels: map[string]^_Channel_State

@(private = "file")
_get_or_create_channel :: proc(render_feed: string) -> ^_Channel_State {
	alloc := runtime.default_allocator()
	if _channels == nil {
		_channels = make(map[string]^_Channel_State, 4, alloc)
	}
	key := engine.camera_render_feed(render_feed)
	if st, ok := _channels[key]; ok do return st
	st := new(_Channel_State, alloc)
	st.default_blend_time = 0.5
	st.default_blend_ease = .SmoothStep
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
// switches on `render_feed` (default: 0.5s SmoothStep).
vcam_set_channel_default_blend :: proc(render_feed: string, duration: f32, ease := Ease_Kind.SmoothStep) {
	st := _get_or_create_channel(render_feed)
	st.default_blend_time = max(duration, 0)
	st.default_blend_ease = ease
}

// Resolves the currently active engine Camera for `render_feed` when `vcam` has
// not yet taken over the feed (so the first `vcam_set` blends from the camera
// that was actually rendering instead of popping).
@(private = "file")
_resolve_engine_feed_camera :: proc(world: ^engine.World, render_feed: string) -> ^engine.Camera {
	if world == nil do return nil
	key := engine.camera_render_feed(render_feed)
	if last_h, ok := engine.render_feed_last_camera(key); ok {
		if engine.pool_valid(&world.transforms, engine.Handle(last_h)) {
			if _, cam := engine.transform_get_comp(last_h, engine.Camera); cam != nil && cam.enabled && engine.transform_active_in_hierarchy(last_h) {
				return cam
			}
		}
	}
	rf_it := engine.pool_iterator(engine.pool_get_RenderFeed(world))
	for rf, _ in engine.pool_next(&rf_it) {
		if !rf.enabled || !engine.transform_active_in_hierarchy(rf.owner) do continue
		if engine.camera_render_feed(rf.render_feed) != key do continue
		if cam := engine.render_ref_to_camera(rf.camera); cam != nil {
			return cam
		}
	}
	if key == engine.MAIN_LANE {
		return engine.camera_active_in_feed(engine.MAIN_LANE)
	}
	return nil
}

// Switches to `cam_owner`'s `Camera` on `render_feed` (default "Main") with an
// explicit transition duration (`0` = instant cut, `< 0` = feed fallback default).
// Never mutates `Camera.enabled` — all cameras can remain enabled in the scene.
vcam_set :: proc(cam_owner: engine.Transform_Handle, duration: f32 = -1, ease := Ease_Kind.SmoothStep, render_feed := engine.MAIN_LANE) {
	_, cam := engine.transform_get_comp(cam_owner, engine.Camera)
	if cam == nil do return
	st := _get_or_create_channel(render_feed)
	if !st.has_last_view {
		if cur := _resolve_engine_feed_camera(engine.ctx_world(), render_feed); cur != nil {
			cur_owner := engine.Transform_Handle(cur.owner)
			if cur_owner != cam_owner {
				st.last_view = engine.camera_snapshot(cur)
				st.has_last_view = true
				st.active_owner = cur_owner
			}
		}
	}
	st.switched_owner = cam_owner
	st.has_pending_blend = true
	st.pending_duration = duration
	st.pending_ease = ease
}

vcam_switch :: vcam_set

// Clears any explicit `vcam_set` / `vcam_switch` target on `render_feed`,
// returning to `RenderFeed.camera` (or `CameraLayerManager` if active).
vcam_clear :: proc(render_feed := engine.MAIN_LANE, duration: f32 = -1, ease := Ease_Kind.SmoothStep) {
	if _channels == nil do return
	st, ok := _channels[engine.camera_render_feed(render_feed)]
	if !ok do return
	st.switched_owner = {}
	st.has_pending_blend = true
	st.pending_duration = duration
	st.pending_ease = ease
}

vcam_clear_switch :: vcam_clear

// Internal bridge from `CameraLayerManager` (`layer_manager.odin`).
@(private = "package")
_vcam_clear_layer_winners :: proc() {
	for _, st in _channels {
		st.has_layer_winner = false
		st.layer_winner = {}
	}
}

@(private = "package")
_vcam_set_layer_winner :: proc(render_feed: string, owner: engine.Transform_Handle, layer: Camera_Layer, priority: i8) {
	st := _get_or_create_channel(render_feed)
	st.has_layer_winner = true
	st.layer_winner = owner
	st.layer_tier = layer
	st.layer_priority = priority
}

// Submits a resolved `Camera_Snapshot` on the `.Timeline` layer for `render_feed`
// (used by `plugins/vcam/sequencer`'s `TrackCamera`). Competes with `CameraLayer`
// so `.Override` can still take over above `.Timeline`.
vcam_set_timeline_snapshot :: proc(render_feed: string, order: i8, snap: engine.Camera_Snapshot) {
	st := _get_or_create_channel(render_feed)
	st.has_timeline_snap = true
	st.timeline_order = order
	st.timeline_snap = snap
}

// Clears any active timeline snapshot on `render_feed` (when leaving all clips
// or ending Sequencer preview).
vcam_clear_timeline_snapshot :: proc(render_feed: string) {
	if _channels == nil do return
	st, ok := _channels[engine.camera_render_feed(render_feed)]
	if !ok do return
	st.has_timeline_snap = false
}

// Evaluates all active feeds, runs smooth blends and generic post-snapshot
// modifiers, and writes each feed's final `Camera_Snapshot` into `engine`.
@(late_update={order=150})
vcam_step :: proc(dt: f32) {
	world := engine.ctx_world()
	if world == nil do return

	seen := make(map[string]bool, context.temp_allocator)
	for ch, _ in _channels do seen[ch] = true
	_collect_modifier_channels(&seen)
	has_global_mod := _has_global_modifiers()

	// Collect default cameras authored on enabled RenderFeeds (read-only; never overwritten).
	// Do NOT force-register feeds into `seen` unless a global modifier targets all feeds —
	// scenes without vcam features (e.g. demo_menu or plain engine cameras) must stay untouched.
	feed_default_cam := make(map[string]engine.Transform_Handle, context.temp_allocator)
	rf_it := engine.pool_iterator(engine.pool_get_RenderFeed(world))
	for rf, _ in engine.pool_next(&rf_it) {
		if !rf.enabled || !engine.transform_active_in_hierarchy(rf.owner) do continue
		ch := engine.camera_render_feed(rf.render_feed)
		if has_global_mod do seen[ch] = true
		if cam := engine.render_ref_to_camera(rf.camera); cam != nil {
			feed_default_cam[ch] = engine.Transform_Handle(cam.owner)
		}
	}

	if has_global_mod {
		if fallback := engine.camera_active_in_feed(engine.MAIN_LANE); fallback != nil {
			seen[engine.MAIN_LANE] = true
		}
	}

	// Track which feeds have any `CameraLayer` component in the world (even if all are
	// currently disabled) so disabling the last zone layer can still blend back to
	// `RenderFeed.camera`, while unloading a scene releases the feed cleanly.
	feed_has_layer_comp := make(map[string]bool, context.temp_allocator)
	cl_it := engine.pool_iterator(pool_get_CameraLayer(world))
	for cl, _ in engine.pool_next(&cl_it) {
		feed_has_layer_comp[engine.camera_render_feed(cl.render_feed)] = true
	}

	for ch, _ in seen {
		st := _get_or_create_channel(ch)

		// Prune destroyed `switched_owner` (e.g. when an additive scene unloads).
		switched_valid := false
		if st.switched_owner != {} {
			if !engine.pool_valid(&world.transforms, engine.Handle(st.switched_owner)) {
				st.switched_owner = {}
			} else if _, c := engine.transform_get_comp(st.switched_owner, engine.Camera); c != nil && c.enabled && engine.transform_active_in_hierarchy(st.switched_owner) {
				switched_valid = true
			}
		}

		has_mod := _has_channel_modifiers(ch)
		active_owner_valid := st.active_owner != {} && engine.pool_valid(&world.transforms, engine.Handle(st.active_owner))

		// If the scene that owned an in-progress blend was unloaded and nothing else
		// uses vcam on this feed, drop the stale blend instead of blending into the next scene.
		if st.blending && !active_owner_valid && !st.has_layer_winner && !st.has_timeline_snap && !switched_valid && !has_mod && !st.has_pending_blend {
			st.blending = false
		}

		// Hands-off when no vcam feature is active on this feed.
		vcam_active := st.has_layer_winner || st.has_timeline_snap || switched_valid || has_mod || st.blending || st.has_pending_blend || (feed_has_layer_comp[ch] && st.has_last_view && active_owner_valid)
		if !vcam_active {
			st.active_owner = {}
			st.blending = false
			st.has_last_view = false
			st.has_pending_blend = false
			continue
		}

		// Resolve target for this feed:
		// 1. CameraLayerManager winner (if any CameraLayer / vcam_layer_set active)
		// 2. TrackCamera (.Timeline) — beats anything below .Timeline
		// 3. vcam_set / vcam_switch target (if still valid & enabled)
		// 4. RenderFeed.camera default
		// 5. Fallback first active Camera (for implicit "Main")
		cam_owner: engine.Transform_Handle
		cam_layer := Camera_Layer.Base
		cam_prio: i8 = 0

		if st.has_layer_winner {
			cam_owner = st.layer_winner
			cam_layer = st.layer_tier
			cam_prio = st.layer_priority
		} else if switched_valid {
			cam_owner = st.switched_owner
		}
		if cam_owner == {} {
			if def, has_def := feed_default_cam[ch]; has_def {
				cam_owner = def
			} else if ch == engine.MAIN_LANE {
				if fb := engine.camera_active_in_feed(engine.MAIN_LANE); fb != nil {
					cam_owner = engine.Transform_Handle(fb.owner)
				}
			}
		}

		use_timeline := false
		if st.has_timeline_snap {
			if cam_owner == {} {
				use_timeline = true
			} else if cam_layer < .Timeline || (cam_layer == .Timeline && cam_prio <= st.timeline_order) {
				use_timeline = true
			}
		}

		if !use_timeline && cam_owner == {} {
			st.active_owner = {}
			st.blending = false
			st.has_last_view = false
			continue
		}

		target_snap: engine.Camera_Snapshot
		winner: engine.Transform_Handle
		if use_timeline {
			target_snap = st.timeline_snap
			winner = target_snap.camera if target_snap.camera != {} else engine.Transform_Handle{index = max(u32) - 1}
		} else {
			winner = cam_owner
			_, cam := engine.transform_get_comp(winner, engine.Camera)
			if cam == nil do continue
			target_snap = engine.camera_snapshot(cam)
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

		resolved := target_snap
		if st.blending {
			st.blend_elapsed += max(dt, 0)
			if st.blend_elapsed >= st.blend_duration || st.blend_duration <= 0 {
				st.blending = false
				resolved = target_snap
			} else {
				alpha := ease_eval(st.blend_ease, st.blend_elapsed / st.blend_duration)
				resolved = camera_snapshot_lerp(st.from_view, target_snap, alpha)
			}
		}

		// Save pre-modifier blended snapshot so post-modifiers (like shake) never
		// bake into subsequent blend snapshots.
		st.last_view = resolved
		st.has_last_view = true

		// Run generic post-snapshot modifiers on the final Camera_Snapshot.
		_apply_channel_modifiers(ch, &resolved, dt)

		engine.render_set_feed_snapshot(ch, resolved)
	}
}

// Clears all runtime feed, layer-manager, and modifier state (for tests and shutdown).
vcam_reset :: proc() {
	alloc := runtime.default_allocator()
	if _channels != nil {
		for k, st in _channels {
			delete(k, alloc)
			free(st, alloc)
		}
		delete(_channels)
		_channels = nil
	}
	_layer_manager_reset()
	_modifiers_reset()
}

@(phase={key=ExitingPlayMode, order=20})
_vcam_exiting_play_mode :: proc() {
	vcam_reset()
}

@(phase={key=EngineShutdown, order=24})
_vcam_shutdown :: proc() {
	vcam_reset()
}
