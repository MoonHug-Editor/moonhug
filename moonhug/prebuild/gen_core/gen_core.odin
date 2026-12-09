package gen_core

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:odin/parser"
import "core:odin/ast"
import "core:odin/tokenizer"
import "core:slice"
import "core:strconv"
import "core:strings"

// The URL template the reference pages link source locations to, with {file}
// and {line} replaced. Set from --source-url (`mh docs` passes it). Empty
// leaves locations as plain code text.
source_url_template: string

// SourceRealPath is an engine-relative path with every link on the way to it
// replaced by the folder it points to: "plugins/engine/camera.odin" for
// "moonhug/packages/engine/camera.odin". A link is a file on GitHub, not a
// folder, and an editor opens the real file. A file outside the engine (a
// project's own plugin) keeps its absolute real path. Temp-allocated.
SourceRealPath :: proc(rel_path: string) -> string {
	if !strings.has_prefix(rel_path, "moonhug/packages/") do return rel_path
	cwd, err := os.get_working_directory(context.temp_allocator)
	if err != nil do return rel_path
	root := RealPath(cwd)
	real := RealPath(strings.concatenate({cwd, "/", rel_path}, context.temp_allocator))
	if strings.has_prefix(real, strings.concatenate({root, "/"}, context.temp_allocator)) do return real[len(root) + 1:]
	return real
}

// RealPath is an absolute path with every link on the way replaced by what it
// points to, one component at a time: the engine's moonhug/packages links to
// a project's packages/, whose plugin links point into the engine again, and a
// sample's link points through its plugin's link. Temp-allocated.
RealPath :: proc(abs: string, depth := 0) -> string {
	context.allocator = context.temp_allocator // filepath.dir and clean take no allocator
	slashed, _ := strings.replace_all(abs, "\\", "/")
	parts := strings.split(slashed, "/")
	cur := parts[0] // "" on Unix, the drive on Windows
	for part in parts[1:] {
		if part == "" do continue
		next := strings.concatenate({cur, "/", part})
		// A link's target can hold links of its own. The bound stops a cycle.
		if target, lerr := os.read_link(next, context.temp_allocator); lerr == nil && depth < 16 {
			target, _ = strings.replace_all(target, "\\", "/")
			if !filepath.is_abs(target) do target = strings.concatenate({cur, "/", target})
			clean, _ := filepath.clean(target)
			next = RealPath(clean, depth + 1)
		}
		cur = next
	}
	return cur
}

// SourceHref fills a source URL template for a repo-relative location:
// {file} is the real path, absolute for an editor's URL scheme (zed://,
// vscode://, file://) and repo-relative for a web URL or the site's own
// pages. Temp-allocated.
SourceHref :: proc(template, rel_path: string, line: int) -> string {
	file := SourceRealPath(rel_path)
	if strings.contains(template, "://") && !strings.has_prefix(template, "https://") && !strings.has_prefix(template, "http://") {
		cwd, _ := os.get_working_directory(context.temp_allocator)
		file = fmt.tprintf("%s/%s", cwd, file)
	}
	href, _ := strings.replace_all(template, "{file}", file, context.temp_allocator)
	href, _ = strings.replace_all(href, "{line}", fmt.tprintf("%d", line), context.temp_allocator)
	return href
}

// SourceLink formats a repo-relative source location as markdown: a link
// whose text is `path:line`, or that text as inline code when there is no
// template.
SourceLink :: proc(rel_path: string, line: int) -> string {
	text := fmt.tprintf("%s:%d", rel_path, line)
	if source_url_template == "" do return fmt.tprintf("`%s`", text)
	return fmt.tprintf("[%s](<%s>)", text, SourceHref(source_url_template, rel_path, line))
}

// SourceLinkAt is SourceLink for a location already written as `path:line`.
SourceLinkAt :: proc(where_: string) -> string {
	i := strings.last_index_byte(where_, ':')
	if i < 0 do return fmt.tprintf("`%s`", where_)
	line, ok := strconv.parse_int(where_[i + 1:])
	if !ok do return fmt.tprintf("`%s`", where_)
	return SourceLink(where_[:i], line)
}

// ParsePackage parses a package from path. Returns (nil, false) on failure.
ParsePackage :: proc(pkg_path: string) -> (^ast.Package, bool) {
	pkg, ok := parser.parse_package_from_path(pkg_path)
	if !ok {
		fmt.eprintf("gen_core: failed to parse package '%s'\n", pkg_path)
		return nil, false
	}
	return pkg, true
}

