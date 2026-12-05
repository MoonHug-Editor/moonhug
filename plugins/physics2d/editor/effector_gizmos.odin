package physics2d_editor

// Effector gizmos in the Scene window, for selected objects: an area
// effector's box and force arrow, a point effector's circle and arrows. The
// geometry lives in the runtime package (packages/physics2d/gizmos.odin),
// shared with the in-app debug view.

import "moonhug:editor/handles"
import physics2d "moonhug:packages/physics2d"

@(comp_on_draw_gizmos={component=AreaEffector2D})
comp_on_draw_gizmos_AreaEffector2D :: proc(e: ^physics2d.AreaEffector2D, ctx: handles.Gizmo_Context) {
	if .In_Selection not_in ctx.state do return
	physics2d.draw_area_effector_2d_wires(e, physics2d.COLLIDER_GIZMO_COLOR)
}

@(comp_on_draw_gizmos={component=PointEffector2D})
comp_on_draw_gizmos_PointEffector2D :: proc(e: ^physics2d.PointEffector2D, ctx: handles.Gizmo_Context) {
	if .In_Selection not_in ctx.state do return
	physics2d.draw_point_effector_2d_wires(e, physics2d.COLLIDER_GIZMO_COLOR)
}
