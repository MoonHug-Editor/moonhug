package navigation_sample

// Interactive demo helper for `nav_grid_demo.scene`:
// - Auto-bakes `NavSurface` on start if not yet baked.
// - Click anywhere on the floor in Game view to move `NavAgent` there.
// - Keys during Simulate:
//   H : Toggle Square / Hex layout and re-bake
//   S : Toggle Raycast Simplify modifier
//   M : Toggle Smooth modifier
//   P : Toggle Mud (tag 2) penalty (0 <-> 5)

import input "moonhug:libs/input"
import "moonhug:libs/log"
import engine "moonhug:packages/engine"
import nav "moonhug:packages/navigation"

@(component={menu="Navigation Sample/NavGridDemo", icon="MAP"})
@(typ_guid={guid = "2e7b4c91-6a13-4d58-9f02-7c8e1a5b4d30"})
NavGridDemo :: struct {
	using base: engine.CompData `inspect:"-"`,
	surface:    engine.Ref_Local `ref:"Transform"`,
	agent:      engine.Ref_Local `ref:"Transform"`,
	agent_b:    engine.Ref_Local `ref:"Transform"`,
	camera:     engine.Ref_Local `ref:"Transform"`,
}

type_reset_NavGridDemo :: proc(d: ^NavGridDemo) {
	_ = d
}

type_cleanup_NavGridDemo :: proc(d: ^NavGridDemo) {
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
_get_agent :: proc(d: ^NavGridDemo) -> ^nav.NavAgent {
	return _get_agent_ref(d.agent)
}

@(private = "file")
_get_camera :: proc(d: ^NavGridDemo) -> ^engine.Camera {
	if d.camera.handle == {} do return nil
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(d.camera.handle)) do return nil
	_, c := engine.transform_get_comp(engine.Transform_Handle(d.camera.handle), engine.Camera)
	return c
}

@(comp_awake={component=NavGridDemo})
comp_awake_NavGridDemo :: proc(d: ^NavGridDemo) {
	s := _get_surface(d)
	if s != nil && !s.baked {
		nav.nav_surface_bake(s)
	}
	if a := _get_agent(d); a != nil && s != nil {
		nav.nav_agent_set_tag_penalty(a, s.test_penalty_tag, s.test_penalty_cost)
		a.simplify_path = s.test_simplify
		a.smooth_path = s.test_smooth
		nav.nav_agent_set_destination(a, s.test_end)
	}
	if b := _get_agent_ref(d.agent_b); b != nil && s != nil {
		nav.nav_agent_set_tag_penalty(b, s.test_penalty_tag, s.test_penalty_cost)
		b.simplify_path = s.test_simplify
		b.smooth_path = s.test_smooth
		nav.nav_agent_set_destination(b, s.test_start)
	}
}

@(comp_update={component=NavGridDemo})
comp_update_NavGridDemo :: proc(dt: f32, d: ^NavGridDemo) {
	_ = dt
	s := _get_surface(d)
	if s == nil do return
	a := _get_agent(d)

	// Left-click to command the agent to walk to the clicked floor point.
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
		s.layout = .Hex if s.layout == .Square else .Square
		nav.nav_surface_bake(s)
		if a != nil && a.has_destination do nav.nav_agent_repath(a)
		log.infof("[Nav Sample] Layout -> %v", s.layout)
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
}
