package dependency_graph_editor

// Generic, data-agnostic focused dependency graph model, 3-zone layered
// auto-layout (Used by <- Selected -> Uses), and read-only node_canvas renderer.

import "core:fmt"
import "core:strings"
import im "moonhug:external/odin-imgui"
import nc "moonhug:editor/node_canvas"
import "moonhug:libs/core"

Edge_Kind :: enum {
	Compile,
	Content,
	Compile_And_Content,
	Tests,
	Asset,
	Missing,
}

Graph_Row :: struct {
	label: string,
	value: string,
}

Graph_Node :: struct {
	id:         string, // unique key (plugin name, asset path/guid, etc.)
	title:      string, // header text
	subtitle:   string, // shown in details panel
	kind:       string, // "plugin", "asset", "missing", "build"
	layer:      int,    // < 0: Used by, 0: Selected/Root, > 0: Uses
	color:      im.Vec4,
	pos:        im.Vec2,
	rows:       [dynamic]Graph_Row,
	dimmed:     bool,
	missing:    bool,
	asset_guid: core.Asset_GUID, // non-zero for pingable assets
	size_bytes: i64,             // optional packed/file size
}

Graph_Edge :: struct {
	from:  int, // index in Dep_Graph.nodes
	to:    int,
	kind:  Edge_Kind,
	label: string,
	why:   string, // detailed explanation shown in side/bottom inspector
}

Dep_Graph :: struct {
	title:         string,
	subtitle:      string,
	nodes:         [dynamic]Graph_Node,
	edges:         [dynamic]Graph_Edge,
	center_idx:    int,
	bounds_lo:     im.Vec2,
	bounds_hi:     im.Vec2,
	has_bounds:    bool,
}

// Palette matching MoonHug's dark Spectrum theme.
COL_CENTER   :: im.Vec4{0.18, 0.48, 0.88, 1.0} // blue
COL_USED_BY  :: im.Vec4{0.26, 0.56, 0.42, 1.0} // sage green
COL_USES     :: im.Vec4{0.34, 0.38, 0.46, 1.0} // slate
COL_ASSET    :: im.Vec4{0.32, 0.44, 0.56, 1.0} // steel blue
COL_BUILD    :: im.Vec4{0.46, 0.36, 0.68, 1.0} // violet
COL_MISSING  :: im.Vec4{0.76, 0.22, 0.22, 1.0} // red

LAYOUT_X_GAP :: f32(84)
LAYOUT_Y_GAP :: f32(20)

edge_color :: proc(kind: Edge_Kind, alpha_scale: f32 = 1.0) -> u32 {
	c: im.Vec4
	switch kind {
	case .Compile:             c = {0.35, 0.65, 0.98, 0.90}
	case .Content:             c = {0.95, 0.68, 0.25, 0.90}
	case .Compile_And_Content: c = {0.45, 0.85, 0.62, 0.92}
	case .Tests:               c = {0.62, 0.56, 0.72, 0.65}
	case .Asset:               c = {0.52, 0.76, 0.92, 0.88}
	case .Missing:             c = {0.92, 0.30, 0.30, 0.95}
	case:                      c = {0.70, 0.70, 0.70, 0.80}
	}
	c.w *= alpha_scale
	return im.ColorConvertFloat4ToU32(c)
}

edge_kind_label :: proc(kind: Edge_Kind) -> string {
	switch kind {
	case .Compile:             return "compile"
	case .Content:             return "content"
	case .Compile_And_Content: return "compile + content"
	case .Tests:               return "tests"
	case .Asset:               return "ref"
	case .Missing:             return "missing"
	}
	return ""
}

graph_destroy :: proc(g: ^Dep_Graph, allocator := context.allocator) {
	context.allocator = allocator
	delete(g.title)
	delete(g.subtitle)
	for &n in g.nodes {
		delete(n.id)
		delete(n.title)
		delete(n.subtitle)
		delete(n.kind)
		for r in n.rows {
			delete(r.label)
			delete(r.value)
		}
		delete(n.rows)
	}
	delete(g.nodes)
	for e in g.edges {
		delete(e.label)
		delete(e.why)
	}
	delete(g.edges)
	g^ = {}
	g.center_idx = -1
}

graph_add_node :: proc(
	g: ^Dep_Graph,
	id, title, subtitle, kind: string,
	layer: int,
	color: im.Vec4,
	allocator := context.allocator,
) -> int {
	context.allocator = allocator
	idx := len(g.nodes)
	append(&g.nodes, Graph_Node{
		id       = strings.clone(id),
		title    = strings.clone(title),
		subtitle = strings.clone(subtitle),
		kind     = strings.clone(kind),
		layer    = layer,
		color    = color,
	})
	return idx
}

