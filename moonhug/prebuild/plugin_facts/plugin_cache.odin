package plugin_facts

// Per-file (mtime, size) cache for plugin dependency & type scanning.
// Stored under builds/tools/deps_cache.tsv so `mh clean` resets it automatically.
// Only files under PLUGINS_DIR ("plugins/") are cached, so unit tests scanning
// temporary directories never collide with the repo cache.

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

@(private = "file")
_CACHE_PATH :: "builds/tools/deps_cache.tsv"
@(private = "file")
_CACHE_VERSION :: "v1"

@(private = "file")
_FLAG_UUIDS :: u8(1 << 0)
@(private = "file")
_FLAG_META :: u8(1 << 1)
@(private = "file")
_FLAG_TYPES :: u8(1 << 2)
@(private = "file")
_FLAG_IMPORTS :: u8(1 << 3)

_Cached_Type :: struct {
	guid: string,
	name: string,
}

_Cached_Import :: struct {
	line: int,
	path: string,
}

@(private = "file")
_File_Cache_Entry :: struct {
	mtime:   i64,
	size:    i64,
	flags:   u8,
	uuids:   []string,
	meta:    []string,
	types:   []_Cached_Type,
	imports: []_Cached_Import,
}

@(private = "file")
_cache_loaded: bool
@(private = "file")
_cache_dirty: bool
@(private = "file")
_cache: map[string]_File_Cache_Entry

@(private = "file")
_is_cacheable :: proc(path: string) -> bool {
	return strings.has_prefix(path, PLUGINS_DIR + "/")
}

@(private = "file")
_cache_ensure_loaded :: proc() {
	if _cache_loaded do return
	_cache_loaded = true
	alloc := runtime.default_allocator()
	_cache = make(map[string]_File_Cache_Entry, 512, alloc)
	data, err := os.read_entire_file(_CACHE_PATH, context.temp_allocator)
	if err != nil do return
	s := string(data)
	first := true
	for line in strings.split_lines_iterator(&s) {
		trimmed := strings.trim_right(line, "\r\n")
		if first {
			first = false
			if trimmed != _CACHE_VERSION do return
			continue
		}
		if trimmed == "" do continue
		cols := strings.split(trimmed, "\t", context.temp_allocator)
		if len(cols) < 8 do continue
		mtime, mok := strconv.parse_i64(cols[1])
		size, sok := strconv.parse_i64(cols[2])
		flags_u64, fok := strconv.parse_u64(cols[3], 16)
		if !mok || !sok || !fok do continue

		entry := _File_Cache_Entry{
			mtime = mtime,
			size  = size,
			flags = u8(flags_u64),
		}
		if cols[4] != "" {
			parts := strings.split(cols[4], ",", context.temp_allocator)
			arr := make([]string, len(parts), alloc)
			for p, i in parts do arr[i] = strings.clone(p, alloc)
			entry.uuids = arr
		}
		if cols[5] != "" {
			parts := strings.split(cols[5], ",", context.temp_allocator)
			arr := make([]string, len(parts), alloc)
			for p, i in parts do arr[i] = strings.clone(p, alloc)
			entry.meta = arr
		}
		if cols[6] != "" {
			parts := strings.split(cols[6], ",", context.temp_allocator)
			arr := make([dynamic]_Cached_Type, 0, len(parts), alloc)
			for p in parts {
				if eq := strings.index_byte(p, '='); eq > 0 {
					append(&arr, _Cached_Type{
						guid = strings.clone(p[:eq], alloc),
						name = strings.clone(p[eq + 1:], alloc),
					})
				}
			}
			entry.types = arr[:]
		}
		if cols[7] != "" {
			parts := strings.split(cols[7], ",", context.temp_allocator)
			arr := make([dynamic]_Cached_Import, 0, len(parts), alloc)
			for p in parts {
				if eq := strings.index_byte(p, '='); eq > 0 {
					if ln, lok := strconv.parse_int(p[:eq]); lok {
						append(&arr, _Cached_Import{
							line = ln,
							path = strings.clone(p[eq + 1:], alloc),
						})
					}
				}
			}
			entry.imports = arr[:]
		}
		_cache[strings.clone(cols[0], alloc)] = entry
	}
}

