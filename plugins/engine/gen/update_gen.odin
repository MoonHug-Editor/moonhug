package engine_gen

// update_gen: ECS prebuild module.
//
//   provide  - iterate the decls, recognise proc decls in an installed package's
//              runtime package carrying an update attribute (below),
//              add Update_GenComp.
//   generate - iterate the {decls, updates} join view, sort by order, build
//              update_generated.odin with BOTH dispatchers, `__ticks` (the
//              dispatchers as engine.Tick_Hooks) and `__frame_tick`, which runs
//              a frame through engine.frame_tick. The game's loop uses those
//              two, never the dispatchers. The editor plays through its own
//              copy in the registration bundle (_generate_editor).
//
// __update runs per frame (view-side work). __fixed_update runs per fixed
// tick, driven by the app loop's accumulator (plugins/engine/fixed_tick.odin); a
// subscriber's divisor=N runs it every Nth tick at fixed_dt * N. __late_update
// runs after __update, the last stage before rendering.
//
// Each stage has two attributes, interleaved by order in one dispatcher:
//
//   @(update={order=1})                       // a system: loops itself
//   tween_tick :: proc(dt: f32)
//
//   @(comp_fixed_update={component=Spinner})  // per component: the loop is generated
//   comp_fixed_update_Spinner :: proc(dt: f32, s: ^Spinner)
//
// The comp_ attributes (comp_update, comp_late_update, comp_fixed_update) name
// a @(component) or @(poolable) type and are the only per-component shape: a
// plain attribute with component= stops the build. The proc is named
// `<attribute>_<T>`, which the generator enforces. The generated wrapper `__<proc>` iterates its pool,
// skips disabled components (a poolable has no `enabled`, every alive item
// runs) and calls the proc.

import "core:fmt"
import "core:strings"
import "core:slice"
import db "moonhug:prebuild/gen_db"
import "moonhug:prebuild/gen_facts"
import "moonhug:prebuild/plugin_facts"

Update_Kind :: enum {
	Frame, // @(update)
	Late,  // @(late_update)
	Fixed, // @(fixed_update)
}

// Update_GenComp marks a DeclInfo entity as an @update / @fixed_update proc.
// The proc's name lives on the entity's DeclInfo.
Update_GenComp :: struct {
	kind:      Update_Kind,
	order:     int,
	divisor:   int,    // fixed only; run every Nth tick (>= 1)
	component: string, // per-item shape: the unqualified type name, "" for a system
}


@(init)
_register_update :: proc "contextless" () {
	db.provider("update/provide", update_provide)
	db.generator("update/generate", update_generate)
}


update_provide :: proc(w: ^db.World) -> bool {
	_updates := db.get_or_create_comps(w, Update_GenComp)
	decls   := db.get_comps_DeclInfo()
	procs   := db.get_comps(w, gen_facts.Proc_GenComp)
	attrs   := db.get_comps(w, gen_facts.Attrs_GenComp)

	// @update / @fixed_update procs in an installed package's runtime
	// package (moonhug/packages/<name>, never its editor/ subpackage or
	// anything below it: the dispatchers are compiled into the game binary).
	m := db.all_of(db.r(decls), db.r(procs), db.r(attrs)); defer db.matcher_destroy(&m)
	for entity in db.matched(w, &m) {
		decl := db.get(decls, entity)
		if decl.name == "" do continue
		is_package := strings.has_prefix(decl.pkg_path, _PACKAGES_PREFIX) && !strings.has_suffix(decl.pkg_path, "/editor") && !strings.contains(decl.pkg_path, "/editor/")
		if !is_package do continue
		attr_set := db.get(attrs, entity)
		// Two attributes per stage: the plain one for a system, the comp_ one
		// for the per-component shape, which names its type.
		for k in Update_Kind {
			for per_item in ([2]bool{false, true}) {
				key := _attr_name(k, per_item)
				args, found := gen_facts.attr_find(attr_set, key)
				if !found do continue
				component := _component_arg(args)
				if per_item && component == "" {
					fmt.eprintf("update_gen: %s.%s: @(%s) runs once per component and needs component=T\n", decl.pkg.name, decl.name, key)
					return false
				}
				if !per_item && component != "" {
					fmt.eprintf("update_gen: %s.%s: @(%s) is a system, the per-component shape is @(%s={component=%s})\n", decl.pkg.name, decl.name, key, _attr_name(k, true), component)
					return false
				}
				if want := gen_facts.comp_proc_name(key, component); per_item && decl.name != want {
					fmt.eprintf("update_gen: %s.%s: a @(%s={{component=%s}}) proc is named %s\n", decl.pkg.name, decl.name, key, component, want)
					return false
				}
				divisor := k == .Fixed ? max(gen_facts.attr_int(args, "divisor"), 1) : 0
				db.set(_updates, entity, Update_GenComp{kind = k, order = gen_facts.attr_int(args, "order"), divisor = divisor, component = component})
			}
		}
	}
	return true
}

