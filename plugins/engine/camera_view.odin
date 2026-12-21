package engine

// Pure viewpoint data and per-frame channel view registry.
//
// Core `engine` has zero blending or camera-behavior logic:
// - `Camera` components hold viewpoint data (and never trigger passes on their own).
// - In `LateUpdate`, optional plugins (e.g. `plugins/vcam`) or game code may
//   write a blended/modified `Camera_View` for a channel via
//   `render_set_channel_view`.
// - In `Render`, `render_world_cameras` reads that channel view if set, or
//   falls back to the highest-order active `Camera` on that channel.

import "base:runtime"
import "core:math"
import "core:math/linalg"
import "core:strings"
import gfx "moonhug:libs/gfx"

// Plain POD snapshot of a camera's pose, lens, and render metadata.
Camera_View :: struct {
	position:          [3]f32,
	rotation:          [4]f32, // quaternion (x, y, z, w) matching Transform.rotation
	projection:        Camera_Projection,
	fov:               f32,
	orthographic_size: f32,
	near_clip:         f32,
	far_clip:          f32,
	clear_color:       [4]f32,
	render_layer_mask: u32,
	slot:              string,
	camera:            Transform_Handle,
}

// Builds a `Camera_View` from a `Camera` component and its world `Transform`.
camera_to_view :: proc(cam: ^Camera) -> Camera_View {
	tw := transform_world(Transform_Handle(cam.owner))
	return Camera_View{
		position          = tw.position,
		rotation          = tw.rotation,
		projection        = cam.projection,
		fov               = cam.fov,
		orthographic_size = cam.orthographic_size,
		near_clip         = cam.near_clip,
		far_clip          = cam.far_clip,
		clear_color       = cam.clear_color,
		render_layer_mask = cam.render_layer_mask,
		slot              = cam.slot,
		camera            = Transform_Handle(cam.owner),
	}
}

// Converts a `Camera_View` into a GPU `Render_View` for a viewport of (width, height).
camera_view_to_render_view :: proc(cv: Camera_View, width, height: f32) -> Render_View {
	rot := quat_to_matrix3(cv.rotation)
	forward := [3]f32{-rot[0, 2], -rot[1, 2], -rot[2, 2]}
	up := [3]f32{rot[0, 1], rot[1, 1], rot[2, 1]}
	view := linalg.matrix4_look_at_f32(cv.position, cv.position + forward, up)
	aspect := width / max(height, 1)
	proj: matrix[4, 4]f32
	switch cv.projection {
	case .Perspective:
		proj = gfx.matrix4_perspective_z01(math.to_radians(cv.fov), aspect, cv.near_clip, cv.far_clip)
	case .Orthographic:
		hh := cv.orthographic_size
		hw := hh * aspect
		proj = gfx.matrix4_ortho_z01(-hw, hw, -hh, hh, cv.near_clip, cv.far_clip)
	}
	rv := render_view_make(view, proj, width, height, cv.render_layer_mask)
	rv.camera = cv.camera
	rv.cull = true
	return rv
}

// Normalized channel name: empty maps to `MAIN_SLOT` ("Main").
camera_channel_name :: proc(channel: string) -> string {
	return channel if channel != "" else MAIN_SLOT
}

// Highest-order enabled `Camera` belonging to `channel` (empty = "Main").
camera_active_in_channel :: proc(channel := MAIN_SLOT) -> ^Camera {
	want := camera_channel_name(channel)
	world := ctx_world()
	best: ^Camera
	best_order: i32 = min(i32)
	it := pool_iterator(pool_get_Camera(world))
	for cam, _ in pool_next(&it) {
		if !cam.enabled do continue
		if !transform_active_in_hierarchy(cam.owner) do continue
		if camera_channel_name(cam.channel) != want do continue
		if cam.order > best_order {
			best_order = cam.order
			best = cam
		}
	}
	return best
}

// --- Per-frame channel view overrides (phase-ordered data, no hooks) ---

@(private = "file")
_Channel_View_Entry :: struct {
	view: Camera_View,
}

@(private = "file")
_channel_views: map[string]_Channel_View_Entry

// Writes the resolved `Camera_View` for `channel` for the current frame.
// Called by `plugins/vcam` (or any game system) in `LateUpdate`; consumed and
// cleared by `render_world_cameras`.
render_set_channel_view :: proc(channel: string, view: Camera_View) {
	alloc := runtime.default_allocator()
	if _channel_views == nil {
		_channel_views = make(map[string]_Channel_View_Entry, 4, alloc)
	}
	key := camera_channel_name(channel)
	v := view
	if v.slot != "" do v.slot = strings.clone(v.slot, alloc)
	if old, has := _channel_views[key]; has {
		delete(old.view.slot, alloc)
		_channel_views[key] = _Channel_View_Entry{view = v}
	} else {
		_channel_views[strings.clone(key, alloc)] = _Channel_View_Entry{view = v}
	}
}

// Reads the per-frame `Camera_View` written for `channel`, if any.
render_get_channel_view :: proc(channel: string) -> (Camera_View, bool) {
	if _channel_views == nil do return {}, false
	entry, ok := _channel_views[camera_channel_name(channel)]
	return entry.view, ok
}

// Clears all per-frame channel view overrides.
render_clear_channel_views :: proc() {
	if _channel_views == nil do return
	alloc := runtime.default_allocator()
	for k, e in _channel_views {
		delete(k, alloc)
		delete(e.view.slot, alloc)
	}
	clear(&_channel_views)
}

// Resolves the `Camera_View` for a `RenderViewport` (or an implicit channel):
// 1. Explicit `explicit_cam` (`Ref_Local` to a `Camera` or `Transform`) if set
// 2. Per-frame channel view written via `render_set_channel_view`
// 3. Highest-order active `Camera` on that channel
render_resolve_channel_view :: proc(channel := MAIN_SLOT, explicit_cam: Ref_Local = {}) -> (Camera_View, bool) {
	if explicit_cam.handle != {} {
		w := ctx_world()
		if explicit_cam.handle.type_key == .Camera {
			if world_pool_valid(w, explicit_cam.handle) {
				cam := cast(^Camera)world_pool_get(w, explicit_cam.handle)
				if cam != nil && cam.enabled && transform_active_in_hierarchy(cam.owner) {
					return camera_to_view(cam), true
				}
			}
			return {}, false
		}
		tH := Transform_Handle(explicit_cam.handle)
		if _, cam := transform_get_comp(tH, Camera); cam != nil && cam.enabled && transform_active_in_hierarchy(cam.owner) {
			return camera_to_view(cam), true
		}
		return {}, false
	}
	if cv, ok := render_get_channel_view(channel); ok do return cv, true
	if cam := camera_active_in_channel(channel); cam != nil do return camera_to_view(cam), true
	return {}, false
}

@(phase={key=EngineShutdown, order=25})
_engine_shutdown_channel_views :: proc() {
	render_clear_channel_views()
	delete(_channel_views)
	_channel_views = nil
}
