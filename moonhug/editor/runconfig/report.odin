package runconfig

// The build report (docs/core/Plugins.md, "Build reports"): what a build
// holds, written as <out>_report.json beside its output and never inside a
// folder that ships. play, play_web and play_profile write it after every
// build, --build-only and --smoke included. The Build Profiles window and the
// size lines of a web build read it. Every path in it is project relative.

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import "moonhug:libs/catalog"
import "moonhug:prebuild/plugin_facts"

REPORT_SUFFIX :: "_report.json"

// The functions a report lists, largest first.
REPORT_FUNCTIONS :: 30

// A package of the build and why the build holds it
// (plugin_facts.build_reasons).
Report_Plugin :: struct {
	name: string,
	why:  string,
}

// A native library the link took and the plugin whose manifest names it, ""
// for the runner's own (SDL).
Report_Library :: struct {
	file:   string,
	plugin: string,
}

// A file the build ships. `packed` names the page file it is packed into
// ("builds/<out>/index.data"), "" for a file that ships as it is. `asset` is
// the asset an artifact file belongs to, "" for none. `gzip` is its gzipped
// size for a page file of a web build, 0 when not measured.
Report_File :: struct {
	path:   string,
	size:   i64,
	gzip:   i64,
	asset:  string,
	packed: string,
}

Report_Function :: struct {
	name: string,
	size: i64,
}

Report_Totals :: struct {
	binary:    i64, // the executable, or index.wasm for a web build
	data:      i64, // the data folder, or index.data for a web build
	total:     i64, // every file that ships
	wasm_gzip: i64, // index.wasm gzipped, 0 for a desktop build
}

Build_Report :: struct {
	name:             string, // the profile's file or the program's name
	target:           string, // "desktop" or "web"
	optimization:     string, // Odin's -o: level, "default" for none
	time:             string, // when the build ended, RFC 3339, UTC
	seconds:          f64,    // how long the build took
	out:              string, // the binary or the page folder
	data:             string, // the data folder, "" for a dev build
	plugins:          []Report_Plugin,
	native_libraries: []Report_Library,
	totals:           Report_Totals,
	assets_left_out:  int, // assets of the project catalog the export did not pack
	files:            []Report_File,
	functions:        []Report_Function,
	// Why `functions` is empty or what its sizes mean.
	functions_note:   string,
}

// What the build in progress records for its report. One build per process.
@(private = "file")
_Build_Note :: struct {
	started:      time.Time,
	libraries:    [dynamic]Report_Library,
	assets_total: int,
}

@(private = "file") _note: _Build_Note

// Marks the start of a build.
@(private)
_note_start :: proc() {
	context.allocator = runtime.default_allocator()
	_note.started = time.now()
	for l in _note.libraries {
		delete(l.file)
		delete(l.plugin)
	}
	clear(&_note.libraries)
	_note.assets_total = 0
}

@(private)
_note_library :: proc(file, plugin: string) {
	context.allocator = runtime.default_allocator()
	append(&_note.libraries, Report_Library{file = strings.clone(file), plugin = strings.clone(plugin)})
}

@(private)
_note_assets_total :: proc(n: int) {
	_note.assets_total = n
}

// The report of a build whose output is `out` (project relative, as Config.out).
report_path :: proc(out: string) -> (path: string, ok: bool) {
	out_abs := out_path(out) or_return
	return strings.concatenate({strings.trim_right(out_abs, "/\\"), REPORT_SUFFIX}, context.temp_allocator), true
}

// Reads the report at `path` (absolute, or project relative). Strings and
// lists on `allocator`, freed by report_destroy when it is not temp. ok=false
// when the file is missing or does not parse.
report_read :: proc(path: string, allocator := context.temp_allocator) -> (r: Build_Report, ok: bool) {
	file := path
	if !filepath.is_abs(path) {
		project := project_dir() or_return
		file, _ = filepath.join({project, path}, context.temp_allocator)
	}
	data, err := os.read_entire_file(file, context.temp_allocator)
	if err != nil do return {}, false
	if json.unmarshal(data, &r, allocator = allocator) != nil {
		report_destroy(&r, allocator)
		return {}, false
	}
	return r, true
}

