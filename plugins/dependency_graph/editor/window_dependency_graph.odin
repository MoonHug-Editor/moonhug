package dependency_graph_editor

// The Dependency Graph & Build Inspector editor window:
// - Plugin mode: focused Used-by <- Selected -> Uses graph for 1 plugin
// - Build Report mode: rooted included-plugin DAG + packed size badges + per-plugin asset table
// - Report Diff mode: compare two builds/*_report.json files (totals, plugins, file deltas)
// - Asset mode: forward & reverse asset GUID reference viewer (Unreal Reference Viewer style)

import "base:runtime"
import "core:encoding/uuid"
import "core:fmt"
import "core:strings"
import im "moonhug:external/odin-imgui"
import "moonhug:editor/builder"
import "moonhug:editor/icons"
import "moonhug:editor/inspector"
import nc "moonhug:editor/node_canvas"
import wnd "moonhug:editor/window"
import "moonhug:libs/assets"
import "moonhug:libs/core"

Graph_Mode :: enum {
	Plugin,
	Build_Report,
	Report_Diff,
	Asset,
}

@(private = "file")
_State :: struct {
	initialized:      bool,
	mode:             Graph_Mode,
	pending_tab:      Graph_Mode,
	has_pending_tab:  bool,
	canvas:           nc.Node_Canvas,
	graph:            Dep_Graph,
	needs_fit:        bool,

	// Plugin mode
	selected_plugin:  string,
	depth:            i32,
	show_tests:       bool,
	hide_engine:      bool,
	minimal:          bool,
	filter_buf:       [128]u8,

	// Build Report mode
	report_path:      string,
	report:           builder.Build_Report,
	has_report:       bool,

	// Report Diff mode
	diff_path_a:      string,
	diff_path_b:      string,
	diff_report_a:    builder.Build_Report,
	diff_report_b:    builder.Build_Report,
	has_diff_a:       bool,
	has_diff_b:       bool,
	diff:             Report_Diff,
	has_diff:         bool,

	// Asset mode
	asset_index:      Asset_Ref_Index,
	selected_asset:   core.Asset_GUID,
	asset_filter_buf: [128]u8,

	// Bottom detail pane split
	detail_ratio:     f32,
}

@(private = "file")
_st: _State

@(init)
_init_dependency_graph :: proc "contextless" () {
	context = runtime.default_context()
	inspector.register_dependency_graph_opener(_open_from_hook)
}

@(menu_item={path="Assets/Show Dependencies", order=390, help="Open the Dependency Graph for the selected asset or package"})
menu_show_dependencies :: proc() {
	path := inspector.get_file_path()
	if path != "" {
		if strings.has_suffix(path, builder.REPORT_SUFFIX) {
			_open_from_hook(.Build_Report, path)
			return
		}
		_open_from_hook(.Asset, path)
		return
	}
	_ensure_init()
	wnd.open("dependency_graph")
}

@(private = "file")
_cstr :: proc(format: string, args: ..any) -> cstring {
	return strings.clone_to_cstring(fmt.tprintf(format, ..args), context.temp_allocator)
}

@(private = "file")
_ensure_init :: proc() {
	if _st.initialized do return
	_st.initialized = true
	nc.canvas_init(&_st.canvas)
	_st.depth = 2
	_st.minimal = true
	_st.detail_ratio = 0.28
	_st.graph.center_idx = -1

	// Pick a sensible initial plugin (physics2d or engine or first available).
	plugins := list_all_plugins()
	if len(plugins) > 0 {
		initial := plugins[0]
		for p in plugins {
			if p == "physics2d" { initial = p; break }
		}
		_select_plugin(initial)
	}
}

// Entry point called by core editor hooks (mh_plugin.json inspector, Build
// Profiles report panel, Project window context menu).
@(private = "file")
_switch_mode :: proc(m: Graph_Mode) {
	_st.mode = m
	_st.pending_tab = m
	_st.has_pending_tab = true
}