// ExtractString returns a string from a Basic_Lit (strips quotes).
ExtractString :: proc(expr: ^ast.Expr) -> string {
	if expr == nil do return ""
	if bl, ok := expr.derived.(^ast.Basic_Lit); ok {
		s := bl.tok.text
		if len(s) >= 2 && s[0] == '"' && s[len(s)-1] == '"' do return s[1 : len(s)-1]
		return s
	}
	return ""
}

// ExtractStringExtended returns a string from Basic_Lit, nameof(ident), Ident, or Selector_Expr (field name).
ExtractStringExtended :: proc(expr: ^ast.Expr) -> string {
	if expr == nil do return ""
	if bl, ok := expr.derived.(^ast.Basic_Lit); ok {
		s := bl.tok.text
		if len(s) >= 2 && s[0] == '"' && s[len(s)-1] == '"' do return s[1 : len(s)-1]
		return s
	}
	if call, ok := expr.derived.(^ast.Call_Expr); ok && call.expr != nil && len(call.args) == 1 {
		if id, ok_callee := call.expr.derived.(^ast.Ident); ok_callee && id.name == "nameof" {
			if arg_id, ok_arg := call.args[0].derived.(^ast.Ident); ok_arg do return arg_id.name
		}
	}
	if id, ok := expr.derived.(^ast.Ident); ok do return id.name
	if sel, ok := expr.derived.(^ast.Selector_Expr); ok && sel.field != nil {
		if fid, ok := sel.field.derived.(^ast.Ident); ok do return fid.name
	}
	return ""
}

// ResolveString resolves an expression to a string: constant lookup (same-package) or ExtractStringExtended.
ResolveString :: proc(expr: ^ast.Expr, constants: ^map[string]string) -> string {
	if expr == nil do return ""
	if id, ok := expr.derived.(^ast.Ident); ok {
		if constants != nil {
			if v, ok2 := constants[id.name]; ok2 do return v
		}
		return id.name
	}
	if sel, ok := expr.derived.(^ast.Selector_Expr); ok && sel.field != nil {
		if fid, ok := sel.field.derived.(^ast.Ident); ok && constants != nil {
			if v, ok2 := constants[fid.name]; ok2 do return v
		}
		if fid, ok := sel.field.derived.(^ast.Ident); ok do return fid.name
	}
	return ExtractStringExtended(expr)
}

// ExtractInt returns an int from Basic_Lit or Unary_Expr(-, expr).
ExtractInt :: proc(expr: ^ast.Expr) -> int {
	if expr == nil do return 0
	#partial switch e in expr.derived {
	case ^ast.Basic_Lit:
		n, _ := strconv.parse_int(e.tok.text)
		return n
	case ^ast.Unary_Expr:
		if e.op.text == "-" {
			return -ExtractInt(e.expr)
		}
		return 0
	case:
		return 0
	}
}

// ExtractKeyName returns enum variant name from Ident, Selector_Expr, Implicit_Selector_Expr, or first arg of Call_Expr.
ExtractKeyName :: proc(expr: ^ast.Expr) -> string {
	if expr == nil do return ""
	#partial switch ex in expr.derived {
	case ^ast.Ident:
		return ex.name
	case ^ast.Selector_Expr:
		if ex.field != nil {
			if id, ok := ex.field.derived.(^ast.Ident); ok do return id.name
		}
		return ""
	case ^ast.Implicit_Selector_Expr:
		if ex.field != nil {
			if id, ok := ex.field.derived.(^ast.Ident); ok do return id.name
		}
		return ""
	case ^ast.Call_Expr:
		if len(ex.args) > 0 do return ExtractKeyName(ex.args[0])
		return ""
	case:
		return ""
	}
}

// BuildConstants builds a map of same-package string constant name -> value from the package AST.
BuildConstants :: proc(pkg: ^ast.Package) -> map[string]string {
	m: map[string]string
	for _, file in pkg.files {
		for decl in file.decls {
			v_decl, is_value := decl.derived.(^ast.Value_Decl)
			if !is_value do continue
			if len(v_decl.names) != 1 || len(v_decl.values) != 1 do continue
			if _, is_struct := v_decl.values[0].derived.(^ast.Struct_Type); is_struct do continue
			bl, ok := v_decl.values[0].derived.(^ast.Basic_Lit)
			if !ok || len(bl.tok.text) < 2 || bl.tok.text[0] != '"' do continue
			name := ""
			if id, ok_id := v_decl.names[0].derived.(^ast.Ident); ok_id do name = id.name
			if name != "" do m[name] = ExtractString(v_decl.values[0])
		}
	}
	return m
}

