package vcam_tests

import "core:testing"
import engine "moonhug:packages/engine"
import vcam "moonhug:packages/vcam"
import common "moonhug:tests/common"

@(private = "file")
_setup :: proc(tc: ^common.TestCtx) {
	common.setup(tc, "")
	vcam.vcam_reset()
	engine.render_clear_feed_snapshots()
}

@(private = "file")
_teardown :: proc(tc: ^common.TestCtx) {
	vcam.vcam_reset()
	engine.render_clear_feed_snapshots()
	common.teardown(tc)
}

@(private = "file")
_make_cam :: proc(name: string, pos: [3]f32) -> (engine.Transform_Handle, ^engine.Camera) {
	tH := engine.transform_new(name)
	if tr := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(tH)); tr != nil {
		tr.position = pos
	}
	_, ptr := engine.transform_add_comp(tH, .Camera)
	cam := cast(^engine.Camera)ptr
	engine.type_reset_Camera(cam)
	cam.enabled = true
	return tH, cam
}

@(test)
test_engine_feed_resolution_and_override :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	_setup(tc)
	context.user_ptr = &tc.uc
	defer _teardown(tc)
	w := engine.ctx_world()
	_ = w

	// 2 active cameras + 1 portrait camera: RenderFeed.camera selects a specific
	// default per feed, and per-frame view overrides it.
	cam_a, _ := _make_cam("CamA", {1, 0, 0})
	cam_b, _ := _make_cam("CamB", {2, 0, 0})
	cam_ui, _ := _make_cam("PortraitCam", {9, 0, 0})

	cv, ok := engine.render_resolve_feed_snapshot(engine.MAIN_LANE)
	testing.expect(t, ok, "Main feed should resolve a camera")
	testing.expect(t, cv.camera == cam_a || cv.camera == cam_b || cv.camera == cam_ui, "Main feed resolves an active camera")

	// Passing RenderFeed.camera deterministically chooses that camera as default.
	cv_a, ok_a := engine.render_resolve_feed_snapshot(engine.MAIN_LANE, vcam.transform_to_ref(cam_a))
	testing.expect(t, ok_a)
	testing.expect_value(t, cv_a.position.x, f32(1))
	testing.expect_value(t, cv_a.camera, cam_a)

	cv_b, ok_b := engine.render_resolve_feed_snapshot(engine.MAIN_LANE, vcam.transform_to_ref(cam_b))
	testing.expect(t, ok_b)
	testing.expect_value(t, cv_b.position.x, f32(2))
	testing.expect_value(t, cv_b.camera, cam_b)

	ui_cv, ui_ok := engine.render_resolve_feed_snapshot("Portrait", vcam.transform_to_ref(cam_ui))
	testing.expect(t, ui_ok, "Portrait feed should resolve its assigned camera")
	testing.expect_value(t, ui_cv.position.x, f32(9))

	// Per-frame feed view override takes precedence over RenderFeed.camera.
	override_cv := cv
	override_cv.position = {42, 0, 0}
	engine.render_set_feed_snapshot(engine.MAIN_LANE, override_cv)
	got, got_ok := engine.render_resolve_feed_snapshot(engine.MAIN_LANE, vcam.transform_to_ref(cam_b))
	testing.expect(t, got_ok)
	testing.expect_value(t, got.position.x, f32(42))
}

@(test)
test_vcam_layers_order_and_override_above_timeline :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	_setup(tc)
	context.user_ptr = &tc.uc
	defer _teardown(tc)
	w := engine.ctx_world()
	_ = w

	base_tH, _ := _make_cam("BaseCam", {0, 0, 0})
	zone_lo, _ := _make_cam("RoomCam", {10, 0, 0})
	zone_hi, _ := _make_cam("AlcoveCam", {20, 0, 0})
	tl_tH, _ := _make_cam("TimelineCam", {30, 0, 0})
	ov_tH, _ := _make_cam("OverrideCam", {40, 0, 0})

	add_layer :: proc(tH: engine.Transform_Handle, layer: vcam.Camera_Layer, order: i8 = 0) -> ^vcam.CameraLayer {
		_, p := engine.transform_add_comp(tH, .CameraLayer)
		cl := cast(^vcam.CameraLayer)p
		vcam.type_reset_CameraLayer(cl)
		cl.enabled = true
		cl.layer = layer
		cl.order = order
		return cl
	}

	// Plain Base camera works without CameraLayer.
	_ = base_tH
	cl_zone_lo := add_layer(zone_lo, .Zone, 0)
	cl_zone_hi := add_layer(zone_hi, .Zone, 1)
	cl_tl := add_layer(tl_tH, .Timeline, 0)
	cl_ov := add_layer(ov_tH, .Override, 0)

	// Override beats Timeline.
	vcam.vcam_set_channel_default_blend(engine.MAIN_LANE, 0)
	vcam.vcam_step(0.016)
	cv, ok := engine.render_get_feed_snapshot(engine.MAIN_LANE)
	testing.expect(t, ok)
	testing.expect_value(t, cv.position.x, f32(40))

	// Disable Override -> Timeline wins.
	cl_ov.enabled = false
	if _, c := engine.transform_get_comp(ov_tH, engine.Camera); c != nil do c.enabled = false
	vcam.vcam_step(0.016)
	cv, _ = engine.render_get_feed_snapshot(engine.MAIN_LANE)
	testing.expect_value(t, cv.position.x, f32(30))

	// Disable Timeline -> nested Zone (order=1) beats Zone (order=0).
	cl_tl.enabled = false
	if _, c := engine.transform_get_comp(tl_tH, engine.Camera); c != nil do c.enabled = false
	vcam.vcam_step(0.016)
	cv, _ = engine.render_get_feed_snapshot(engine.MAIN_LANE)
	testing.expect_value(t, cv.position.x, f32(20))

	// Disable Alcove -> Room wins.
	cl_zone_hi.enabled = false
	if _, c := engine.transform_get_comp(zone_hi, engine.Camera); c != nil do c.enabled = false
	vcam.vcam_step(0.016)
	cv, _ = engine.render_get_feed_snapshot(engine.MAIN_LANE)
	testing.expect_value(t, cv.position.x, f32(10))

	// Disable Room -> plain BaseCam wins out of the box.
	cl_zone_lo.enabled = false
	if _, c := engine.transform_get_comp(zone_lo, engine.Camera); c != nil do c.enabled = false
	vcam.vcam_step(0.016)
	cv, _ = engine.render_get_feed_snapshot(engine.MAIN_LANE)
	testing.expect_value(t, cv.position.x, f32(0))
}