// Frees what report_read put on `allocator`.
report_destroy :: proc(r: ^Build_Report, allocator := context.allocator) {
	context.allocator = allocator
	delete(r.name)
	delete(r.target)
	delete(r.optimization)
	delete(r.time)
	delete(r.out)
	delete(r.data)
	delete(r.functions_note)
	for p in r.plugins {
		delete(p.name)
		delete(p.why)
	}
	delete(r.plugins)
	for l in r.native_libraries {
		delete(l.file)
		delete(l.plugin)
	}
	delete(r.native_libraries)
	for f in r.files {
		delete(f.path)
		delete(f.asset)
		delete(f.packed)
	}
	delete(r.files)
	for f in r.functions do delete(f.name)
	delete(r.functions)
	r^ = {}
}

// The name a report gives the build: the config's, else the program's file
// name, as mh and the editor compile it (builds/<package>_<name>,
// builds/run_config_<package>_<name>).
@(private = "file")
_report_name :: proc(cfg: Config) -> string {
	if cfg.name != "" do return cfg.name
	return strings.trim_prefix(filepath.stem(filepath.base(os.args[0])), "run_config_")
}

// `path` relative to the project, with forward slashes. Temp.
@(private = "file")
_project_rel :: proc(project, path: string) -> string {
	rel, err := filepath.rel(project, path, context.temp_allocator)
	if err != nil do rel = path
	slashed, _ := strings.replace_all(rel, "\\", "/", context.temp_allocator)
	return slashed
}

// The gzipped size of a file, 0 when it cannot be measured.
@(private = "file")
_gzip_size :: proc(path: string) -> i64 {
	state, stdout, _, err := os.process_exec({command = {"sh", "-c", fmt.tprintf("gzip -9 -c %q | wc -c", path)}}, context.temp_allocator)
	if err != nil || state.exit_code != 0 do return 0
	n, _ := strconv.parse_i64(strings.trim_space(string(stdout)))
	return n
}

// The files under `dir`, each with the asset it belongs to when the exported
// catalog in `dir` names it (temp).
@(private = "file")
_data_files :: proc(project, dir, packed: string) -> [dynamic]Report_File {
	context.allocator = context.temp_allocator
	files := make([dynamic]Report_File)
	if !os.is_dir(dir) do return files
	names := make(map[string]string) // artifact key -> asset path
	if bytes, err := os.read_entire_file(fmt.tprintf("%s/catalog.json", dir), context.temp_allocator); err == nil {
		if cf, ok := catalog.parse(bytes); ok {
			for _, e in cf.assets do if e.artifact != "" do names[e.artifact] = e.path
		}
	}
	w := os.walker_create(dir)
	defer os.walker_destroy(&w)
	for info in os.walker_walk(&w) {
		if info.type != .Regular do continue
		// An artifact file is `<key>.bin` or `<key>_<part>.bin`: say whose.
		stem := filepath.stem(info.name)
		key := stem[:strings.index_byte(stem, '_')] if strings.contains_rune(stem, '_') else stem
		append(&files, Report_File{
			path   = strings.clone(_project_rel(project, info.fullpath)),
			size   = info.size,
			asset  = names[key] if key in names else "",
			packed = packed,
		})
	}
	return files
}

