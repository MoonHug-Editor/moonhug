package vcam

// Data-driven CameraLayerManager:
// Runs right before `vcam_step` (order 145 vs 150). Collects enabled
// `CameraLayer` components (grouped by `CameraLayer.render_feed`) plus any
// code-registered `vcam_layer_set` entries, resolves the highest
// `(layer, priority, activated_seq)` per feed, and hands the winner to the
// `vcam` blender.
//
// When a feed has NO enabled `CameraLayer`s and NO `vcam_layer_set` entries,
// this manager submits nothing — leaving `vcam_set` and `RenderFeed.camera`
// completely untouched.

import "base:runtime"
import "core:slice"
import "core:strings"
import engine "moonhug:packages/engine"

// Debug entry for inspecting active layer candidates on a render_feed.
Channel_Candidate :: struct {
	owner:         engine.Transform_Handle,
	layer:         Camera_Layer,
	priority:      i8,
	activated_seq: u64,
}

@(private = "file")
_Dynamic_Layer_Entry :: struct {
	owner:         engine.Transform_Handle,
	render_feed:   string,
	layer:         Camera_Layer,
	priority:      i8,
	activated_seq: u64,
}

@(private = "file")
_Layer_Feed_Cache :: struct {
	candidates:      [dynamic]Channel_Candidate,
	has_tie_warning: bool,
}

@(private = "file")
_dynamic_layers: [dynamic]_Dynamic_Layer_Entry

@(private = "file")
_layer_caches: map[string]^_Layer_Feed_Cache

@(private = "file")
_layer_activation_seq: u64 = 1

@(private = "file")
_get_or_create_layer_cache :: proc(render_feed: string) -> ^_Layer_Feed_Cache {
	alloc := runtime.default_allocator()
	if _layer_caches == nil {
		_layer_caches = make(map[string]^_Layer_Feed_Cache, 4, alloc)
	}
	key := engine.camera_render_feed(render_feed)
	if c, ok := _layer_caches[key]; ok do return c
	c := new(_Layer_Feed_Cache, alloc)
	c.candidates = make([dynamic]Channel_Candidate, 0, 8, alloc)
	_layer_caches[strings.clone(key, alloc)] = c
	return c
}

// Registers (or updates) a camera on `(render_feed, layer, priority)` without
// mutating `CameraLayer` on the scene object — ideal for split-screen triggers
// where the same room camera can be active on `"P1"` and `"P2"` independently.
vcam_layer_set :: proc(cam_owner: engine.Transform_Handle, layer: Camera_Layer, priority: i8 = 0, render_feed := engine.MAIN_LANE) {
	alloc := runtime.default_allocator()
	key := engine.camera_render_feed(render_feed)
	_layer_activation_seq += 1
	for &e in _dynamic_layers {
		if e.owner == cam_owner && e.render_feed == key {
			e.layer = layer
			e.priority = priority
			e.activated_seq = _layer_activation_seq
			return
		}
	}
	append(&_dynamic_layers, _Dynamic_Layer_Entry{
		owner         = cam_owner,
		render_feed   = strings.clone(key, alloc),
		layer         = layer,
		priority      = priority,
		activated_seq = _layer_activation_seq,
	})
}

// Removes a camera registered via `vcam_layer_set`. If `render_feed` is empty,
// removes it from all feeds; otherwise removes it only from `render_feed`.
vcam_layer_clear :: proc(cam_owner: engine.Transform_Handle, render_feed := "") {
	alloc := runtime.default_allocator()
	want := engine.camera_render_feed(render_feed) if render_feed != "" else ""
	for i := len(_dynamic_layers) - 1; i >= 0; i -= 1 {
		e := _dynamic_layers[i]
		if e.owner != cam_owner do continue
		if want != "" && e.render_feed != want do continue
		delete(e.render_feed, alloc)
		ordered_remove(&_dynamic_layers, i)
	}
}

