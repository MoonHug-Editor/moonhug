package engine_gen

// gizmos_gen: the Scene window gizmo and handles hooks (docs/core/Gizmos.md,
// docs/core/Handles.md).
//
//   @(comp_on_draw_gizmos={component=BoxCollider2D})   // drawing, every enabled instance
//   @(comp_on_scene_handles={component=RectTransform}) // interaction, selected objects
//   box_collider_gizmos :: proc(c: ^physics2d.BoxCollider2D, ctx: handles.Gizmo_Context) {
//       if .In_Selection not_in ctx.state do return
//       ...
//   }
//
//   provide  - recognise procs carrying one of the attributes; the value names
//              a @(component) type by its unqualified name.
//   generate - emit <engine>/editor/scene_tools/draw_gizmos_generated.odin
//              with two dispatchers, __draw_gizmos() and __scene_handles().
//              Each iterates the named component's alive instances (typed
//              World pools for engine components, ext pools via the runtime
//              registry's each_alive for app/package components) and calls the
//              proc with the instance's context (selection state, tool), built
//              by the scene tools' gizmo_context. __scene_handles skips
//              instances that are not selected themselves. Procs draw with
//              libs/gizmos.
//
// The dispatcher lives in the scene tools (the engine side of the editor) and
// calls INTO plugin editor packages — the legal layering direction
// (docs/core/Plugins.md). It never calls into the editor root package.

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import db "moonhug:prebuild/gen_db"
import "moonhug:prebuild/gen_facts"

// Output path built on the engine paths in components_gen.odin.
_OUT_PKG  :: "scene_tools"
_OUT_FILE :: _ENGINE_EDITOR_PKG_PATH + "/scene_tools/draw_gizmos_generated.odin"

Gizmo_Hook_Kind :: enum {
	Draw,    // comp_on_draw_gizmos
	Handles, // comp_on_scene_handles
}

Gizmos_GenComp :: struct {
	component: string, // unqualified @(component) type name
	kind:      Gizmo_Hook_Kind,
}

@(init)
_register_gizmos :: proc "contextless" () {
	db.provider("gizmos/provide", gizmos_provide)
	db.generator("gizmos/generate", gizmos_generate)
}

gizmos_provide :: proc(w: ^db.World) -> bool {
	_gizmos := db.get_or_create_comps(w, Gizmos_GenComp)
	decls := db.get_comps_DeclInfo()
	procs := db.get_comps(w, gen_facts.Proc_GenComp)
	attrs := db.get_comps(w, gen_facts.Attrs_GenComp)

	m := db.all_of(db.r(decls), db.r(procs), db.r(attrs)); defer db.matcher_destroy(&m)
	for entity in db.matched(w, &m) {
		decl := db.get(decls, entity)
		if decl.name == "" do continue
		attr_set := db.get(attrs, entity)
		// Not attributes (any more): the ignore-unknown-attributes build would
		// drop the proc without a word.
		for old in ([3][2]string{{"on_draw_gizmos_selected", "comp_on_draw_gizmos and check ctx.state (.In_Selection)"}, {"on_draw_gizmos", "comp_on_draw_gizmos"}, {"on_scene_handles", "comp_on_scene_handles"}}) {
			if _, found := gen_facts.attr_find(attr_set, old[0]); found {
				fmt.eprintf("gizmos_gen: %s.%s: @(%s) is now @(%s)\n", decl.pkg.name, decl.name, old[0], old[1])
				return false
			}
		}
		for key, kind in ([2]struct{key: string, kind: Gizmo_Hook_Kind}{{"comp_on_draw_gizmos", .Draw}, {"comp_on_scene_handles", .Handles}}) {
			args, found := gen_facts.attr_find(attr_set, key.key)
			if !found do continue
			component := _component_arg(args)
			if want := gen_facts.comp_proc_name(key.key, component); decl.name != want {
				fmt.eprintf("gizmos_gen: %s.%s: a @(%s={{component=%s}}) proc is named %s\n", decl.pkg.name, decl.name, key.key, component, want)
				return false
			}
			db.set(_gizmos, entity, Gizmos_GenComp{component = component, kind = key.kind})
			break
		}
	}
	return true
}

_component_arg :: proc(args: gen_facts.Attr_Args) -> string {
	if v := args.fields["component"]; v != "" do return v
	return gen_facts.attr_keyname(args, "component")
}

_Row :: struct {
	proc_name: string,
	pkg:       string, // declared package name; "" when in the scene tools
	pkg_path:  string,
	component: string,
	kind:      Gizmo_Hook_Kind,
	// resolved from components_gen data:
	comp_pkg:      string,
	comp_pkg_path: string,
	comp_plural:   string,
	comp_engine:   bool,
}