_PACKAGES_PREFIX :: "moonhug/packages/"

_UpdateRow :: struct {
	name:    string,
	pkg:     string, // "" for app procs; package name for packages: imports
	path:    string, // pkg_path: a subpackage imports by its folder, not its name
	order:   int,
	divisor: int,
	// Per-item shape, resolved from components_gen facts. component == "" is a system.
	component:     string,
	comp_pkg:      string, // the type's package, "" or "engine" for the engine
	comp_pkg_path: string,
	comp_plural:   string, // the pool accessor, or the World field for a poolable
	comp_poolable: bool,
}

// One dispatcher file PER RUNNABLE PACKAGE (a package with `main`, 0..N of
// them, docs/core/Plugins.md): the host's own ticks call unqualified, the
// ticks of the plugins its build holds go through collection imports, and
// every other package is left out (plugin_facts.build_includes).
update_generate :: proc(w: ^db.World) -> bool {
	frame_rows: [dynamic]_UpdateRow
	late_rows:  [dynamic]_UpdateRow
	fixed_rows: [dynamic]_UpdateRow
	defer { delete(frame_rows); delete(late_rows); delete(fixed_rows) }

	decls := db.get_comps_DeclInfo()
	_updates := db.get_comps(w, Update_GenComp)
	comps := db.get_comps(w, gen_facts.Component_GenComp)
	m := db.all_of(db.r(decls), db.r(_updates)); defer db.matcher_destroy(&m)
	for entity in db.matched(w, &m) {
		decl := db.get(decls, entity)
		update := db.get(_updates, entity)
		row := _UpdateRow{
			name      = decl.name,
			pkg       = decl.pkg.name,
			path      = decl.pkg_path,
			order     = update.order,
			divisor   = update.divisor,
			component = update.component,
		}
		if row.component != "" && !_resolve_component(w, decls, comps, &row) {
			fmt.eprintf("update_gen: %s.%s: component=%s is not a @(component) or @(poolable) type\n", decl.pkg.name, decl.name, row.component)
			return false
		}
		switch update.kind {
		case .Frame: append(&frame_rows, row)
		case .Late:  append(&late_rows, row)
		case .Fixed: append(&fixed_rows, row)
		}
	}

	// The wrapper is named after the proc, so two packages' per-item procs
	// with one name would generate one wrapper twice.
	_check_unique :: proc(rows: []_UpdateRow) -> bool {
		for a, i in rows do for b in rows[i + 1:] {
			if a.component != "" && b.component != "" && a.name == b.name {
				fmt.eprintf("update_gen: %s.%s and %s.%s share a name, rename one\n", a.pkg, a.name, b.pkg, b.name)
				return false
			}
		}
		return true
	}
	if !_check_unique(frame_rows[:]) || !_check_unique(late_rows[:]) || !_check_unique(fixed_rows[:]) do return false

	// Preserve previous collect_finalize ordering: sort by order.
	sort_rows :: proc(rows: []_UpdateRow) {
		// Total order — same-order ticks (the common case: no explicit order)
		// would otherwise emit in entity iteration order and churn between
		// builds. Call order within a tie is arbitrary but now STABLE.
		slice.cold_sort_by(rows, proc(a, b: _UpdateRow) -> bool {
			if a.order != b.order do return a.order < b.order
			if a.pkg != b.pkg do return a.pkg < b.pkg
			return a.name < b.name
		})
	}
	sort_rows(frame_rows[:])
	sort_rows(late_rows[:])
	sort_rows(fixed_rows[:])

	runnables := gen_facts.runnable_packages(w)
	defer delete(runnables)
	for host in runnables {
		_generate_host(w, host, frame_rows[:], late_rows[:], fixed_rows[:], runnables[:])
	}
	_generate_editor(w, frame_rows[:], late_rows[:], fixed_rows[:], runnables[:])
	return true
}

