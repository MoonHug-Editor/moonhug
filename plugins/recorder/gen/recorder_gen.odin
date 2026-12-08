package recorder_gen

// recorder_gen: registers every @(recorder) settings struct with the recorder
// plugin (recorder/recorder.odin) as a kind of recorder.
//
//   @(recorder={name="Movie", picture=true, sound=true})
//   @(typ_guid={guid="..."})
//   Recorder_Movie :: struct { ... }
//
//   recorder_begin_Recorder_Movie  :: proc(r: ^Recorder_Movie, s: ^recorder.Session) -> bool
//   recorder_frame_Recorder_Movie  :: proc(r: ^Recorder_Movie, s: ^recorder.Session, f: ^recorder.Frame)
//   recorder_end_Recorder_Movie    :: proc(r: ^Recorder_Movie, s: ^recorder.Session)
//   recorder_sample_Recorder_Movie :: proc(r: ^Recorder_Movie, s: ^recorder.Session, frame: int) // optional
//
// - A kind is a struct with @(typ_guid), a `name` unique across packages, and
//   the begin, frame and end procs in its own file. Anything else stops the
//   build.
// - Each package with kinds gets recorders_generated.odin: an @(init) that
//   registers each one, the typed procs behind untyped pointers.
// - An @(init): this file is not on disk when the phase table is scanned in
//   the same prebuild.
//
// A package that loses its last kind keeps a stale generated file until it is
// deleted by hand: it then fails the build loudly, naming the missing type.

import "base:runtime"
import "core:fmt"
import "core:slice"
import "core:strings"
import "moonhug:prebuild/gen_core"
import db "moonhug:prebuild/gen_db"
import "moonhug:prebuild/gen_facts"

_ATTR :: "recorder"
_NAMING :: "recorder_kind"
_RECORDER_PKG :: "moonhug/packages/recorder"

Recorder_Kind_GenComp :: struct {
	name:       string,
	guid:       string,
	picture:    bool,
	sound:      bool,
	has_sample: bool,
}

@(init)
_register :: proc "contextless" () {
	db.provider("recorder/kinds/provide", recorder_kinds_provide)
	db.generator("recorder/kinds/generate", recorder_kinds_generate)
	context = runtime.default_context()
	gen_facts.register_naming({
		key     = _NAMING,
		title   = "Recorder kind procs",
		subject = "a struct with @(recorder)",
		layer   = "recorder",
		owner   = "recorder_gen",
		scope   = .Subject_File,
		procs   = {
			{prefix = "recorder_begin_", signature = "proc(r: ^T, s: ^recorder.Session) -> bool", required = true, summary = "Opens the recorder's output. False, after logging why, when it cannot."},
			{prefix = "recorder_sample_", signature = "proc(r: ^T, s: ^recorder.Session, frame: int)", summary = "Runs right after the tick of a recorded frame: the place to read the world."},
			{prefix = "recorder_frame_", signature = "proc(r: ^T, s: ^recorder.Session, f: ^recorder.Frame)", required = true, summary = "Takes one frame's picture and sound."},
			{prefix = "recorder_end_", signature = "proc(r: ^T, s: ^recorder.Session)", required = true, summary = "Closes the recorder's output."},
		},
		doc     = "Every struct with `@(recorder)` is a kind of recorder: the Recorder window lists it in its Add menu and draws the struct as the recorder's settings. A recording calls these procs by name. The struct's defaults come from its `type_reset_T`.",
	})
}

recorder_kinds_provide :: proc(w: ^db.World) -> bool {
	decls := db.get_comps_DeclInfo()
	attrs := db.get_comps(w, gen_facts.Attrs_GenComp)
	structs := db.get_comps(w, gen_facts.Struct_GenComp)
	tagged := db.get_or_create_comps(w, Recorder_Kind_GenComp)

	m := db.all_of(db.r(decls), db.r(attrs))
	defer db.matcher_destroy(&m)
	for entity in db.matched(w, &m) {
		decl := db.get(decls, entity)
		if decl.name == "" do continue
		args, found := gen_facts.attr_find(db.get(attrs, entity), _ATTR)
		if !found do continue
		where_ := fmt.tprintf("%s:%d", gen_facts.decl_rel_path(decl), decl.decl.pos.line)
		if !db.has(structs, entity) || db.get(structs, entity).is_union {
			fmt.eprintf("recorder_gen: %s: @(recorder) goes on the recorder's settings struct\n", where_)
			return false
		}
		name := args.fields["name"]
		if name == "" {
			fmt.eprintf("recorder_gen: %s: @(recorder) needs name=, the kind's name in the Recorder window\n", where_)
			return false
		}
		guid_args, has_guid := gen_facts.attr_find(db.get(attrs, entity), "typ_guid")
		if !has_guid || guid_args.fields["guid"] == "" {
			fmt.eprintf("recorder_gen: %s: %s needs @(typ_guid={{guid=\"...\"}}), a saved recorder list names the kind by it\n", where_, decl.name)
			return false
		}
		for required in ([]string{"recorder_begin_", "recorder_frame_", "recorder_end_"}) {
			proc_name := strings.concatenate({required, decl.name}, context.temp_allocator)
			if !gen_core.FileHasProc(decl.file, proc_name) {
				fmt.eprintf("recorder_gen: %s: the recorder kind %s needs %s in the same file\n", where_, decl.name, proc_name)
				return false
			}
		}
		gen_facts.naming_subject(_NAMING, decl.name, decl.file_path, where_)
		db.set(tagged, entity, Recorder_Kind_GenComp{
			name       = name,
			guid       = guid_args.fields["guid"],
			picture    = args.fields["picture"] == "true",
			sound      = args.fields["sound"] == "true",
			has_sample = gen_core.FileHasProc(decl.file, strings.concatenate({"recorder_sample_", decl.name}, context.temp_allocator)),
		})
	}
	return true
}

