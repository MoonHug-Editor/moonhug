package navigation_sample

// PointGraph waypoint demo (`nav_point_demo.scene`):
// - Sparse `NavPoint` waypoint network with automatic distance + LOS wall-culling edges
// - Center divider wall blocking direct west <-> east line of sight
// - Mud-tagged shortcut waypoints (tag 2) toggled with `P`
// - Off-mesh `NavLink` jump over the divider wall
// - Toggleable `NavObstacle` gate (`O`) dynamically blocking/unblocking a waypoint
// - Cyan click-to-move agent + Orange patrolling agent
//
// Keys during Simulate:
//   H          : Toggle compact / expanded Help HUD
//   Left-Click : Move Cyan agent to nearest waypoint at clicked ground point
//   P          : Toggle Mud (tag 2) penalty (0 <-> 5)
//   O          : Toggle Gate obstacle on/off

import "core:fmt"
import "core:strings"
import input "moonhug:libs/input"
import "moonhug:libs/log"
import engine "moonhug:packages/engine"
import nav "moonhug:packages/navigation"
import txt "moonhug:packages/text"

@(component={menu="Navigation Sample/NavPointDemo", icon="TRIP_ORIGIN"})
@(typ_guid={guid = "6b9f4e23-1c55-4d82-9f34-7a2b8d5e3f91"})
NavPointDemo :: struct {
	using base:    engine.CompData `inspect:"-"`,
	surface:       engine.Ref_Local `ref:"Transform" decor:header(text="References")`,
	agent_main:    engine.Ref_Local `ref:"Transform"`,
	agent_patrol:  engine.Ref_Local `ref:"Transform"`,
	camera:        engine.Ref_Local `ref:"Transform"`,
	hud_text:      engine.Ref_Local `ref:"Transform"`,
	gate_obstacle: engine.Ref_Local `ref:"Transform"`,

	patrol_step:  int `json:"-" inspect:"-"`,
	hud_expanded: bool `json:"-" inspect:"-"`,
}

type_reset_NavPointDemo :: proc(d: ^NavPointDemo) {
	d.patrol_step = 0
	d.hud_expanded = true
}

@(private = "file")
_pt_get_surface :: proc(d: ^NavPointDemo) -> ^nav.NavSurface {
	if d.surface.handle == {} do return nil
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(d.surface.handle)) do return nil
	_, s := nav.get_comp(engine.Transform_Handle(d.surface.handle), nav.NavSurface)
	return s
}

@(private = "file")
_pt_get_agent :: proc(ref: engine.Ref_Local) -> ^nav.NavAgent {
	if ref.handle == {} do return nil
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(ref.handle)) do return nil
	// Agent may live directly on `ref` or on its prefab root child.
	tH := engine.Transform_Handle(ref.handle)
	if _, a := nav.get_comp(tH, nav.NavAgent); a != nil do return a
	if tr := engine.pool_get(&w.transforms, engine.Handle(tH)); tr != nil {
		for ch in tr.children {
			if _, a := nav.get_comp(engine.Transform_Handle(ch.handle), nav.NavAgent); a != nil do return a
		}
	}
	return nil
}

@(private = "file")
_pt_get_camera :: proc(d: ^NavPointDemo) -> ^engine.Camera {
	if d.camera.handle == {} do return nil
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(d.camera.handle)) do return nil
	_, c := engine.transform_get_comp(engine.Transform_Handle(d.camera.handle), engine.Camera)
	return c
}

POINT_PATROL :: [4][3]f32{
	{-6.0, 0.0, -4.0},
	{ 6.0, 0.0, -4.0},
	{ 6.0, 0.0,  5.0},
	{-6.0, 0.0,  5.0},
}