@(test)
test_vcam_blend_and_instant_cut :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	_setup(tc)
	context.user_ptr = &tc.uc
	defer _teardown(tc)
	w := engine.ctx_world()
	_ = w

	// Both cameras stay enabled — RenderFeed.camera selects CamA as default,
	// and vcam_switch switches to CamB without touching Camera.enabled.
	cam_a, _ := _make_cam("CamA", {0, 0, 0})
	cam_b, c_b := _make_cam("CamB", {10, 0, 0})
	rf_tH := engine.transform_new("MainFeed")
	_, rf_ptr := engine.transform_add_comp(rf_tH, .RenderFeed)
	rf := cast(^engine.RenderFeed)rf_ptr
	engine.type_reset_RenderFeed(rf)
	rf.enabled = true
	rf.camera = vcam.transform_to_ref(cam_a)

	// Initial frame locks onto CamA without blending.
	vcam.vcam_step(0.016)
	cv, _ := engine.render_get_feed_snapshot(engine.MAIN_LANE)
	testing.expect_value(t, cv.position.x, f32(0))

	// Linear 1.0s blend to CamB (still enabled): halfway at dt=0.5 should be x=5.
	vcam.vcam_switch(cam_b, 1.0, .Linear)
	vcam.vcam_step(0.5)
	cv, _ = engine.render_get_feed_snapshot(engine.MAIN_LANE)
	testing.expect(t, abs(cv.position.x - 5.0) < 1e-3, "halfway through 1s linear blend should be at x=5")
	testing.expect(t, c_b.enabled, "vcam_switch should leave Camera.enabled intact")

	// Finish blend; RenderFeed.camera reflects the live camera CamB.
	vcam.vcam_step(0.5)
	cv, _ = engine.render_get_feed_snapshot(engine.MAIN_LANE)
	testing.expect(t, abs(cv.position.x - 10.0) < 1e-3, "completed blend should reach x=10")
	testing.expect(t, engine.render_ref_to_camera(rf.camera) == c_b, "RenderFeed.camera should reflect live active camera")

	// Instant cut back to CamA via duration=0 (without disabling CamB).
	vcam.vcam_switch(cam_a, 0)
	vcam.vcam_step(0.016)
	cv, _ = engine.render_get_feed_snapshot(engine.MAIN_LANE)
	testing.expect_value(t, cv.position.x, f32(0))
	testing.expect(t, c_b.enabled, "CamB remains enabled after switching back to CamA")
}

@(test)
test_vcam_generic_modifier_and_shake_non_destructive :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	_setup(tc)
	context.user_ptr = &tc.uc
	defer _teardown(tc)
	w := engine.ctx_world()
	_ = w

	cam_tH, cam := _make_cam("OrthoCam", {0, 0, 10})
	cam.projection = .Orthographic
	cam.orthographic_size = 5

	// Custom generic modifier that adds +5 to FOV/ortho_size.
	extra_fov :: proc(view: ^engine.Camera_Snapshot, dt: f32, user_data: rawptr) {
		view.orthographic_size += 2.0
	}
	mod_id := vcam.vcam_add_modifier(engine.MAIN_LANE, 10, extra_fov)
	defer vcam.vcam_remove_modifier(mod_id)

	shake: vcam.Camera_Shake
	vcam.camera_shake_init(&shake, engine.MAIN_LANE, 20)
	defer vcam.camera_shake_destroy(&shake)
	vcam.camera_shake_add_trauma(&shake, 1.0)

	vcam.vcam_step(0.05)
	cv, ok := engine.render_get_feed_snapshot(engine.MAIN_LANE)
	testing.expect(t, ok)
	testing.expect_value(t, cv.orthographic_size, f32(7.0))
	testing.expect(t, cv.position.x != 0 || cv.position.y != 0, "shake modifier should offset resolved view")

	// Original Camera Transform and ortho_size must remain completely untouched.
	tr := engine.pool_get(&w.transforms, engine.Handle(cam_tH))
	testing.expect_value(t, tr.position, [3]f32{0, 0, 10})
	testing.expect_value(t, cam.orthographic_size, f32(5))
}

