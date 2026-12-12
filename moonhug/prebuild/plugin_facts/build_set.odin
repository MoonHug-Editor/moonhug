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

import "core:os"
import "core:slice"
import "core:strings"

// host name -> the plugins its build holds, the host among them.
@(private = "file")
_build_sets: map[string]map[string]bool

// host name -> the plugins the build in progress starts from (build_roots_set).
@(private = "file")
_build_roots: map[string][]string

// A build that starts from a scene (docs/core/Plugins.md, "What a build
// holds"). `roots` are the plugins the scene needs (build_scene_plugins). The
// set of `host` then starts from them, from what the host's own code imports
// and from its dependencies_custom, and no longer from the whole of the
// host's `dependencies`: that list also holds what the host's other scenes
// need. One build at a time: the generated files of `host` are written for
// these roots until the next prebuild.
build_roots_set :: proc(host: string, roots: []string) {
	kept := make([dynamic]string)
	for r in roots do append(&kept, strings.clone(r))
	_build_roots[strings.clone(host)] = kept[:]
	delete_key(&_build_sets, host)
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
build_plugins :: proc(host: string) -> map[string]bool {
	if set, has := _build_sets[host]; has do return set
	set := make(map[string]bool)
	queue := make([dynamic]string, context.temp_allocator)
	if roots, rooted := _build_roots[host]; rooted {
		// From a scene: the host's code, its own list and the scene's plugins.
		set[strings.clone(host)] = true
		append(&queue, ..roots)
		dir := strings.join({PLUGINS_ROOT, host}, "/", context.temp_allocator)
		if m, found, ok := plugin_manifest_read(dir); found && ok do append(&queue, ..m.dependencies_custom)
		dirs := make(map[string]string, context.temp_allocator)
		for f in plugin_installed_folders() do dirs[f.name] = f.dir
		uses, _ := plugin_walk(host, dirs, game_only = true)
		for u in uses do append(&queue, u.needs)
	} else {
		append(&queue, host)
	}
	for len(queue) > 0 {
		name := pop(&queue)
		if name in set do continue
		set[strings.clone(name)] = true
		dir := strings.join({PLUGINS_ROOT, name}, "/", context.temp_allocator)
		m, found, ok := plugin_manifest_read(dir)
		if !found || !ok do continue
		for dep in plugin_manifest_declared(m) do append(&queue, dep)
	}
	_build_sets[strings.clone(host)] = set
	return set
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
