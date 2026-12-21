package vcam

import "core:math/linalg"
import engine "moonhug:packages/engine"

Camera_Group_Target :: struct {
	target: engine.Ref_Local `ref:"Transform"`,
	weight: f32,
	radius: f32,
}

// Computes the weighted centroid and bounding radius of multiple targets and
// places its own Transform at the centroid so `CameraFollow` / `CameraLookAt`
// can target this object directly. Optionally adjusts a sibling `Camera`'s
// `orthographic_size` (2D) to keep all targets framed.
@(component={max=32, menu="Camera/CameraTargetGroup", icon="VIDEOCAM"})
@(typ_guid={guid = "5a7d1e3c-9b24-4f88-b610-3c9e2a4f7d81"})
CameraTargetGroup :: struct {
	using base:     engine.CompData `inspect:"-"`,
	targets:        [dynamic]Camera_Group_Target,
	padding:        f32,
	auto_zoom_2d:   bool,
	min_ortho_size: f32 `show_if:"auto_zoom_2d=true" decor:min(0.1)`,
	max_ortho_size: f32 `show_if:"auto_zoom_2d=true" decor:min(0.1)`,
	zoom_damping:   f32 `show_if:"auto_zoom_2d=true" decor:min(0)`,
	// Computed bounding half-extent around the centroid.
	extent:         [3]f32 `json:"-" inspect:"-"`,
}

type_reset_CameraTargetGroup :: proc(g: ^CameraTargetGroup) {
	g.padding = 1.5
	g.min_ortho_size = 3.0
	g.max_ortho_size = 20.0
	g.zoom_damping = 5.0
}

type_cleanup_CameraTargetGroup :: proc(g: ^CameraTargetGroup) {
	delete(g.targets)
	engine.comp_zero(g)
}

@(comp_late_update={component=CameraTargetGroup, order=100})
comp_late_update_CameraTargetGroup :: proc(dt: f32, g: ^CameraTargetGroup) {
	if len(g.targets) == 0 do return

	sum_pos: [3]f32
	sum_w: f32
	lo := [3]f32{1e9, 1e9, 1e9}
	hi := [3]f32{-1e9, -1e9, -1e9}
	count := 0

	for item in g.targets {
		tH, ok := ref_to_transform(item.target)
		if !ok || !engine.transform_active_in_hierarchy(tH) do continue
		w := max(item.weight, 0.0001)
		p := engine.transform_world(tH).position
		r := max(item.radius, 0)
		sum_pos += p * w
		sum_w += w
		lo = linalg.min(lo, p - [3]f32{r, r, r})
		hi = linalg.max(hi, p + [3]f32{r, r, r})
		count += 1
	}
	if count == 0 || sum_w <= 0 do return

	centroid := sum_pos / sum_w
	g.extent = (hi - lo) * 0.5 + [3]f32{g.padding, g.padding, g.padding}

	if tr := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(g.owner)); tr != nil {
		tr.position = centroid
	}

	if g.auto_zoom_2d {
		if _, cam := engine.transform_get_comp(engine.Transform_Handle(g.owner), engine.Camera); cam != nil && cam.projection == .Orthographic {
			vp := engine.canvas_game_viewport()
			aspect := vp.x / max(vp.y, 1) if vp.y > 0 else f32(16.0 / 9.0)
			need_h := max(g.extent.y, g.extent.x / max(aspect, 0.01))
			want := clamp(need_h, g.min_ortho_size, max(g.max_ortho_size, g.min_ortho_size))
			if g.zoom_damping > 0 && dt > 0 {
				a := 1 - linalg.exp(-dt * g.zoom_damping)
				cam.orthographic_size += (want - cam.orthographic_size) * a
			} else {
				cam.orthographic_size = want
			}
		}
	}
}