graph_node_add_row :: proc(g: ^Dep_Graph, node_idx: int, label, value: string, allocator := context.allocator) {
	if node_idx < 0 || node_idx >= len(g.nodes) do return
	context.allocator = allocator
	append(&g.nodes[node_idx].rows, Graph_Row{
		label = strings.clone(label),
		value = strings.clone(value),
	})
}

graph_add_edge :: proc(
	g: ^Dep_Graph,
	from, to: int,
	kind: Edge_Kind,
	label := "",
	why := "",
	allocator := context.allocator,
) {
	if from < 0 || to < 0 || from >= len(g.nodes) || to >= len(g.nodes) || from == to do return
	// Avoid duplicate edges between the same pair.
	for e in g.edges do if e.from == from && e.to == to do return
	context.allocator = allocator
	lbl := label if label != "" else edge_kind_label(kind)
	append(&g.edges, Graph_Edge{
		from  = from,
		to    = to,
		kind  = kind,
		label = strings.clone(lbl),
		why   = strings.clone(why),
	})
}

// Lays out nodes in vertical columns by `node.layer` (< 0 left, 0 center, > 0 right).
// Each column is centered vertically around Y = 0 and sorted alphabetically by title
// for deterministic, crossing-minimized visuals.
graph_layout :: proc(g: ^Dep_Graph) {
	g.has_bounds = false
	if len(g.nodes) == 0 do return

	min_layer := g.nodes[0].layer
	max_layer := g.nodes[0].layer
	for n in g.nodes {
		if n.layer < min_layer do min_layer = n.layer
		if n.layer > max_layer do max_layer = n.layer
	}

	col_step := nc.CANVAS_NODE_W + LAYOUT_X_GAP
	lo := im.Vec2{1e9, 1e9}
	hi := im.Vec2{-1e9, -1e9}

	col_indices := make([dynamic]int, context.temp_allocator)
	for layer in min_layer ..= max_layer {
		clear(&col_indices)
		for n, i in g.nodes {
			if n.layer == layer do append(&col_indices, i)
		}
		if len(col_indices) == 0 do continue

		// Stable deterministic order within each column by title.
		// Insertion sort avoids needing a capture in slice.sort_by.
		for a in 1 ..< len(col_indices) {
			key := col_indices[a]
			b := a - 1
			for b >= 0 && g.nodes[col_indices[b]].title > g.nodes[key].title {
				col_indices[b + 1] = col_indices[b]
				b -= 1
			}
			col_indices[b + 1] = key
		}

		total_h := f32(0)
		for idx, k in col_indices {
			sz := nc.canvas_node_size(max(len(g.nodes[idx].rows), 1))
			total_h += sz.y
			if k > 0 do total_h += LAYOUT_Y_GAP
		}

		x := f32(layer) * col_step
		y := -total_h * 0.5
		for idx in col_indices {
			sz := nc.canvas_node_size(max(len(g.nodes[idx].rows), 1))
			g.nodes[idx].pos = {x, y}
			lo.x = min(lo.x, x)
			lo.y = min(lo.y, y)
			hi.x = max(hi.x, x + sz.x)
			hi.y = max(hi.y, y + sz.y)
			y += sz.y + LAYOUT_Y_GAP
		}
	}

	g.bounds_lo = lo
	g.bounds_hi = hi
	g.has_bounds = true
}

// Formats a byte count cleanly ("142 B", "12.4 KB", "3.2 MB"). Temp.
format_bytes :: proc(n: i64) -> string {
	abs_n := n if n >= 0 else -n
	sign := "-" if n < 0 else ""
	if abs_n >= 1024 * 1024 {
		return fmt.tprintf("%s%.2f MB", sign, f64(abs_n) / (1024.0 * 1024.0))
	}
	if abs_n >= 1024 {
		return fmt.tprintf("%s%.1f KB", sign, f64(abs_n) / 1024.0)
	}
	return fmt.tprintf("%s%d B", sign, abs_n)
}

// Removes redundant shortcut edges: an edge (u -> v) is dropped when another
// path of length >= 2 already reaches v from u. Fast O(E * (V + E)) on small
// focused subgraphs; turns dense webs into clean layered trees.
graph_transitive_reduce :: proc(g: ^Dep_Graph, allocator := context.allocator) {
	n := len(g.nodes)
	if n == 0 || len(g.edges) <= 1 do return

	adj := make([][dynamic]int, n, context.temp_allocator)
	for e in g.edges {
		if e.from >= 0 && e.from < n && e.to >= 0 && e.to < n {
			append(&adj[e.from], e.to)
		}
	}

	reachable_indirect :: proc(adj: [][dynamic]int, start, target: int) -> bool {
		visited := make([]bool, len(adj), context.temp_allocator)
		queue := make([dynamic]int, context.temp_allocator)
		// Start from direct neighbors of `start` other than `target`.
		for nb in adj[start] {
			if nb == target do continue
			if !visited[nb] {
				visited[nb] = true
				append(&queue, nb)
			}
		}
		for qi := 0; qi < len(queue); qi += 1 {
			cur := queue[qi]
			for nb in adj[cur] {
				if nb == target do return true
				if !visited[nb] {
					visited[nb] = true
					append(&queue, nb)
				}
			}
		}
		return false
	}

	context.allocator = allocator
	kept := make([dynamic]Graph_Edge, 0, len(g.edges))
	for e in g.edges {
		if reachable_indirect(adj, e.from, e.to) {
			delete(e.label)
			delete(e.why)
			continue
		}
		append(&kept, e)
	}
	delete(g.edges)
	g.edges = kept
}

