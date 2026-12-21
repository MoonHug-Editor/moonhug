package vcam

import "core:math"
import engine "moonhug:packages/engine"

// Rotates its owner Transform to look at `target + offset` with optional
// exponential damping.
@(component={max=64, menu="Camera/CameraLookAt", icon="VIDEOCAM"})
@(typ_guid={guid = "3d8e6f14-2a95-4c08-b731-4e9a2c5f8d06"})
CameraLookAt :: struct {
	using base: engine.CompData `inspect:"-"`,
	target:     engine.Ref_Local `ref:"Transform"`,
	offset:     [3]f32,
	up:         [3]f32,
	damping:    f32 `decor:min(0)`,
}

type_reset_CameraLookAt :: proc(la: ^CameraLookAt) {
	la.offset = {}
	la.up = {0, 1, 0}
	la.damping = 10.0
}

type_cleanup_CameraLookAt :: proc(la: ^CameraLookAt) {
	engine.comp_zero(la)
}

@(comp_late_update={component=CameraLookAt, order=120})
comp_late_update_CameraLookAt :: proc(dt: f32, la: ^CameraLookAt) {
	target_tH, ok := ref_to_transform(la.target)
	if !ok do return
	tr := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(la.owner))
	if tr == nil do return

	my_pos := engine.transform_world(engine.Transform_Handle(la.owner)).position
	target_pos := engine.transform_world(target_tH).position + la.offset
	want := _look_rotation(target_pos - my_pos, la.up)

	if la.damping > 0 && dt > 0 {
		a := 1 - math.exp(-dt * la.damping)
		tr.rotation = quat_slerp_v4(tr.rotation, want, a)
	} else {
		tr.rotation = want
	}
}
