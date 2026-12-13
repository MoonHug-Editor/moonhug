package builder

// The export's side of the build filter (docs/core/Plugins.md, "What a build
// holds"). A game's build holds the plugins its manifest reaches
// (plugin_facts.build_plugins). The export follows the same set:
//
//   - The assets of a plugin the build leaves out are not packed, a
//     `resources` folder of theirs included.
//   - A packed asset that names a type or an asset of such a plugin stops the
//     export. The game would meet a type it does not know, or miss a file.

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "moonhug:libs/catalog"
import "moonhug:prebuild/plugin_facts"

// The game the export in progress is for, "" for none (no filter, no check).
@(private = "file") _host: string

PACKAGES :: "moonhug/packages"

// The plugin a project relative asset path belongs to, "" for a file outside
// packages/.
@(private)
_asset_plugin :: proc(path: string) -> string {
	PREFIX :: "packages/"
	if !strings.has_prefix(path, PREFIX) do return ""
	rest := path[len(PREFIX):]
	if i := strings.index_byte(rest, '/'); i >= 0 do return rest[:i]
	return rest
}

// Who owns each guid: every installed package's types and assets. Read once.
@(private = "file") _owners_read: bool
@(private = "file") _owners_map: map[string]plugin_facts.Plugin_Owner

@(private)
_owners :: proc() -> map[string]plugin_facts.Plugin_Owner {
	if !_owners_read {
		_owners_map = plugin_facts.plugin_owners(plugin_facts.plugin_installed_folders(PACKAGES)[:])
		_owners_read = true
	}
	return _owners_map
}

