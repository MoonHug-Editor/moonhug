package decorator_gen

// decorator_gen: ECS prebuild module for decorators_generated.odin.
//
//   provide  - walk the decls, recognise struct decls whose fields carry
//              `decor:` struct tags, tag each with a Decorator_GenComp carrying the
//              per-type FieldDecorators (a nested [dynamic] owned by the world
//              for the run).
//   generate - join {decls, Decorator_GenComp}, rebuild TypeDecorators rows,
//              sort, build decorators_generated.odin, emit it (gen_db writes).
//
// String-building output is identical to the previous collect/generate version.

import "base:runtime"
import "core:fmt"
import "core:slice"
import "core:strconv"
import "core:strings"
import db "../gen_db"
import "../gen_facts"

DecoratorCall :: struct {
	call_with_ctx: string, // e.g. `header(ctx, text="Hello")`
	is_button:     bool,   // buttons are position-sorted by row, not tag order
	row:           int,    // button row: >= 0 above the field, < 0 below
}

FieldDecorators :: struct {
	field_name: string,
	calls:      [dynamic]DecoratorCall,
	// The `decor:` tags as written, with the file and line of the field they
	// sit on, rendered by gen_facts.tag_origin. A decorator draws part of the
	// field's row, so debug tooltips show this while that row draws.
	origin:     string,
}

TypeDecorators :: struct {
	pkg_alias: string,
	pkg_path:  string,
	type_name: string,
	fields:    [dynamic]FieldDecorators,
}

// Decorator_GenComp marks a DeclInfo entity as a struct with decorator tags and
// carries the per-type data the generator needs. The nested [dynamic] arrays
// are owned by the world for the run and rebuilt into rows by generate.
Decorator_GenComp :: struct {
	pkg_alias: string,
	pkg_path:  string,
	fields:    [dynamic]FieldDecorators,
}

// The name the generated file imports a package under, and the package part of
// every generated identifier: the package path below `moonhug/` with `_` for
// `/`, so `moonhug/packages/physics2d` is `packages_physics2d`. Two packages
// that declare the same package name, or the same type name, stay apart. The
// editor's own package is the one the generated file cannot import (inspector
// is below it), so its types stay unqualified.
_pkg_alias :: proc(pkg_path: string) -> string {
	if pkg_path == "" || pkg_path == "moonhug/editor" do return ""
	rel := strings.trim_prefix(pkg_path, "moonhug/")
	alias, _ := strings.replace_all(rel, "/", "_")
	return alias
}


@(init)
_register :: proc "contextless" () {
	db.provider("decorator/provide", provide)
	db.generator("decorator/generate", generate)
	context = runtime.default_context()
	gen_facts.register_naming({
		key          = "decorator",
		title        = "Decorator procs",
		subject      = "a decorator name written after `decor:`",
		layer        = "editor",
		owner        = "decorator_gen",
		scope        = .Package,
		package_path = "moonhug/editor/inspector",
		unclaimed    = .Warn,
		procs        = {
			{prefix = "decorator_", signature = "proc(ctx: ^DrawContext, args...)", required = true, summary = "Draws the decoration. `decor:min(0.5)` calls `decorator_min(ctx, 0.5)`, the arguments being the parameters after `ctx`."},
		},
		doc          = "decorator_gen writes the calls into a generated file in package inspector, so a decorator is a proc in that package. The `decor` field tag page lists every decorator with its uses.",
	})
}


// Writes call line to builder; unescapes \" to " so generated Odin source is valid.
_write_call_line :: proc(b: ^strings.Builder, call_with_ctx: string) {
	strings.write_string(b, "\t\t")
	for i := 0; i < len(call_with_ctx); i += 1 {
		if call_with_ctx[i] == '\\' && i+1 < len(call_with_ctx) && call_with_ctx[i+1] == '"' {
			strings.write_byte(b, '"')
			i += 1
		} else {
			strings.write_byte(b, call_with_ctx[i])
		}
	}
	strings.write_string(b, "\n")
}