@(private = "file")
_pt_update_hud :: proc(d: ^NavPointDemo) {
	if d.hud_text.handle == {} do return
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(d.hud_text.handle)) do return
	_, tcomp := engine.transform_get_comp(engine.Transform_Handle(d.hud_text.handle), txt.Text)
	if tcomp == nil do return

	pen: f32 = 0
	if a := _pt_get_agent(d.agent_main); a != nil {
		pen = a.tag_penalties[2]
	}
	gate_on := false
	if d.gate_obstacle.handle != {} && engine.pool_valid(&w.transforms, engine.Handle(d.gate_obstacle.handle)) {
		gate_on = engine.transform_active_in_hierarchy(engine.Transform_Handle(d.gate_obstacle.handle))
	}

	s: string
	if d.hud_expanded {
		s = fmt.tprintf(
			"PointGraph Demo  [H: Compact]\n" +
			"LMB: Move Cyan to nearest NavPoint\n" +
			"P: Mud Penalty = %.0f\n" +
			"O: Gate Obstacle = %s",
			pen,
			"ON" if gate_on else "OFF",
		)
	} else {
		s = "PointGraph Demo  [H: Help]"
	}
	if tcomp.text != s {
		delete(tcomp.text)
		tcomp.text = strings.clone(s)
	}
}

@(comp_awake={component=NavPointDemo})
comp_awake_NavPointDemo :: proc(d: ^NavPointDemo) {
	if d == nil do return
	s := _pt_get_surface(d)
	if s != nil && !s.baked {
		nav.nav_surface_bake(s)
	}
	if a := _pt_get_agent(d.agent_main); a != nil {
		nav.nav_agent_set_tag_penalty(a, 2, 5.0)
	}
	if p := _pt_get_agent(d.agent_patrol); p != nil {
		nav.nav_agent_set_tag_penalty(p, 2, 5.0)
		d.patrol_step = 0
		nav.nav_agent_set_destination(p, POINT_PATROL[0])
	}
	_pt_update_hud(d)
}

@(comp_update={component=NavPointDemo})
comp_update_NavPointDemo :: proc(dt: f32, d: ^NavPointDemo) {
	if d == nil do return
	_ = dt

	if input.key_pressed(.H) {
		d.hud_expanded = !d.hud_expanded
		_pt_update_hud(d)
	}

	if input.key_pressed(.P) {
		if a := _pt_get_agent(d.agent_main); a != nil {
			next_pen: f32 = 0.0 if a.tag_penalties[2] > 0.5 else 5.0
			nav.nav_agent_set_tag_penalty(a, 2, next_pen)
			if p := _pt_get_agent(d.agent_patrol); p != nil {
				nav.nav_agent_set_tag_penalty(p, 2, next_pen)
				nav.nav_agent_repath(p)
			}
			if a.has_destination do nav.nav_agent_repath(a)
			log.infof("[NavPointDemo] Mud (tag 2) penalty = %.0f", next_pen)
			_pt_update_hud(d)
		}
	}

	if input.key_pressed(.O) && d.gate_obstacle.handle != {} {
		w := engine.ctx_world()
		if w != nil && engine.pool_valid(&w.transforms, engine.Handle(d.gate_obstacle.handle)) {
			gtH := engine.Transform_Handle(d.gate_obstacle.handle)
			next_active := !engine.transform_active_in_hierarchy(gtH)
			engine.transform_set_active(gtH, next_active)
			_pt_update_hud(d)
		}
	}

	// Patrol loop for Orange agent.
	if p := _pt_get_agent(d.agent_patrol); p != nil {
		if p.reached_destination || !p.has_destination {
			patrol := POINT_PATROL
			d.patrol_step = (d.patrol_step + 1) % len(patrol)
			nav.nav_agent_set_destination(p, patrol[d.patrol_step])
		}
	}

	// Click ground plane to move Cyan agent to nearest NavPoint.
	if input.mouse_pressed(.Left) {
		cam := _pt_get_camera(d)
		s := _pt_get_surface(d)
		a := _pt_get_agent(d.agent_main)
		if cam != nil && s != nil && s.baked && a != nil {
			vp := input.viewport_size()
			if vp.x > 0 && vp.y > 0 {
				ray := engine.camera_screen_ray(cam, input.mouse_position(), vp)
				if abs(ray.direction.y) > 1e-4 {
					t := -ray.origin.y / ray.direction.y
					if t > 0 {
						hit := ray.origin + ray.direction * t
						if pt, ok := nav.nav_surface_sample_point(s, hit, 12.0, nav.nav_agent_filter(a)); ok {
							nav.nav_agent_set_destination(a, pt)
						}
					}
				}
			}
		}
	}
}