// Starts the build of the game at `package_path` from its scenes: `scene`,
// the config's pinned one (a guid or a project relative path), its other
// scenes `scenes`, and the invoker's live scene. The game then holds its own code's plugins and the
// plugins those scenes need (plugin_facts.build_roots_set), and prebuild
// writes its generated files for that set. With no scene, or with a scene of
// the game itself, the set is the game's whole dependency list. `plugins`
// join the roots: a build profile's extra plugins, which neither its code nor
// its scenes show. One build at a time: the files stay written for this build
// until the next prebuild.
build_from_scene :: proc(package_path: string, scene: string, plugins: []string = nil, scenes: []string = nil, own_package := "") -> bool {
	if !chdir_repo_root() do return false
	game := package_path
	if game == "" do game = host_package() or_return
	host := host_name(game)
	project := project_dir() or_return

	// Each root with why the build holds it, for the report
	// (plugin_facts.build_reasons). The first reason of a plugin wins.
	roots := make([dynamic]plugin_facts.Build_Root, context.temp_allocator)
	add :: proc(roots: ^[dynamic]plugin_facts.Build_Root, name, why: string) {
		for r in roots do if r.name == name do return
		append(roots, plugin_facts.Build_Root{name, why})
	}
	any, whole := false, false
	names := make([dynamic]string, context.temp_allocator)
	append(&names, scene, scene_arg())
	append(&names, ..scenes)
	for name in names {
		if name == "" do continue
		own, file: string
		if owner, owned := _owners()[strings.to_lower(name, context.temp_allocator)]; owned && !owner.type {
			own = owner.pkg
			file = strings.concatenate({PACKAGES, "/", owner.pkg, "/", owner.what}, context.temp_allocator)
		} else {
			own = _asset_plugin(name)
			file = name if filepath.is_abs(name) else strings.concatenate({project, "/", name}, context.temp_allocator)
		}
		data, err := os.read_entire_file(file, context.temp_allocator)
		if err != nil {
			fmt.eprintf("build: cannot read the scene %s (%s): %v\n", name, file, err)
			return false
		}
		any = true
		// The scene as the report names it: project relative.
		shown := strings.trim_prefix(file, "moonhug/")
		if filepath.is_abs(file) {
			if rel, rerr := filepath.rel(project, file, context.temp_allocator); rerr == nil do shown = rel
		}
		for plugin in plugin_facts.build_scene_plugins(string(data), own, _owners()) {
			// A scene of the game itself, or one that names the game's
			// assets: those name each other in turn (a menu scene lists the
			// game's other scenes), and the game's own list covers them all.
			if plugin == host do whole = true
			if plugin == own {
				add(&roots, plugin, fmt.tprintf("the scene's own plugin, scene %s", shown))
			} else {
				add(&roots, plugin, fmt.tprintf("a guid of it in scene %s", shown))
			}
		}
	}
	rooted := any && !whole
	// The whole list is a build from roots too when something joins it: the
	// extra plugins, or what another of the scenes needs. The editor's Build
	// & Run boots the open scene, which can be a scene of a plugin the
	// game's list does not name. The game's `dependencies` join the roots.
	if !rooted && (any || len(plugins) > 0) {
		m, found, ok := plugin_facts.plugin_manifest_read(strings.concatenate({PACKAGES, "/", host}, context.temp_allocator))
		if found && !ok {
			fmt.eprintf("build: cannot read %s/%s/%s\n", PACKAGES, host, plugin_facts.PLUGIN_MANIFEST)
			return false
		}
		for dep in m.dependencies do add(&roots, dep, plugin_facts.BUILD_WHY_GAME_LIST)
		// The game is the host of the build, never one of its roots.
		for r, i in roots do if r.name == host {
			ordered_remove(&roots, i)
			break
		}
		rooted = true
	}
	if own_package != "" {
		add(&roots, own_package, "the build profile's own package")
		rooted = true
	}
	if len(plugins) > 0 {
		for plugin in plugins {
			if !os.is_dir(strings.concatenate({PACKAGES, "/", plugin}, context.temp_allocator)) {
				fmt.eprintf("build: the extra plugin %s is not installed (no %s/%s)\n", plugin, PACKAGES, plugin)
				return false
			}
			add(&roots, plugin, "the profile's extra plugins")
		}
	}
	slice.sort_by(roots[:], proc(a, b: plugin_facts.Build_Root) -> bool { return a.name < b.name })
	names_only := make([dynamic]string, context.temp_allocator)
	for r in roots do append(&names_only, r.name)
	if rooted do plugin_facts.build_roots_set_why(host, roots[:])
	if run_only() do return true

	// The game's generated files, written for this set.
	root, _ := find_repo_root()
	mh := strings.concatenate({root, "/builds/tools/mh", EXE_SUFFIX}, context.temp_allocator)
	if !os.exists(mh) {
		fmt.eprintf("build: %s is missing, so the game's generated files cannot be written for this scene. Run make build.\n", mh)
		return false
	}
	// Without roots the files are written for the game's whole list, which
	// also undoes what an earlier build from a scene left.
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, mh, "prebuild")
	if rooted do append(&cmd, fmt.tprintf("--game-roots=%s:%s", host, strings.join(names_only[:], ",", context.temp_allocator)))
	if spawn(cmd[:]) != 0 {
		fmt.eprintf("build: prebuild failed for %s\n", host)
		return false
	}
	return true
}

// The name of the game package at `package_path` ("moonhug/packages/app").
host_name :: proc(package_path: string) -> string {
	return filepath.base(strings.trim_right(package_path, "/\\"))
}

// Narrows `cf` to what `host`'s build holds and arms the check that
// catalog.export calls (build_export_check). False when `scene`, the export's
// start scene, belongs to a plugin the build leaves out.
build_filter_catalog :: proc(cf: ^catalog.File, host: string, scene: string) -> bool {
	_host = host
	if host == "" do return true
	set := plugin_facts.build_plugins(host)
	drop := make([dynamic]string, context.temp_allocator)
	for guid, entry in cf.assets {
		plugin := _asset_plugin(entry.path)
		if plugin == "" || plugin in set do continue
		if scene != "" && (guid == scene || entry.path == scene) {
			fmt.eprintf("build: the start scene %s belongs to the plugin %s, which the build of %s leaves out.\n", entry.path, plugin, host)
			fmt.eprintf("  Build the game package the scene belongs to, or add \"%s\" to dependencies_custom in packages/%s/mh_plugin.json.\n", plugin, host)
			return false
		}
		append(&drop, guid)
	}
	for guid in drop do delete_key(&cf.assets, guid)
	return true
}

