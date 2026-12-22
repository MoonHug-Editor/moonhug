package navigation_sample

// 3D Tiled Recast NavMesh demo (`nav_recast_demo.scene`):
// - True multi-level 3D geometry: ground floor + sloped ramp + overpass bridge (walkable over AND under)
// - Multi-tile Recast NavMesh (3x3 tiles with cross-tile portals)
// - Ground-only Mud `NavModifierVolume` (tag 2) underneath the bridge
// - Off-mesh `NavLink`s (Drop from bridge + Ladder back up)
// - Cyan click-to-move agent (3D raycast directly against Recast NavMesh polygons)
// - Orange patrolling agent cycling up the ramp, across the bridge, down the Drop link, and under the bridge
//
// Keys during Simulate:
//   H          : Toggle compact / expanded Help HUD
//   Left-Click : Move Cyan agent to clicked 3D surface (ground, ramp, or bridge)
//   1 / 2 / 3  : Send Cyan agent to West Ground / Upper Bridge / East Ground
//   P          : Toggle Mud (tag 2) penalty (0 <-> 5)

import "core:fmt"
import "core:strings"
import input "moonhug:libs/input"
import "moonhug:libs/log"
import engine "moonhug:packages/engine"
import nav "moonhug:packages/navigation"
import rc "moonhug:packages/navigation/recast"
import txt "moonhug:packages/text"

@(component={menu="Navigation Sample/NavRecastDemo", icon="MAP"})
@(typ_guid={guid = "5a8e3d12-9b44-4c71-8e23-6f1a9c4d2e80"})
NavRecastDemo :: struct {
	using base:   engine.CompData `inspect:"-"`,
	surface:      engine.Ref_Local `ref:"Transform" decor:header(text="References")`,
	agent_main:   engine.Ref_Local `ref:"Transform"`,
	agent_patrol: engine.Ref_Local `ref:"Transform"`,
	camera:       engine.Ref_Local `ref:"Transform"`,
	hud_text:     engine.Ref_Local `ref:"Transform"`,

	patrol_step:  int `json:"-" inspect:"-"`,
	hud_expanded: bool `json:"-" inspect:"-"`,
}

type_reset_NavRecastDemo :: proc(d: ^NavRecastDemo) {
	d.patrol_step = 0
	d.hud_expanded = true
}

@(private = "file")
_rc_get_surface :: proc(d: ^NavRecastDemo) -> ^nav.NavSurface {
	if d.surface.handle == {} do return nil
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(d.surface.handle)) do return nil
	_, s := nav.get_comp(engine.Transform_Handle(d.surface.handle), nav.NavSurface)
	return s
}

@(private = "file")
_rc_get_agent :: proc(ref: engine.Ref_Local) -> ^nav.NavAgent {
	if ref.handle == {} do return nil
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(ref.handle)) do return nil
	_, a := nav.get_comp(engine.Transform_Handle(ref.handle), nav.NavAgent)
	return a
}

@(private = "file")
_rc_get_camera :: proc(d: ^NavRecastDemo) -> ^engine.Camera {
	if d.camera.handle == {} do return nil
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(d.camera.handle)) do return nil
	_, c := engine.transform_get_comp(engine.Transform_Handle(d.camera.handle), engine.Camera)
	return c
}

// Moller-Trumbore ray-triangle intersection against all baked Recast NavMesh polygons.
@(private = "file")
_raycast_navmesh :: proc(nm: ^rc.Nav_Mesh, origin, dir: [3]f32) -> (hit: [3]f32, ok: bool) {
	h, _, hok := rc.nav_mesh_raycast(nm, origin, dir)
	return h, hok
}

RECAST_PATROL :: [4][3]f32{
	{5.5, 3.0, 0.0},   // Up the ramp onto the upper bridge
	{9.5, 0.0, 0.0},   // Drop NavLink off the east end of the bridge
	{-9.5, 0.0, 5.5},  // Walk underneath the bridge back to west ground
	{-9.5, 0.0, 0.0},  // Line up with the ramp again
}

