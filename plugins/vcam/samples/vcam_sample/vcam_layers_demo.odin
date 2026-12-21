package vcam_sample

// Interactive demo for data-driven `CameraLayer` + `CameraLayerManager`:
// - Zero `vcam_set` / `vcam_switch` calls! All switching is driven strictly by
//   enabling/disabling `CameraLayer` components and changing `CameraLayer.priority`.
// - All 5 `Camera` components remain enabled the whole time.
// - Keys:
//   1 : Toggle RoomZoneCam   (Zone, priority 0 or 5)
//   2 : Toggle AlcoveZoneCam (Zone, priority 1 — beats RoomZoneCam at prio 0)
//   P : Toggle RoomZoneCam priority (0 <-> 5) to test within-layer priority
//   3 : Toggle ActionAimCam  (Action — beats any Zone camera)
//   4 : Toggle OverrideTopCam (Override — beats even the Timeline!)
//   T : Play/restart CutsceneTimeline (Timeline — beats Base/Zone/Action)

import "core:fmt"
import "core:math"
import "core:strings"
import input "moonhug:libs/input"
import "moonhug:libs/log"
import engine "moonhug:packages/engine"
import seq "moonhug:packages/sequencer"
import txt "moonhug:packages/text"
import vcam "moonhug:packages/vcam"

@(component={menu="VCam Sample/VcamLayersDemo", icon="VIDEOCAM"})
@(typ_guid={guid = "9f4a2d71-5c83-4e19-a064-2b7e5f9c1d38"})
VcamLayersDemo :: struct {
	using base:    engine.CompData `inspect:"-"`,
	hero:          engine.Ref_Local `ref:"Transform"`,
	base_cam:      engine.Ref_Local `ref:"Transform"`,
	room_cam:      engine.Ref_Local `ref:"Transform"`,
	alcove_cam:    engine.Ref_Local `ref:"Transform"`,
	action_cam:    engine.Ref_Local `ref:"Transform"`,
	override_cam:  engine.Ref_Local `ref:"Transform"`,
	director:      engine.Ref_Local `ref:"Transform"`,
	hud_text:      engine.Ref_Local `ref:"Transform"`,

	_elapsed:      f32 `json:"-" inspect:"-"`,
}

type_reset_VcamLayersDemo :: proc(d: ^VcamLayersDemo) {
	d._elapsed = 0
}

type_cleanup_VcamLayersDemo :: proc(d: ^VcamLayersDemo) {
	engine.comp_zero(d)
}

@(private = "file")
_get_layer :: proc(ref: engine.Ref_Local) -> ^vcam.CameraLayer {
	tH, ok := vcam.ref_to_transform(ref)
	if !ok do return nil
	_, cl := engine.transform_get_comp(tH, vcam.CameraLayer)
	return cl
}

@(private = "file")
_toggle_layer :: proc(ref: engine.Ref_Local) -> bool {
	cl := _get_layer(ref)
	if cl == nil do return false
	cl.enabled = !cl.enabled
	return cl.enabled
}