// Fills the pool facts of a per-item row from components_gen's facts.
_resolve_component :: proc(w: ^db.World, decls: ^db.Comps(db.DeclInfo), comps: ^db.Comps(gen_facts.Component_GenComp), row: ^_UpdateRow) -> bool {
	if comps == nil do return false
	cm := db.all_of(db.r(decls), db.r(comps)); defer db.matcher_destroy(&cm)
	for ce in db.matched(w, &cm) {
		cdecl := db.get(decls, ce)
		if cdecl.name != row.component do continue
		cc := db.get(comps, ce)
		row.comp_plural = cc.plural
		row.comp_poolable = cc.kind == .Poolable
		row.comp_pkg = cc.pkg
		row.comp_pkg_path = cc.pkg_path
		if cc.pkg == "" || cc.pkg == "engine" {
			row.comp_pkg = "engine"
			row.comp_pkg_path = "moonhug/packages/engine"
		}
		return true
	}
	return false
}

// Whose tick a file holds.
//   Game:   a game's own, in its package: what its build holds
//           (plugin_facts.build_includes).
//   Editor: the editor playing that game, in the registration bundle. The
//           editor is not filtered, so it also ticks every package that is no
//           program of its own: a scene of a plugin the game leaves out still
//           plays in the editor.
_Tick_For :: enum { Game, Editor }

_row_included :: proc(e: _UpdateRow, host: string, runnables: []gen_facts.Runnable_Pkg, tick: _Tick_For) -> bool {
	if tick == .Editor && (e.pkg == host || !gen_facts.is_runnable(runnables, e.pkg)) do return true
	return plugin_facts.build_includes(host, e.pkg, e.path)
}

// The packages the included rows call into, `own` (the file's package) left out.
_collect_tick_imports :: proc(imports: ^[dynamic]_UpdateRow, rows: []_UpdateRow, own, host: string, runnables: []gen_facts.Runnable_Pkg, tick: _Tick_For) {
	_add_import :: proc(imports: ^[dynamic]_UpdateRow, pkg, path: string) {
		for p in imports^ do if p.pkg == pkg do return
		append(imports, _UpdateRow{pkg = pkg, path = path})
	}
	for e in rows {
		if !_row_included(e, host, runnables, tick) do continue
		if e.pkg != own do _add_import(imports, e.pkg, e.path)
		// A per-item wrapper reaches the type's pool through its package.
		if e.component != "" && e.comp_pkg != own do _add_import(imports, e.comp_pkg, e.comp_pkg_path)
	}
	// __ticks and __frame_tick are engine types, divisor guards read its tick
	// counter, wrappers its world.
	_add_import(imports, "engine", "moonhug/packages/engine")
}

_write_tick_imports :: proc(b: ^strings.Builder, imports: ^[dynamic]_UpdateRow) {
	slice.cold_sort_by(imports[:], proc(a, b: _UpdateRow) -> bool { return a.pkg < b.pkg })
	for p in imports {
		fmt.sbprintf(b, "import %s \"moonhug:packages/%s\"\n", p.pkg, p.path[len(_PACKAGES_PREFIX):])
	}
}

