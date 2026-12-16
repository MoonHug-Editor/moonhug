package editor

// Packages section of the Project window (docs/core/Plugins.md). Each installed
// package's assets/ folder is an ADDITIONAL ROOT, the same concept as the
// Assets root: label = package name, path = packages/<name>/assets. The
// Packages node and the package rows are special the way the Assets root is —
// non-renameable, non-deletable, no file ops on the rows themselves.
// Everything BELOW a package root is regular real paths.

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strings"
import "moonhug:editor/inspector"
import "moonhug:editor/keymap"
import assets "moonhug:libs/assets"
import core "moonhug:libs/core"

// Project-level Project window preferences, persisted in ProjectSettings/project.json.
Project_Packages_Settings :: struct {
	// Packages shown at the top level of the Project window, above Packages, instead of inside it.
	top_packages: [dynamic]string,
}

@(project_settings = {name = "Project"})
project_packages_settings: Project_Packages_Settings

project_top_package_is :: proc(name: string) -> bool {
	for p in project_packages_settings.top_packages do if p == name do return true
	return false
}

project_path_is_top_package :: proc(path: string) -> bool {
	return project_path_is_package_root(path) && project_top_package_is(project_package_root_name(path))
}

project_top_package_toggle :: proc(name: string) {
	context.allocator = runtime.default_allocator()
	found := false
	for p, i in project_packages_settings.top_packages do if p == name {
		delete(p)
		ordered_remove(&project_packages_settings.top_packages, i)
		found = true
		break
	}
	if !found {
		append(&project_packages_settings.top_packages, strings.clone(name))
	}
	core.project_settings_save("Project", &project_packages_settings, typeid_of(Project_Packages_Settings))
	_pv.tree_dirty = true
}

// Default folder the Project window opens to: the first installed top package,
// else the Packages node. Temp-allocated.
project_default_path :: proc() -> string {
	for name in project_packages_settings.top_packages {
		p := fmt.tprintf("%s/%s/assets", _PROJECT_PACKAGES_PATH, name)
		if os.is_dir(p) do return p
	}
	return _PROJECT_PACKAGES_PATH
}

// Installed packages split into top-level packages (in top_packages order) and
// the remaining packages (alphabetical). Temp-allocated.
project_packages_split :: proc() -> (top: []Project_Package, regular: []Project_Package) {
	all := project_packages_list()
	if len(all) == 0 do return nil, nil
	top_list := make([dynamic]Project_Package, context.temp_allocator)
	for want in project_packages_settings.top_packages {
		for pkg in all do if pkg.name == want {
			append(&top_list, pkg)
			break
		}
	}
	reg_list := make([dynamic]Project_Package, context.temp_allocator)
	for pkg in all {
		if !project_top_package_is(pkg.name) do append(&reg_list, pkg)
	}
	return top_list[:], reg_list[:]
}

// Display path for search results: drops "packages/<pkg>/assets/" for top
// packages ("Art/Rock.scene") and shortens regular packages to "<pkg>/<rel>".
// Temp-allocated.
_project_search_display :: proc(path: string) -> string {
	prefix :: _PROJECT_PACKAGES_PATH + "/"
	if !strings.has_prefix(path, prefix) do return path
	rest := path[len(prefix):]
	i := strings.index(rest, "/")
	if i <= 0 do return path
	pkg := rest[:i]
	after := rest[i + 1:]
	if !strings.has_prefix(after, "assets/") do return path
	rel := after[len("assets/"):]
	if project_top_package_is(pkg) do return rel
	return fmt.tprintf("%s/%s", pkg, rel)
}

// Whether `path` sits inside a non-top package (one listed under the Packages node).
project_path_is_under_regular_package :: proc(path: string) -> bool {
	prefix :: _PROJECT_PACKAGES_PATH + "/"
	if !strings.has_prefix(path, prefix) do return false
	rest := path[len(prefix):]
	i := strings.index(rest, "/")
	if i <= 0 do return false
	return !project_top_package_is(rest[:i])
}

@(private = "file")
_top_pkg_target :: proc() -> string {
	if sel_proj_count() != 1 do return ""
	sel := projectWindowData.selectedFile
	if !project_path_is_package_root(sel) do return ""
	return project_package_root_name(sel)
}

@(private)
_top_pkg_can_add :: proc() -> bool {
	name := _top_pkg_target()
	return name != "" && !project_top_package_is(name)
}

@(private)
_top_pkg_can_remove :: proc() -> bool {
	name := _top_pkg_target()
	return name != "" && project_top_package_is(name)
}

@(private)
_top_pkg_enabled :: proc() -> bool {
	return _top_pkg_target() != "" || keymap.disabled("Select one package")
}

@(menu_item = {path = "Assets/Mark as Top Package", order = -63, enabled = _top_pkg_enabled, visible = _top_pkg_can_add, help = "Shows this package at the top level of the Project window, above Packages"})
project_menu_top_package_add :: proc() {
	if name := _top_pkg_target(); name != "" do project_top_package_toggle(name)
}