// AttrElemKeyValue returns the key and value for an attribute element (Field_Value or Field).
AttrElemKeyValue :: proc(elem: ^ast.Expr) -> (key: string, value: ^ast.Expr, found: bool) {
	if elem == nil do return "", nil, false
	#partial switch ex in elem.derived {
	case ^ast.Field_Value:
		if ex.field != nil {
			if id, ok := ex.field.derived.(^ast.Ident); ok {
				return id.name, ex.value, true
			}
		}
		return "", nil, false
	case ^ast.Field:
		if len(ex.names) > 0 {
			if id, ok := ex.names[0].derived.(^ast.Ident); ok {
				return id.name, ex.default_value, true
			}
		}
		return "", nil, false
	case:
		return "", nil, false
	}
}

// AttrFindFieldValue finds the attribute element with the given key and returns its value expression.
AttrFindFieldValue :: proc(attr: ^ast.Attribute, key: string) -> (value: ^ast.Expr, found: bool) {
	if attr == nil || attr.elems == nil do return nil, false
	for elem in attr.elems {
		k, val, ok := AttrElemKeyValue(elem)
		if ok && k == key do return val, true
	}
	return nil, false
}

// CompLitGetField returns the value expression for the named field in a compound literal.
CompLitGetField :: proc(comp: ^ast.Comp_Lit, field_name: string) -> (value: ^ast.Expr, found: bool) {
	if comp == nil || comp.elems == nil do return nil, false
	for sub in comp.elems {
		k, val, ok := AttrElemKeyValue(sub)
		if ok && k == field_name do return val, true
	}
	return nil, false
}

// StructFieldTag returns the raw tag string from an ast.Field (parser already filled field.tag).
StructFieldTag :: proc(field: ^ast.Field) -> string {
	if field == nil do return ""
	if field.tag.kind == .Invalid do return ""
	s := field.tag.text
	if len(s) >= 2 && s[0] == '`' && s[len(s)-1] == '`' do return s[1 : len(s)-1]
	if len(s) >= 2 && s[0] == '"' && s[len(s)-1] == '"' do return s[1 : len(s)-1]
	return s
}

// FileHasProc returns true if the file contains a proc declaration with the given name.
FileHasProc :: proc(file: ^ast.File, name: string) -> bool {
	for decl in file.decls {
		v_decl, is_value := decl.derived.(^ast.Value_Decl)
		if !is_value do continue
		if len(v_decl.names) == 0 do continue
		id, ok := v_decl.names[0].derived.(^ast.Ident)
		if !ok || id.name != name do continue
		if len(v_decl.values) > 0 {
			if _, ok2 := v_decl.values[0].derived.(^ast.Proc_Lit); ok2 {
				return true
			}
		}
	}
	return false
}

// ── Typed facade: AST → plain data ───────────────────────────────────────────
// gen_core is the ONLY place (besides type_guid_gen, which needs constant
// resolution + nested literals) that speaks core:odin/ast. The procs below turn
// raw declarations into plain Odin structs so the *_gen modules never unwrap
// `^ast.*` themselves. A "value" is rendered to a canonical string by
// RenderValue, which is a superset of ExtractString / ExtractStringExtended /
// ExtractKeyName / _type_expr_string / ExtractInt-as-digits — so a single rule
// reproduces every module's previous extraction byte-for-byte.

// Struct_Field is one field of a struct/union declaration, names echoing
// core:reflect.Struct_Field (name/type/tag) — but `type` is a written NAME,
// not a resolved typeid: at prebuild there is only syntax.
Struct_Field :: struct {
	name: string,
	type: string, // rendered type expression: "Transform", "engine.Tween", "^Foo", "[4]int"
	tag:  string, // raw struct tag (see StructFieldTag)
	line: int,    // the field's own line, for origin strings (see TagOrigin)
}

// Attr_Args is one @(...) attribute element, flattened to plain data. `key` is
// the attribute name ("component", "menu_item", …); `fields` holds its compound-
// literal members rendered via RenderValue. A bare attribute like @(poolable) yields {key="poolable"} — present,
// empty. If a same-package string-constant map is supplied to DeclAttrs, a field
// whose value is a bare identifier matching a constant is resolved to that
// constant's value (reproducing the old ResolveString).
Attr_Args :: struct {
	key:    string,
	fields: map[string]string,
}