// catalog.Export_Check: every guid in a packed text asset, and in the files
// the walk started from, that a plugin outside the build owns.
build_export_check :: proc(src: ^catalog.File, ship: []string, root: string, extra_roots: []string) -> bool {
	if _host == "" do return true
	set := plugin_facts.build_plugins(_host)

	owners := _owners()

	Problem :: struct {
		file:   string,
		plugin: string,
		what:   string,
		type:   bool,
	}
	problems := make([dynamic]Problem, context.temp_allocator)
	scan :: proc(file, text: string, set: map[string]bool, owners: map[string]plugin_facts.Plugin_Owner, problems: ^[dynamic]Problem) {
		ids := make([dynamic]string, context.temp_allocator)
		plugin_facts.plugin_scan_uuids(text, &ids)
		for id in ids {
			owner, owned := owners[id]
			if !owned do continue
			in_build := owner.pkg in set
			// A type of a subpackage follows the subpackage, which needs
			// every plugin it imports (an integration's two sides).
			if in_build && owner.type && owner.dir != "" {
				in_build = plugin_facts.build_includes(_host, filepath.base(owner.dir), owner.dir)
			}
			if in_build do continue
			seen := false
			for p in problems do if p.file == file && p.what == owner.what && p.plugin == owner.pkg { seen = true; break }
			if !seen do append(problems, Problem{file = file, plugin = owner.pkg, what = owner.what, type = owner.type})
		}
	}

	for guid in ship {
		entry := src.assets[guid]
		// An imported asset's settings may name another asset.
		if entry.settings != "" do scan(entry.path, entry.settings, set, owners, &problems)
		if entry.artifact != "" do continue // read from its artifact, which holds no guid text
		path := entry.path if root == "" else strings.concatenate({root, "/", entry.path}, context.temp_allocator)
		if os.is_dir(path) do continue
		data, err := os.read_entire_file(path, context.temp_allocator)
		if err != nil do continue
		scan(entry.path, string(data), set, owners, &problems)
	}
	for extra in extra_roots {
		// A project setting is read by the plugin that owns it. The settings
		// of a plugin the build leaves out are read by nobody, so what they
		// name is not packed and is no problem.
		if strings.has_prefix(extra, "ProjectSettings/") do continue
		path := extra if root == "" || filepath.is_abs(extra) else strings.concatenate({root, "/", extra}, context.temp_allocator)
		if !os.is_file(path) do continue
		data, err := os.read_entire_file(path, context.temp_allocator)
		if err != nil do continue
		scan(extra, string(data), set, owners, &problems)
	}
	if len(problems) == 0 do return true

	slice.sort_by(problems[:], proc(a, b: Problem) -> bool {
		if a.plugin != b.plugin do return a.plugin < b.plugin
		if a.file != b.file do return a.file < b.file
		return a.what < b.what
	})
	fmt.eprintf("build: the build of %s leaves out plugins its data needs:\n", _host)
	plugins := make([dynamic]string, context.temp_allocator)
	for p in problems {
		fmt.eprintf("  %s names the %s %s of the plugin %s\n", p.file, p.type ? "type" : "asset", p.what, p.plugin)
		if !slice.contains(plugins[:], p.plugin) do append(&plugins, p.plugin)
	}
	quoted := make([dynamic]string, context.temp_allocator)
	for p in plugins do append(&quoted, fmt.tprintf("%q", p))
	fmt.eprintf("  Add %s to dependencies_custom in packages/%s/mh_plugin.json, or remove what names them.\n", strings.join(quoted[:], ", ", context.temp_allocator), _host)
	return false
}