@(private = "file")
_refresh_layers_hud :: proc(d: ^VcamLayersDemo) {
	hud_tH, ok := vcam.ref_to_transform(d.hud_text)
	if !ok do return
	_, t := engine.transform_get_comp(hud_tH, txt.Text)
	if t == nil do return

	tag :: proc(on: bool) -> string { return "ON " if on else "off" }

	base_cl := _get_layer(d.base_cam)
	room_cl := _get_layer(d.room_cam)
	alcove_cl := _get_layer(d.alcove_cam)
	action_cl := _get_layer(d.action_cam)
	ov_cl := _get_layer(d.override_cam)

	base_on := base_cl != nil && base_cl.enabled
	base_layer := base_cl.layer if base_cl != nil else vcam.Camera_Layer.Base
	base_prio := base_cl.priority if base_cl != nil else i8(0)

	room_on := room_cl != nil && room_cl.enabled
	room_layer := room_cl.layer if room_cl != nil else vcam.Camera_Layer.Zone
	room_prio := room_cl.priority if room_cl != nil else i8(0)

	alcove_on := alcove_cl != nil && alcove_cl.enabled
	alcove_layer := alcove_cl.layer if alcove_cl != nil else vcam.Camera_Layer.Zone
	alcove_prio := alcove_cl.priority if alcove_cl != nil else i8(1)

	action_on := action_cl != nil && action_cl.enabled
	action_layer := action_cl.layer if action_cl != nil else vcam.Camera_Layer.Action
	action_prio := action_cl.priority if action_cl != nil else i8(0)

	ov_on := ov_cl != nil && ov_cl.enabled
	ov_layer := ov_cl.layer if ov_cl != nil else vcam.Camera_Layer.Override
	ov_prio := ov_cl.priority if ov_cl != nil else i8(0)

	tl_line := "T  Play Timeline (Timeline layer)"
	if dir_tH, has_dir := vcam.ref_to_transform(d.director); has_dir {
		if _, dir := engine.transform_get_comp(dir_tH, seq.PlayableDirector); dir != nil && dir.playing {
			tl_line = fmt.tprintf("T  Timeline [PLAY %.1fs / %.1fs]", dir.time, dir.duration)
		}
	}

	msg := fmt.tprintf(
		"CameraLayer Demo (zero vcam_set calls)\n"+
		"BaseFollowCam [%s]  (%v, prio %d)\n"+
		"1  RoomZoneCam   [%s]  (%v, prio %d)  |  P  Flip prio (0 <-> 5)\n"+
		"2  AlcoveZoneCam [%s]  (%v, prio %d)\n"+
		"3  ActionAimCam  [%s]  (%v, prio %d)\n"+
		"4  OverrideCam   [%s]  (%v, prio %d)\n"+
		"%s",
		tag(base_on), base_layer, base_prio,
		tag(room_on), room_layer, room_prio,
		tag(alcove_on), alcove_layer, alcove_prio,
		tag(action_on), action_layer, action_prio,
		tag(ov_on), ov_layer, ov_prio,
		tl_line,
	)
	if msg != t.text {
		delete(t.text)
		t.text = strings.clone(msg)
	}
}

@(comp_update={component=VcamLayersDemo})
comp_update_VcamLayersDemo :: proc(dt: f32, d: ^VcamLayersDemo) {
	if d._elapsed == 0 {
		log.info("[VCam Layers Demo] 1:RoomZone  2:AlcoveZone  P:FlipRoomPrio(0<->5)  3:Action  4:Override  T:Timeline")
	}

	d._elapsed += dt
	w := engine.ctx_world()

	// Move Hero along a figure-8 path so Follow / LookAt track live motion.
	if hero_tH, ok := vcam.ref_to_transform(d.hero); ok {
		if tr := engine.pool_get(&w.transforms, engine.Handle(hero_tH)); tr != nil {
			t := d._elapsed * 0.7
			tr.position = {math.sin(t) * 4.5, 0.5, math.sin(t * 2.0) * 2.2}
		}
	}

	if input.key_pressed(._1) do _toggle_layer(d.room_cam)
	if input.key_pressed(._2) do _toggle_layer(d.alcove_cam)
	if input.key_pressed(.P) {
		if cl := _get_layer(d.room_cam); cl != nil {
			cl.priority = 5 if cl.priority == 0 else 0
		}
	}
	if input.key_pressed(._3) do _toggle_layer(d.action_cam)
	if input.key_pressed(._4) do _toggle_layer(d.override_cam)
	if input.key_pressed(.T) {
		if dir_tH, ok := vcam.ref_to_transform(d.director); ok {
			if _, dir := engine.transform_get_comp(dir_tH, seq.PlayableDirector); dir != nil {
				seq.director_stop(dir)
				seq.director_play(dir)
			}
		}
	}

	// Re-check every frame so live Inspector edits & timeline elapsed time update immediately.
	_refresh_layers_hud(d)
}
