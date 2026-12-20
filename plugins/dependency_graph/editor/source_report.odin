package dependency_graph_editor

// Build Report graph source & Report-to-Report diff:
// - Discovers builds/*_report.json files
// - Renders the included-plugin DAG with packed asset size badges & reasons
// - Compares two Build_Report files (plugin deltas + wasm/data/asset size deltas)

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "moonhug:editor/builder"
import "moonhug:editor/inspector"

// Project-relative paths of all `builds/*_report.json` files, sorted. Temp.
discover_build_reports :: proc() -> []string {
	out := make([dynamic]string, context.temp_allocator)
	builds_dir := "builds"
	if proj, ok := builder.project_dir(); ok {
		builds_dir, _ = filepath.join({proj, "builds"}, context.temp_allocator)
	}
	handle, err := os.open(builds_dir)
	if err != nil do return out[:]
	defer os.close(handle)
	entries, rerr := os.read_dir(handle, -1, context.temp_allocator)
	if rerr != nil do return out[:]
	for e in entries {
		if e.type == .Directory do continue
		if !strings.has_suffix(e.name, builder.REPORT_SUFFIX) do continue
		append(&out, fmt.tprintf("builds/%s", e.name))
	}
	slice.sort(out[:])
	return out[:]
}

// Extracts the owning plugin name from a project-relative path like
// "packages/physics2d/assets/..." or "" if not inside a package.
plugin_of_report_path :: proc(path: string) -> string {
	PREFIX :: "packages/"
	if !strings.has_prefix(path, PREFIX) do return ""
	rest := path[len(PREFIX):]
	if slash := strings.index_byte(rest, '/'); slash > 0 do return rest[:slash]
	return ""
}

// Computes packed asset size per plugin from a Build_Report. Caller owns map.
report_plugin_sizes :: proc(r: ^builder.Build_Report, allocator := context.temp_allocator) -> map[string]i64 {
	sizes := make(map[string]i64, allocator)
	for f in r.files {
		src := f.asset if f.asset != "" else f.path
		pkg := plugin_of_report_path(src)
		if pkg != "" {
			sizes[pkg] += f.size
		}
	}
	return sizes
}

// Builds a rooted DAG of all plugins included in `r`, layered from the build's
// root package(s) outward, with packed asset size & native library badges.
build_report_graph :: proc(
	r: ^builder.Build_Report,
	deps := inspector.plugin_deps,
	allocator := context.allocator,
	minimal := true,
) -> (g: Dep_Graph) {
	context.allocator = allocator
	g.center_idx = -1
	if len(r.plugins) == 0 do return

	g.title = strings.clone(r.name)
	if r.target == "web" {
		g.subtitle = fmt.aprintf("%s (%s) — %s total, wasm %s (%s gz), %d plugins",
			r.target, r.optimization, format_bytes(r.totals.total),
			format_bytes(r.totals.binary), format_bytes(r.totals.wasm_gzip), len(r.plugins))
	} else {
		g.subtitle = fmt.aprintf("%s (%s) — %s total, binary %s, %d plugins",
			r.target, r.optimization, format_bytes(r.totals.total),
			format_bytes(r.totals.binary), len(r.plugins))
	}

	sizes := report_plugin_sizes(r, context.temp_allocator)
	in_report := make(map[string]bool, context.temp_allocator)
	why_of := make(map[string]string, context.temp_allocator)
	for p in r.plugins {
		in_report[p.name] = true
		why_of[p.name] = p.why
	}

	// Identify root plugins: those with no incoming compile/content edge from
	// another included plugin (or whose `why` says "the game" / "start scene" / "profile").
	has_incoming := make(map[string]bool, context.temp_allocator)
	for d in deps {
		if !(d.compile || d.content) do continue
		if d.plugin in in_report && d.needs in in_report && d.plugin != d.needs {
			has_incoming[d.needs] = true
		}
	}

	// Compute topological layers via BFS from roots.
	layer_of := make(map[string]int, context.temp_allocator)
	queue := make([dynamic]string, context.temp_allocator)
	for p in r.plugins {
		if !(p.name in has_incoming) {
			layer_of[p.name] = 0
			append(&queue, p.name)
		}
	}
	if len(queue) == 0 {
		// Cycle fallback: put the first plugin at layer 0.
		layer_of[r.plugins[0].name] = 0
		append(&queue, r.plugins[0].name)
	}
	for qi := 0; qi < len(queue); qi += 1 {
		cur := queue[qi]
		cur_l := layer_of[cur]
		for d in deps {
			if d.plugin != cur || !(d.compile || d.content) do continue
			if !(d.needs in in_report) || d.needs == cur do continue
			next_l := cur_l + 1
			if existing, has := layer_of[d.needs]; !has || next_l > existing {
				if next_l <= 8 {
					layer_of[d.needs] = next_l
					append(&queue, d.needs)
				}
			}
		}
	}
	for p in r.plugins {
		if !(p.name in layer_of) do layer_of[p.name] = 1
	}

	node_of := make(map[string]int, context.temp_allocator)
	for p in r.plugins {
		l := layer_of[p.name]
		col := COL_BUILD if l == 0 else COL_USES
		idx := graph_add_node(&g, p.name, p.name, p.why, "plugin", l, col, allocator)
		sz := sizes[p.name]
		g.nodes[idx].size_bytes = sz
		if sz > 0 {
			graph_node_add_row(&g, idx, "assets", format_bytes(sz), allocator)
		} else {
			graph_node_add_row(&g, idx, "assets", "code only", allocator)
		}
		if p.why != "" {
			short_why := p.why if len(p.why) <= 22 else fmt.tprintf("%s...", p.why[:19])
			graph_node_add_row(&g, idx, "why", short_why, allocator)
		}
		for lib in r.native_libraries {
			if lib.plugin == p.name {
				graph_node_add_row(&g, idx, "links", filepath.base(lib.file), allocator)
			}
		}
		node_of[p.name] = idx
		if g.center_idx < 0 && l == 0 do g.center_idx = idx
	}

	for d in deps {
		if !(d.compile || d.content) do continue
		fi, fhas := node_of[d.plugin]
		ti, thas := node_of[d.needs]
		if !fhas || !thas do continue
		ek := Edge_Kind.Compile_And_Content if (d.compile && d.content) else (Edge_Kind.Compile if d.compile else Edge_Kind.Content)
		why := why_of[d.needs]
		if why == "" do why = fmt.tprintf("%s -> %s (%s)", d.plugin, d.needs, edge_kind_label(ek))
		graph_add_edge(&g, fi, ti, ek, edge_kind_label(ek), why, allocator)
	}

	graph_mark_redundant_edges(&g)
	graph_layout(&g)
	if minimal do graph_apply_filters(&g, 0, true, false, true)
	return
}