// `button(proc_name, args...)` references a PROC, not a literal — qualify it
// with the component's package so the generated file compiles the reference
// (a renamed proc then fails the build there), and default the label to the
// proc name when the tag doesn't set one. Also extracts `row` so emission can
// position-sort buttons (row >= 0 above the field, < 0 below).
_rewrite_button_call :: proc(rest: string, pkg_alias: string) -> (call: string, row: int) {
	// rest is everything after "button(" e.g. `tank_fire, label="Fire", row=0)`
	end := strings.index_rune(rest, ',')
	tail: string
	proc_name: string
	if end < 0 {
		close := strings.index_rune(rest, ')')
		if close < 0 do return "", 0
		proc_name = strings.trim_space(rest[:close])
		tail = ")"
	} else {
		proc_name = strings.trim_space(rest[:end])
		tail = rest[end:] // ", label=..., row=...)"
	}
	if proc_name == "" do return "", 0
	if ri := strings.index(tail, "row="); ri >= 0 {
		rv := tail[ri + len("row="):]
		re := 0
		for re < len(rv) && (rv[re] == '-' || (rv[re] >= '0' && rv[re] <= '9')) do re += 1
		if v, rok := strconv.parse_int(rv[:re]); rok do row = v
	}
	qualified := proc_name
	if pkg_alias != "" {
		qualified = fmt.tprintf("%s.%s", pkg_alias, proc_name)
	}
	if !strings.contains(tail, "label=") {
		tail = fmt.tprintf(", label=\"%s\"%s", proc_name, tail)
	}
	return fmt.tprintf("decorator_button(ctx, %s%s", qualified, tail), row
}

// _unescape_tag_quotes turns the tag's \" back into " so a rendered origin
// reads the way the tag is written in source.
_unescape_tag_quotes :: proc(s: string) -> string {
	b := strings.builder_make()
	for i := 0; i < len(s); i += 1 {
		if s[i] == '\\' && i + 1 < len(s) && s[i+1] == '"' {
			strings.write_byte(&b, '"')
			i += 1
		} else {
			strings.write_byte(&b, s[i])
		}
	}
	return strings.to_string(b)
}

// `raw` is every decor: value of the tag as written, joined — what debug tooltips
// shows as the origin of the field's decorators.
_parse_decor_calls_from_tag :: proc(tag: string, pkg_alias: string) -> (out: [dynamic]DecoratorCall, raw: string) {
	calls: [dynamic]DecoratorCall
	defer if len(calls) > 0 do delete(calls)
	raw_b := strings.builder_make()

	key := "decor:"
	pos := 0
	for {
		i := strings.index(tag[pos:], key)
		if i < 0 do break
		start := pos + i + len(key)
		pos = start
		// Find end of this decor value: next "decor:" or end of string
		end := strings.index(tag[pos:], key)
		if end >= 0 {
			end += pos
		} else {
			end = len(tag)
		}
		val := tag[start:end]
		// Trim whitespace
		for len(val) > 0 && (val[0] == ' ' || val[0] == '\t' || val[0] == '\n' || val[0] == '\r') {
			val = val[1:]
		}
		for len(val) > 0 {
			c := val[len(val)-1]
			if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
				val = val[:len(val)-1]
			} else do break
		}
		if len(val) == 0 do continue
		if strings.builder_len(raw_b) > 0 do strings.write_byte(&raw_b, ' ')
		strings.write_string(&raw_b, "decor:")
		strings.write_string(&raw_b, _unescape_tag_quotes(val))
		// val is e.g. "header(text=\"Hello\")" or "separator()"
		// Prepend "decorator_" to proc name; insert "ctx, " after "(" (or just "ctx" if no args)
		paren := strings.index_rune(val, '(')
		if paren >= 0 && val[:paren] == "button" {
			call, row := _rewrite_button_call(val[paren+1:], pkg_alias)
			if call != "" do append(&calls, DecoratorCall{call_with_ctx = call, is_button = true, row = row})
			pos = end
			continue
		}
		if paren >= 0 {
			proc_name := fmt.tprintf("decorator_%s", val[:paren])
			rest := val[paren+1:]
			call_with_ctx: string
			if len(rest) > 0 && rest[0] == ')' {
				call_with_ctx = fmt.tprintf("%s(ctx)", proc_name)
			} else {
				if strings.contains(rest, "=") {
					call_with_ctx = fmt.tprintf("%s(ctx=ctx, %s", proc_name, rest)
				} else {
					call_with_ctx = fmt.tprintf("%s(ctx, %s", proc_name, rest)
				}
			}
			append(&calls, DecoratorCall{call_with_ctx = call_with_ctx})
		} else {
			append(&calls, DecoratorCall{call_with_ctx = fmt.tprintf("decorator_%s(ctx)", val)})
		}
		pos = end
	}

	result: [dynamic]DecoratorCall
	for c in calls do append(&result, c)
	return result, strings.to_string(raw_b)
}

