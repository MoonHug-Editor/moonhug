package vcam_sequencer

// Sequencer Camera Track for `plugins/vcam`:
// - `TrackCamera` targets a camera channel (default "Main") on `vcam.Camera_Layer.Timeline`
//   (so `.Override` cameras can still take over above the Timeline).
// - Each `ClipCamera` names an `engine.Camera` in the scene.
// - Two overlapping `ClipCamera` spans crossfade smoothly using `seq.track_clip_weight`,
//   so both play mode and editor scrubbing produce the exact same blended view.

import "moonhug:packages/engine"
import seq "moonhug:packages/sequencer"
import vcam "moonhug:packages/vcam"

@(component={menu="Playables/Tracks/TrackCamera", icon="VIDEOCAM"})
@(typ_guid={guid = "4a9e3c12-8b50-4f71-9d26-1e7c3a8b5f40"})
TrackCamera :: struct {
	using base:  engine.CompData `inspect:"-"`,
	// RenderViewport group to drive (matched by RenderViewport.viewport_id; empty = Main).
	viewport_id: string `decor:tooltip(desc="RenderViewport group to drive (matched by RenderViewport.viewport_id). Empty uses Main.")`,
	// Order within the `.Timeline` layer when multiple camera tracks overlap.
	order:       i8,
}

type_reset_TrackCamera :: proc(t: ^TrackCamera) {
	t.order = 0
}

type_cleanup_TrackCamera :: proc(t: ^TrackCamera) {
	delete(t.viewport_id)
	engine.comp_zero(t)
}

@(component={menu="Playables/Clips/ClipCamera", icon="VIDEOCAM"})
@(typ_guid={guid = "7b2f6d48-1c93-4e05-a831-5d9b2f4c6e18"})
ClipCamera :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The scene Camera this clip shows during its span.
	camera:     engine.Ref_Local `ref:"Camera"`,
}

type_reset_ClipCamera :: proc(c: ^ClipCamera) {
	c.camera = {}
}

type_cleanup_ClipCamera :: proc(c: ^ClipCamera) {
	engine.comp_zero(c)
}

@(phase={key=ImportersInit, order=4})
vcam_track_init :: proc() {
	@(static) done := false
	if done do return
	done = true
	seq.track_register(seq.Track_Desc{
		track_key   = .TrackCamera,
		clip_key    = .ClipCamera,
		label       = "camera",
		color       = {0.28, 0.62, 0.88, 0.9},
		tick        = _camera_track_tick,
		preview_end = _camera_track_preview_end,
	})
}

@(private = "file")
_clip_camera :: proc(node: engine.Transform_Handle) -> ^engine.Camera {
	_, cc := get_comp(node, ClipCamera)
	if cc == nil || cc.camera.handle.type_key != .Camera do return nil
	w := engine.ctx_world()
	if !engine.world_pool_valid(w, cc.camera.handle) do return nil
	return cast(^engine.Camera)engine.world_pool_get(w, cc.camera.handle)
}

_camera_track_tick :: proc(ctx: ^seq.Track_Ctx) {
	_, tc := get_comp(ctx.track.node, TrackCamera)
	if tc == nil do return

	Active_Shot :: struct {
		view:   engine.Camera_View,
		weight: f32,
		start:  f32,
	}
	shots := make([dynamic]Active_Shot, 0, 2, context.temp_allocator)
	for &c, ci in ctx.track.clips {
		if !seq.track_clip_active(ctx, &c) do continue
		cam := _clip_camera(c.node)
		if cam == nil do continue
		w := seq.track_clip_weight(ctx.track.clips, ci, ctx.time)
		append(&shots, Active_Shot{
			view   = engine.camera_to_view(cam),
			weight = max(w, 0.0001),
			start  = c.start,
		})
	}

	if len(shots) == 0 {
		vcam.vcam_clear_timeline_view(tc.viewport_id)
		return
	}

	resolved := shots[0].view
	if len(shots) >= 2 {
		// Blend earlier-starting clip -> later-starting clip by relative clip weight.
		a, b := shots[0], shots[1]
		if b.start < a.start do a, b = b, a
		alpha := clamp(b.weight / (a.weight + b.weight), 0, 1)
		resolved = vcam.camera_view_lerp(a.view, b.view, alpha)
	}

	vcam.vcam_set_timeline_view(tc.viewport_id, tc.order, resolved)
	// In editor scrub/preview mode (when LateUpdate isn't ticking play mode),
	// also publish directly so the Game window reflects the scrubbed shot.
	if ctx.mode != .Play {
		engine.render_set_viewport_view(tc.viewport_id, resolved)
	}
}

_camera_track_preview_end :: proc(ctx: ^seq.Track_Ctx) {
	_, tc := get_comp(ctx.track.node, TrackCamera)
	if tc == nil do return
	vcam.vcam_clear_timeline_view(tc.viewport_id)
}