plugin_cache_flush :: proc() {
	if !_cache_loaded || !_cache_dirty do return
	_cache_dirty = false
	_ = os.make_directory_all("builds/tools")
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, _CACHE_VERSION)
	strings.write_byte(&b, '\n')
	for path, entry in _cache {
		fmt.sbprintf(&b, "%s\t%d\t%d\t%x\t", path, entry.mtime, entry.size, entry.flags)
		for u, i in entry.uuids {
			if i > 0 do strings.write_byte(&b, ',')
			strings.write_string(&b, u)
		}
		strings.write_byte(&b, '\t')
		for m, i in entry.meta {
			if i > 0 do strings.write_byte(&b, ',')
			strings.write_string(&b, m)
		}
		strings.write_byte(&b, '\t')
		for t, i in entry.types {
			if i > 0 do strings.write_byte(&b, ',')
			fmt.sbprintf(&b, "%s=%s", t.guid, t.name)
		}
		strings.write_byte(&b, '\t')
		for imp, i in entry.imports {
			if i > 0 do strings.write_byte(&b, ',')
			fmt.sbprintf(&b, "%d=%s", imp.line, imp.path)
		}
		strings.write_byte(&b, '\n')
	}
	tmp := _CACHE_PATH + ".tmp"
	if os.write_entire_file(tmp, transmute([]u8)strings.to_string(b)) == nil {
		_ = os.rename(tmp, _CACHE_PATH)
	}
}

@(private = "file")
_cache_entry_for :: proc(path: string) -> (entry: ^_File_Cache_Entry, mtime, size: i64, ok: bool) {
	if !_is_cacheable(path) do return nil, 0, 0, false
	info, err := os.stat(path, context.temp_allocator)
	if err != nil do return nil, 0, 0, false
	_cache_ensure_loaded()
	mtime = info.modification_time._nsec
	size = info.size
	if ptr, has := &_cache[path]; has {
		if ptr.mtime == mtime && ptr.size == size do return ptr, mtime, size, true
		ptr.mtime = mtime
		ptr.size = size
		ptr.flags = 0
		ptr.uuids = nil
		ptr.meta = nil
		ptr.types = nil
		ptr.imports = nil
		_cache_dirty = true
		return ptr, mtime, size, true
	}
	alloc := runtime.default_allocator()
	key := strings.clone(path, alloc)
	_cache[key] = _File_Cache_Entry{mtime = mtime, size = size}
	_cache_dirty = true
	return &_cache[key], mtime, size, true
}

@(private = "file")
_dedupe_strings :: proc(items: []string, alloc: runtime.Allocator) -> []string {
	if len(items) == 0 do return nil
	seen := make(map[string]bool, len(items), context.temp_allocator)
	out := make([dynamic]string, 0, len(items), alloc)
	for s in items {
		if s in seen do continue
		seen[s] = true
		append(&out, strings.clone(s, alloc))
	}
	return out[:]
}

// Cached UUID scan for a file (text assets & .odin files).
_cached_file_uuids :: proc(path: string, out: ^[dynamic]string) {
	if _is_known_binary_ext(path) do return
	if entry, _, _, ok := _cache_entry_for(path); ok {
		if entry.flags & _FLAG_UUIDS != 0 {
			for u in entry.uuids do append(out, u)
			return
		}
		tmp := make([dynamic]string, context.temp_allocator)
		if text, tok := plugin_read_text(path); tok {
			plugin_scan_uuids(text, &tmp)
		}
		entry.uuids = _dedupe_strings(tmp[:], runtime.default_allocator())
		entry.flags |= _FLAG_UUIDS
		_cache_dirty = true
		for u in entry.uuids do append(out, u)
		return
	}
	if text, tok := plugin_read_text(path); tok {
		plugin_scan_uuids(text, out)
	}
}