provide :: proc(w: ^db.World) -> bool {
	_decorators := db.get_or_create_comps(w, Decorator_GenComp)
	decls       := db.get_comps_DeclInfo()
	field_comps := db.get_comps(w, gen_facts.Fields_GenComp)

	m := db.all_of(db.r(decls), db.r(field_comps)); defer db.matcher_destroy(&m)
	for entity in db.matched(w, &m) {
		decl := db.get(decls, entity)
		if decl.name == "" do continue

		struct_fields := db.get(field_comps, entity).fields

		fields: [dynamic]FieldDecorators
		has_any := false
		for sf in struct_fields {
			if sf.name == "" do continue
			calls, raw := _parse_decor_calls_from_tag(sf.tag, _pkg_alias(decl.pkg_path))
			defer delete(calls)
			for c in calls {
				// "decorator_min(ctx, 0.5)": the name between the prefix and the paren.
				name := strings.trim_prefix(c.call_with_ctx, "decorator_")
				if paren := strings.index_byte(name, '('); paren >= 0 do name = name[:paren]
				gen_facts.naming_subject("decorator", name, decl.file_path, fmt.tprintf("%s:%d", gen_facts.decl_rel_path(decl), decl.decl.pos.line))
			}
			if len(calls) == 0 {
				append(&fields, FieldDecorators{field_name = sf.name})
				continue
			}
			has_any = true
			origin := gen_facts.tag_origin(
				raw,
				gen_facts.decl_rel_path(decl),
				sf.line,
				fmt.aprintf("%s.%s", decl.name, sf.name),
			)
			fd: FieldDecorators = {field_name = sf.name, origin = origin}
			for c in calls do append(&fd.calls, c)
			append(&fields, fd)
		}
		if has_any {
			db.set(_decorators, entity, Decorator_GenComp{pkg_alias = _pkg_alias(decl.pkg_path), pkg_path = decl.pkg_path, fields = fields})
		} else {
			for fd in fields do delete(fd.calls)
			delete(fields)
		}
	}
	return true
}

