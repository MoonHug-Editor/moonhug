package plugin_facts

// Which packages a game build holds (docs/core/BuildProfilesRoadmap.md).
//
// A runnable package (a host) builds as a program. Its build holds the host
// and the plugins its manifest reaches: `dependencies`, which the scan writes
// from imports and from the guids in the plugin's assets, and
// `dependencies_custom`, the user's own list, followed through every plugin
// they name. A plugin outside that set gets no row in any generated list of
// the build, so Odin compiles none of it and the linker drops its libraries.
//
// The editor and the tests are not a host: their lists hold every package.

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"

// host name -> the plugins its build holds, the host among them.
@(private = "file")
_build_sets: map[string]map[string]bool

// host name -> plugin -> why the build holds it (build_reasons). Written by the
// same walk that writes the set.
@(private = "file")
_build_why: map[string]map[string]string

// host name -> the plugins the build in progress starts from (build_roots_set).
@(private = "file")
_build_roots: map[string][]Build_Root

// A plugin a build starts from and why: "a guid of it in scene <path>", "the
// scene's own plugin", "the profile's extra plugins".
Build_Root :: struct {
	name: string,
	why:  string,
}

// The reasons build_plugins gives besides a root's own.
BUILD_WHY_GAME          :: "the game"
BUILD_WHY_GAME_LIST     :: "the game's manifest list"
BUILD_WHY_GAME_CUSTOM   :: "the game's dependencies_custom"
BUILD_WHY_GAME_IMPORT   :: "an import in the game's code"
BUILD_WHY_ROOT          :: "a root of the build"
BUILD_WHY_DEPENDENCY_OF :: "dependency of "

// A build that starts from a scene (docs/core/Plugins.md, "What a build
// holds"). `roots` are the plugins the scene needs (build_scene_plugins). The
// set of `host` then starts from them, from what the host's own code imports
// and from its dependencies_custom, and no longer from the whole of the
// host's `dependencies`: that list also holds what the host's other scenes
// need. One build at a time: the generated files of `host` are written for
// these roots until the next prebuild.
build_roots_set :: proc(host: string, roots: []string) {
	why := make([dynamic]Build_Root, context.temp_allocator)
	for r in roots do append(&why, Build_Root{name = r, why = BUILD_WHY_ROOT})
	build_roots_set_why(host, why[:])
}

// build_roots_set with the reason of each root, which build_reasons reports.
build_roots_set_why :: proc(host: string, roots: []Build_Root) {
	context.allocator = runtime.default_allocator()
	kept := make([dynamic]Build_Root)
	for r in roots do append(&kept, Build_Root{name = strings.clone(r.name), why = strings.clone(r.why)})
	if old, had := _build_roots[host]; had {
		for r in old {
			delete(r.name)
			delete(r.why)
		}
		delete(old)
		_build_roots[host] = kept[:]
	} else {
		_build_roots[strings.clone(host)] = kept[:]
	}
	_build_forget(host)
}

// Undoes build_roots_set: the build of `host` holds its whole list again.
build_roots_clear :: proc(host: string) {
	context.allocator = runtime.default_allocator()
	if host in _build_roots {
		key, old := delete_key(&_build_roots, host)
		for r in old {
			delete(r.name)
			delete(r.why)
		}
		delete(old)
		delete(key)
	}
	_build_forget(host)
}

// Drops the set and the reasons kept for `host`, so the next build_plugins
// walks again.
@(private = "file")
_build_forget :: proc(host: string) {
	context.allocator = runtime.default_allocator()
	if host in _build_sets {
		key, set := delete_key(&_build_sets, host)
		for name in set do delete(name)
		delete(set)
		delete(key)
	}
	if host in _build_why {
		key, why := delete_key(&_build_why, host)
		for name, text in why {
			delete(name)
			delete(text)
		}
		delete(why)
		delete(key)
	}
}