@(test)
test_vcam_follow_deadzone_and_confiner_2d :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	_setup(tc)
	context.user_ptr = &tc.uc
	defer _teardown(tc)
	w := engine.ctx_world()
	_ = w
	engine.canvas_set_game_viewport({1600, 800}) // aspect 2:1

	player := engine.transform_new("Player")
	player_tr := engine.pool_get(&w.transforms, engine.Handle(player))
	player_tr.position = {0.5, 0, 0}

	cam_tH, cam := _make_cam("Cam2D", {0, 0, 10})
	cam.projection = .Orthographic
	cam.orthographic_size = 5 // half_y=5, half_x=10 at aspect 2:1

	_, f_ptr := engine.transform_add_comp(cam_tH, .CameraFollow)
	f := cast(^vcam.CameraFollow)f_ptr
	vcam.type_reset_CameraFollow(f)
	f.enabled = true
	f.target = vcam.transform_to_ref(player)
	f.offset = {0, 0, 10}
	f.damping = {0, 0, 0}
	f.deadzone_size = {1.0, 1.0}

	// Player at x=0.5 is inside deadzone (1.0), so camera stays at x=0.
	vcam.comp_late_update_CameraFollow(0.016, f)
	cam_tr := engine.pool_get(&w.transforms, engine.Handle(cam_tH))
	testing.expect_value(t, cam_tr.position.x, f32(0))

	// Move player far right to x=25 -> follow moves camera to 24, then confiner clamps it.
	player_tr.position.x = 25
	vcam.comp_late_update_CameraFollow(0.016, f)
	testing.expect_value(t, cam_tr.position.x, f32(24))

	_, c_ptr := engine.transform_add_comp(cam_tH, .CameraConfiner)
	conf := cast(^vcam.CameraConfiner)c_ptr
	vcam.type_reset_CameraConfiner(conf)
	conf.enabled = true
	conf.mode = .Rect_2D
	conf.bounds_min = {-20, -10, -50}
	conf.bounds_max = {20, 10, 50}

	// With half_x = 10, max allowed camera X is 20 - 10 = 10.
	vcam.comp_late_update_CameraConfiner(0.016, conf)
	testing.expect_value(t, cam_tr.position.x, f32(10))
}

@(test)
test_vcam_orbit_and_target_group :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	_setup(tc)
	context.user_ptr = &tc.uc
	defer _teardown(tc)
	w := engine.ctx_world()
	_ = w

	a := engine.transform_new("A")
	b := engine.transform_new("B")
	engine.pool_get(&w.transforms, engine.Handle(a)).position = {-4, 0, 0}
	engine.pool_get(&w.transforms, engine.Handle(b)).position = {4, 0, 0}

	grp_tH := engine.transform_new("Group")
	_, gp := engine.transform_add_comp(grp_tH, .CameraTargetGroup)
	g := cast(^vcam.CameraTargetGroup)gp
	vcam.type_reset_CameraTargetGroup(g)
	g.enabled = true
	append(&g.targets, vcam.Camera_Group_Target{target = vcam.transform_to_ref(a), weight = 1, radius = 0})
	append(&g.targets, vcam.Camera_Group_Target{target = vcam.transform_to_ref(b), weight = 1, radius = 0})

	vcam.comp_late_update_CameraTargetGroup(0.016, g)
	grp_pos := engine.pool_get(&w.transforms, engine.Handle(grp_tH)).position
	testing.expect_value(t, grp_pos, [3]f32{0, 0, 0})

	cam_tH, _ := _make_cam("OrbitCam", {0, 0, 0})
	_, op := engine.transform_add_comp(cam_tH, .CameraOrbit)
	orb := cast(^vcam.CameraOrbit)op
	vcam.type_reset_CameraOrbit(orb)
	orb.enabled = true
	orb.target = vcam.transform_to_ref(grp_tH)
	orb.target_offset = {0, 0, 0}
	orb.distance = 10
	orb.yaw_deg = 0
	orb.pitch_deg = 0
	orb.damping = 0

	vcam.comp_late_update_CameraOrbit(0.016, orb)
	pos := engine.pool_get(&w.transforms, engine.Handle(cam_tH)).position
	testing.expect(t, abs(pos.z - 10.0) < 1e-3 && abs(pos.x) < 1e-3, "orbit at yaw=0,pitch=0,dist=10 should sit at (0,0,10)")
}