generate :: proc(w: ^db.World) -> bool {
	entries: [dynamic]TypeDecorators
	defer {
		for e in entries {
			for fd in e.fields do delete(fd.calls)
			delete(e.fields)
		}
		delete(entries)
	}

	decls := db.get_comps_DeclInfo()
	_decorators := db.get_comps(w, Decorator_GenComp)
	m := db.all_of(db.r(decls), db.r(_decorators)); defer db.matcher_destroy(&m)
	for entity in db.matched(w, &m) {
		decl := db.get(decls, entity)
		deco := db.get(_decorators, entity)
		append(&entries, TypeDecorators{
			pkg_alias = deco.pkg_alias,
			pkg_path  = deco.pkg_path,
			type_name = decl.name,
			fields    = deco.fields,
		})
	}

	// Sorted by (package alias, type name) so the file is reproducible.
	slice.cold_sort_by(entries[:], proc(a, b: TypeDecorators) -> bool {
		if a.pkg_alias != b.pkg_alias do return a.pkg_alias < b.pkg_alias
		return a.type_name < b.type_name
	})

	b := strings.builder_make()
	defer strings.builder_destroy(&b)

	strings.write_string(&b, "package inspector\n\n")
	packages_used: map[string]string // alias -> pkg_path
	defer delete(packages_used)
	for e in entries {
		if e.pkg_alias != "" do packages_used[e.pkg_alias] = e.pkg_path
	}
	import_pkgs: [dynamic]string
	defer delete(import_pkgs)
	for pkg in packages_used {
		append(&import_pkgs, pkg)
	}
	slice.cold_sort(import_pkgs[:])
	for pkg in import_pkgs {
		// Every decorated type lives in a libs package or an installed package
		// (the engine and app included) reached via the collection at its
		// pkg_path, imported under its alias.
		fmt.sbprintf(&b, "import %s \"moonhug:%s\"\n", pkg, packages_used[pkg][len("moonhug/"):])
	}
	if len(import_pkgs) > 0 do strings.write_string(&b, "\n")
	strings.write_string(&b, "// Code generated by decorator_gen. Do not edit.\n\n")

	for e in entries {
		type_prefix := _type_prefix(e)
		type_slice_name := _type_slice_name(e)

		for fd in e.fields {
			if len(fd.calls) == 0 do continue
			proc_name := fmt.tprintf("%s%s", type_prefix, fd.field_name)
			strings.write_string(&b, proc_name)
			strings.write_string(&b, " :: proc(ctx: ^DrawContext) {\n")

			// Buttons are position-sorted by row (HIGHER row renders HIGHER on
			// screen): row >= 0 rows stack above the field in the pre pass,
			// row < 0 rows below it in the post pass. Non-button decorators
			// keep tag order; the above-field button block sits where the
			// first button appeared in the tag. Ties (same row) keep tag order
			// left-to-right on the shared line.
			above: [dynamic]DecoratorCall
			below: [dynamic]DecoratorCall
			others: [dynamic]DecoratorCall
			defer { delete(above); delete(below); delete(others) }
			first_button := -1
			for c in fd.calls {
				if c.is_button {
					if first_button < 0 do first_button = len(others)
					if c.row >= 0 do append(&above, c)
					else do append(&below, c)
				} else {
					append(&others, c)
				}
			}
			slice.cold_sort_by(above[:], proc(a, b: DecoratorCall) -> bool { return a.row > b.row })
			slice.cold_sort_by(below[:], proc(a, b: DecoratorCall) -> bool { return a.row > b.row })

			strings.write_string(&b, "\tif ctx.is_pre {\n")
			insert_at := first_button < 0 ? len(others) : first_button
			for c, ci in others {
				if ci == insert_at do for a in above do _write_call_line(&b, a.call_with_ctx)
				_write_call_line(&b, c.call_with_ctx)
			}
			if insert_at == len(others) do for a in above do _write_call_line(&b, a.call_with_ctx)
			strings.write_string(&b, "\t} else {\n")
			// Non-buttons run reversed (push/pop symmetry: readonly's End,
			// tooltip against the just-drawn field), THEN the below-field rows.
			for i := len(others) - 1; i >= 0; i -= 1 do _write_call_line(&b, others[i].call_with_ctx)
			for c in below do _write_call_line(&b, c.call_with_ctx)
			strings.write_string(&b, "\t}\n")
			strings.write_string(&b, "}\n\n")
		}

		strings.write_string(&b, type_slice_name)
		strings.write_string(&b, ": []DecoratorProc\n")
		fmt.sbprintf(&b, "%s: []string\n\n", _origin_slice_name(e))
	}

	strings.write_string(&b, "init_decorators :: proc() {\n")
	for e in entries {
		type_slice_name := _type_slice_name(e)
		origin_slice_name := _origin_slice_name(e)
		type_prefix := _type_prefix(e)
		qual := e.type_name
		if e.pkg_alias != "" do qual = fmt.tprintf("%s.%s", e.pkg_alias, e.type_name)
		n := len(e.fields)
		fmt.sbprintf(&b, "\t%s = make([]DecoratorProc, %d)\n", type_slice_name, n)
		fmt.sbprintf(&b, "\t%s = make([]string, %d)\n", origin_slice_name, n)
		for fd, idx in e.fields {
			if len(fd.calls) == 0 {
				fmt.sbprintf(&b, "\t%s[%d] = nil\n", type_slice_name, idx)
			} else {
				fmt.sbprintf(&b, "\t%s[%d] = %s%s\n", type_slice_name, idx, type_prefix, fd.field_name)
				fmt.sbprintf(&b, "\t%s[%d] = %q\n", origin_slice_name, idx, fd.origin)
			}
		}
		strings.write_string(&b, "\tdecorator_registry[typeid_of(")
		strings.write_string(&b, qual)
		strings.write_string(&b, ")] = ")
		strings.write_string(&b, type_slice_name)
		strings.write_string(&b, "\n")
		fmt.sbprintf(&b, "\tdecorator_origin_registry[typeid_of(%s)] = %s\n", qual, origin_slice_name)
	}
	strings.write_string(&b, "}\n")

	db.emit(w, "moonhug/editor/inspector/decorators_generated.odin", strings.to_string(b))
	return true
}

// The generated identifiers carry the package alias before the type name, so
// two packages declaring a type of the same name both get their procs.
_type_prefix :: proc(e: TypeDecorators) -> string {
	return fmt.tprintf("__decorator__%s__%s__", e.pkg_alias, e.type_name)
}

_type_slice_name :: proc(e: TypeDecorators) -> string {
	return fmt.tprintf("__decorators__%s__%s", e.pkg_alias, e.type_name)
}

_origin_slice_name :: proc(e: TypeDecorators) -> string {
	return fmt.tprintf("__decorator_origins__%s__%s", e.pkg_alias, e.type_name)
}