// `--game-roots=<host>:<plugin>,<plugin>`, the form prebuild and the run
// configs pass a build's roots in. ok=false when `text` is not that.
build_roots_parse :: proc(text: string) -> (host: string, roots: []string, ok: bool) {
	colon := strings.index_byte(text, ':')
	if colon <= 0 do return "", nil, false
	list := make([dynamic]string, context.temp_allocator)
	for part in strings.split(text[colon + 1:], ",", context.temp_allocator) {
		if name := strings.trim_space(part); name != "" do append(&list, name)
	}
	return text[:colon], list[:], true
}

// Every installed package, a link to a folder included (temp).
plugin_installed_folders :: proc(root := PLUGINS_ROOT) -> [dynamic]Plugin_Folder {
	out := make([dynamic]Plugin_Folder, context.temp_allocator)
	handle, err := os.open(root)
	if err != nil do return out
	defer os.close(handle)
	entries, _ := os.read_dir(handle, -1, context.temp_allocator)
	for e in entries {
		// The entry's own type is a link's, so the path is asked.
		dir := strings.join({root, e.name}, "/", context.temp_allocator)
		if strings.has_prefix(e.name, ".") || !os.is_dir(dir) do continue
		append(&out, Plugin_Folder{name = strings.clone(e.name, context.temp_allocator), dir = dir})
	}
	slice.cold_sort_by(out[:], proc(a, b: Plugin_Folder) -> bool { return a.name < b.name })
	return out
}

// The plugins a scene needs: the owner of every guid in its text, types and
// assets alike, and `own`, the plugin the file itself belongs to ("" for a
// file outside the packages). Each of those plugins' own lists covers what
// its assets need in turn, so the file is not followed further (temp).
build_scene_plugins :: proc(text: string, own: string, owners: map[string]Plugin_Owner) -> []string {
	out := make([dynamic]string, context.temp_allocator)
	if own != "" do append(&out, own)
	ids := make([dynamic]string, context.temp_allocator)
	plugin_scan_uuids(text, &ids)
	for id in ids {
		owner, owned := owners[id]
		if owned && !slice.contains(out[:], owner.pkg) do append(&out, owner.pkg)
	}
	slice.cold_sort(out[:])
	return out[:]
}

// The plugins `host`'s build holds. Read from the manifests once per host.
// The same walk writes why each plugin is there (build_reasons).
build_plugins :: proc(host: string) -> map[string]bool {
	if set, has := _build_sets[host]; has do return set
	context.allocator = runtime.default_allocator()
	set := make(map[string]bool)
	why := make(map[string]string)
	// The walk is breadth first, so a plugin keeps the reason closest to the
	// game: a root's own before "dependency of".
	queue := make([dynamic]Build_Root, context.temp_allocator)
	dir := strings.join({PLUGINS_ROOT, host}, "/", context.temp_allocator)
	m, found, ok := plugin_manifest_read(dir)
	if roots, rooted := _build_roots[host]; rooted {
		// From a scene: the host's code, its own list and the scene's plugins.
		append(&queue, Build_Root{host, BUILD_WHY_GAME})
		append(&queue, ..roots)
		if found && ok do for c in m.dependencies_custom do append(&queue, Build_Root{c, BUILD_WHY_GAME_CUSTOM})
		dirs := make(map[string]string, context.temp_allocator)
		for f in plugin_installed_folders() do dirs[f.name] = f.dir
		uses, _ := plugin_walk(host, dirs, game_only = true)
		for u in uses {
			file := strings.trim_prefix(u.file, "moonhug/")
			append(&queue, Build_Root{u.needs, fmt.tprintf("%s, %s:%d", BUILD_WHY_GAME_IMPORT, file, u.line)})
		}
	} else {
		append(&queue, Build_Root{host, BUILD_WHY_GAME})
		if found && ok {
			for d in m.dependencies do append(&queue, Build_Root{d, BUILD_WHY_GAME_LIST})
			for c in m.dependencies_custom do append(&queue, Build_Root{c, BUILD_WHY_GAME_CUSTOM})
		}
	}
	for len(queue) > 0 {
		next := pop_front(&queue)
		if next.name in set do continue
		set[strings.clone(next.name)] = true
		why[strings.clone(next.name)] = strings.clone(next.why)
		if next.name == host do continue // the host's own lists are queued above
		pm, pfound, pok := plugin_manifest_read(strings.join({PLUGINS_ROOT, next.name}, "/", context.temp_allocator))
		if !pfound || !pok do continue
		by := strings.concatenate({BUILD_WHY_DEPENDENCY_OF, next.name}, context.temp_allocator)
		for dep in plugin_manifest_declared(pm) do append(&queue, Build_Root{dep, by})
	}
	_build_sets[strings.clone(host)] = set
	_build_why[strings.clone(host)] = why
	return set
}

