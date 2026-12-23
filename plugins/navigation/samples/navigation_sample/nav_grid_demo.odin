package navigation_sample

// All-in-one Grid Graph demo (`nav_grid_demo.scene`) with 3 feature zones:
// - Zone 1 (West):   Walls + Mud penalty shortcut + click-to-move agent
// - Zone 2 (Center): 20 agents (10 cyan vs 10 orange) crossing a narrow bottleneck with ORCA
// - Zone 3 (East):   All 4 NavLink kinds (Ladder, Drop, Jump, Teleport) with patrolling agent
//
// Keys during Simulate:
//   H          : Toggle compact / expanded Help HUD
//   Left-Click : Move Zone 1 agent to clicked floor point
//   L          : Toggle Square / Hex layout and re-bake
//   S          : Toggle Raycast Simplify modifier
//   M          : Toggle Smooth modifier
//   P          : Toggle Mud (tag 2) penalty (0 <-> 5)
//   A          : Toggle ORCA avoidance on/off for the 20-agent crowd
//   R          : Reverse the 20-agent crowd destinations

import "core:encoding/uuid"
import "core:fmt"
import "core:math"
import "core:strings"
import input "moonhug:libs/input"
import "moonhug:libs/log"
import engine "moonhug:packages/engine"
import nav "moonhug:packages/navigation"
import txt "moonhug:packages/text"

@(component={menu="Navigation Sample/NavGridDemo", icon="MAP"})
@(typ_guid={guid = "2e7b4c91-6a13-4d58-9f02-7c8e1a5b4d30"})
NavGridDemo :: struct {
	using base:     engine.CompData `inspect:"-"`,
	surface:        engine.Ref_Local `ref:"Transform" decor:header(text="References")`,
	agent_main:     engine.Ref_Local `ref:"Transform"`,
	agent_links:    engine.Ref_Local `ref:"Transform"`,
	camera:          engine.Ref_Local `ref:"Transform"`,
	hud_text:        engine.Ref_Local `ref:"Transform"`,
	gate_obstacle:   engine.Ref_Local `ref:"Transform"`,
	moving_obstacle: engine.Ref_Local `ref:"Transform"`,
	prefab_cyan:     engine.PPtr `ext:"scene" decor:header(text="Zone 2 — Crowd (ORCA)")`,
	prefab_orange:   engine.PPtr `ext:"scene"`,
	crowd_per_side:  i32 `decor:range(1, 15) decor:tooltip(desc="Agents spawned on each side of the narrow central path (10 = 20 total).")`,
	avoidance:       bool `decor:tooltip(desc="Initial ORCA avoidance state (toggle live with A).")`,

	crowd_agents:    [dynamic]engine.Transform_Handle `json:"-" inspect:"-"`,
	crowd_goals_a:   [dynamic][3]f32 `json:"-" inspect:"-"`,
	crowd_goals_b:   [dynamic][3]f32 `json:"-" inspect:"-"`,
	crowd_to_b:      [dynamic]bool `json:"-" inspect:"-"`,
	move_time:       f32 `json:"-" inspect:"-"`,
	links_step:      int `json:"-" inspect:"-"`,
	hud_expanded:    bool `json:"-" inspect:"-"`,
}

type_reset_NavGridDemo :: proc(d: ^NavGridDemo) {
	d.crowd_per_side = 10
	d.avoidance = true
	d.move_time = 0
	d.links_step = 0
	d.hud_expanded = true
}

type_cleanup_NavGridDemo :: proc(d: ^NavGridDemo) {
	delete(d.crowd_agents)
	delete(d.crowd_goals_a)
	delete(d.crowd_goals_b)
	delete(d.crowd_to_b)
	engine.comp_zero(d)
}

@(private = "file")
_get_surface :: proc(d: ^NavGridDemo) -> ^nav.NavSurface {
	if d.surface.handle == {} do return nil
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(d.surface.handle)) do return nil
	_, s := nav.get_comp(engine.Transform_Handle(d.surface.handle), nav.NavSurface)
	return s
}

@(private = "file")
_get_agent_ref :: proc(ref: engine.Ref_Local) -> ^nav.NavAgent {
	if ref.handle == {} do return nil
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(ref.handle)) do return nil
	_, a := nav.get_comp(engine.Transform_Handle(ref.handle), nav.NavAgent)
	return a
}

