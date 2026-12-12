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

import "core:strings"

// host name -> the plugins its build holds, the host among them.
@(private = "file")
_build_sets: map[string]map[string]bool

// The plugins `host`'s build holds. Read from the manifests once per host.
build_plugins :: proc(host: string) -> map[string]bool {
	if set, has := _build_sets[host]; has do return set
	set := make(map[string]bool)
	queue := make([dynamic]string, context.temp_allocator)
	append(&queue, host)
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
