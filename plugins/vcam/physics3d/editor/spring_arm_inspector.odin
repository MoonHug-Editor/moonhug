package vcam_physics3d_editor

// Inspector drawer for `CameraSpringArm`: adds the shared "Snap Pose" button
// in Edit Mode (evaluates all enabled camera handlers on the object with Undo).

import im "moonhug:external/odin-imgui"
import "moonhug:editor/inspector"
import "moonhug:editor/simulate"
import "moonhug:editor/undo"
import "moonhug:editor/widgets"
import "moonhug:packages/engine"
import vcam "moonhug:packages/vcam"
import vcam_p3d "moonhug:packages/vcam/physics3d"

@(property_drawer={type=vcam_p3d.CameraSpringArm, order="middle"})
property_drawer_CameraSpringArm_snap :: proc(ctx: ^inspector.Ctx) {
	inspector.draw(ctx)
	if simulate.is_active() do return
	s := cast(^vcam_p3d.CameraSpringArm)ctx.ptr
	if s == nil do return
	owner := engine.Transform_Handle(s.owner)
	if owner == {} do return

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
