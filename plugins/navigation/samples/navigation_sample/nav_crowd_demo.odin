package navigation_sample

// Narrow-doorway ORCA crowd demo (`nav_crowd_demo.scene`):
// - Auto-bakes `NavSurface` and spawns `count_per_side` cyan agents on the left
//   and `count_per_side` orange agents on the right, sending both teams through
//   a narrow central doorway to opposite sides.
// - Keys during Simulate:
//   A : Toggle ORCA local avoidance on/off across all agents
//   R : Reverse all agents' destinations (swap rooms again)

import input "moonhug:libs/input"
import "moonhug:libs/log"
import engine "moonhug:packages/engine"
import nav "moonhug:packages/navigation"

@(component={menu="Navigation Sample/NavCrowdDemo", icon="DIRECTIONS_RUN"})
@(typ_guid={guid = "7f100004-8a42-4c31-9b05-2e6d1a8f3c04"})
NavCrowdDemo :: struct {
	using base:     engine.CompData `inspect:"-"`,
	surface:        engine.Ref_Local `ref:"Transform" decor:header(text="References")`,
	agent_mesh:     engine.PPtr `ext:"mesh"`,
	mat_left:       engine.PPtr `ext:"mat"`,
	mat_right:      engine.PPtr `ext:"mat"`,
	count_per_side: i32 `decor:header(text="Crowd") decor:range(1, 20) decor:tooltip(desc="Number of agents spawned on each side of the doorway.")`,
	avoidance:      bool `decor:tooltip(desc="Initial ORCA avoidance state (toggle live with A).")`,

	agents:         [dynamic]engine.Transform_Handle `json:"-" inspect:"-"`,
	goals_a:        [dynamic][3]f32 `json:"-" inspect:"-"`,
	goals_b:        [dynamic][3]f32 `json:"-" inspect:"-"`,
	swapped:        bool `json:"-" inspect:"-"`,
}

type_reset_NavCrowdDemo :: proc(d: ^NavCrowdDemo) {
	d.count_per_side = 6
	d.avoidance = true
	d.swapped = false
}

type_cleanup_NavCrowdDemo :: proc(d: ^NavCrowdDemo) {
	delete(d.agents)
	delete(d.goals_a)
	delete(d.goals_b)
	engine.comp_zero(d)
}

@(private = "file")
_spawn_crowd_agent :: proc(
	name: string,
	pos, goal: [3]f32,
	surface: engine.Ref_Local,
	mesh_ref, mat_ref: engine.PPtr,
	avoidance: bool,
	speed: f32,
) -> engine.Transform_Handle {
	tH := engine.transform_new(name)
	engine.transform_set_world_position(tH, pos)

	_, ag_raw := engine.transform_add_comp(tH, .NavAgent)
	ag := cast(^nav.NavAgent)ag_raw
	ag.surface = surface
	ag.speed = speed
	ag.acceleration = 14.0
	ag.radius = 0.42
	ag.avoidance = avoidance
	ag.avoidance_horizon = 1.6
	ag.stopping_distance = 0.35
	ag.repath_interval = 0.75
	ag.simplify_path = true

	body_tH := engine.transform_new("Body")
	engine.transform_set_parent(body_tH, tH)
	if tr := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(body_tH)); tr != nil {
		tr.position = {0, 0.55, 0}
		tr.scale = {0.65, 1.1, 0.65}
	}
	_, mf_raw := engine.transform_add_comp(body_tH, .MeshFilter)
	mf := cast(^engine.MeshFilter)mf_raw
	mf.mesh = mesh_ref

	_, mr_raw := engine.transform_add_comp(body_tH, .MeshRenderer)
	mr := cast(^engine.MeshRenderer)mr_raw
	append(&mr.materials, mat_ref)

	nav.nav_agent_set_destination(ag, goal)
	return tH
}

@(comp_awake={component=NavCrowdDemo})
comp_awake_NavCrowdDemo :: proc(d: ^NavCrowdDemo) {
	w := engine.ctx_world()
	if w == nil do return
	if d.surface.handle != {} && engine.pool_valid(&w.transforms, engine.Handle(d.surface.handle)) {
		if _, s := nav.get_comp(engine.Transform_Handle(d.surface.handle), nav.NavSurface); s != nil && !s.baked {
			nav.nav_surface_bake(s)
		}
	}

	n := int(clamp(d.count_per_side, 1, 20))
	cols := 2
	rows := (n + cols - 1) / cols
	for i in 0 ..< n {
		row := i / cols
		col := i % cols
		z := (f32(row) - f32(rows - 1) * 0.5) * 1.8
		x_left := -5.5 - f32(col) * 1.6
		x_right := 5.5 + f32(col) * 1.6
		// Slight speed variation helps crowds flow naturally through the narrow doorway.
		spd_l := 3.6 + f32(i % 3) * 0.35
		spd_r := 3.5 + f32((i + 1) % 3) * 0.35

		p_l := [3]f32{x_left, 0, z}
		g_l := [3]f32{x_right, 0, -z}
		a_l := _spawn_crowd_agent("LeftAgent", p_l, g_l, d.surface, d.agent_mesh, d.mat_left, d.avoidance, spd_l)
		append(&d.agents, a_l)
		append(&d.goals_a, p_l)
		append(&d.goals_b, g_l)

		p_r := [3]f32{x_right, 0, z}
		g_r := [3]f32{x_left, 0, -z}
		a_r := _spawn_crowd_agent("RightAgent", p_r, g_r, d.surface, d.agent_mesh, d.mat_right, d.avoidance, spd_r)
		append(&d.agents, a_r)
		append(&d.goals_a, p_r)
		append(&d.goals_b, g_r)
	}
}

@(comp_update={component=NavCrowdDemo})
comp_update_NavCrowdDemo :: proc(dt: f32, d: ^NavCrowdDemo) {
	_ = dt
	if input.key_pressed(.A) {
		d.avoidance = !d.avoidance
		for tH in d.agents {
			if _, ag := nav.get_comp(tH, nav.NavAgent); ag != nil {
				ag.avoidance = d.avoidance
			}
		}
		log.infof("[Nav Crowd] ORCA avoidance -> %v", d.avoidance)
	}
	if input.key_pressed(.R) {
		d.swapped = !d.swapped
		for tH, i in d.agents {
			if _, ag := nav.get_comp(tH, nav.NavAgent); ag != nil {
				target := d.goals_a[i] if d.swapped else d.goals_b[i]
				nav.nav_agent_set_destination(ag, target)
			}
		}
		log.infof("[Nav Crowd] Reversed crowd destinations")
	}
}
