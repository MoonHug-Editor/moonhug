package vcam_sample

// Interactive demo for `plugins/vcam` and `plugins/vcam/sequencer`:
// - Hero cube moves along a smooth figure-8 so Follow / Orbit / LookAt are live.
// - Keys:
//   1     : FollowCam (Base layer, smooth 0.6s blend)
//   2     : Toggle OrbitCam (Zone layer; Q/E rotates yaw)
//   3     : Toggle CloseupCam (Action layer)
//   4     : Toggle OverviewCam (Override layer — beats even the Timeline!)
//   T     : Play/restart CutsceneTimeline (TrackCamera crossfade on Timeline layer)
//   Space : Trigger trauma Shake post-view modifier
//   0     : Instant cut to FollowCam (duration = 0)

import "core:math"
import input "moonhug:libs/input"
import "moonhug:libs/log"
import engine "moonhug:packages/engine"
import seq "moonhug:packages/sequencer"
import vcam "moonhug:packages/vcam"

@(component={menu="VCam Sample/VcamDemo", icon="VIDEOCAM"})
@(typ_guid={guid = "6e81a4d2-9c35-4b70-8f12-3a9d5c1e7b44"})
VcamDemo :: struct {
	using base:   engine.CompData `inspect:"-"`,
	hero:         engine.Ref_Local `ref:"Transform"`,
	follow_cam:   engine.Ref_Local `ref:"Transform"`,
	orbit_cam:    engine.Ref_Local `ref:"Transform"`,
	closeup_cam:  engine.Ref_Local `ref:"Transform"`,
	overview_cam: engine.Ref_Local `ref:"Transform"`,
	director:     engine.Ref_Local `ref:"Transform"`,

	_elapsed:     f32 `json:"-" inspect:"-"`,
	_shake:       vcam.Camera_Shake `json:"-" inspect:"-"`,
	_shake_ready: bool `json:"-" inspect:"-"`,
}

type_reset_VcamDemo :: proc(d: ^VcamDemo) {
	d._elapsed = 0
	d._shake_ready = false
}

type_cleanup_VcamDemo :: proc(d: ^VcamDemo) {
	if d._shake_ready {
		vcam.camera_shake_destroy(&d._shake)
		d._shake_ready = false
	}
	engine.comp_zero(d)
}

@(private = "file")
_switch_cam :: proc(ref: engine.Ref_Local, blend: f32) {
	if tH, ok := vcam.ref_to_transform(ref); ok {
		vcam.vcam_switch(tH, blend, .SmoothStep)
	}
}

@(comp_update={component=VcamDemo})
comp_update_VcamDemo :: proc(dt: f32, d: ^VcamDemo) {
	if !d._shake_ready {
		vcam.camera_shake_init(&d._shake, engine.MAIN_LANE, 100)
		d._shake_ready = true
		log.info("[VCam Sample] 1:Follow  2:Orbit(Q/E)  3:Closeup  4:Overview  T:Timeline  Space:Shake  0:Cut")
	}

	d._elapsed += dt
	w := engine.ctx_world()

	// Move Hero along a figure-8 path so Follow / Orbit / LookAt track live motion.
	if hero_tH, ok := vcam.ref_to_transform(d.hero); ok {
		if tr := engine.pool_get(&w.transforms, engine.Handle(hero_tH)); tr != nil {
			t := d._elapsed * 0.7
			tr.position = {math.sin(t) * 4.5, 0.5, math.sin(t * 2.0) * 2.2}
		}
	}

	// Q / E rotates OrbitCam yaw.
	if orbit_tH, ok := vcam.ref_to_transform(d.orbit_cam); ok {
		if _, orb := engine.transform_get_comp(orbit_tH, vcam.CameraOrbit); orb != nil {
			if input.key_down(.Q) do vcam.camera_orbit_rotate(orb, -90 * dt, 0)
			if input.key_down(.E) do vcam.camera_orbit_rotate(orb, 90 * dt, 0)
		}
	}

	if input.key_pressed(._1) do _switch_cam(d.follow_cam, 0.6)
	if input.key_pressed(._2) do _switch_cam(d.orbit_cam, 0.6)
	if input.key_pressed(._3) do _switch_cam(d.closeup_cam, 0.4)
	if input.key_pressed(._4) do _switch_cam(d.overview_cam, 0.35)
	if input.key_pressed(._0) do _switch_cam(d.follow_cam, 0)
	if input.key_pressed(.SPACE) {
		vcam.camera_shake_add_trauma(&d._shake, 0.75)
	}
	if input.key_pressed(.T) {
		if dir_tH, ok := vcam.ref_to_transform(d.director); ok {
			if _, dir := engine.transform_get_comp(dir_tH, seq.PlayableDirector); dir != nil {
				seq.director_stop(dir)
				seq.director_play(dir)
				log.info("[VCam Sample] Playing CutsceneTimeline (6s): Overview -> Closeup -> Orbit")
			}
		}
	}
}