@(private = "file")
_get_camera :: proc(d: ^NavGridDemo) -> ^engine.Camera {
	if d.camera.handle == {} do return nil
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(d.camera.handle)) do return nil
	_, c := engine.transform_get_comp(engine.Transform_Handle(d.camera.handle), engine.Camera)
	return c
}

@(private = "file")
_spawn_crowd_agent :: proc(
	prefab: engine.PPtr,
	parent: engine.Transform_Handle,
	pos, goal: [3]f32,
	surface: engine.Ref_Local,
	avoidance: bool,
	speed: f32,
) -> engine.Transform_Handle {
	if engine.asset_guid_is_empty(prefab.guid) do return {}
	tH := engine.scene_instantiate_guid(prefab.guid, parent)
	if tH == {} do return {}
	engine.transform_set_world_position(tH, pos)

	if _, ag := nav.get_comp(tH, nav.NavAgent); ag != nil {
		ag.surface = surface
		ag.speed = speed
		ag.avoidance = avoidance
		nav.nav_agent_set_destination(ag, goal)
	}
	return tH
}

// Zone 3 patrol waypoints cycling through Ladder -> Drop -> Jump -> Teleport.
LINKS_PATROL :: [4][3]f32{
	{15.5, 0.0, -6.5}, // East side after Ladder up + Drop down
	{8.5, 0.0, 0.0},   // West side after Jump back across chasm
	{15.5, 0.0, 6.5},  // East side after Teleport through wall
	{8.5, 0.0, -6.5},  // Back to Ladder base
}

@(private = "file")
_refresh_hud :: proc(d: ^NavGridDemo, s: ^nav.NavSurface) {
	if d.hud_text.handle == {} do return
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(d.hud_text.handle)) do return
	hud_tH := engine.Transform_Handle(d.hud_text.handle)
	_, t := txt.get_comp(hud_tH, txt.Text)
	if t == nil do return

	// Resize parent KeysPanel RectTransform to fit compact vs expanded help HUD.
	if tr := engine.pool_get(&w.transforms, engine.Handle(hud_tH)); tr != nil && tr.parent.handle != {} {
		if _, rt := engine.transform_get_comp(engine.Transform_Handle(tr.parent.handle), engine.RectTransform); rt != nil {
			rt.size_delta = {600, 222} if d.hud_expanded else {175, 46}
		}
	}

	msg: string
	if !d.hud_expanded {
		msg = "H  Show Help"
	} else {
		on_off :: proc(on: bool) -> string { return "ON " if on else "off" }
		layout := nav.Grid_Layout.Square
		if s != nil {
			if gcfg, ok_g := s.graph.(nav.NavGraph_Grid); ok_g do layout = gcfg.layout
		}
		simp := s.test_simplify if s != nil else true
		smth := s.test_smooth if s != nil else false
		mud_pen := s.test_penalty_cost if s != nil else f32(5.0)
		mud_tag := s.test_penalty_tag if s != nil else u8(2)
		gate_active := false
		if d.gate_obstacle.handle != {} && engine.pool_valid(&w.transforms, engine.Handle(d.gate_obstacle.handle)) {
			gate_active = engine.transform_active_in_hierarchy(engine.Transform_Handle(d.gate_obstacle.handle))
		}
		gate_lbl := "CLOSED" if gate_active else "OPEN"

		msg = fmt.tprintf(
			"Grid Navigation Demo  (West: Mud & Obstacles | Center: ORCA | East: NavLinks)\n"+
			"H    Hide Help\n"+
			"LMB  Click floor to move Zone 1 agent\n"+
			"L    Grid Layout [%v]\n"+
			"S    Simplify [%s]  |  M  Smooth [%s]\n"+
			"P    Mud Penalty [%.0f] (tag %d)  |  O  Zone 1 Gate [%s]\n"+
			"A    ORCA Avoidance [%s] (%d agents)  |  R  Reverse crowd",
			layout,
			on_off(simp), on_off(smth),
			mud_pen, mud_tag, gate_lbl,
			on_off(d.avoidance), len(d.crowd_agents),
		)
	}
	if msg != t.text {
		delete(t.text)
		t.text = strings.clone(msg)
	}
}