// Draws the graph inside an active `nc.canvas_begin` / `nc.canvas_end` block.
// Highlights edges and neighbors connected to the hovered (or selected) node
// while dimming unrelated wires to keep dense graphs readable. Edge labels are
// shown only on the hovered or selected edge.
// Returns the index of a double-clicked node (-1 if none) so the caller can
// re-center or navigate.
graph_draw_on_canvas :: proc(cv: ^nc.Node_Canvas, g: ^Dep_Graph) -> (double_clicked: int) {
	double_clicked = -1
	if len(g.nodes) == 0 do return

	// Hit-test hovered node first so edge highlighting responds on the same frame.
	mp := im.GetMousePos()
	hovered_node := -1
	for &n, ni in g.nodes {
		sz := nc.canvas_node_size(max(len(n.rows), 1))
		rmin := nc.canvas_to_screen(cv, n.pos)
		rmax := rmin + sz * cv.zoom
		if mp.x >= rmin.x && mp.x <= rmax.x && mp.y >= rmin.y && mp.y <= rmax.y {
			hovered_node = ni
			break
		}
	}

	// Focus node: hovered node takes priority; otherwise a non-center selected node.
	focus := hovered_node
	if focus < 0 && cv.sel >= 0 && cv.sel < len(g.nodes) && cv.sel != g.center_idx {
		focus = cv.sel
	}

	// Mark nodes connected to `focus` (direct neighbors + focus itself) so
	// unrelated nodes & edges dim cleanly.
	node_lit := make([]bool, len(g.nodes), context.temp_allocator)
	if focus >= 0 {
		node_lit[focus] = true
		for e in g.edges {
			if e.from == focus do node_lit[e.to] = true
			if e.to == focus do node_lit[e.from] = true
		}
	}

	// Edges first so nodes render cleanly on top.
	for e, ei in g.edges {
		from_n := &g.nodes[e.from]
		to_n := &g.nodes[e.to]
		from_pt := nc.canvas_port_out(cv, from_n.pos, 0)
		to_pt := nc.canvas_port_in(cv, to_n.pos, 0)

		is_edge_hot := (cv.link_hover == ei || cv.sel_link == ei)
		is_incident := (focus < 0) || (e.from == focus || e.to == focus) || is_edge_hot
		alpha := f32(1.0) if is_incident else f32(0.14)
		base_thick := f32(2.0) if (e.kind == .Compile || e.kind == .Compile_And_Content || e.kind == .Missing) else f32(1.5)
		thickness := base_thick + (0.6 if (focus >= 0 && is_incident) else 0)
		// Only show text label on hovered/selected edge to avoid wire text clutter.
		lbl: cstring = nil
		if is_edge_hot && e.label != "" {
			lbl = strings.clone_to_cstring(e.label, context.temp_allocator)
		}
		nc.canvas_link(cv, from_pt, to_pt, edge_color(e.kind, alpha), thickness = thickness, label = lbl, index = ei)
	}

	// Nodes.
	rows_buf := make([dynamic]nc.Canvas_Row, context.temp_allocator)
	for &n, ni in g.nodes {
		clear(&rows_buf)
		has_in := false
		has_out := false
		for e in g.edges {
			if e.to == ni do has_in = true
			if e.from == ni do has_out = true
		}
		if len(n.rows) == 0 {
			append(&rows_buf, nc.Canvas_Row{
				label = strings.clone_to_cstring(n.kind, context.temp_allocator),
				value = "",
				port  = has_in,
				col   = n.color,
			})
		} else {
			for r, ri in n.rows {
				append(&rows_buf, nc.Canvas_Row{
					label = strings.clone_to_cstring(r.label, context.temp_allocator),
					value = strings.clone_to_cstring(r.value, context.temp_allocator),
					port  = has_in && ri == 0,
					col   = n.color,
				})
			}
		}
		dim := n.dimmed || (focus >= 0 && !node_lit[ni])
		title_cs := strings.clone_to_cstring(n.title, context.temp_allocator)
		nc.canvas_node(cv, ni, &n.pos, title_cs, n.color, rows_buf[:], has_out = has_out, out_row = 0, movable = true, dimmed = dim)

		// Detect double-click on a node to re-center.
		if cv.sel == ni && im.IsMouseDoubleClicked(.Left) && hovered_node == ni {
			double_clicked = ni
		}
	}
	return
}