// RenderValue renders an expression to the canonical string the old extractors
// produced: Basic_Lit string → unquoted; number → digits; Ident/Selector →
// name; nameof(x) → x; unary minus → "-N"; pointer/array types → "^T"/"[N]T".
RenderValue :: proc(expr: ^ast.Expr) -> string {
	if expr == nil do return ""
	#partial switch ex in expr.derived {
	case ^ast.Basic_Lit:
		s := ex.tok.text
		if len(s) >= 2 && s[0] == '"' && s[len(s)-1] == '"' do return s[1 : len(s)-1]
		return s
	case ^ast.Ident:
		return ex.name
	case ^ast.Implicit_Selector_Expr:
		if ex.field != nil {
			if id, ok := ex.field.derived.(^ast.Ident); ok do return id.name
		}
		return ""
	case ^ast.Selector_Expr:
		base := RenderValue(ex.expr)
		if ex.field != nil {
			if id, ok := ex.field.derived.(^ast.Ident); ok {
				if base != "" do return fmt.tprintf("%s.%s", base, id.name)
				return id.name
			}
		}
		return base
	case ^ast.Pointer_Type:
		elem := RenderValue(ex.elem)
		if elem != "" do return fmt.tprintf("^%s", elem)
		return ""
	case ^ast.Multi_Pointer_Type:
		elem := RenderValue(ex.elem)
		if elem != "" do return fmt.tprintf("[^]%s", elem)
		return ""
	case ^ast.Array_Type:
		elem := RenderValue(ex.elem)
		len_str := RenderValue(ex.len)
		return fmt.tprintf("[%s]%s", len_str, elem)
	case ^ast.Dynamic_Array_Type:
		return fmt.tprintf("[dynamic]%s", RenderValue(ex.elem))
	case ^ast.Unary_Expr:
		if ex.op.text == "-" do return fmt.tprintf("-%s", RenderValue(ex.expr))
		return ""
	case ^ast.Call_Expr:
		if ex.expr != nil && len(ex.args) == 1 {
			if id, ok := ex.expr.derived.(^ast.Ident); ok && id.name == "nameof" {
				if arg_id, ok_arg := ex.args[0].derived.(^ast.Ident); ok_arg do return arg_id.name
			}
		}
		return ""
	case:
		return ""
	}
}

// _render_resolved renders a value, then resolves a bare-identifier result
// against the same-package string-constant map (nil = no resolution), matching
// the old ResolveString. Type names and dotted paths are unaffected.
_render_resolved :: proc(expr: ^ast.Expr, constants: ^map[string]string) -> string {
	s := RenderValue(expr)
	if constants != nil {
		if v, ok := constants[s]; ok do return v
	}
	return s
}

// DeclAttrs flattens every @(...) attribute element on a declaration into
// Attr_Args (compound-literal members in `fields`, nested literals in `nested`,
// one level deep). `constants` (optional) resolves identifier-valued fields to
// same-package string constants. Returns a fresh slice; caller owns it.
DeclAttrs :: proc(v_decl: ^ast.Value_Decl, constants: ^map[string]string = nil) -> []Attr_Args {
	out: [dynamic]Attr_Args
	if v_decl == nil do return out[:]
	for attr in v_decl.attributes {
		if attr.elems == nil do continue
		for elem in attr.elems {
			// bare ident: @(poolable), @(component), @(update)
			if id, ok := elem.derived.(^ast.Ident); ok {
				append(&out, Attr_Args{key = id.name})
				continue
			}
			key, val, ok := AttrElemKeyValue(elem)
			if !ok do continue
			args := Attr_Args{key = key}
			if comp, comp_ok := val.derived.(^ast.Comp_Lit); comp_ok {
				for sub in comp.elems {
					k, v, kv_ok := AttrElemKeyValue(sub)
					if !kv_ok do continue
					args.fields[k] = _render_resolved(v, constants)
				}
			} else {
				// scalar value form: @(key=value) — store under "".
				args.fields[""] = _render_resolved(val, constants)
			}
			append(&out, args)
		}
	}
	return out[:]
}

// AttrFind returns the first Attr_Args with the given key.
AttrFind :: proc(attrs: []Attr_Args, key: string) -> (Attr_Args, bool) {
	for a in attrs {
		if a.key == key do return a, true
	}
	return {}, false
}