@(private = "file")
_rc_refresh_hud :: proc(d: ^NavRecastDemo, s: ^nav.NavSurface) {
	if d.hud_text.handle == {} do return
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(d.hud_text.handle)) do return
	hud_tH := engine.Transform_Handle(d.hud_text.handle)
	_, t := txt.get_comp(hud_tH, txt.Text)
	if t == nil do return

	if tr := engine.pool_get(&w.transforms, engine.Handle(hud_tH)); tr != nil && tr.parent.handle != {} {
		if _, rt := engine.transform_get_comp(engine.Transform_Handle(tr.parent.handle), engine.RectTransform); rt != nil {
			rt.size_delta = {580, 174} if d.hud_expanded else {175, 46}
		}
	}

	msg: string
	if !d.hud_expanded {
		msg = "H  Show Help"
	} else {
		tiles_x := s.navmesh.tiles_x if s != nil else i32(0)
		tiles_z := s.navmesh.tiles_z if s != nil else i32(0)
		polys := rc.nav_mesh_poly_count(&s.navmesh) if s != nil else 0
		mud_pen := s.test_penalty_cost if s != nil else f32(5.0)
		mud_tag := s.test_penalty_tag if s != nil else u8(2)

		msg = fmt.tprintf(
			"3D Recast NavMesh Demo  (%dx%d tiles, %d polys)\n"+
			"H        Hide Help\n"+
			"LMB      Click ground, ramp, or bridge to move Cyan agent\n"+
			"1/2/3    Send Cyan agent to West / Bridge / East\n"+
			"P        Ground Mud Penalty [%.0f] (tag %d)\n"+
			"Orange   Patrols ramp -> bridge -> Drop link -> under bridge",
			tiles_x, tiles_z, polys,
			mud_pen, mud_tag,
		)
	}
	if msg != t.text {
		delete(t.text)
		t.text = strings.clone(msg)
	}
}

@(comp_awake={component=NavRecastDemo})
comp_awake_NavRecastDemo :: proc(d: ^NavRecastDemo) {
	s := _rc_get_surface(d)
	if s != nil && !s.baked {
		nav.nav_surface_bake(s)
	}

	if a := _rc_get_agent(d.agent_main); a != nil && s != nil {
		nav.nav_agent_set_tag_penalty(a, s.test_penalty_tag, s.test_penalty_cost)
		nav.nav_agent_set_destination(a, s.test_end)
	}
	if ap := _rc_get_agent(d.agent_patrol); ap != nil && s != nil {
		nav.nav_agent_set_tag_penalty(ap, s.test_penalty_tag, s.test_penalty_cost)
		d.patrol_step = 0
		nav.nav_agent_set_destination(ap, RECAST_PATROL[0])
	}
}

@(comp_update={component=NavRecastDemo})
comp_update_NavRecastDemo :: proc(dt: f32, d: ^NavRecastDemo) {
	_ = dt
	s := _rc_get_surface(d)
	if s == nil do return
	a := _rc_get_agent(d.agent_main)

	if ap := _rc_get_agent(d.agent_patrol); ap != nil && ap.reached_destination {
		patrol := RECAST_PATROL
		d.patrol_step = (d.patrol_step + 1) % len(patrol)
		nav.nav_agent_set_destination(ap, patrol[d.patrol_step])
	}

	if a != nil && input.mouse_pressed(.Left) {
		if cam := _rc_get_camera(d); cam != nil {
			vp := input.viewport_size()
			if vp.x > 0 && vp.y > 0 {
				ray := engine.camera_screen_ray(cam, input.mouse_position(), vp)
				if hit, ok := _raycast_navmesh(&s.navmesh, ray.origin, ray.direction); ok {
					s.test_end = hit
					nav.nav_agent_set_destination(a, hit)
				}
			}
		}
	}

	if input.key_pressed(.H) {
		d.hud_expanded = !d.hud_expanded
	}
	if a != nil {
		if input.key_pressed(._1) {
			s.test_end = {-9.5, 0.0, 0.0}
			nav.nav_agent_set_destination(a, s.test_end)
		}
		if input.key_pressed(._2) {
			s.test_end = {4.0, 3.0, 0.0}
			nav.nav_agent_set_destination(a, s.test_end)
		}
		if input.key_pressed(._3) {
			s.test_end = {9.5, 0.0, 0.0}
			nav.nav_agent_set_destination(a, s.test_end)
		}
	}
	if input.key_pressed(.P) {
		s.test_penalty_cost = 0 if s.test_penalty_cost > 0 else 5.0
		if a != nil {
			nav.nav_agent_set_tag_penalty(a, s.test_penalty_tag, s.test_penalty_cost)
			if a.has_destination do nav.nav_agent_repath(a)
		}
		if ap := _rc_get_agent(d.agent_patrol); ap != nil {
			nav.nav_agent_set_tag_penalty(ap, s.test_penalty_tag, s.test_penalty_cost)
			if ap.has_destination do nav.nav_agent_repath(ap)
		}
		log.infof("[Nav Recast Sample] Mud (tag %d) penalty -> %.1f", s.test_penalty_tag, s.test_penalty_cost)
	}

	_rc_refresh_hud(d, s)
}
