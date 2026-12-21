package vcam_sequencer_tests

import "core:testing"
import engine "moonhug:packages/engine"
import seq "moonhug:packages/sequencer"
import vcam "moonhug:packages/vcam"
import vseq "moonhug:packages/vcam/sequencer"
import common "moonhug:tests/common"

@(private = "file")
_make_cam :: proc(name: string, pos: [3]f32) -> (engine.Transform_Handle, ^engine.Camera, engine.Owned) {
	tH := engine.transform_new(name)
	engine.pool_get(&engine.ctx_world().transforms, engine.Handle(tH)).position = pos
	ch, ptr := engine.transform_add_comp(tH, .Camera)
	cam := cast(^engine.Camera)ptr
	engine.type_reset_Camera(cam)
	cam.enabled = true
	return tH, cam, ch
}

@(test)
test_track_camera_single_clip_crossfade_and_override :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc, "")
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	vcam.vcam_reset()
	defer vcam.vcam_reset()
	engine.render_clear_feed_snapshots()
	defer engine.render_clear_feed_snapshots()

	vseq.vcam_track_init()

	// Base camera + two cutscene cameras (disabled so they only show via TrackCamera) + an Override camera.
	_, _, _ = _make_cam("BaseCam", {0, 0, 0})
	_, shot1_cam, shot1_ch := _make_cam("Shot1", {10, 0, 0})
	_, shot2_cam, shot2_ch := _make_cam("Shot2", {20, 0, 0})
	shot1_cam.enabled = false
	shot2_cam.enabled = false
	ov_tH, ov_cam, _ := _make_cam("OverrideCam", {99, 0, 0})
	ov_cam.enabled = false
	_, ov_cl_ptr := engine.transform_add_comp(ov_tH, .CameraLayer)
	ov_cl := cast(^vcam.CameraLayer)ov_cl_ptr
	vcam.type_reset_CameraLayer(ov_cl)
	ov_cl.enabled = true
	ov_cl.layer = .Override

	// Build a TrackCamera with two overlapping ClipCameras:
	// Shot1 [0..2], Shot2 [1..3] with ease_in=1, Shot1 ease_out=1 -> at t=1.5 both have weight 0.5 -> x=15.
	track_tH := engine.transform_new("CameraTrack")
	_, tk_ptr := engine.transform_add_comp(track_tH, .TrackCamera)
	vseq.type_reset_TrackCamera(cast(^vseq.TrackCamera)tk_ptr)

	c1_tH := engine.transform_new("Clip1")
	_, c1_ptr := engine.transform_add_comp(c1_tH, .ClipCamera)
	(cast(^vseq.ClipCamera)c1_ptr).camera = engine.Ref_Local{handle = shot1_ch.handle}

	c2_tH := engine.transform_new("Clip2")
	_, c2_ptr := engine.transform_add_comp(c2_tH, .ClipCamera)
	(cast(^vseq.ClipCamera)c2_ptr).camera = engine.Ref_Local{handle = shot2_ch.handle}

	clips := []seq.Clip_View{
		{node = c1_tH, start = 0, duration = 2, ease_out = 1},
		{node = c2_tH, start = 1, duration = 2, ease_in = 1},
	}
	tv := seq.Track_View{node = track_tH, clips = clips}
	tctx := seq.Track_Ctx{
		track = &tv,
		mode  = .Play,
	}

	vcam.vcam_set_channel_default_blend(engine.MAIN_LANE, 0)

	// At t=0.5: only Shot1 active -> x=10.
	tctx.time = 0.5
	vseq._camera_track_tick(&tctx)
	vcam.vcam_layer_manager_step(0.016)
	vcam.vcam_step(0.016)
	cv, ok := engine.render_get_feed_snapshot(engine.MAIN_LANE)
	testing.expect(t, ok)
	testing.expect(t, abs(cv.position.x - 10.0) < 1e-3, "t=0.5 should show Shot1 at x=10")

	// At t=1.5: Shot1 & Shot2 overlap at equal weight -> x=15.
	tctx.time = 1.5
	vseq._camera_track_tick(&tctx)
	vcam.vcam_layer_manager_step(0.016)
	vcam.vcam_step(0.016)
	cv, _ = engine.render_get_feed_snapshot(engine.MAIN_LANE)
	testing.expect(t, abs(cv.position.x - 15.0) < 1e-3, "t=1.5 overlap should crossfade to x=15")

	// Enabling Override camera must beat Timeline even while Shot2 is active.
	ov_cam.enabled = true
	tctx.time = 2.5
	vseq._camera_track_tick(&tctx)
	vcam.vcam_layer_manager_step(0.016)
	vcam.vcam_step(0.016)
	cv, _ = engine.render_get_feed_snapshot(engine.MAIN_LANE)
	testing.expect(t, abs(cv.position.x - 99.0) < 1e-3, "Override layer must beat Timeline track")

	// Disabling Override and leaving all clips returns to BaseCam (x=0).
	ov_cam.enabled = false
	tctx.time = 5.0
	vseq._camera_track_tick(&tctx)
	vcam.vcam_layer_manager_step(0.016)
	vcam.vcam_step(0.016)
	cv, _ = engine.render_get_feed_snapshot(engine.MAIN_LANE)
	testing.expect(t, abs(cv.position.x - 0.0) < 1e-3, "after clips end, BaseCam should resume")
}