@(private = "file")
_open_from_hook :: proc(kind: inspector.Dep_Graph_Target_Kind, target: string) {
	_ensure_init()
	wnd.open("dependency_graph")
	switch kind {
	case .Plugin:
		_switch_mode(.Plugin)
		_select_plugin(target)
	case .Build_Report:
		_switch_mode(.Build_Report)
		_select_report(target)
	case .Asset:
		_switch_mode(.Asset)
		if !_st.asset_index.built && !asset_ref_index_scanning() do asset_ref_index_start_async()
		if g, ok := assets.asset_db_get_guid(target); ok {
			_select_asset(core.Asset_GUID(g))
		} else if id, uerr := uuid.read(target); uerr == nil {
			_select_asset(core.Asset_GUID(id))
		}
	}
}

@(private = "file")
_select_plugin :: proc(name: string) {
	if name == "" do return
	alloc := runtime.default_allocator()
	next := strings.clone(name, alloc)
	delete(_st.selected_plugin, alloc)
	_st.selected_plugin = next
	graph_destroy(&_st.graph, alloc)
	_st.graph = build_plugin_graph(_st.selected_plugin, int(_st.depth), _st.show_tests, all_plugin_deps(), alloc, _st.hide_engine, _st.minimal)
	_st.canvas.sel = _st.graph.center_idx
	_st.canvas.sel_link = -1
	_st.needs_fit = true
}

@(private = "file")
_select_report :: proc(path: string) {
	alloc := runtime.default_allocator()
	next := strings.clone(path, alloc)
	delete(_st.report_path, alloc)
	_st.report_path = next
	if _st.has_report {
		builder.report_destroy(&_st.report, alloc)
		_st.has_report = false
	}
	graph_destroy(&_st.graph, alloc)
	if _st.report_path != "" {
		_st.report, _st.has_report = builder.report_read(_st.report_path, alloc)
		if _st.has_report {
			_st.graph = build_report_graph(&_st.report, all_plugin_deps(), alloc, _st.minimal)
		}
	}
	_st.canvas.sel = _st.graph.center_idx
	_st.canvas.sel_link = -1
	_st.needs_fit = true
}

@(private = "file")
_select_asset :: proc(guid: core.Asset_GUID) {
	alloc := runtime.default_allocator()
	_st.selected_asset = guid
	if !_st.asset_index.built && !asset_ref_index_scanning() do asset_ref_index_start_async()
	graph_destroy(&_st.graph, alloc)
	_st.graph = build_asset_graph(&_st.asset_index, guid, int(_st.depth), alloc, _st.minimal)
	_st.canvas.sel = _st.graph.center_idx
	_st.canvas.sel_link = -1
	_st.needs_fit = true
}

@(private = "file")
_recompute_diff :: proc() {
	alloc := runtime.default_allocator()
	if _st.has_diff {
		report_diff_destroy(&_st.diff, alloc)
		_st.has_diff = false
	}
	if _st.has_diff_a && _st.has_diff_b {
		_st.diff = compute_report_diff(&_st.diff_report_a, &_st.diff_report_b, alloc)
		_st.has_diff = true
	}
}

@(private = "file")
_load_diff_side :: proc(is_b: bool, path: string) {
	alloc := runtime.default_allocator()
	next := strings.clone(path, alloc)
	if !is_b {
		delete(_st.diff_path_a, alloc)
		_st.diff_path_a = next
		if _st.has_diff_a {
			builder.report_destroy(&_st.diff_report_a, alloc)
			_st.has_diff_a = false
		}
		if _st.diff_path_a != "" do _st.diff_report_a, _st.has_diff_a = builder.report_read(_st.diff_path_a, alloc)
	} else {
		delete(_st.diff_path_b, alloc)
		_st.diff_path_b = next
		if _st.has_diff_b {
			builder.report_destroy(&_st.diff_report_b, alloc)
			_st.has_diff_b = false
		}
		if _st.diff_path_b != "" do _st.diff_report_b, _st.has_diff_b = builder.report_read(_st.diff_path_b, alloc)
	}
	_recompute_diff()
}

