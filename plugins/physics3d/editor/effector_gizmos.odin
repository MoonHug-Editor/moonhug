package physics3d_editor

// Effector gizmos in the Scene window, for selected objects: an area
// effector's box and force arrow, a point effector's sphere and arrows, a
// buoyancy effector's box and flow arrow. The
// geometry lives in the runtime package (packages/physics3d/gizmos.odin),
// shared with the in-app debug view.

import "moonhug:editor/handles"
import physics3d "moonhug:packages/physics3d"

@(comp_on_draw_gizmos={component=AreaEffector})
comp_on_draw_gizmos_AreaEffector :: proc(e: ^physics3d.AreaEffector, ctx: handles.Gizmo_Context) {
	if .In_Selection not_in ctx.state do return
	physics3d.draw_area_effector_wires(e, physics3d.COLLIDER_GIZMO_COLOR)
}

@(comp_on_draw_gizmos={component=PointEffector})
comp_on_draw_gizmos_PointEffector :: proc(e: ^physics3d.PointEffector, ctx: handles.Gizmo_Context) {
	if .In_Selection not_in ctx.state do return
	physics3d.draw_point_effector_wires(e, physics3d.COLLIDER_GIZMO_COLOR)
}

@(comp_on_draw_gizmos={component=BuoyancyEffector})
comp_on_draw_gizmos_BuoyancyEffector :: proc(e: ^physics3d.BuoyancyEffector, ctx: handles.Gizmo_Context) {
	if .In_Selection not_in ctx.state do return
	physics3d.draw_buoyancy_effector_wires(e, physics3d.COLLIDER_GIZMO_COLOR)
}