// Generated files are not committed, so a checkout can still hold this one
// from an older prebuild. It declares the dispatchers in the editor root
// against procs that live in the scene tools and fails the editor build, so
// generate removes it.
_GIZMOS_STALE_FILE :: "moonhug/editor/draw_gizmos_generated.odin"

// Collection paths: "moonhug/packages/audio/editor" -> "moonhug:packages/audio/editor",
// "moonhug/app_editor" -> "moonhug:app_editor".
_import_path :: proc(pkg_path: string) -> string {
	if strings.has_prefix(pkg_path, "moonhug/") {
		return fmt.tprintf("moonhug:%s", pkg_path[len("moonhug/"):])
	}
	return pkg_path
}

gizmos_generate :: proc(w: ^db.World) -> bool {
	decls := db.get_comps_DeclInfo()
	_gizmos := db.get_comps(w, Gizmos_GenComp)
	comps := db.get_comps(w, gen_facts.Component_GenComp)

	// Component name -> facts (pkg, plural, engine-typed or ext).
	rows: [dynamic]_Row
	defer delete(rows)
	m := db.all_of(db.r(decls), db.r(_gizmos)); defer db.matcher_destroy(&m)
	for entity in db.matched(w, &m) {
		decl := db.get(decls, entity)
		g := db.get(_gizmos, entity)
		if g.component == "" {
			fmt.eprintf("gizmos_gen: %s.%s: draw_gizmos needs component=<Type>\n", decl.pkg.name, decl.name)
			return false
		}
		if decl.pkg_path == "moonhug/editor" {
			// The dispatcher sits in the scene tools, which the editor root imports.
			fmt.eprintf("gizmos_gen: %s.%s: gizmo hooks cannot live in the editor root package, move it to a plugin editor package\n", decl.pkg.name, decl.name)
			return false
		}
		row := _Row{
			proc_name = decl.name,
			pkg       = decl.pkg.name == _OUT_PKG ? "" : decl.pkg.name,
			pkg_path  = decl.pkg_path,
			component = g.component,
			kind      = g.kind,
		}
		// Resolve the component's owning package from components_gen facts.
		found := false
		if comps != nil {
			cm := db.all_of(db.r(decls), db.r(comps)); defer db.matcher_destroy(&cm)
			for ce in db.matched(w, &cm) {
				cdecl := db.get(decls, ce)
				cc := db.get(comps, ce)
				if cc.kind != .Component || cdecl.name != g.component do continue
				row.comp_pkg = cc.pkg
				row.comp_pkg_path = cc.pkg_path
				row.comp_plural = cc.plural
				row.comp_engine = cc.pkg == "engine" || cc.pkg == ""
				found = true
				break
			}
		}
		if !found {
			fmt.eprintf("gizmos_gen: %s.%s: unknown @(component) type %q\n", decl.pkg.name, decl.name, g.component)
			return false
		}
		append(&rows, row)
	}
	slice.cold_sort_by(rows[:], proc(a, b: _Row) -> bool {
		if a.component != b.component do return a.component < b.component
		return a.proc_name < b.proc_name
	})

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "package %s\n\n", _OUT_PKG)
	strings.write_string(&b, "// Code generated by gizmos_gen. Do not edit.\n\n")
	fmt.sbprintf(&b, "import engine \"%s\"\n", _ENGINE_IMPORT)
	strings.write_string(&b, "import \"moonhug:libs/gizmos\"\n")

	// Aliased imports: gizmo-proc packages + component packages (for casts).
	imports: map[string]string // pkg name -> import path
	defer delete(imports)
	for r in rows {
		if r.pkg != "" && r.pkg not_in imports {
			imports[r.pkg] = _import_path(r.pkg_path)
		}
		if !r.comp_engine && r.comp_pkg not_in imports {
			imports[r.comp_pkg] = _import_path(r.comp_pkg_path)
		}
	}
	import_names: [dynamic]string
	defer delete(import_names)
	for name in imports do append(&import_names, name)
	slice.cold_sort(import_names[:])
	for name in import_names {
		fmt.sbprintf(&b, "import %s %q\n", name, imports[name])
	}
	strings.write_string(&b, "\n")

	strings.write_string(&b, "// Called by the editor's gizmo pass every frame: every enabled instance.\n")
	_write_dispatcher(&b, "__draw_gizmos", rows[:], .Draw)
	strings.write_string(&b, "\n// Called by the editor's gizmo pass every frame while the Scene window is on screen, in every tool: selected instances only.\n")
	_write_dispatcher(&b, "__scene_handles", rows[:], .Handles)

	// The component types with a gizmo hook, for the gizmo settings rows.
	strings.write_string(&b, "\n// The component types with an @(comp_on_draw_gizmos) hook, for the gizmo settings (gizmos.gizmo_types, set in scene_tools.odin).\n")
	strings.write_string(&b, "__gizmo_types := [?]string{\n")
	last := ""
	for r in rows {
		if r.kind != .Draw || r.component == last do continue
		fmt.sbprintf(&b, "\t%q,\n", r.component)
		last = r.component
	}
	strings.write_string(&b, "}\n")

	db.emit(w, _OUT_FILE, strings.to_string(b))
	if os.exists(_GIZMOS_STALE_FILE) do _ = os.remove(_GIZMOS_STALE_FILE)
	return true
}

