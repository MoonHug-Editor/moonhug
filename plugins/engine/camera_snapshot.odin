package engine

// Pure camera snapshot data and per-frame feed snapshot registry.
//
// Core `engine` has zero blending or camera-behavior logic:
// - `Camera` components hold pure lens data (and never trigger passes on their own).
// - In `LateUpdate`, optional plugins (e.g. `plugins/vcam`) or game code may
//   write a blended/modified `Camera_Snapshot` for a render_feed via
//   `render_set_feed_snapshot`.
// - In `Render`, `render_world_cameras` reads that snapshot if set, or falls
//   back to `RenderFeed.camera` / the first active `Camera`.

import "base:runtime"
import "core:math"
import "core:math/linalg"
import "core:strings"
import gfx "moonhug:libs/gfx"

// Plain POD snapshot of a camera's blendable pose and lens settings.
Camera_Snapshot :: struct {
	position:          [3]f32,
	rotation:          [4]f32, // quaternion (x, y, z, w) matching Transform.rotation
	projection:        Camera_Projection,
	// Continuous projection blend factor: 0 = pure Perspective, 1 = pure Orthographic.
	// Enables smooth Perspective <-> Orthographic matrix transitions during blends.
	ortho_blend:       f32,
	fov:               f32,
	orthographic_size: f32,
	near_clip:         f32,
	far_clip:          f32,
	camera:            Transform_Handle,
}

// Captures a `Camera_Snapshot` from a `Camera` component and its world `Transform`.
camera_snapshot :: proc(cam: ^Camera) -> Camera_Snapshot {
	tw := transform_world(Transform_Handle(cam.owner))
	return Camera_Snapshot{
		position          = tw.position,
		rotation          = tw.rotation,
		projection        = cam.projection,
		ortho_blend       = 1.0 if cam.projection == .Orthographic else 0.0,
		fov               = cam.fov,
		orthographic_size = cam.orthographic_size,
		near_clip         = cam.near_clip,
		far_clip          = cam.far_clip,
		camera            = Transform_Handle(cam.owner),
	}
}

// Converts a `Camera_Snapshot` into a GPU `Render_View` for a viewport of (width, height).
camera_snapshot_to_render_view :: proc(snap: Camera_Snapshot, width, height: f32, render_layer_mask: u32 = 0xFFFFFFFF) -> Render_View {
	rot := quat_to_matrix3(snap.rotation)
	forward := [3]f32{-rot[0, 2], -rot[1, 2], -rot[2, 2]}
	up := [3]f32{rot[0, 1], rot[1, 1], rot[2, 1]}
	view := linalg.matrix4_look_at_f32(snap.position, snap.position + forward, up)
	aspect := width / max(height, 1)

	ob := clamp(snap.ortho_blend, 0, 1)
	if ob == 0 && snap.projection == .Orthographic {
		ob = 1
	}

	proj: matrix[4, 4]f32
	if ob <= 1e-5 {
		proj = gfx.matrix4_perspective_z01(math.to_radians(snap.fov), aspect, snap.near_clip, snap.far_clip)
	} else if ob >= 1.0 - 1e-5 {
		hh := snap.orthographic_size
		hw := hh * aspect
		proj = gfx.matrix4_ortho_z01(-hw, hw, -hh, hh, snap.near_clip, snap.far_clip)
	} else {
		// Smooth Perspective <-> Orthographic matrix blend.
		// Perceptual reparameterization: compensate for perspective divide (1/z)
		// at the matching focal distance d = ortho_size / tan(fov/2) so depth
		// foreshortening dissolves at a uniform visual rate across [0, 1].
		fov_rad := math.to_radians(clamp(snap.fov, 1, 179))
		hh := max(snap.orthographic_size, 0.001)
		hw := hh * aspect
		p_persp := gfx.matrix4_perspective_z01(fov_rad, aspect, snap.near_clip, snap.far_clip)
		p_ortho := gfx.matrix4_ortho_z01(-hw, hw, -hh, hh, snap.near_clip, snap.far_clip)
		d := clamp(hh / max(math.tan(fov_rad * 0.5), 1e-3), f32(2.0), f32(50.0))
		u := (ob * d) / (ob * d + (1.0 - ob))
		for r in 0 ..< 4 {
			for c in 0 ..< 4 {
				proj[r, c] = math.lerp(p_persp[r, c], p_ortho[r, c], u)
			}
		}
	}
	rv := render_view_make(view, proj, width, height, render_layer_mask)
	rv.camera = snap.camera
	rv.cull = true
	return rv
}

// Normalized render_feed name: empty maps to `MAIN_LANE` ("Main").
camera_render_feed :: proc(render_feed: string) -> string {
	return render_feed if render_feed != "" else MAIN_LANE
}

// Resolves a `Ref_Local` (`ref:"Camera"` or `Transform`) to an active `Camera`.
render_ref_to_camera :: proc(ref: Ref_Local) -> ^Camera {
	if ref.handle == {} do return nil
	w := ctx_world()
	if w == nil do return nil
	if ref.handle.type_key == .Camera {
		if world_pool_valid(w, ref.handle) {
			cam := cast(^Camera)world_pool_get(w, ref.handle)
			if cam != nil && cam.enabled && transform_active_in_hierarchy(cam.owner) do return cam
		}
		return nil
	}
	tH := Transform_Handle(ref.handle)
	if _, cam := transform_get_comp(tH, Camera); cam != nil && cam.enabled && transform_active_in_hierarchy(cam.owner) {
		return cam
	}
	return nil
}