// AttrInt parses an int field the same way ExtractInt did (handles "-N").
AttrInt :: proc(args: Attr_Args, field: string) -> int {
	s, ok := args.fields[field]
	if !ok do return 0
	n, _ := strconv.parse_int(s)
	return n
}

// EnumFieldNames returns the variant names of an enum declaration, in order.
// Empty slice if the decl is not an enum. Caller owns the slice.
EnumFieldNames :: proc(v_decl: ^ast.Value_Decl) -> []string {
	out: [dynamic]string
	if v_decl == nil || len(v_decl.values) == 0 do return out[:]
	enum_type, is_enum := v_decl.values[0].derived.(^ast.Enum_Type)
	if !is_enum || enum_type.fields == nil do return out[:]
	for field in enum_type.fields {
		if id, ok := field.derived.(^ast.Ident); ok {
			append(&out, id.name)
		} else if f, ok := field.derived.(^ast.Field); ok && len(f.names) > 0 {
			if id, ok := f.names[0].derived.(^ast.Ident); ok do append(&out, id.name)
		}
	}
	return out[:]
}

// StructFields extracts a struct/union declaration's fields as plain data.
// Returns an empty slice if the decl is not a struct or union. Caller owns it.
StructFields :: proc(v_decl: ^ast.Value_Decl) -> []Struct_Field {
	out: [dynamic]Struct_Field
	if v_decl == nil || len(v_decl.values) == 0 do return out[:]
	st_fields: ^ast.Field_List
	#partial switch t in v_decl.values[0].derived {
	case ^ast.Struct_Type: st_fields = t.fields
	case ^ast.Union_Type:  return out[:] // unions have variants, not named fields
	case: return out[:]
	}
	if st_fields == nil do return out[:]
	for field_expr in st_fields.list {
		f, ok := field_expr.derived.(^ast.Field)
		if !ok || len(f.names) == 0 do continue
		name := ""
		if id, ok_id := f.names[0].derived.(^ast.Ident); ok_id do name = id.name
		if name == "" do continue
		append(&out, Struct_Field{
			name = name,
			type = RenderValue(f.type),
			tag  = StructFieldTag(f),
			line = f.names[0].pos.line,
		})
	}
	return out[:]
}

// Const_Lit is a constant whose value is a compound literal of a named type,
// as plain data: `TAG_REF :: Field_Tag{key = "ref", form = .Value}` gives
// type "Field_Tag" and fields {key = "ref", form = "Value"}. Values are
// rendered by RenderValue. Positional elements are not recorded.
Const_Lit :: struct {
	type:   string,
	fields: map[string]string,
}

// ConstLit reads a `NAME :: Type{...}` declaration. ok is false for a variable,
// for any other value, and for a literal without a written type.
ConstLit :: proc(v_decl: ^ast.Value_Decl, allocator := context.temp_allocator) -> (lit: Const_Lit, ok: bool) {
	if v_decl == nil || v_decl.is_mutable || len(v_decl.values) != 1 do return {}, false
	comp, is_comp := v_decl.values[0].derived.(^ast.Comp_Lit)
	if !is_comp || comp.type == nil do return {}, false
	lit.type = RenderValue(comp.type)
	if lit.type == "" do return {}, false
	lit.fields = make(map[string]string, allocator)
	for elem in comp.elems {
		k, v, kv_ok := AttrElemKeyValue(elem)
		if kv_ok do lit.fields[k] = RenderValue(v)
	}
	return lit, true
}

// FileImportPath is the import path `alias` names in `file`, without quotes:
// "moonhug:editor/inspector" for `import "moonhug:editor/inspector"` (alias
// "inspector", the path's last segment) or `import ins "moonhug:editor/inspector"`.
FileImportPath :: proc(file: ^ast.File, alias: string) -> (path: string, ok: bool) {
	if file == nil do return "", false
	for imp in file.imports {
		p := imp.fullpath
		if len(p) >= 2 && (p[0] == '"' || p[0] == '`') do p = p[1:len(p) - 1]
		name := imp.name.text
		if name == "" {
			name = p
			if colon := strings.last_index_byte(name, ':'); colon >= 0 do name = name[colon + 1:]
			if slash := strings.last_index_byte(name, '/'); slash >= 0 do name = name[slash + 1:]
		}
		if name == alias do return p, true
	}
	return "", false
}