@(editor_window={id="dependency_graph", title="Dependency Graph", icon="HUB", width=1040, height=640})
dependency_graph_window_draw :: proc(w: ^wnd.Window) {
	_ensure_init()

	// Apply finished background asset reference scan on the main thread.
	if asset_ref_index_poll(&_st.asset_index, runtime.default_allocator()) {
		if _st.mode == .Asset && _st.selected_asset != {} {
			_select_asset(_st.selected_asset)
		}
	}

	// Mode selector bar.
	_draw_toolbar()
	im.Separator()

	if _st.mode == .Report_Diff {
		_draw_report_diff_view()
		return
	}

	// Graph canvas + resizable bottom detail/asset pane.
	avail := im.GetContentRegionAvail()
	detail_h := clamp(avail.y * _st.detail_ratio, 110, max(avail.y - 160, 110))
	canvas_h := max(avail.y - detail_h - 8, 120)

	if im.BeginChild("##dep_graph_canvas_host", {0, canvas_h}) {
		if nc.canvas_begin(&_st.canvas, "##dep_graph_canvas") {
			if _st.needs_fit && _st.graph.has_bounds {
				nc.canvas_frame(&_st.canvas, _st.graph.bounds_lo, _st.graph.bounds_hi)
				_st.needs_fit = false
			}
			dbl := graph_draw_on_canvas(&_st.canvas, &_st.graph)
			nc.canvas_end(&_st.canvas)

			if dbl >= 0 && dbl < len(_st.graph.nodes) {
				node := _st.graph.nodes[dbl]
				switch _st.mode {
				case .Plugin:
					_select_plugin(node.id)
				case .Build_Report:
					_switch_mode(.Plugin)
					_select_plugin(node.id)
				case .Asset:
					if !node.missing && node.asset_guid != {} {
						_select_asset(node.asset_guid)
					}
				case .Report_Diff:
				}
			}
		}
	}
	im.EndChild()

	// Splitter handle.
	im.InvisibleButton("##dep_graph_split", {-1, 6})
	if im.IsItemHovered() || im.IsItemActive() do im.SetMouseCursor(.ResizeNS)
	if im.IsItemActive() && avail.y > 0 {
		_st.detail_ratio = clamp(_st.detail_ratio - im.GetIO().MouseDelta.y / avail.y, 0.15, 0.65)
	}
	im.Separator()

	if im.BeginChild("##dep_graph_details", {0, 0}) {
		_draw_details_pane()
	}
	im.EndChild()
}