@(private)
_sync_mud_visual_material :: proc(penalty: f32) {
	w := engine.ctx_world()
	if w == nil do return
	mat_str := "c3e60a42-5b73-4d14-a039-4f8c1e6b3d03" if penalty > 0 else "c3e60a42-5b73-4d14-a039-4f8c1e6b3d04"
	guid, gerr := uuid.read(mat_str)
	if gerr != nil do return
	target := engine.PPtr{guid = engine.Asset_GUID(guid)}

	it := engine.pool_iterator(&w.transforms)
	for tr, h in engine.pool_next(&it) {
		if tr.name != "Mud_Visual" do continue
		if _, mr := engine.transform_get_comp(engine.Transform_Handle(h), engine.MeshRenderer); mr != nil {
			if len(mr.materials) == 0 {
				append(&mr.materials, target)
			} else if mr.materials[0].guid != target.guid {
				mr.materials[0] = target
			}
		}
	}
}

@(comp_awake={component=NavGridDemo})
comp_awake_NavGridDemo :: proc(d: ^NavGridDemo) {
	s := _get_surface(d)
	if s != nil && !s.baked {
		nav.nav_surface_bake(s)
	}

	// Zone 1: Mud & Pathfinding agent
	if a := _get_agent_ref(d.agent_main); a != nil && s != nil {
		nav.nav_agent_set_tag_penalty(a, s.test_penalty_tag, s.test_penalty_cost)
		a.simplify_path = s.test_simplify
		a.smooth_path = s.test_smooth
		nav.nav_agent_set_destination(a, s.test_end)
	}

	// Zone 3: NavLinks patrol agent
	if al := _get_agent_ref(d.agent_links); al != nil {
		d.links_step = 0
		nav.nav_agent_set_destination(al, LINKS_PATROL[0])
	}

	// Zone 2: 20-agent narrow-path ORCA crowd (10 north vs 10 south)
	n := int(clamp(d.crowd_per_side, 1, 15))
	cols := 5
	for i in 0 ..< n {
		row := i / cols
		col := i % cols
		x := (f32(col) - f32(cols - 1) * 0.5) * 1.45
		z_north := -6.2 - f32(row) * 1.6
		z_south := 6.2 + f32(row) * 1.6
		spd_n := 3.4 + f32(i % 3) * 0.3
		spd_s := 3.3 + f32((i + 1) % 3) * 0.3

		p_n := [3]f32{x, 0, z_north}
		g_n := [3]f32{-x, 0, z_south}
		if a_n := _spawn_crowd_agent(d.prefab_cyan, engine.Transform_Handle(d.owner), p_n, g_n, d.surface, d.avoidance, spd_n); a_n != {} {
			append(&d.crowd_agents, a_n)
			append(&d.crowd_goals_a, p_n)
			append(&d.crowd_goals_b, g_n)
			append(&d.crowd_to_b, true)
		}

		p_s := [3]f32{x, 0, z_south}
		g_s := [3]f32{-x, 0, z_north}
		if a_s := _spawn_crowd_agent(d.prefab_orange, engine.Transform_Handle(d.owner), p_s, g_s, d.surface, d.avoidance, spd_s); a_s != {} {
			append(&d.crowd_agents, a_s)
			append(&d.crowd_goals_a, p_s)
			append(&d.crowd_goals_b, g_s)
			append(&d.crowd_to_b, true)
		}
	}
}