// --- Report Diff ---

Asset_Size_Delta :: struct {
	path:   string,
	size_a: i64,
	size_b: i64,
	delta:  i64,
}

Report_Diff :: struct {
	total_delta:     i64,
	binary_delta:    i64,
	wasm_gzip_delta: i64,
	data_delta:      i64,
	added_plugins:   [dynamic]string,
	removed_plugins: [dynamic]string,
	file_deltas:     [dynamic]Asset_Size_Delta,
}

report_diff_destroy :: proc(d: ^Report_Diff, allocator := context.allocator) {
	context.allocator = allocator
	for s in d.added_plugins do delete(s)
	delete(d.added_plugins)
	for s in d.removed_plugins do delete(s)
	delete(d.removed_plugins)
	for f in d.file_deltas do delete(f.path)
	delete(d.file_deltas)
	d^ = {}
}

// Computes B minus A across totals, plugins, and individual shipped files.
compute_report_diff :: proc(a, b: ^builder.Build_Report, allocator := context.allocator) -> (d: Report_Diff) {
	context.allocator = allocator
	d.total_delta = b.totals.total - a.totals.total
	d.binary_delta = b.totals.binary - a.totals.binary
	d.wasm_gzip_delta = b.totals.wasm_gzip - a.totals.wasm_gzip
	d.data_delta = b.totals.data - a.totals.data

	a_plugs := make(map[string]bool, context.temp_allocator)
	b_plugs := make(map[string]bool, context.temp_allocator)
	for p in a.plugins do a_plugs[p.name] = true
	for p in b.plugins do b_plugs[p.name] = true
	for p in b.plugins do if !(p.name in a_plugs) do append(&d.added_plugins, strings.clone(p.name))
	for p in a.plugins do if !(p.name in b_plugs) do append(&d.removed_plugins, strings.clone(p.name))
	slice.sort(d.added_plugins[:])
	slice.sort(d.removed_plugins[:])

	a_files := make(map[string]i64, context.temp_allocator)
	b_files := make(map[string]i64, context.temp_allocator)
	all_keys := make(map[string]bool, context.temp_allocator)
	file_key :: proc(f: builder.Report_File) -> string {
		return f.asset if f.asset != "" else f.path
	}
	for f in a.files {
		k := file_key(f)
		a_files[k] += f.size
		all_keys[k] = true
	}
	for f in b.files {
		k := file_key(f)
		b_files[k] += f.size
		all_keys[k] = true
	}
	for k in all_keys {
		sa := a_files[k]
		sb := b_files[k]
		delta := sb - sa
		if delta == 0 do continue
		append(&d.file_deltas, Asset_Size_Delta{
			path   = strings.clone(k),
			size_a = sa,
			size_b = sb,
			delta  = delta,
		})
	}
	slice.cold_sort_by(d.file_deltas[:], proc(x, y: Asset_Size_Delta) -> bool {
		ax := x.delta if x.delta >= 0 else -x.delta
		ay := y.delta if y.delta >= 0 else -y.delta
		if ax != ay do return ax > ay
		return x.path < y.path
	})
	return
}