@(private = "file")
_draw_toolbar :: proc() {
	// Real ImGui tabs for switching graph mode.
	if im.BeginTabBar("##dep_graph_tabs") {
		tab_flags :: proc(m: Graph_Mode) -> im.TabItemFlags {
			if _st.has_pending_tab && _st.pending_tab == m do return {.SetSelected}
			return {}
		}
		if im.BeginTabItem(_cstr("%s Plugin", icons.ICON_MD_EXTENSION), nil, tab_flags(.Plugin)) {
			if _st.mode != .Plugin {
				_st.mode = .Plugin
				if _st.selected_plugin != "" do _select_plugin(_st.selected_plugin)
			}
			im.EndTabItem()
		}
		if im.BeginTabItem(_cstr("%s Build Report", icons.ICON_MD_BUILD), nil, tab_flags(.Build_Report)) {
			if _st.mode != .Build_Report {
				_st.mode = .Build_Report
				if _st.report_path == "" {
					reports := discover_build_reports()
					if len(reports) > 0 do _select_report(reports[0])
				} else {
					_select_report(_st.report_path)
				}
			}
			im.EndTabItem()
		}
		if im.BeginTabItem(_cstr("%s Report Diff", icons.ICON_MD_SWAP_HORIZ), nil, tab_flags(.Report_Diff)) {
			if _st.mode != .Report_Diff {
				_st.mode = .Report_Diff
				reports := discover_build_reports()
				if _st.diff_path_a == "" && len(reports) > 0 do _load_diff_side(false, reports[0])
				if _st.diff_path_b == "" && len(reports) > 1 do _load_diff_side(true, reports[1])
				else if _st.diff_path_b == "" && len(reports) > 0 do _load_diff_side(true, reports[0])
			}
			im.EndTabItem()
		}
		if im.BeginTabItem(_cstr("%s Asset", icons.ICON_MD_ACCOUNT_TREE), nil, tab_flags(.Asset)) {
			if _st.mode != .Asset {
				_st.mode = .Asset
				if !_st.asset_index.built && !asset_ref_index_scanning() do asset_ref_index_start_async()
				if _st.selected_asset != {} {
					_select_asset(_st.selected_asset)
				} else {
					all := list_all_assets()
					if len(all) > 0 {
						if g, ok := assets.asset_db_get_guid(all[0]); ok do _select_asset(core.Asset_GUID(g))
					}
				}
			}
			im.EndTabItem()
		}
		_st.has_pending_tab = false
		im.EndTabBar()
	}

	switch _st.mode {
	case .Plugin:
		plugins := list_all_plugins()
		im.SetNextItemWidth(220)
		preview := _cstr("%s", _st.selected_plugin if _st.selected_plugin != "" else "(select plugin)")
		if im.BeginCombo("##plugin_pick", preview) {
			im.SetNextItemWidth(-1)
			im.InputTextWithHint("##plugin_filter", "Filter...", cstring(&_st.filter_buf[0]), len(_st.filter_buf))
			filter := strings.to_lower(strings.trim_space(string(cstring(&_st.filter_buf[0]))), context.temp_allocator)
			for p in plugins {
				if filter != "" && !strings.contains(strings.to_lower(p, context.temp_allocator), filter) do continue
				sel := p == _st.selected_plugin
				if im.Selectable(_cstr("%s", p), sel) do _select_plugin(p)
			}
			im.EndCombo()
		}
		im.SameLine()
		im.SetNextItemWidth(80)
		if im.SliderInt("Depth", &_st.depth, 1, 4) do _select_plugin(_st.selected_plugin)
		im.SameLine()
		if im.Checkbox("Minimal", &_st.minimal) do _select_plugin(_st.selected_plugin)
		im.SameLine()
		if im.Checkbox("Hide engine", &_st.hide_engine) do _select_plugin(_st.selected_plugin)
		im.SameLine()
		if im.Checkbox("Tests", &_st.show_tests) do _select_plugin(_st.selected_plugin)
		im.SameLine()
		if im.Button(_cstr("%s Fit", icons.ICON_MD_FIT_SCREEN)) do _st.needs_fit = true
		_draw_edge_legend(true)

	case .Build_Report:
		reports := discover_build_reports()
		im.SetNextItemWidth(300)
		preview := _cstr("%s", _st.report_path if _st.report_path != "" else "(no builds/*_report.json)")
		if im.BeginCombo("##report_pick", preview) {
			for rp in reports {
				if im.Selectable(_cstr("%s", rp), rp == _st.report_path) do _select_report(rp)
			}
			im.EndCombo()
		}
		im.SameLine()
		if im.Checkbox("Minimal", &_st.minimal) do _select_report(_st.report_path)
		im.SameLine()
		if im.Button(_cstr("%s Reload", icons.ICON_MD_REFRESH)) do _select_report(_st.report_path)
		im.SameLine()
		if im.Button(_cstr("%s Fit", icons.ICON_MD_FIT_SCREEN)) do _st.needs_fit = true
		_draw_edge_legend(false)

	case .Report_Diff:
		reports := discover_build_reports()
		im.TextUnformatted("Base (A):")
		im.SameLine()
		im.SetNextItemWidth(240)
		if im.BeginCombo("##diff_a", _cstr("%s", _st.diff_path_a if _st.diff_path_a != "" else "(select)")) {
			for rp in reports {
				if im.Selectable(_cstr("%s", rp), rp == _st.diff_path_a) do _load_diff_side(false, rp)
			}
			im.EndCombo()
		}
		im.SameLine()
		im.TextUnformatted("New (B):")
		im.SameLine()
		im.SetNextItemWidth(240)
		if im.BeginCombo("##diff_b", _cstr("%s", _st.diff_path_b if _st.diff_path_b != "" else "(select)")) {
			for rp in reports {
				if im.Selectable(_cstr("%s", rp), rp == _st.diff_path_b) do _load_diff_side(true, rp)
			}
			im.EndCombo()
		}

	case .Asset:
		all := list_all_assets()
		cur_path, _ := assets.asset_db_get_path(uuid.Identifier(_st.selected_asset))
		im.SetNextItemWidth(300)
		preview := _cstr("%s", cur_path if cur_path != "" else "(select asset)")
		if im.BeginCombo("##asset_pick", preview) {
			im.SetNextItemWidth(-1)
			im.InputTextWithHint("##asset_filter", "Filter path...", cstring(&_st.asset_filter_buf[0]), len(_st.asset_filter_buf))
			filter := strings.to_lower(strings.trim_space(string(cstring(&_st.asset_filter_buf[0]))), context.temp_allocator)
			for p in all {
				if filter != "" && !strings.contains(strings.to_lower(p, context.temp_allocator), filter) do continue
				if im.Selectable(_cstr("%s", p), p == cur_path) {
					if g, ok := assets.asset_db_get_guid(p); ok do _select_asset(core.Asset_GUID(g))
				}
			}
			im.EndCombo()
		}
		im.SameLine()
		im.SetNextItemWidth(80)
		if im.SliderInt("Depth", &_st.depth, 1, 4) do _select_asset(_st.selected_asset)
		im.SameLine()
		if im.Checkbox("Minimal", &_st.minimal) do _select_asset(_st.selected_asset)
		im.SameLine()
		if asset_ref_index_scanning() {
			im.TextDisabledUnformatted("Scanning...")
		} else if im.Button(_cstr("%s Rescan", icons.ICON_MD_REFRESH)) {
			asset_ref_index_start_async()
		}
		im.SameLine()
		if im.Button(_cstr("%s Fit", icons.ICON_MD_FIT_SCREEN)) do _st.needs_fit = true
	}
}