// Returns the sorted `CameraLayer` candidate stack and tie-warning flag for
// `render_feed` (for editor debugging / inspector).
vcam_channel_candidates :: proc(render_feed := engine.MAIN_LANE) -> (candidates: []Channel_Candidate, tie_warning: bool) {
	if _layer_caches == nil do return nil, false
	c, ok := _layer_caches[engine.camera_render_feed(render_feed)]
	if !ok do return nil, false
	return c.candidates[:], c.has_tie_warning
}

@(private = "package")
_layer_manager_reset :: proc() {
	alloc := runtime.default_allocator()
	for e in _dynamic_layers do delete(e.render_feed, alloc)
	delete(_dynamic_layers)
	_dynamic_layers = nil
	if _layer_caches != nil {
		for k, c in _layer_caches {
			delete(k, alloc)
			delete(c.candidates)
			free(c, alloc)
		}
		delete(_layer_caches)
		_layer_caches = nil
	}
	_layer_activation_seq = 1
}

// Evaluates all enabled `CameraLayer` components and `vcam_layer_set` entries,
// publishing each feed's winning layer candidate to `vcam` before `vcam_step`.
@(late_update={order=145})
vcam_layer_manager_step :: proc(dt: f32) {
	_ = dt
	world := engine.ctx_world()
	if world == nil do return

	_vcam_clear_layer_winners()

	seen := make(map[string]bool, context.temp_allocator)
	for k, c in _layer_caches {
		clear(&c.candidates)
		c.has_tie_warning = false
		seen[k] = true
	}

	// 1. Update activation timestamps and collect enabled `CameraLayer` components.
	cl_it := engine.pool_iterator(pool_get_CameraLayer(world))
	for cl, _ in engine.pool_next(&cl_it) {
		now_active := cl.enabled && engine.transform_active_in_hierarchy(cl.owner)
		if now_active && !cl._was_active {
			_layer_activation_seq += 1
			cl.activated_seq = _layer_activation_seq
		}
		cl._was_active = now_active
		if !now_active do continue

		owner := engine.Transform_Handle(cl.owner)
		_, cam := engine.transform_get_comp(owner, engine.Camera)
		if cam == nil || !cam.enabled do continue

		feed := engine.camera_render_feed(cl.render_feed)
		c := _get_or_create_layer_cache(feed)
		seen[feed] = true
		append(&c.candidates, Channel_Candidate{
			owner         = owner,
			layer         = cl.layer,
			priority      = cl.priority,
			activated_seq = cl.activated_seq,
		})
	}

	// 2. Collect code-driven `vcam_layer_set` entries (prune invalid/destroyed owners).
	alloc := runtime.default_allocator()
	for i := len(_dynamic_layers) - 1; i >= 0; i -= 1 {
		e := _dynamic_layers[i]
		if !engine.pool_valid(&world.transforms, engine.Handle(e.owner)) {
			delete(e.render_feed, alloc)
			ordered_remove(&_dynamic_layers, i)
			continue
		}
		if !engine.transform_active_in_hierarchy(e.owner) do continue
		_, cam := engine.transform_get_comp(e.owner, engine.Camera)
		if cam == nil || !cam.enabled do continue

		c := _get_or_create_layer_cache(e.render_feed)
		seen[e.render_feed] = true
		append(&c.candidates, Channel_Candidate{
			owner         = e.owner,
			layer         = e.layer,
			priority      = e.priority,
			activated_seq = e.activated_seq,
		})
	}

	// 3. Sort per feed and publish winner to `vcam` director.
	for feed, _ in seen {
		c, ok := _layer_caches[feed]
		if !ok || len(c.candidates) == 0 do continue

		slice.cold_sort_by(c.candidates[:], proc(a, b: Channel_Candidate) -> bool {
			if a.layer != b.layer do return a.layer > b.layer
			if a.priority != b.priority do return a.priority > b.priority
			return a.activated_seq > b.activated_seq
		})

		if len(c.candidates) >= 2 {
			a, b := c.candidates[0], c.candidates[1]
			c.has_tie_warning = (a.layer == b.layer && a.priority == b.priority)
		}

		top := c.candidates[0]
		_vcam_set_layer_winner(feed, top.owner, top.layer, top.priority)
	}
}