// ProcParams is each parameter of a proc declaration as written in `src`, the
// file's source: {"ctx: ^DrawContext", "min_value: Min_Value"}. Empty for a
// declaration that is not a proc literal.
ProcParams :: proc(v_decl: ^ast.Value_Decl, src: string, allocator := context.temp_allocator) -> []string {
	out := make([dynamic]string, allocator)
	if v_decl == nil || len(v_decl.values) == 0 do return out[:]
	lit, is_proc := v_decl.values[0].derived.(^ast.Proc_Lit)
	if !is_proc || lit.type == nil || lit.type.params == nil do return out[:]
	for f in lit.type.params.list {
		lo, hi := f.pos.offset, f.end.offset
		if lo < 0 || hi > len(src) || lo >= hi do continue
		append(&out, strings.trim_space(src[lo:hi]))
	}
	return out[:]
}

// AttrOrigin renders where one registration came from, in the form
//
//   @(editor_window id="Inspector" lock="instance")  moonhug/packages/engine/editor/scene_windows/window_inspector.odin:52  scene_inspector_window_draw
//
// A generator emits this into the registration call as `origin = "..."`, the
// registry stores it, and debug tooltips append it to the element's tooltip — so
// the attribute behind any piece of editor UI is one hover away.
//
// Fields are sorted by key: a map iterates in an unspecified order, and an
// unsorted rendering would make the generated file churn between builds. A
// value that parses as an integer prints bare, anything else is quoted, which
// reproduces how the attribute is written in source.
AttrOrigin :: proc(args: Attr_Args, file_path: string, line: int, decl_name: string) -> string {
	keys: [dynamic]string
	defer delete(keys)
	for k in args.fields do append(&keys, k)
	slice.cold_sort(keys[:])

	b := strings.builder_make()
	strings.write_string(&b, "@(")
	strings.write_string(&b, args.key)
	for k in keys {
		v := args.fields[k]
		// The scalar form @(key=value) stores its value under the empty key.
		if k == "" {
			strings.write_string(&b, "=")
		} else {
			strings.write_string(&b, " ")
			strings.write_string(&b, k)
			strings.write_string(&b, "=")
		}
		if _, is_int := strconv.parse_int(v); is_int && v != "" {
			strings.write_string(&b, v)
		} else {
			fmt.sbprintf(&b, "%q", v)
		}
	}
	fmt.sbprintf(&b, ")  %s:%d  %s", file_path, line, decl_name)
	return strings.to_string(b)
}

// TagOrigin is AttrOrigin for a registration written as a struct TAG rather
// than an @(...) attribute, in the form
//
//   `decor:range(min=0, max=1)`  moonhug/packages/app/tank.odin:12  Tank.blend
//
// `tag_text` is the tag as written, `decl_name` the owner and field joined
// ("Tank.blend"). The layout matches AttrOrigin so debug tooltips read the same
// either way.
TagOrigin :: proc(tag_text: string, file_path: string, line: int, decl_name: string) -> string {
	return fmt.aprintf("`%s`  %s:%d  %s", tag_text, file_path, line, decl_name)
}

// WriteGeneratedFile writes content to path (creating the parent directory —
// e.g. moonhug/registration exists only as generated output) and reports
// errors. A file that already holds exactly `content` is left untouched, so
// only files that change are written and reported, and file watchers see no
// change. Returns false on failure.
WriteGeneratedFile :: proc(path: string, content: string) -> bool {
	if current, err := os.read_entire_file(path, context.temp_allocator); err == nil && string(current) == content do return true
	// filepath.dir returns a view into path — nothing to free.
	if dir := filepath.dir(path); dir != "." {
		os.make_directory(dir)
	}
	if err := os.write_entire_file(path, transmute([]u8)(content)); err != nil {
		fmt.eprintf("gen_core: failed to write %s\n", path)
		return false
	}
	fmt.println("gen_core: wrote", path)
	return true
}

// RemoveStaleFile deletes a generated file a checkout can still hold at a path
// no generator writes any more (generated files are not committed), then its
// directory when that is left empty. Removing a directory fails unless it is
// empty, so a directory with other content stays.
RemoveStaleFile :: proc(path: string) {
	if !os.exists(path) do return
	_ = os.remove(path)
	fmt.println("gen_core: removed stale", path)
	if dir := filepath.dir(path); dir != "." do _ = os.remove(dir)
}