@(private = "file")
_draw_edge_legend :: proc(include_tests: bool) {
	im.SameLine()
	im.TextDisabledUnformatted("|")
	im.SameLine()
	im.TextColoredUnformatted({0.35, 0.65, 0.98, 1.0}, "compile")
	im.SameLine()
	im.TextColoredUnformatted({0.95, 0.68, 0.25, 1.0}, "content")
	im.SameLine()
	im.TextColoredUnformatted({0.45, 0.85, 0.62, 1.0}, "both")
	if include_tests && _st.show_tests {
		im.SameLine()
		im.TextColoredUnformatted({0.62, 0.56, 0.72, 1.0}, "tests")
	}
}

@(private = "file")
_draw_details_pane :: proc() {
	// Edge selection details take priority when an edge is clicked.
	if _st.canvas.sel_link >= 0 && _st.canvas.sel_link < len(_st.graph.edges) {
		e := _st.graph.edges[_st.canvas.sel_link]
		im.TextUnformatted(_cstr("Edge: %s  ->  %s  (%s)", _st.graph.nodes[e.from].title, _st.graph.nodes[e.to].title, e.label))
		if e.why != "" do im.TextDisabledUnformatted(_cstr("%s", e.why))
		return
	}

	sel := _st.canvas.sel
	if sel < 0 || sel >= len(_st.graph.nodes) do sel = _st.graph.center_idx
	if sel < 0 || sel >= len(_st.graph.nodes) {
		im.TextDisabledUnformatted("Select a plugin, build report, or asset above. Double-click any node to re-center.")
		return
	}

	n := _st.graph.nodes[sel]
	im.TextUnformatted(_cstr("%s", n.title))
	im.SameLine()
	im.TextDisabledUnformatted(_cstr("[%s]  %s", n.kind, n.subtitle))

	if _st.mode == .Plugin && sel != _st.graph.center_idx {
		im.SameLine()
		if im.SmallButton("Focus this plugin") do _select_plugin(n.id)
	}
	if _st.mode == .Build_Report {
		im.SameLine()
		if im.SmallButton("Open in Plugin Graph") {
			_switch_mode(.Plugin)
			_select_plugin(n.id)
			return
		}
	}
	if _st.mode == .Asset && !n.missing && n.asset_guid != {} {
		im.SameLine()
		if im.SmallButton("Ping in Project") {
			core.inspector_request_ping_asset(n.asset_guid)
		}
		if sel != _st.graph.center_idx {
			im.SameLine()
			if im.SmallButton("Focus this asset") do _select_asset(n.asset_guid)
		}
	}

	if _st.mode == .Build_Report && _st.has_report {
		// Show packed assets belonging to the selected plugin (or all if none match).
		flags := im.TableFlags_RowBg | im.TableFlags_BordersInnerV | im.TableFlags_ScrollY | im.TableFlags_SizingStretchProp
		if im.BeginTable("##report_pkg_assets", 2, flags, {0, 0}) {
			im.TableSetupColumn("Shipped file / asset")
			im.TableSetupColumn("Size", {.WidthFixed}, 90)
			im.TableHeadersRow()
			for f in _st.report.files {
				src := f.asset if f.asset != "" else f.path
				if plugin_of_report_path(src) != n.id do continue
				im.TableNextRow()
				im.TableNextColumn()
				im.TextUnformatted(_cstr("%s", src))
				im.TableNextColumn()
				im.TextUnformatted(_cstr("%s", format_bytes(f.size)))
			}
			im.EndTable()
		}
	} else {
		// Summary of incoming / outgoing edges for the selected node.
		im.Spacing()
		im.TextDisabledUnformatted("Double-click any node to re-center. Click any edge to inspect why it exists.")
		for e in _st.graph.edges {
			if e.from == sel {
				im.BulletText("%s", _cstr("uses %s (%s)", _st.graph.nodes[e.to].title, e.label))
			} else if e.to == sel {
				im.BulletText("%s", _cstr("used by %s (%s)", _st.graph.nodes[e.from].title, e.label))
			}
		}
	}
}