@(comp_update={component=NavGridDemo})
comp_update_NavGridDemo :: proc(dt: f32, d: ^NavGridDemo) {
	s := _get_surface(d)
	if s == nil do return
	a := _get_agent_ref(d.agent_main)

	// Zone 1: Oscillate the moving NavObstacle along Z.
	if d.moving_obstacle.handle != {} {
		if w := engine.ctx_world(); w != nil && engine.pool_valid(&w.transforms, engine.Handle(d.moving_obstacle.handle)) {
			d.move_time += dt
			mtH := engine.Transform_Handle(d.moving_obstacle.handle)
			pos := engine.transform_world(mtH).position
			pos.z = math.sin(d.move_time * 0.9) * 5.0
			engine.transform_set_world_position(mtH, pos)
		}
	}

	// Zone 2: Keep the 20 crowd agents shuttling back and forth continuously.
	for tH, i in d.crowd_agents {
		if _, ca := nav.get_comp(tH, nav.NavAgent); ca != nil && ca.reached_destination {
			d.crowd_to_b[i] = !d.crowd_to_b[i]
			target := d.crowd_goals_b[i] if d.crowd_to_b[i] else d.crowd_goals_a[i]
			nav.nav_agent_set_destination(ca, target)
		}
	}

	// Zone 3: Advance patrol loop whenever the links agent reaches its current waypoint.
	if al := _get_agent_ref(d.agent_links); al != nil && al.reached_destination {
		patrol := LINKS_PATROL
		d.links_step = (d.links_step + 1) % len(patrol)
		nav.nav_agent_set_destination(al, patrol[d.links_step])
	}

	// Left-click to command Zone 1 agent to walk to the clicked floor point.
	if a != nil && input.mouse_pressed(.Left) {
		if cam := _get_camera(d); cam != nil {
			vp := input.viewport_size()
			if vp.x > 0 && vp.y > 0 {
				ray := engine.camera_screen_ray(cam, input.mouse_position(), vp)
				surface_y := engine.transform_world(engine.Transform_Handle(s.owner)).position.y
				if abs(ray.direction.y) > 1e-5 {
					t := (surface_y - ray.origin.y) / ray.direction.y
					if t > 0 {
						hit := ray.origin + ray.direction * t
						s.test_end = hit
						nav.nav_agent_set_destination(a, hit)
					}
				}
			}
		}
	}

	if input.key_pressed(.H) {
		d.hud_expanded = !d.hud_expanded
	}
	if input.key_pressed(.L) {
		if gcfg, ok_g := &s.graph.(nav.NavGraph_Grid); ok_g {
			gcfg.layout = .Hex if gcfg.layout == .Square else .Square
			nav.nav_surface_bake(s)
			if a != nil && a.has_destination do nav.nav_agent_repath(a)
			if al := _get_agent_ref(d.agent_links); al != nil && al.has_destination do nav.nav_agent_repath(al)
			for tH in d.crowd_agents {
				if _, ca := nav.get_comp(tH, nav.NavAgent); ca != nil && ca.has_destination {
					nav.nav_agent_repath(ca)
				}
			}
			log.infof("[Nav Sample] Layout -> %v", gcfg.layout)
		}
	}
	if input.key_pressed(.S) {
		s.test_simplify = !s.test_simplify
		if a != nil {
			a.simplify_path = s.test_simplify
			if a.has_destination do nav.nav_agent_repath(a)
		}
		log.infof("[Nav Sample] Simplify -> %v", s.test_simplify)
	}
	if input.key_pressed(.M) {
		s.test_smooth = !s.test_smooth
		if a != nil {
			a.smooth_path = s.test_smooth
			if a.has_destination do nav.nav_agent_repath(a)
		}
		log.infof("[Nav Sample] Smooth -> %v", s.test_smooth)
	}
	if input.key_pressed(.P) {
		s.test_penalty_cost = 0 if s.test_penalty_cost > 0 else 5.0
		if a != nil {
			nav.nav_agent_set_tag_penalty(a, s.test_penalty_tag, s.test_penalty_cost)
			if a.has_destination do nav.nav_agent_repath(a)
		}
		log.infof("[Nav Sample] Mud (tag %d) penalty -> %.1f", s.test_penalty_tag, s.test_penalty_cost)
	}
	if input.key_pressed(.O) && d.gate_obstacle.handle != {} {
		if w := engine.ctx_world(); w != nil && engine.pool_valid(&w.transforms, engine.Handle(d.gate_obstacle.handle)) {
			gtH := engine.Transform_Handle(d.gate_obstacle.handle)
			next_active := !engine.transform_active_in_hierarchy(gtH)
			engine.transform_set_active(gtH, next_active)
			log.infof("[Nav Sample] Zone 1 Gate -> %s", "CLOSED" if next_active else "OPEN")
		}
	}
	if input.key_pressed(.A) {
		d.avoidance = !d.avoidance
		for tH in d.crowd_agents {
			if _, ca := nav.get_comp(tH, nav.NavAgent); ca != nil {
				ca.avoidance = d.avoidance
			}
		}
		log.infof("[Nav Sample] ORCA avoidance -> %v", d.avoidance)
	}
	if input.key_pressed(.R) {
		for tH, i in d.crowd_agents {
			if _, ca := nav.get_comp(tH, nav.NavAgent); ca != nil {
				d.crowd_to_b[i] = !d.crowd_to_b[i]
				target := d.crowd_goals_b[i] if d.crowd_to_b[i] else d.crowd_goals_a[i]
				nav.nav_agent_set_destination(ca, target)
			}
		}
		log.infof("[Nav Sample] Reversed 20-agent crowd")
	}

	_sync_mud_visual_material(s.test_penalty_cost)
	_refresh_hud(d, s)
}
