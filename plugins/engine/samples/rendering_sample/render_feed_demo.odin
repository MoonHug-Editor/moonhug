package rendering_sample

// Interactive timed showcase for `engine.RenderFeed`:
// - Cycles through `Render_Feed_Clear` modes (`Skybox`, `Color`, `Depth`, `None`),
//   stacking `order`, and `render_layer_mask` every `step_duration` seconds.
// - Set `manual = true` in the Inspector (or press M) to freeze auto-cycling
//   and tweak `MainFeed` / `OverlayFeed` freely in the Inspector.
// - Direct hotkeys: 1-4 (Overlay clear), Q/W (Main clear), O (Overlay on/off),
//   E (swap order), N (next auto step).

import "core:fmt"
import "core:math"
import "core:strings"
import input "moonhug:libs/input"
import "moonhug:libs/log"
import engine "moonhug:packages/engine"
import txt "moonhug:packages/text"

@(component={menu="Rendering Sample/RenderFeedDemo", icon="VIEW_QUILT"})
@(typ_guid={guid = "4c7e1a90-8b2d-4f63-91a5-6e3d2b8f0c41"})
RenderFeedDemo :: struct {
	using base:      engine.CompData `inspect:"-"`,
	// Pause automatic cycling so you can tweak MainFeed / OverlayFeed in the Inspector.
	manual:          bool `decor:tooltip(desc="Stop automatic cycling so you can tweak RenderFeed fields live in the Inspector (shortcut: M).")`,
	// Seconds per showcase step in auto mode.
	step_duration:   f32 `decor:min(0.5) decor:tooltip(desc="Seconds spent on each showcase step before advancing.")`,
	// Optional Render_Layers asset activated while this demo runs (so "Overlay" and "HUD" show in the Inspector).
	render_layers:   engine.Asset_GUID `ref:"Render_Layers"`,
	main_feed:       engine.Ref_Local `ref:"Transform"`,
	overlay_feed:    engine.Ref_Local `ref:"Transform"`,
	world_cube:      engine.Ref_Local `ref:"Transform"`,
	overlay_cube:    engine.Ref_Local `ref:"Transform"`,
	hud_text:        engine.Ref_Local `ref:"Transform"`,

	_elapsed:        f32 `json:"-" inspect:"-"`,
	_step_timer:     f32 `json:"-" inspect:"-"`,
	_step:           int `json:"-" inspect:"-"`,
	_started:        bool `json:"-" inspect:"-"`,
	_layers_swapped: bool `json:"-" inspect:"-"`,
	_prev_layers:    engine.Asset_GUID `json:"-" inspect:"-"`,
}

type_reset_RenderFeedDemo :: proc(d: ^RenderFeedDemo) {
	d.manual = false
	d.step_duration = 3.5
	d._elapsed = 0
	d._step_timer = 0
	d._step = 0
	d._started = false
	d._layers_swapped = false
	d._prev_layers = {}
}

type_cleanup_RenderFeedDemo :: proc(d: ^RenderFeedDemo) {
	if d._layers_swapped {
		engine.layers_settings.render_layers = d._prev_layers
		engine.layers_sync()
		d._layers_swapped = false
	}
	engine.comp_zero(d)
}

@(private = "file")
_RF_STEP_COUNT :: 6

@(private = "file")
_ref_to_transform :: proc(r: engine.Ref_Local) -> (engine.Transform_Handle, bool) {
	if r.handle == {} do return {}, false
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(r.handle)) do return {}, false
	return engine.Transform_Handle(r.handle), true
}

@(private = "file")
_get_feed :: proc(ref: engine.Ref_Local) -> ^engine.RenderFeed {
	tH, ok := _ref_to_transform(ref)
	if !ok do return nil
	_, rf := engine.transform_get_comp(tH, engine.RenderFeed)
	return rf
}