// The three dispatchers of `host`, `__ticks` and `__frame_tick`, each name
// followed by `suffix`. `own` is the package the file is in: its procs are
// called unqualified.
_write_dispatchers :: proc(b: ^strings.Builder, own, host, suffix: string, frame_rows, late_rows, fixed_rows: []_UpdateRow, runnables: []gen_facts.Runnable_Pkg, tick: _Tick_For) {
	// A row's name as a profiler zone (libs/prof): its package and proc.
	_zone_name :: proc(e: _UpdateRow) -> string {
		return fmt.tprintf("%s.%s", e.pkg, e.name)
	}

	// A system is called where it lives, a per-item proc through its wrapper.
	_call_name :: proc(e: _UpdateRow, own: string, kind: Update_Kind) -> string {
		if e.component != "" do return _wrapper_name(e, kind)
		if e.pkg != own do return fmt.tprintf("%s.%s", e.pkg, e.name)
		return e.name
	}

	_write_frame_dispatcher :: proc(b: ^strings.Builder, name: string, rows: []_UpdateRow, kind: Update_Kind, own, host: string, runnables: []gen_facts.Runnable_Pkg, tick: _Tick_For) {
		fmt.sbprintf(b, "%s :: proc(dt: f32) {{\n", name)
		for e in rows {
			if !_row_included(e, host, runnables, tick) do continue
			fmt.sbprintf(b, "\t{{ prof.zone_call(%q); %s(dt) }}\n", _zone_name(e), _call_name(e, own, kind))
		}
		strings.write_string(b, "}\n\n")
	}
	_write_frame_dispatcher(b, fmt.tprintf("__update%s", suffix), frame_rows, .Frame, own, host, runnables, tick)
	strings.write_string(b, "// After __update, the last stage before the frame renders.\n")
	_write_frame_dispatcher(b, fmt.tprintf("__late_update%s", suffix), late_rows, .Late, own, host, runnables, tick)

	// Fixed-tick dispatcher (plugins/engine/docs/FixedTick.md): the app loop's accumulator
	// calls this 0..k times per frame with the constant fixed_dt. divisor=N
	// subscribers run every Nth tick at fixed_dt * N.
	fmt.sbprintf(b, "__fixed_update%s :: proc(fixed_dt: f32) {{\n", suffix)
	for e in fixed_rows {
		if !_row_included(e, host, runnables, tick) do continue
		if e.divisor > 1 {
			fmt.sbprintf(b, "\tif engine.fixed_tick_index() %% %d == 0 {{ prof.zone_call(%q); %s(fixed_dt * %d) }}\n", e.divisor, _zone_name(e), _call_name(e, own, .Fixed), e.divisor)
		} else {
			fmt.sbprintf(b, "\t{{ prof.zone_call(%q); %s(fixed_dt) }}\n", _zone_name(e), _call_name(e, own, .Fixed))
		}
	}
	strings.write_string(b, "}\n\n")

	strings.write_string(b, "// The dispatchers as one value, and a frame of simulation through engine.frame_tick.\n")
	fmt.sbprintf(b, "__ticks%s :: engine.Tick_Hooks{{fixed_update = __fixed_update%s, update = __update%s, late_update = __late_update%s}}\n\n", suffix, suffix, suffix, suffix)
	fmt.sbprintf(b, "__frame_tick%s :: proc(dt: f32, step: bool) {{\n", suffix)
	fmt.sbprintf(b, "\tengine.frame_tick(__ticks%s, dt, step)\n", suffix)
	strings.write_string(b, "}\n\n")
}