// The largest functions of the build, largest first, and a note on them.
// Web: the game object through Emscripten's nm, which reads each function's
// size. Desktop: the system nm on the binary, a function's size taken as the
// distance to the next symbol, since a Mach-O binary holds no sizes.
@(private = "file")
_functions :: proc(target: Build_Target, file: string) -> (out: []Report_Function, note: string) {
	context.allocator = context.temp_allocator
	list := make([dynamic]Report_Function)
	MAX_NAME :: 200
	clip :: proc(name: string) -> string {
		return name if len(name) <= MAX_NAME else strings.concatenate({name[:MAX_NAME], "..."})
	}
	switch target {
	case .Web:
		text, ok := _capture({_em("emnm"), "--print-size", "--size-sort", "--defined-only", file}, quiet = true)
		if !ok do return nil, "emnm cannot read the game object"
		for line in strings.split_lines(text) {
			// <address> <size> <type> <name>
			fields := strings.fields(line)
			if len(fields) < 4 || (fields[2] != "t" && fields[2] != "T") do continue
			size, sok := strconv.parse_i64_of_base(fields[1], 16)
			if !sok do continue
			at := strings.index(line, fields[3])
			append(&list, Report_Function{name = clip(line[at:]), size = size})
		}
		note = "sizes from the game object game.wasm.o, before the link"
	case .Desktop:
		when ODIN_OS == .Windows {
			return nil, "no nm on Windows: the desktop report lists no functions there"
		} else {
			text, ok := _capture({"nm", "-n", "--defined-only", file}, quiet = true)
			if !ok do return nil, "the system nm cannot read the binary"
			Symbol :: struct { address: u64, text: bool, name: string }
			symbols := make([dynamic]Symbol)
			for line in strings.split_lines(text) {
				fields := strings.fields(line)
				if len(fields) < 3 do continue
				address, aok := strconv.parse_u64_of_base(fields[0], 16)
				if !aok do continue
				at := strings.index(line, fields[2])
				name := line[at:]
				when ODIN_OS == .Darwin do name = strings.trim_prefix(name, "_")
				append(&symbols, Symbol{address, fields[1] == "t" || fields[1] == "T", name})
			}
			for s, i in symbols {
				if !s.text || i + 1 >= len(symbols) do continue
				size := i64(symbols[i + 1].address - s.address)
				if size > 0 do append(&list, Report_Function{name = clip(s.name), size = size})
			}
			note = "sizes are the distance from each function to the next symbol of the binary"
		}
	}
	slice.sort_by(list[:], proc(a, b: Report_Function) -> bool {
		if a.size != b.size do return a.size > b.size
		return a.name < b.name
	})
	if len(list) > REPORT_FUNCTIONS do resize(&list, REPORT_FUNCTIONS)
	if len(list) == 0 && note != "" do note = "nm found no function with a size"
	return list[:], note
}

// Writes the report of the build that just ended and prints its summary.
// `out` is the config's output (project relative), `target` the build's,
// `opt` its optimization ("" for the compiler's default), `dev` a build with
// no export. Returns the report's absolute path.
report_write :: proc(cfg: Config, target: Build_Target, opt: string, dev := false) -> (path: string, ok: bool) {
	context.allocator = context.temp_allocator
	project := project_dir() or_return
	out_abs := out_path(cfg.out) or_return
	path = report_path(cfg.out) or_return
	game := cfg.package_path
	if game == "" do game = host_package() or_return
	host := host_name(game)

	r: Build_Report
	r.name = _report_name(cfg)
	r.target = "web" if target == .Web else "desktop"
	r.optimization = opt if opt != "" else "default"
	ended := time.now()
	r.time, _ = time.time_to_rfc3339(ended, include_nanos = false)
	r.seconds = time.duration_seconds(time.diff(_note.started, ended))

	// The plugins and why, from the walk that made the set.
	reasons := plugin_facts.build_reasons(host)
	plugins := make([dynamic]Report_Plugin)
	for name, why in reasons do append(&plugins, Report_Plugin{name, why})
	slice.sort_by(plugins[:], proc(a, b: Report_Plugin) -> bool { return a.name < b.name })
	r.plugins = plugins[:]
	r.native_libraries = _note.libraries[:]

	files := make([dynamic]Report_File)
	data_dir := fmt.tprintf("%s_data", out_abs)
	switch target {
	case .Desktop:
		exe := strings.concatenate({out_abs, EXE_SUFFIX})
		r.out = _project_rel(project, exe)
		if st, err := os.stat(exe, context.temp_allocator); err == nil {
			r.totals.binary = st.size
			append(&files, Report_File{path = r.out, size = st.size})
		}
		if !dev {
			r.data = _project_rel(project, data_dir)
			for f in _data_files(project, data_dir, "") {
				r.totals.data += f.size
				append(&files, f)
			}
		}
		r.totals.total = r.totals.binary + r.totals.data
		r.functions, r.functions_note = _functions(.Desktop, exe)
	case .Web:
		r.out = _project_rel(project, out_abs)
		r.data = r.out
		page := os.read_all_directory_by_path(out_abs, context.temp_allocator) or_else nil
		for e in page {
			if e.type != .Regular do continue
			f := Report_File{path = _project_rel(project, e.fullpath), size = e.size}
			switch e.name {
			case "index.wasm":
				f.gzip = _gzip_size(e.fullpath)
				r.totals.binary = e.size
				r.totals.wasm_gzip = f.gzip
			case "index.data":
				f.gzip = _gzip_size(e.fullpath)
				r.totals.data = e.size
			case "index.js":
				f.gzip = _gzip_size(e.fullpath)
			}
			r.totals.total += e.size
			append(&files, f)
		}
		packed := fmt.tprintf("%s/index.data", r.out)
		append(&files, .._data_files(project, data_dir, packed)[:])
		append(&files, .._data_files(project, filepath.join({project, "ProjectSettings"}) or_else "", packed)[:])
		r.functions, r.functions_note = _functions(.Web, fmt.tprintf("%s_obj/game.wasm.o", out_abs))
	}
	slice.sort_by(files[:], proc(a, b: Report_File) -> bool {
		if a.size != b.size do return a.size > b.size
		return a.path < b.path
	})
	r.files = files[:]

	if !dev && _note.assets_total > 0 {
		shipped := 0
		if bytes, err := os.read_entire_file(fmt.tprintf("%s/catalog.json", data_dir), context.temp_allocator); err == nil {
			if cf, cok := catalog.parse(bytes); cok do shipped = len(cf.assets)
		}
		r.assets_left_out = max(_note.assets_total - shipped, 0)
	}

	report_save(path, r) or_return
	report_print(r, _project_rel(project, path))
	return path, true
}