@(private = "file")
_apply_step :: proc(d: ^RenderFeedDemo, step: int) {
	main_rf := _get_feed(d.main_feed)
	ov_rf := _get_feed(d.overlay_feed)
	if main_rf == nil || ov_rf == nil do return

	main_rf.enabled = true
	main_rf.order = 0
	main_rf.render_layer_mask = 1 // Default layer only
	ov_rf.order = 10
	ov_rf.render_layer_mask = 2   // Overlay layer only

	switch step % _RF_STEP_COUNT {
	case 0: // Skybox + Depth overlay (FPS weapon / 3D HUD over wall)
		main_rf.clear = .Skybox
		main_rf.clear_color = {0.10, 0.16, 0.24, 1.0}
		ov_rf.enabled = true
		ov_rf.clear = .Depth
		ov_rf.clear_color = {0.18, 0.08, 0.24, 1.0}
	case 1: // Skybox + None overlay (depth preserved -> beacon occluded behind wall!)
		main_rf.clear = .Skybox
		ov_rf.enabled = true
		ov_rf.clear = .None
	case 2: // Solid Color on Main (no skybox, IBL still lights cubes) + Depth overlay
		main_rf.clear = .Color
		main_rf.clear_color = {0.06, 0.18, 0.22, 1.0}
		ov_rf.enabled = true
		ov_rf.clear = .Depth
	case 3: // Overlay clears to solid Color (wipes world behind it)
		main_rf.clear = .Skybox
		ov_rf.enabled = true
		ov_rf.clear = .Color
		ov_rf.clear_color = {0.20, 0.07, 0.22, 1.0}
	case 4: // Overlay clears to Skybox (wipes world with skybox, draws only Overlay layer)
		main_rf.clear = .Color
		main_rf.clear_color = {0.06, 0.18, 0.22, 1.0}
		ov_rf.enabled = true
		ov_rf.clear = .Skybox
	case 5: // Overlay disabled (MainFeed only)
		main_rf.clear = .Skybox
		ov_rf.enabled = false
	}
}

@(private = "file")
_step_note :: proc(step: int) -> string {
	switch step % _RF_STEP_COUNT {
	case 0: return "Overlay Clear=Depth: red beacon draws OVER the wall (FPS weapon / 3D HUD)"
	case 1: return "Overlay Clear=None: depth kept from Main -> beacon is OCCLUDED behind the wall"
	case 2: return "Main Clear=Color: solid teal bg (no skybox, IBL still active) + Depth overlay"
	case 3: return "Overlay Clear=Color: wipes screen to purple, draws only Overlay layer"
	case 4: return "Overlay Clear=Skybox: replaces screen with skybox + only Overlay layer"
	case 5: return "Overlay disabled: only MainFeed (Default layer) renders"
	}
	return ""
}

@(private = "file")
_refresh_rf_hud :: proc(d: ^RenderFeedDemo) {
	hud_tH, ok := _ref_to_transform(d.hud_text)
	if !ok do return
	_, t := engine.transform_get_comp(hud_tH, txt.Text)
	if t == nil do return

	main_rf := _get_feed(d.main_feed)
	ov_rf := _get_feed(d.overlay_feed)

	mode_str := "MANUAL (tweak MainFeed / OverlayFeed in Inspector)" if d.manual else fmt.tprintf(
		"AUTO step %d/%d (%.1fs / %.1fs)",
		(d._step % _RF_STEP_COUNT) + 1, _RF_STEP_COUNT, d._step_timer, max(d.step_duration, 0.5),
	)

	m_en := "ON " if (main_rf != nil && main_rf.enabled) else "off"
	m_clr := main_rf.clear if main_rf != nil else engine.Render_Feed_Clear.Skybox
	m_ord := main_rf.order if main_rf != nil else i32(0)

	o_en := "ON " if (ov_rf != nil && ov_rf.enabled) else "off"
	o_clr := ov_rf.clear if ov_rf != nil else engine.Render_Feed_Clear.Depth
	o_ord := ov_rf.order if ov_rf != nil else i32(10)

	note := "Use hotkeys below or tweak MainFeed / OverlayFeed in Inspector" if d.manual else _step_note(d._step)

	msg := fmt.tprintf(
		"RenderFeed Demo  |  %s\n"+
		"MainFeed    [%s]  clear=%v  order=%d  (layer: Default)\n"+
		"OverlayFeed [%s]  clear=%v  order=%d  (layer: Overlay)\n"+
		"HudFeed     [ON ]  clear=Depth  order=100  (layer: HUD)\n"+
		"%s\n"+
		"M  Auto/Manual  |  N  Next Auto  |  O  Toggle Overlay  |  E  Swap Order\n"+
		"Overlay clear:  1 Skybox  2 Color  3 Depth  4 None   |   Main clear:  Q Skybox  W Color",
		mode_str,
		m_en, m_clr, m_ord,
		o_en, o_clr, o_ord,
		note,
	)
	if msg != t.text {
		delete(t.text)
		t.text = strings.clone(msg)
	}
}