@(menu_item = {path = "Assets/Unmark as Top Package", order = -63, enabled = _top_pkg_enabled, visible = _top_pkg_can_remove, help = "Moves this package back under Packages in the Project window"})
project_menu_top_package_remove :: proc() {
	if name := _top_pkg_target(); name != "" do project_top_package_toggle(name)
}

_PROJECT_PACKAGES_PATH :: "packages"

Project_Package :: struct {
	name:        string, // temp
	assets_path: string, // temp; "packages/<name>/assets"
	is_link:     bool,   // packages/<name> is a symlink (a plugin link or a linked sample)
}

// Installed packages via the dir cache (500ms TTL — same freshness as the
// rest of the Project window). Temp-allocated.
project_packages_list :: proc() -> []Project_Package {
	entries, ok := project_dir_listing(_PROJECT_PACKAGES_PATH)
	if !ok do return nil
	out := make([dynamic]Project_Package, context.temp_allocator)
	for entry in entries {
		if !entry.is_dir do continue
		if strings.has_prefix(entry.name, ".") do continue
		append(&out, Project_Package{
			name        = strings.clone(entry.name, context.temp_allocator),
			assets_path = fmt.tprintf("%s/%s/assets", _PROJECT_PACKAGES_PATH, entry.name),
			is_link     = entry.is_link,
		})
	}
	return out[:]
}

// "packages/<name>/assets" with exactly one segment for <name>.
project_path_is_package_root :: proc(path: string) -> bool {
	prefix :: _PROJECT_PACKAGES_PATH + "/"
	if !strings.has_prefix(path, prefix) do return false
	rest := path[len(prefix):]
	i := strings.index(rest, "/")
	if i <= 0 do return false
	return rest[i + 1:] == "assets"
}

// "packages/<name>/assets" -> "<name>".
project_package_root_name :: proc(path: string) -> string {
	rest := path[len(_PROJECT_PACKAGES_PATH) + 1:]
	return rest[:strings.index(rest, "/")]
}

// Roots (Packages, each package) are structural: no rename, no file ops on the
// row itself.
project_path_is_protected :: proc(path: string) -> bool {
	return path == _PROJECT_PACKAGES_PATH ||
	       project_path_is_package_root(path)
}

// Parent for "go up" navigation, aware of the package roots: a top package is
// a root of its own, a regular package root's parent is the Packages node
// (never the raw package folder, which would expose code to the file list),
// and the Packages node is a top.
_project_parent_dir :: proc(path: string) -> (parent: string, ok: bool) {
	if path == _PROJECT_PACKAGES_PATH || project_path_is_top_package(path) do return "", false
	if project_path_is_package_root(path) do return _PROJECT_PACKAGES_PATH, true
	if i := strings.last_index(path, "/"); i > 0 {
		return path[:i], true
	}
	return "", false
}

// One segment of the Project window's path bar: the label to show and the path
// to go to. ("Path bar", not breadcrumb — engine's breadcrumb_* is the
// nested-scene host anchor and unrelated.)
Project_Path_Segment :: struct {
	label: string, // temp
	path:  string, // temp; "" for a segment that is not navigable
}

// The current path as path-bar segments, root first. Built by walking parents
// with _project_parent_dir, so it inherits the package-root rules: a
// package's assets folder shows as the package name under a Packages segment,
// and the path inside a package continues from there. Temp-allocated.
project_path_segments :: proc(path: string) -> []Project_Path_Segment {
	// Walk up, then reverse: each step knows only its own parent.
	rev := make([dynamic]Project_Path_Segment, context.temp_allocator)
	cur := path
	for {
		append(&rev, Project_Path_Segment{label = _project_segment_label(cur), path = cur})
		parent, ok := _project_parent_dir(cur)
		if !ok do break
		cur = parent
	}
	out := make([]Project_Path_Segment, len(rev), context.temp_allocator)
	for c, i in rev do out[len(rev) - 1 - i] = c
	return out
}

// A path's own name: the package name for a package root (its assets folder),
// the last segment otherwise.
_project_segment_label :: proc(path: string) -> string {
	if project_path_is_package_root(path) do return project_package_root_name(path)
	if i := strings.last_index(path, "/"); i >= 0 do return path[i + 1:]
	return path
}

_project_package_asset_count :: proc(assets_path: string) -> int {
	prefix := fmt.tprintf("%s/", assets_path)
	count := 0
	for path in assets.asset_db.path_to_guid {
		if strings.has_prefix(path, prefix) do count += 1
	}
	return count
}

// The package inspector's dependency rows: a click pings the package's row
// under the Packages node, a double click selects it (which inspects it).
package_reveal :: proc(pkg: string, select: bool) {
	_project_reveal_path(strings.join({_PROJECT_PACKAGES_PATH, pkg, "assets"}, "/", context.temp_allocator), select)
}

// The inspector package can't import the editor root (cycle), so the editor
// injects it, the way the samples section is.
@(init)
_package_reveal_hook :: proc "contextless" () {
	inspector.package_reveal = package_reveal
}