@(private = "file")
_draw_report_diff_view :: proc() {
	if !_st.has_diff {
		im.TextDisabledUnformatted("Select two build reports (builds/*_report.json) above to compare.")
		return
	}
	d := &_st.diff
	delta_col :: proc(v: i64) -> im.Vec4 {
		if v > 0 do return {0.95, 0.42, 0.42, 1.0}
		if v < 0 do return {0.42, 0.88, 0.55, 1.0}
		return {0.75, 0.75, 0.75, 1.0}
	}
	fmt_delta :: proc(v: i64) -> cstring {
		prefix := "+" if v > 0 else ""
		return _cstr("%s%s", prefix, format_bytes(v))
	}

	im.TextUnformatted(_cstr("A: %s (%s)", _st.diff_report_a.name, format_bytes(_st.diff_report_a.totals.total)))
	im.SameLine()
	im.TextUnformatted("  ->  ")
	im.SameLine()
	im.TextUnformatted(_cstr("B: %s (%s)", _st.diff_report_b.name, format_bytes(_st.diff_report_b.totals.total)))

	im.TextUnformatted("Total:")
	im.SameLine()
	im.TextColoredUnformatted(delta_col(d.total_delta), fmt_delta(d.total_delta))
	im.SameLine()
	im.TextUnformatted("   Binary/WASM:")
	im.SameLine()
	im.TextColoredUnformatted(delta_col(d.binary_delta), fmt_delta(d.binary_delta))
	if _st.diff_report_a.totals.wasm_gzip > 0 || _st.diff_report_b.totals.wasm_gzip > 0 {
		im.SameLine()
		im.TextUnformatted("   WASM gz:")
		im.SameLine()
		im.TextColoredUnformatted(delta_col(d.wasm_gzip_delta), fmt_delta(d.wasm_gzip_delta))
	}
	im.SameLine()
	im.TextUnformatted("   Data:")
	im.SameLine()
	im.TextColoredUnformatted(delta_col(d.data_delta), fmt_delta(d.data_delta))

	if len(d.added_plugins) > 0 || len(d.removed_plugins) > 0 {
		im.SeparatorText("Plugin changes")
		for p in d.added_plugins do im.TextColoredUnformatted({0.95, 0.42, 0.42, 1.0}, _cstr("+ %s", p))
		for p in d.removed_plugins do im.TextColoredUnformatted({0.42, 0.88, 0.55, 1.0}, _cstr("- %s", p))
	}

	im.SeparatorText(_cstr("Changed files (%d)", len(d.file_deltas)))
	flags := im.TableFlags_RowBg | im.TableFlags_BordersInnerV | im.TableFlags_ScrollY | im.TableFlags_SizingStretchProp
	if im.BeginTable("##diff_files", 4, flags, {0, 0}) {
		im.TableSetupColumn("File / Asset")
		im.TableSetupColumn("Base (A)", {.WidthFixed}, 90)
		im.TableSetupColumn("New (B)", {.WidthFixed}, 90)
		im.TableSetupColumn("Delta", {.WidthFixed}, 95)
		im.TableHeadersRow()
		for f in d.file_deltas {
			im.TableNextRow()
			im.TableNextColumn()
			im.TextUnformatted(_cstr("%s", f.path))
			im.TableNextColumn()
			im.TextUnformatted(_cstr("%s", format_bytes(f.size_a)))
			im.TableNextColumn()
			im.TextUnformatted(_cstr("%s", format_bytes(f.size_b)))
			im.TableNextColumn()
			im.TextColoredUnformatted(delta_col(f.delta), fmt_delta(f.delta))
		}
		im.EndTable()
	}
}