// Cached .meta "guid" scan for a file.
_cached_meta_guids :: proc(path: string, out: ^[dynamic]string) {
	if entry, _, _, ok := _cache_entry_for(path); ok {
		if entry.flags & _FLAG_META != 0 {
			for g in entry.meta do append(out, g)
			return
		}
		tmp := make([dynamic]string, context.temp_allocator)
		if data, err := os.read_entire_file(path, context.temp_allocator); err == nil {
			_scan_meta_guids(string(data), &tmp)
		}
		entry.meta = _dedupe_strings(tmp[:], runtime.default_allocator())
		entry.flags |= _FLAG_META
		_cache_dirty = true
		for g in entry.meta do append(out, g)
		return
	}
	if data, err := os.read_entire_file(path, context.temp_allocator); err == nil {
		_scan_meta_guids(string(data), out)
	}
}

// Cached @(typ_guid) scan for an .odin file.
_cached_typ_guids :: proc(path, pkg, dir: string, out: ^[dynamic]Plugin_Type_Decl) {
	if entry, _, _, ok := _cache_entry_for(path); ok {
		if entry.flags & _FLAG_TYPES != 0 {
			for t in entry.types {
				append(out, Plugin_Type_Decl{guid = t.guid, name = t.name, pkg = pkg, dir = dir})
			}
			return
		}
		tmp := make([dynamic]Plugin_Type_Decl, context.temp_allocator)
		if data, err := os.read_entire_file(path, context.temp_allocator); err == nil {
			plugin_scan_typ_guids(string(data), pkg, dir, &tmp)
		}
		alloc := runtime.default_allocator()
		arr := make([]_Cached_Type, len(tmp), alloc)
		for d, i in tmp {
			arr[i] = _Cached_Type{
				guid = strings.clone(d.guid, alloc),
				name = strings.clone(d.name, alloc),
			}
		}
		entry.types = arr
		entry.flags |= _FLAG_TYPES
		_cache_dirty = true
		for t in entry.types {
			append(out, Plugin_Type_Decl{guid = t.guid, name = t.name, pkg = pkg, dir = dir})
		}
		return
	}
	if data, err := os.read_entire_file(path, context.temp_allocator); err == nil {
		plugin_scan_typ_guids(string(data), pkg, dir, out)
	}
}

// Cached `import "moonhug:packages/..."` scan for an .odin file.
_cached_odin_imports :: proc(path: string) -> []_Cached_Import {
	if entry, _, _, ok := _cache_entry_for(path); ok {
		if entry.flags & _FLAG_IMPORTS != 0 do return entry.imports
		alloc := runtime.default_allocator()
		arr := make([dynamic]_Cached_Import, alloc)
		_scan_odin_imports(path, &arr, alloc)
		entry.imports = arr[:]
		entry.flags |= _FLAG_IMPORTS
		_cache_dirty = true
		return entry.imports
	}
	arr := make([dynamic]_Cached_Import, context.temp_allocator)
	_scan_odin_imports(path, &arr, context.temp_allocator)
	return arr[:]
}

@(private = "file")
_scan_odin_imports :: proc(path: string, out: ^[dynamic]_Cached_Import, alloc: runtime.Allocator) {
	PREFIX :: "\"moonhug:packages/"
	data, ferr := os.read_entire_file(path, context.temp_allocator)
	if ferr != nil do return
	for line, i in strings.split_lines(string(data), context.temp_allocator) {
		l := strings.trim_space(line)
		if !strings.has_prefix(l, "import") do continue
		at := strings.index(l, PREFIX)
		if at < 0 do continue
		rest := l[at + len(PREFIX):]
		end := strings.index_byte(rest, '"')
		if end <= 0 do continue
		append(out, _Cached_Import{line = i + 1, path = strings.clone(rest[:end], alloc)})
	}
}