_write_dispatcher :: proc(b: ^strings.Builder, name: string, rows: []_Row, kind: Gizmo_Hook_Kind) {
	fmt.sbprintf(b, "%s :: proc() {{\n", name)
	strings.write_string(b, "\tw := engine.ctx_world()\n")
	strings.write_string(b, "\t_ = w\n")
	for r in rows {
		if r.kind != kind do continue
		selected_only := r.kind == .Handles
		call := r.pkg == "" ? r.proc_name : fmt.tprintf("%s.%s", r.pkg, r.proc_name)
		// A gizmo hook runs inside its type's gizmo settings: a hidden gizmo
		// records no shapes, a hidden icon no icon, both hidden skips it.
		if kind == .Draw {
			strings.write_string(b, "\t{\n")
			fmt.sbprintf(b, "\t\tshown := gizmos.gizmo_type_shown(%q)\n", r.component)
			strings.write_string(b, "\t\tgizmos.with_shapes(.Gizmo in shown)\n")
			strings.write_string(b, "\t\tgizmos.with_icons(.Icon in shown)\n")
			strings.write_string(b, "\t\tif shown != {} {\n")
			inner := strings.builder_make(context.temp_allocator)
			_write_row(&inner, r, call, selected_only)
			for line in strings.split_lines(strings.trim_right(strings.to_string(inner), "\n"), context.temp_allocator) {
				fmt.sbprintf(b, "\t\t%s\n", line)
			}
			strings.write_string(b, "\t\t}\n")
			strings.write_string(b, "\t}\n")
			continue
		}
		_write_row(b, r, call, selected_only)
	}
	strings.write_string(b, "}\n")
}

// One hook's iteration over its component's instances.
_write_row :: proc(b: ^strings.Builder, r: _Row, call: string, selected_only: bool) {
	if r.comp_engine {
		// Engine components live in ext_pools like everything else
		// (unified components) — go through the typed pool accessor.
		strings.write_string(b, "\t{\n")
		fmt.sbprintf(b, "\t\tit := engine.pool_iterator(engine.pool_get_%s(w))\n", r.component)
		strings.write_string(b, "\t\tfor c, _ in engine.pool_next(&it) {\n")
		strings.write_string(b, "\t\t\tif !c.enabled do continue\n")
		strings.write_string(b, "\t\t\tif !gizmo_owner_visible(engine.Transform_Handle(c.owner)) do continue\n")
		strings.write_string(b, "\t\t\tctx := gizmo_context(engine.Transform_Handle(c.owner))\n")
		if selected_only {
			strings.write_string(b, "\t\t\tif .Selected not_in ctx.state do continue\n")
		}
		fmt.sbprintf(b, "\t\t\t%s(c, ctx)\n", call)
		strings.write_string(b, "\t\t}\n")
		strings.write_string(b, "\t}\n")
	} else {
		// Ext component (a package's): iterate via the runtime registry.
		fmt.sbprintf(b, "\tif pool := w.ext_pools[engine.TypeKey.%s]; pool != nil {{\n", r.component)
		fmt.sbprintf(b, "\t\tif desc := engine.component_registry[engine.TypeKey.%s]; desc.each_alive != nil {{\n", r.component)
		strings.write_string(b, "\t\t\tdesc.each_alive(pool, proc(_: engine.TypeKey, ptr: rawptr) {\n")
		comp_ref := fmt.tprintf("%s.%s", r.comp_pkg, r.component)
		fmt.sbprintf(b, "\t\t\t\tc := cast(^%s)ptr\n", comp_ref)
		strings.write_string(b, "\t\t\t\tif !c.enabled do return\n")
		strings.write_string(b, "\t\t\t\tif !gizmo_owner_visible(engine.Transform_Handle(c.owner)) do return\n")
		strings.write_string(b, "\t\t\t\tctx := gizmo_context(engine.Transform_Handle(c.owner))\n")
		if selected_only {
			strings.write_string(b, "\t\t\t\tif .Selected not_in ctx.state do return\n")
		}
		fmt.sbprintf(b, "\t\t\t\t%s(c, ctx)\n", call)
		strings.write_string(b, "\t\t\t})\n")
		strings.write_string(b, "\t\t}\n")
		strings.write_string(b, "\t}\n")
	}
}