@(private = "file")
_Row :: struct {
	pkg_path:  string,
	pkg_name:  string,
	type_name: string,
	where_:    string,
	using gen: Recorder_Kind_GenComp,
}

recorder_kinds_generate :: proc(w: ^db.World) -> bool {
	decls := db.get_comps_DeclInfo()
	tagged := db.get_comps(w, Recorder_Kind_GenComp)
	if tagged == nil do return true

	rows := make([dynamic]_Row, context.temp_allocator)
	m := db.all_of(db.r(decls), db.r(tagged))
	defer db.matcher_destroy(&m)
	for entity in db.matched(w, &m) {
		decl := db.get(decls, entity)
		append(&rows, _Row{
			pkg_path  = decl.pkg_path,
			pkg_name  = decl.pkg.name,
			type_name = decl.name,
			where_    = fmt.tprintf("%s:%d", gen_facts.decl_rel_path(decl), decl.decl.pos.line),
			gen       = db.get(tagged, entity)^,
		})
	}
	slice.cold_sort_by(rows[:], proc(a, b: _Row) -> bool {
		if a.pkg_path != b.pkg_path do return a.pkg_path < b.pkg_path
		return a.type_name < b.type_name
	})
	for r, i in rows {
		for o in rows[:i] {
			if o.name == r.name {
				fmt.eprintf("recorder_gen: %s: the recorder kind %q is also declared at %s, rename one: the Recorder window lists kinds by name\n", r.where_, r.name, o.where_)
				return false
			}
		}
	}

	for i := 0; i < len(rows); {
		first := rows[i]
		j := i
		for j < len(rows) && rows[j].pkg_path == first.pkg_path do j += 1
		own := first.pkg_path == _RECORDER_PKG
		q := own ? "" : "recorder."

		b := strings.builder_make(context.temp_allocator)
		fmt.sbprintf(&b, "package %s\n\n", first.pkg_name)
		strings.write_string(&b, "import \"base:runtime\"\n")
		if !own do strings.write_string(&b, "import recorder \"moonhug:packages/recorder\"\n")
		strings.write_string(&b, "\n// Code generated by recorder's recorder_gen. Do not edit.\n")
		strings.write_string(&b, "// The package's @(recorder) kinds, registered with the recorder plugin.\n\n")
		strings.write_string(&b, "@(init)\n")
		fmt.sbprintf(&b, "_register_%s_recorder_kinds :: proc \"contextless\" () {{\n", first.pkg_name)
		strings.write_string(&b, "\tcontext = runtime.default_context()\n")
		for r in rows[i:j] {
			t := r.type_name
			inputs := r.picture && r.sound ? ".Picture, .Sound" : r.picture ? ".Picture" : r.sound ? ".Sound" : ""
			fmt.sbprintf(&b, "\t%skind_add({{\n", q)
			fmt.sbprintf(&b, "\t\tname     = %q,\n", r.name)
			fmt.sbprintf(&b, "\t\tguid     = %q,\n", r.guid)
			fmt.sbprintf(&b, "\t\tsettings = %s,\n", t)
			fmt.sbprintf(&b, "\t\tinputs   = {{%s}},\n", inputs)
			fmt.sbprintf(&b, "\t\tbegin    = proc(r: rawptr, s: ^%sSession) -> bool {{ return recorder_begin_%s(cast(^%s)r, s) }},\n", q, t, t)
			if r.has_sample {
				fmt.sbprintf(&b, "\t\tsample   = proc(r: rawptr, s: ^%sSession, frame: int) {{ recorder_sample_%s(cast(^%s)r, s, frame) }},\n", q, t, t)
			}
			fmt.sbprintf(&b, "\t\tframe    = proc(r: rawptr, s: ^%sSession, f: ^%sFrame) {{ recorder_frame_%s(cast(^%s)r, s, f) }},\n", q, q, t, t)
			fmt.sbprintf(&b, "\t\tend      = proc(r: rawptr, s: ^%sSession) {{ recorder_end_%s(cast(^%s)r, s) }},\n", q, t, t)
			strings.write_string(&b, "\t})\n")
		}
		strings.write_string(&b, "}\n")
		db.emit(w, fmt.tprintf("%s/recorders_generated.odin", first.pkg_path), strings.to_string(b))
		i = j
	}
	return true
}