// First enabled `Camera` in the active world (fallback when RenderFeed.camera is unset).
// When resolving the implicit `"Main"` feed, skips cameras explicitly assigned to
// a non-Main or offscreen `Render_Texture` `RenderFeed` so they cannot hijack `"Main"`.
camera_active_in_feed :: proc(render_feed := MAIN_LANE) -> ^Camera {
	want := camera_render_feed(render_feed)
	world := ctx_world()
	if world == nil do return nil

	excluded: [dynamic]^Camera
	if want == MAIN_LANE {
		rf_it := pool_iterator(pool_get_RenderFeed(world))
		for rf, _ in pool_next(&rf_it) {
			if !rf.enabled || !transform_active_in_hierarchy(rf.owner) do continue
			if rf.output == .Render_Texture || camera_render_feed(rf.render_feed) != MAIN_LANE {
				if c := render_ref_to_camera(rf.camera); c != nil {
					if excluded == nil do excluded = make([dynamic]^Camera, 0, 4, context.temp_allocator)
					append(&excluded, c)
				}
			}
		}
	}

	it := pool_iterator(pool_get_Camera(world))
	for cam, _ in pool_next(&it) {
		if !cam.enabled do continue
		if !transform_active_in_hierarchy(cam.owner) do continue
		skip := false
		for ex in excluded {
			if ex == cam {
				skip = true
				break
			}
		}
		if skip do continue
		return cam
	}
	return nil
}

// --- Per-frame feed snapshot overrides (phase-ordered data, no hooks) ---

@(private = "file")
_Feed_Snapshot_Entry :: struct {
	snapshot: Camera_Snapshot,
}

@(private = "file")
_feed_snapshots: map[string]_Feed_Snapshot_Entry

@(private = "file")
_feed_last_cameras: map[string]Transform_Handle

// Records the camera that actually rendered on `render_feed` this frame (for editor UI).
@(private = "package")
_render_record_feed_camera :: proc(render_feed: string, cam: Transform_Handle) {
	if cam == {} do return
	alloc := runtime.default_allocator()
	if _feed_last_cameras == nil {
		_feed_last_cameras = make(map[string]Transform_Handle, 4, alloc)
	}
	key := camera_render_feed(render_feed)
	if _, has := _feed_last_cameras[key]; has {
		_feed_last_cameras[key] = cam
	} else {
		_feed_last_cameras[strings.clone(key, alloc)] = cam
	}
}

// Returns the last camera rendered on `render_feed` (for Inspector status display).
render_feed_last_camera :: proc(render_feed := MAIN_LANE) -> (Transform_Handle, bool) {
	if _feed_last_cameras == nil do return {}, false
	h, ok := _feed_last_cameras[camera_render_feed(render_feed)]
	return h, ok && h != {}
}

// Writes the resolved `Camera_Snapshot` for `render_feed` for the current frame.
// Called by `plugins/vcam` (or any game system) in `LateUpdate`; consumed and
// cleared by `render_world_cameras`.
render_set_feed_snapshot :: proc(render_feed: string, snapshot: Camera_Snapshot) {
	alloc := runtime.default_allocator()
	if _feed_snapshots == nil {
		_feed_snapshots = make(map[string]_Feed_Snapshot_Entry, 4, alloc)
	}
	key := camera_render_feed(render_feed)
	if _, has := _feed_snapshots[key]; has {
		_feed_snapshots[key] = _Feed_Snapshot_Entry{snapshot = snapshot}
	} else {
		_feed_snapshots[strings.clone(key, alloc)] = _Feed_Snapshot_Entry{snapshot = snapshot}
	}
}

// Reads the per-frame `Camera_Snapshot` written for `render_feed`, if any.
render_get_feed_snapshot :: proc(render_feed: string) -> (Camera_Snapshot, bool) {
	if _feed_snapshots == nil do return {}, false
	entry, ok := _feed_snapshots[camera_render_feed(render_feed)]
	return entry.snapshot, ok
}

// Clears all per-frame feed snapshot overrides.
render_clear_feed_snapshots :: proc() {
	if _feed_snapshots == nil do return
	alloc := runtime.default_allocator()
	for k, _ in _feed_snapshots {
		delete(k, alloc)
	}
	clear(&_feed_snapshots)
}

// Resolves the `Camera_Snapshot` for a `RenderFeed` (or the implicit "Main" feed):
// 1. Per-frame feed snapshot written via `render_set_feed_snapshot` (vcam / Sequencer)
// 2. Default `default_cam` (`RenderFeed.camera`) if assigned and active
// 3. First active `Camera` in the scene
render_resolve_feed_snapshot :: proc(render_feed := MAIN_LANE, default_cam: Ref_Local = {}) -> (Camera_Snapshot, bool) {
	if snap, ok := render_get_feed_snapshot(render_feed); ok do return snap, true
	if cam := render_ref_to_camera(default_cam); cam != nil do return camera_snapshot(cam), true
	if cam := camera_active_in_feed(render_feed); cam != nil do return camera_snapshot(cam), true
	return {}, false
}

@(phase={key=EngineShutdown, order=25})
_engine_shutdown_feed_snapshots :: proc() {
	render_clear_feed_snapshots()
	delete(_feed_snapshots)
	_feed_snapshots = nil
	if _feed_last_cameras != nil {
		alloc := runtime.default_allocator()
		for k, _ in _feed_last_cameras do delete(k, alloc)
		delete(_feed_last_cameras)
		_feed_last_cameras = nil
	}
}
