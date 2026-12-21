package vcam

// Edit-mode handler snap: evaluates ALL enabled camera handlers on an object
// in exact runtime execution order with dt = 0 (instant snap, no damping) so
// Follow + Orbit + LookAt + SpringArm + Confiner all land at their steady-state pose.

import "base:runtime"
import "core:slice"
import engine "moonhug:packages/engine"

Camera_Handler_Snap_Proc :: proc(owner: engine.Transform_Handle)

@(private = "file")
_Snap_Entry :: struct {
	order: i32,
	cb:    Camera_Handler_Snap_Proc,
}

@(private = "file")
_ext_snaps: [dynamic]_Snap_Entry

// Registers an external camera handler snap callback (e.g. `CameraSpringArm`
// from `plugins/vcam/physics3d`) at its LateUpdate execution `order`.
vcam_register_handler_snap :: proc(order: i32, cb: Camera_Handler_Snap_Proc) {
	if cb == nil do return
	if _ext_snaps == nil {
		_ext_snaps = make([dynamic]_Snap_Entry, 0, 4, runtime.default_allocator())
	}
	for e in _ext_snaps {
		if e.cb == cb do return
	}
	append(&_ext_snaps, _Snap_Entry{order = order, cb = cb})
	slice.cold_sort_by(_ext_snaps[:], proc(a, b: _Snap_Entry) -> bool {
		return a.order < b.order
	})
}

// Evaluates all enabled camera handlers on `owner` in exact runtime order
// (TargetGroup -> Follow/Orbit -> LookAt -> Confiner / SpringArm) with dt = 0.
vcam_snap_handlers :: proc(owner: engine.Transform_Handle) {
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(owner)) do return

	run_ext :: proc(owner: engine.Transform_Handle, lo, hi: i32) {
		for e in _ext_snaps {
			if e.order >= lo && e.order < hi {
				e.cb(owner)
			}
		}
	}

	run_ext(owner, min(i32), 100)

	// order 100: CameraTargetGroup
	if _, g := engine.transform_get_comp(owner, CameraTargetGroup); g != nil && g.enabled {
		comp_late_update_CameraTargetGroup(0, g)
	}
	run_ext(owner, 100, 110)

	// order 110: CameraFollow, CameraOrbit
	if _, f := engine.transform_get_comp(owner, CameraFollow); f != nil && f.enabled {
		comp_late_update_CameraFollow(0, f)
	}
	if _, o := engine.transform_get_comp(owner, CameraOrbit); o != nil && o.enabled {
		comp_late_update_CameraOrbit(0, o)
	}
	run_ext(owner, 110, 120)

	// order 120: CameraLookAt
	if _, la := engine.transform_get_comp(owner, CameraLookAt); la != nil && la.enabled {
		comp_late_update_CameraLookAt(0, la)
	}
	run_ext(owner, 120, 130)

	// order 130: CameraConfiner + external handlers (e.g. CameraSpringArm)
	if _, c := engine.transform_get_comp(owner, CameraConfiner); c != nil && c.enabled {
		comp_late_update_CameraConfiner(0, c)
	}
	run_ext(owner, 130, max(i32))
}

@(inspector_button={label="Snap Pose", row=-1, tooltip="Evaluate all enabled camera handlers on this object and snap to steady-state pose."})
camera_follow_snap_pose :: proc(f: ^CameraFollow) {
	if f != nil do vcam_snap_handlers(engine.Transform_Handle(f.owner))
}

@(inspector_button={label="Snap Pose", row=-1, tooltip="Evaluate all enabled camera handlers on this object and snap to steady-state pose."})
camera_orbit_snap_pose :: proc(o: ^CameraOrbit) {
	if o != nil do vcam_snap_handlers(engine.Transform_Handle(o.owner))
}

@(inspector_button={label="Snap Pose", row=-1, tooltip="Evaluate all enabled camera handlers on this object and snap to steady-state pose."})
camera_look_at_snap_pose :: proc(la: ^CameraLookAt) {
	if la != nil do vcam_snap_handlers(engine.Transform_Handle(la.owner))
}

@(inspector_button={label="Snap Pose", row=-1, tooltip="Evaluate all enabled camera handlers on this object and snap to steady-state pose."})
camera_confiner_snap_pose :: proc(c: ^CameraConfiner) {
	if c != nil do vcam_snap_handlers(engine.Transform_Handle(c.owner))
}

@(inspector_button={label="Snap Pose", row=-1, tooltip="Evaluate all enabled camera handlers on this object and snap to steady-state pose."})
camera_target_group_snap_pose :: proc(g: ^CameraTargetGroup) {
	if g != nil do vcam_snap_handlers(engine.Transform_Handle(g.owner))
}
