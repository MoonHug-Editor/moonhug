package navigation_sample

// Interactive demo helper for `nav_grid_demo.scene`:
// - Auto-bakes `NavSurface` on start if not yet baked.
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
	_, s := engine.transform_get_comp(engine.Transform_Handle(d.surface.handle), nav.NavSurface)
	return s
}

@(comp_awake={component=NavGridDemo})
comp_awake_NavGridDemo :: proc(d: ^NavGridDemo) {
	if s := _get_surface(d); s != nil && !s.baked {
		nav.nav_surface_bake(s)
	}
}

@(comp_update={component=NavGridDemo})
comp_update_NavGridDemo :: proc(dt: f32, d: ^NavGridDemo) {
	_ = dt
	s := _get_surface(d)
	if s == nil do return

	if input.key_pressed(.H) {
		s.layout = .Hex if s.layout == .Square else .Square
		nav.nav_surface_bake(s)
		log.infof("[Nav Sample] Layout -> %v", s.layout)
	}
	if input.key_pressed(.S) {
		s.test_simplify = !s.test_simplify
		log.infof("[Nav Sample] Simplify -> %v", s.test_simplify)
	}
	if input.key_pressed(.M) {
		s.test_smooth = !s.test_smooth
		log.infof("[Nav Sample] Smooth -> %v", s.test_smooth)
	}
	if input.key_pressed(.P) {
		s.test_penalty_cost = 0 if s.test_penalty_cost > 0 else 5.0
		log.infof("[Nav Sample] Mud (tag %d) penalty -> %.1f", s.test_penalty_tag, s.test_penalty_cost)
	}
}
