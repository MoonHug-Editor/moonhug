package navigation

// Core graph-agnostic navigation types and attribute-driven extension registries.
//
// Extension points (wired automatically by `plugins/navigation/gen/nav_gen.odin`):
// - `@(nav_geometry_collector)` — feeds walkable/blocking triangles into graph bakes.
// - `@(nav_path_modifier={order=N})` — post-processes computed paths (Funnel, Simplify, Smooth).

import "base:runtime"
import "core:slice"
import engine "moonhug:packages/engine"

NAV_MAX_TAGS :: 32

Nav_Graph_Kind :: enum u8 {
	Grid,
	Recast,
	Point,
}

Nav_Plane :: enum u8 {
	XZ_3D, // Standard 3D ground plane (X right, Z forward, Y up)
	XY_2D, // Standard 2D plane (X right, Y up, Z depth)
}

Nav_Gizmo_Mode :: enum u8 {
	Always,
	Selected,
	None,
}

// Graph-agnostic node identifier.
Node_Ref :: struct {
	graph_id:   u32,
	node_index: u32,
}

NODE_REF_INVALID :: Node_Ref{graph_id = 0, node_index = max(u32)}

// Per-agent traversal filter: which tags are walkable and extra cost per tag.
Path_Filter :: struct {
	tag_mask:      u32,
	tag_penalties: [NAV_MAX_TAGS]f32,
}

path_filter_default :: proc() -> Path_Filter {
	return Path_Filter{tag_mask = ~u32(0)}
}

Path_Kind :: enum u8 {
	AB,
	Multi_Target,
	Flee,
	Random,
	Constant,
}

Path_Status :: enum u8 {
	None,
	Complete,
	Partial,
	Unreachable,
}

Path_Request :: struct {
	kind:       Path_Kind,
	start:      [3]f32,
	end:        [3]f32,
	filter:     Path_Filter,
	max_cost:   f32,
}

Path_Link_Span :: struct {
	waypoint_index: int, // off-mesh transition from waypoints[waypoint_index] -> waypoints[waypoint_index + 1]
	kind:           Nav_Link_Kind,
	arc_height:     f32,
}

Path_Result :: struct {
	status:      Path_Status,
	nodes:       [dynamic]Node_Ref,
	waypoints:   [dynamic][3]f32,
	link_spans:  [dynamic]Path_Link_Span,
	total_cost:  f32,
	// Context for `@(nav_path_modifier)` procs (non-owning).
	grid:        ^Grid_Graph,
	filter:      Path_Filter,
	step_height: f32,
	do_simplify: bool,
	do_smooth:   bool,
}

path_result_destroy :: proc(r: ^Path_Result) {
	delete(r.nodes)
	delete(r.waypoints)
	delete(r.link_spans)
	r^ = {}
}

// World-space triangle fed into graph builders by `@(nav_geometry_collector)` procs.
Nav_Triangle :: struct {
	a, b, c: [3]f32,
}

Nav_Geometry_Collector_Proc :: proc(
	world: ^engine.World,
	bounds_min, bounds_max: [3]f32,
	render_layer_mask: u32,
	out_tris: ^[dynamic]Nav_Triangle,
)

Nav_Path_Modifier_Proc :: proc(result: ^Path_Result)

@(private = "file")
_Collector_Entry :: struct {
	order: i32,
	cb:    Nav_Geometry_Collector_Proc,
}

@(private = "file")
_Modifier_Entry :: struct {
	order: i32,
	cb:    Nav_Path_Modifier_Proc,
}

@(private = "file")
_collectors: [dynamic]_Collector_Entry

@(private = "file")
_modifiers: [dynamic]_Modifier_Entry

// Feeds world-space triangles into navigation graph bakes.
//
// Declare `@(nav_geometry_collector)` (or `@(nav_geometry_collector={order=10})`)
// on a proc matching `Nav_Geometry_Collector_Proc`; prebuild registers it automatically.
@(extension_point={attribute="nav_geometry_collector", target="proc", fields="order"})
nav_register_geometry_collector :: proc(order: i32, cb: Nav_Geometry_Collector_Proc) {
	if cb == nil do return
	if _collectors == nil {
		_collectors = make([dynamic]_Collector_Entry, 0, 4, runtime.default_allocator())
	}
	for e in _collectors {
		if e.cb == cb do return
	}
	append(&_collectors, _Collector_Entry{order = order, cb = cb})
	slice.cold_sort_by(_collectors[:], proc(a, b: _Collector_Entry) -> bool {
		return a.order < b.order
	})
}

// Post-processes a computed `Path_Result` in ascending `order`.
//
// Declare `@(nav_path_modifier={order=10})` on a proc matching `Nav_Path_Modifier_Proc`;
// prebuild registers it automatically.
@(extension_point={attribute="nav_path_modifier", target="proc", fields="order"})
nav_register_path_modifier :: proc(order: i32, cb: Nav_Path_Modifier_Proc) {
	if cb == nil do return
	if _modifiers == nil {
		_modifiers = make([dynamic]_Modifier_Entry, 0, 4, runtime.default_allocator())
	}
	for e in _modifiers {
		if e.cb == cb do return
	}
	append(&_modifiers, _Modifier_Entry{order = order, cb = cb})
	slice.cold_sort_by(_modifiers[:], proc(a, b: _Modifier_Entry) -> bool {
		return a.order < b.order
	})
}

// Runs every registered `@(nav_geometry_collector)` in ascending order.
nav_collect_geometry :: proc(
	world: ^engine.World,
	bounds_min, bounds_max: [3]f32,
	render_layer_mask: u32,
	out_tris: ^[dynamic]Nav_Triangle,
) {
	if world == nil || out_tris == nil do return
	for e in _collectors {
		e.cb(world, bounds_min, bounds_max, render_layer_mask, out_tris)
	}
}

// Runs every registered `@(nav_path_modifier)` in ascending order.
nav_run_path_modifiers :: proc(result: ^Path_Result) {
	if result == nil do return
	for e in _modifiers {
		e.cb(result)
	}
}

@(phase={key=EngineShutdown, order=24})
_nav_shutdown :: proc() {
	delete(_collectors)
	_collectors = nil
	delete(_modifiers)
	_modifiers = nil
}