// Why `host`'s build holds each plugin of build_plugins: one reason per plugin,
// written by the walk that makes the set, so the two hold the same names.
build_reasons :: proc(host: string) -> map[string]string {
	build_plugins(host)
	return _build_why[host]
}

// A native library a plugin of a build links, as its manifest names it.
Build_Native_Library :: struct {
	plugin: string,
	file:   string,
}

// The native libraries the plugins of `host`'s build name for any of
// `targets` in their manifests (`native_libraries`), sorted by plugin, in the
// order each manifest lists them (temp). ok=false, with the reason printed,
// when a manifest of the set does not parse.
build_native_libraries :: proc(host: string, targets: []string) -> (libs: []Build_Native_Library, ok: bool) {
	out := make([dynamic]Build_Native_Library, context.temp_allocator)
	names := make([dynamic]string, context.temp_allocator)
	for name in build_plugins(host) do append(&names, name)
	slice.sort(names[:])
	for name in names {
		dir := strings.join({PLUGINS_ROOT, name}, "/", context.temp_allocator)
		m, found, mok := plugin_manifest_read(dir)
		if !found do continue
		if !mok {
			fmt.eprintfln("%s/%s does not parse", dir, PLUGIN_MANIFEST)
			return nil, false
		}
		for target in targets {
			for file in m.native_libraries[target] do append(&out, Build_Native_Library{plugin = name, file = file})
		}
	}
	return out[:], true
}

// True when `host`'s build holds the package: `pkg_name` as it is declared,
// `pkg_path` its scan path ("moonhug/packages/audio/sequencer"), "" when the
// caller has none and the package is a plugin's root.
//
//   - A package outside moonhug/packages (the libs, the shell) is always in.
//   - A plugin's root is in when the plugin is in the host's set. Another
//     runnable package is no exception: one the host names is in as a
//     library (a demo menu that loads a sample's scene), any other is out.
//   - A subpackage is in when its plugin is and every plugin its own files
//     import is too: an integration follows both of its sides.
build_includes :: proc(host: string, pkg_name, pkg_path: string) -> bool {
	if host == "" || pkg_name == "" || pkg_name == host do return true
	PREFIX :: PLUGINS_ROOT + "/"
	plugin, sub := pkg_name, ""
	if pkg_path != "" {
		if !strings.has_prefix(pkg_path, PREFIX) do return true
		rest := pkg_path[len(PREFIX):]
		plugin = rest
		if i := strings.index_byte(rest, '/'); i >= 0 {
			plugin = rest[:i]
			sub = rest[i + 1:]
		}
	} else if !plugin_installed(pkg_name) {
		// A name that is no plugin folder: a lib ("core"), or a subpackage
		// whose caller passed no path. Neither can be told apart from here,
		// and leaving a lib out breaks the build, so it stays in.
		return true
	}
	set := build_plugins(host)
	if plugin not_in set do return false
	if sub == "" do return true
	for imp in plugin_dir_imports(pkg_path) {
		if plugin_import_name(imp.path) not_in set do return false
	}
	return true
}
