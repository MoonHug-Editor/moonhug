package vcam_editor

// Inspector drawers for `vcam` camera handler components: adds a "Snap Pose"
// button in Edit Mode that evaluates ALL enabled camera handlers on the object
// in exact runtime order (with Undo).

import im "moonhug:external/odin-imgui"
import "moonhug:editor/inspector"
import "moonhug:editor/simulate"
import "moonhug:editor/undo"
import "moonhug:editor/widgets"
import "moonhug:packages/engine"
import vcam "moonhug:packages/vcam"

@(private = "file")
_draw_snap_button :: proc(owner: engine.Transform_Handle) {
	if simulate.is_active() || owner == {} do return
	im.Spacing()
	if im.Button("Snap Pose") {
		whole := [?]undo.Edit_Target{undo.edit_target_whole(engine.Handle(owner))}
		sess := undo.edit_session_begin(whole[:], "Snap Camera Handlers")
		vcam.vcam_snap_handlers(owner)
		undo.edit_session_end(&sess)
		inspector.mark_inspector_changed()
	}
	widgets.tooltip("Evaluate all enabled camera handlers on this object and snap to steady-state pose.")
}

@(property_drawer={type=vcam.CameraFollow, order="middle"})
property_drawer_CameraFollow_snap :: proc(ctx: ^inspector.Ctx) {
	inspector.draw(ctx)
	if f := cast(^vcam.CameraFollow)ctx.ptr; f != nil {
		_draw_snap_button(engine.Transform_Handle(f.owner))
	}
}

@(property_drawer={type=vcam.CameraOrbit, order="middle"})
property_drawer_CameraOrbit_snap :: proc(ctx: ^inspector.Ctx) {
	inspector.draw(ctx)
	if o := cast(^vcam.CameraOrbit)ctx.ptr; o != nil {
		_draw_snap_button(engine.Transform_Handle(o.owner))
	}
}

@(property_drawer={type=vcam.CameraLookAt, order="middle"})
property_drawer_CameraLookAt_snap :: proc(ctx: ^inspector.Ctx) {
	inspector.draw(ctx)
	if la := cast(^vcam.CameraLookAt)ctx.ptr; la != nil {
		_draw_snap_button(engine.Transform_Handle(la.owner))
	}
}

@(property_drawer={type=vcam.CameraConfiner, order="middle"})
property_drawer_CameraConfiner_snap :: proc(ctx: ^inspector.Ctx) {
	inspector.draw(ctx)
	if c := cast(^vcam.CameraConfiner)ctx.ptr; c != nil {
		_draw_snap_button(engine.Transform_Handle(c.owner))
	}
}

@(property_drawer={type=vcam.CameraTargetGroup, order="middle"})
property_drawer_CameraTargetGroup_snap :: proc(ctx: ^inspector.Ctx) {
	inspector.draw(ctx)
	if g := cast(^vcam.CameraTargetGroup)ctx.ptr; g != nil {
		_draw_snap_button(engine.Transform_Handle(g.owner))
	}
}