// The editor's ticks, one set per runnable package, in the registration
// bundle (moonhug/registration/update_generated.odin). The sim host table
// names `__frame_tick_<host>` (sim_host_gen). A game's own file holds only
// what its build holds, so the editor cannot play through it.
_generate_editor :: proc(w: ^db.World, frame_rows, late_rows, fixed_rows: []_UpdateRow, runnables: []gen_facts.Runnable_Pkg) {
	OWN :: "registration"
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "package registration\n\n")
	strings.write_string(&b, "// Code generated by update_gen. Do not edit.\n")
	strings.write_string(&b, "// The editor's tick of each runnable package: the game's own procs and every\n")
	strings.write_string(&b, "// package that is no program of its own.\n\n")
	editor_hosts := make([dynamic]gen_facts.Runnable_Pkg, context.temp_allocator)
	for host in runnables do if host.path != gen_facts.MAIN_WRAPPER_PATH do append(&editor_hosts, host)
	if len(editor_hosts) > 0 {
		imports: [dynamic]_UpdateRow
		defer delete(imports)
		for host in editor_hosts {
			_collect_tick_imports(&imports, frame_rows, OWN, host.name, runnables, .Editor)
			_collect_tick_imports(&imports, late_rows, OWN, host.name, runnables, .Editor)
			_collect_tick_imports(&imports, fixed_rows, OWN, host.name, runnables, .Editor)
		}
		_write_tick_imports(&b, &imports)
		strings.write_string(&b, "import \"moonhug:libs/prof\"\n\n")

		// One wrapper per per-item row some host ticks, shared by the hosts.
		_any_host :: proc(e: _UpdateRow, editor_hosts, runnables: []gen_facts.Runnable_Pkg) -> bool {
			for host in editor_hosts do if _row_included(e, host.name, runnables, .Editor) do return true
			return false
		}
		for e in frame_rows do if e.component != "" && _any_host(e, editor_hosts[:], runnables) do _write_wrapper(&b, e, OWN, .Frame)
		for e in late_rows do if e.component != "" && _any_host(e, editor_hosts[:], runnables) do _write_wrapper(&b, e, OWN, .Late)
		for e in fixed_rows do if e.component != "" && _any_host(e, editor_hosts[:], runnables) do _write_wrapper(&b, e, OWN, .Fixed)

		for host in editor_hosts {
			_write_dispatchers(&b, OWN, host.name, fmt.tprintf("_%s", host.name), frame_rows, late_rows, fixed_rows, runnables, .Editor)
		}
	}
	db.emit(w, "moonhug/registration/update_generated.odin", strings.to_string(b))
}

_generate_host :: proc(w: ^db.World, host: gen_facts.Runnable_Pkg, frame_rows, late_rows, fixed_rows: []_UpdateRow, runnables: []gen_facts.Runnable_Pkg) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)

	fmt.sbprintf(&b, "package %s\n\n", host.name)
	strings.write_string(&b, "// Code generated by update_gen. Do not edit.\n\n")

	// Package ticks call through aliased collection imports, interleaved with
	// the host's own ticks by order (docs/core/Plugins.md).
	imports: [dynamic]_UpdateRow
	defer delete(imports)
	_collect_tick_imports(&imports, frame_rows, host.name, host.name, runnables, .Game)
	_collect_tick_imports(&imports, late_rows, host.name, host.name, runnables, .Game)
	_collect_tick_imports(&imports, fixed_rows, host.name, host.name, runnables, .Game)
	_write_tick_imports(&b, &imports)
	strings.write_string(&b, "import core \"moonhug:libs/core\"\n")
	strings.write_string(&b, "import \"moonhug:libs/prof\"\n\n")

	for e in frame_rows do if _row_included(e, host.name, runnables, .Game) && e.component != "" do _write_wrapper(&b, e, host.name, .Frame)
	for e in late_rows do if _row_included(e, host.name, runnables, .Game) && e.component != "" do _write_wrapper(&b, e, host.name, .Late)
	for e in fixed_rows do if _row_included(e, host.name, runnables, .Game) && e.component != "" do _write_wrapper(&b, e, host.name, .Fixed)

	_write_dispatchers(&b, host.name, host.name, "", frame_rows, late_rows, fixed_rows, runnables, .Game)

	// The standalone player (plugins/engine/standalone.odin): the phases
	// around the loop and the loop itself, with this package's phase_run and
	// ticks. A game's main calls __standalone_run. It is three procedures so
	// a browser build can call the frame from the page's own loop.
	strings.write_string(&b, `// The standalone player: phases, boot scene and the frame loop (plugins/engine/standalone.odin).
__standalone_run :: proc() {
	if !__standalone_start() do return
	context.user_ptr = core.user_context
	for __standalone_frame() {}
	__standalone_stop()
}

// Everything before the first frame. False when no window opens.
__standalone_start :: proc() -> bool {
	__register_render_steps() // render_steps_generated.odin
	__register_render_collectors() // render_collectors_generated.odin
	__register_canvas() // canvas_generated.odin
	__register_asset_loads() // asset_loads_generated.odin
	engine.standalone_prepare()
	if !engine.standalone_window_open() do return false
	phase_run(.EngineInit)
	// The engine reads the user context through context.user_ptr.
	context.user_ptr = core.user_context
	phase_run(.Init)
	if engine.standalone_load_boot_scene() do phase_run(.SceneLoaded)
	return true
}

// One frame. False once the window is closed.
__standalone_frame :: proc() -> bool {
	if !engine.standalone_frame_begin() do return false
	engine.frame_tick(__ticks, engine.standalone_frame_dt())
	engine.standalone_render(proc() { if engine.debug_draw_enabled do phase_run(.DebugDraw) })
	engine.standalone_frame_end()
	return true
}

__standalone_stop :: proc() {
	phase_run(.Shutdown)
	phase_run(.EngineShutdown)
	engine.standalone_window_close()
}

`)
	// Only in the package being built: a game that holds another runnable
	// package as a library must not export that one's entry points too.
	fmt.sbprintf(&b, `// A browser build has no main: the page calls these, one frame per callback
// (plugins/engine/standalone_web.odin).
when ODIN_ARCH == .wasm32 && ODIN_BUILD_PROJECT_NAME == %q {{
	@(export)
	mh_web_start :: proc "c" () -> bool {{ return engine.web_start(__standalone_start) }}

	@(export)
	mh_web_frame :: proc "c" () -> bool {{ return engine.web_frame(__standalone_frame) }}
}}
`, host.name)

	db.emit(w, fmt.tprintf("%s/update_generated.odin", host.path), strings.to_string(b))
}