// Writes `r` as JSON to `path`, the form report_read reads. ok=false, with
// the reason printed, when the file cannot be written.
report_save :: proc(path: string, r: Build_Report) -> bool {
	text, merr := json.marshal(r, {pretty = true, use_spaces = true, spaces = 2}, context.temp_allocator)
	if merr != nil {
		fmt.eprintf("run config: cannot write the build report: %v\n", merr)
		return false
	}
	if err := os.write_entire_file(path, text); err != nil {
		fmt.eprintf("run config: cannot write the build report %s: %v\n", path, err)
		return false
	}
	return true
}

// The summary of a report on the console: for a web build the page's files
// as they are and gzipped, then the largest files of the data, then one line
// with the total, the plugin count and the report's path.
report_print :: proc(r: Build_Report, path: string) {
	mb :: proc(n: i64) -> f64 { return f64(n) / (1024 * 1024) }
	if r.target == "web" {
		fmt.println("run config: the page")
		for name in ([]string{"index.wasm", "index.data", "index.js"}) {
			for f in r.files {
				if f.packed != "" || filepath.base(f.path) != name do continue
				fmt.printfln("  %-11s %6.1f MB, %.1f MB gzipped", name, mb(f.size), mb(f.gzip))
			}
		}
	}
	shown := 0
	for f in r.files {
		if f.path == r.out || (r.target == "web" && f.packed == "") do continue
		if shown == 0 do fmt.println("run config: the largest files of the data")
		if shown == 8 do break
		shown += 1
		// A file of the data folder by its path in the folder.
		shown := f.path
		if at := strings.index(shown, "_data/"); at >= 0 do shown = shown[at + len("_data/"):]
		if f.asset != "" {
			fmt.printfln("  %6.1f MB  %s (%s)", mb(f.size), f.asset, filepath.base(f.path))
		} else {
			fmt.printfln("  %6.1f MB  %s", mb(f.size), shown)
		}
	}
	if r.target == "web" {
		fmt.printfln("run config: built %s, %.1f MB, wasm %.1f MB gzipped, %d plugins, report %s", r.name, mb(r.totals.total), mb(r.totals.wasm_gzip), len(r.plugins), path)
	} else {
		fmt.printfln("run config: built %s, %.1f MB, %d plugins, report %s", r.name, mb(r.totals.total), len(r.plugins), path)
	}
}