@(comp_update={component=RenderFeedDemo})
comp_update_RenderFeedDemo :: proc(dt: f32, d: ^RenderFeedDemo) {
	if !d._started {
		d._started = true
		if d.render_layers != {} {
			engine.layers_settings_ensure_loaded()
			d._prev_layers = engine.layers_settings.render_layers
			engine.layers_settings.render_layers = d.render_layers
			engine.layers_sync()
			d._layers_swapped = true
		}
		if !d.manual {
			_apply_step(d, d._step)
		}
		log.info("[RenderFeed Demo] M:Auto/Manual  N:Next  1-4:OverlayClear  Q/W:MainClear  O:ToggleOverlay  E:SwapOrder")
	}

	d._elapsed += dt
	w := engine.ctx_world()

	// Gently bob/sway the world cube and overlay beacon so depth occlusion behind the wall is vivid.
	if wc_tH, ok := _ref_to_transform(d.world_cube); ok {
		if tr := engine.pool_get(&w.transforms, engine.Handle(wc_tH)); tr != nil {
			tr.position = {-2.2, 1.2 + math.sin(d._elapsed * 1.8) * 0.35, 0.5}
		}
	}
	if oc_tH, ok := _ref_to_transform(d.overlay_cube); ok {
		if tr := engine.pool_get(&w.transforms, engine.Handle(oc_tH)); tr != nil {
			// Moves back and forth BEHIND WorldWall (which sits at z=2.0, x in [-1.6..1.6]).
			tr.position = {math.sin(d._elapsed * 1.2) * 2.4, 1.4, -0.5}
		}
	}

	if input.key_pressed(.M) {
		d.manual = !d.manual
	}
	if input.key_pressed(.N) {
		d._step = (d._step + 1) % _RF_STEP_COUNT
		d._step_timer = 0
		_apply_step(d, d._step)
	}

	// Direct per-setting hotkeys (automatically switch to manual so auto doesn't overwrite them).
	main_rf := _get_feed(d.main_feed)
	ov_rf := _get_feed(d.overlay_feed)
	if ov_rf != nil {
		if input.key_pressed(._1) { d.manual = true; ov_rf.enabled = true; ov_rf.clear = .Skybox }
		if input.key_pressed(._2) { d.manual = true; ov_rf.enabled = true; ov_rf.clear = .Color }
		if input.key_pressed(._3) { d.manual = true; ov_rf.enabled = true; ov_rf.clear = .Depth }
		if input.key_pressed(._4) { d.manual = true; ov_rf.enabled = true; ov_rf.clear = .None }
		if input.key_pressed(.O)  { d.manual = true; ov_rf.enabled = !ov_rf.enabled }
	}
	if main_rf != nil {
		if input.key_pressed(.Q) { d.manual = true; main_rf.clear = .Skybox }
		if input.key_pressed(.W) { d.manual = true; main_rf.clear = .Color }
	}
	if main_rf != nil && ov_rf != nil && input.key_pressed(.E) {
		d.manual = true
		main_rf.order, ov_rf.order = ov_rf.order, main_rf.order
	}

	if !d.manual {
		dur := max(d.step_duration, 0.5)
		d._step_timer += dt
		if d._step_timer >= dur {
			d._step_timer -= dur
			d._step = (d._step + 1) % _RF_STEP_COUNT
			_apply_step(d, d._step)
		}
	}

	_refresh_rf_hud(d)
}