// `__fixed_update_Spinner` for `comp_fixed_update_Spinner`: a profile or a
// breakpoint reads as the proc it wraps.
_wrapper_name :: proc(e: _UpdateRow, kind: Update_Kind) -> string {
	return fmt.tprintf("__%s", e.name)
}

// The attribute of a stage: `update`, or `comp_update` for the per-component
// shape.
_attr_name :: proc(kind: Update_Kind, per_item := false) -> string {
	switch kind {
	case .Frame: return per_item ? "comp_update" : "update"
	case .Late:  return per_item ? "comp_late_update" : "late_update"
	case .Fixed: return per_item ? "comp_fixed_update" : "fixed_update"
	}
	return ""
}

// The loop a per-item proc does not write: every enabled instance of its type
// in the current world, in pool order.
_write_wrapper :: proc(b: ^strings.Builder, e: _UpdateRow, host: string, kind: Update_Kind) {
	call := e.name if e.pkg == host else fmt.tprintf("%s.%s", e.pkg, e.name)
	pool: string
	if e.comp_poolable {
		pool = fmt.tprintf("&w.%s", e.comp_plural)
	} else if e.comp_pkg == host {
		pool = fmt.tprintf("pool_get_%s(w)", e.component)
	} else {
		pool = fmt.tprintf("%s.pool_get_%s(w)", e.comp_pkg, e.component)
	}
	fmt.sbprintf(b, "// @(%s={{component=%s}}) %s\n", _attr_name(kind, true), e.component, call)
	fmt.sbprintf(b, "%s :: proc(dt: f32) {{\n", _wrapper_name(e, kind))
	strings.write_string(b, "\tw := engine.ctx_world()\n")
	fmt.sbprintf(b, "\tit := engine.pool_iterator(%s)\n", pool)
	strings.write_string(b, "\tfor c, _ in engine.pool_next(&it) {\n")
	if !e.comp_poolable do strings.write_string(b, "\t\tif !c.enabled do continue\n")
	fmt.sbprintf(b, "\t\t%s(dt, c)\n", call)
	strings.write_string(b, "\t}\n")
	strings.write_string(b, "}\n\n")
}
