package editor

// Project Settings > Plugins. Lists every folder in the engine's plugins/
// (engine/plugins in the project folder) with a toggle: on means a symlink to
// it exists in packages/, which is what enables a plugin (docs/core/Plugins.md,
// Folder structure). The filesystem IS the state, so nothing persists here.
//
// Code changes apply on the next build: the tab offers Reload Editor once a toggle
// changed. Assets mount right away through the refresh.

import "core:fmt"
import "core:os"
import "core:strings"
import im "moonhug:external/odin-imgui"
import asset_pipeline "moonhug:editor/assets"
import "moonhug:editor/icons"
import "moonhug:editor/widgets"

// The working directory is the project, and the engine is its engine/ folder
// (docs/core/Projects.md).
PLUGINS_DIR :: "engine/plugins"

Plugin_Link_State :: enum {
	Off,       // nothing in packages/ for this plugin
	Linked,    // packages/<name> is a symlink: enabled
	Directory, // packages/<name> is a real directory: a copy, not toggled here
}

Plugin_Entry :: struct {
	name:  string, // temp
	state: Plugin_Link_State,
}

project_plugins_register :: proc() {
	settings_add_custom_tab("Plugins", project_plugins_draw)
}

// Temp-allocated, sorted by the dir cache.
plugins_list :: proc() -> []Plugin_Entry {
	entries, ok := project_dir_listing(PLUGINS_DIR)
	if !ok do return nil
	out := make([dynamic]Plugin_Entry, context.temp_allocator)
	for entry in entries {
		if !entry.is_dir || strings.has_prefix(entry.name, ".") do continue
		link := fmt.tprintf("%s/%s", _PROJECT_PACKAGES_PATH, entry.name)
		state := Plugin_Link_State.Off
		if info, lerr := os.lstat(link, context.temp_allocator); lerr == nil {
			state = info.type == .Symlink ? .Linked : .Directory
		}
		append(&out, Plugin_Entry{name = strings.clone(entry.name, context.temp_allocator), state = state})
	}
	return out[:]
}

@(private = "file")
_plugin_after_change :: proc(verb, name: string) {
	asset_pipeline.asset_db_refresh()
	project_dir_cache_invalidate()
	fmt.printfln("[Editor] %s plugin %s - code changes apply after Reload Editor", verb, name)
}

// packages/<name> -> ../engine/plugins/<name>, relative so the project can move.
@(private = "file")
_plugin_enable :: proc(name: string) {
	link := fmt.tprintf("%s/%s", _PROJECT_PACKAGES_PATH, name)
	target := fmt.tprintf("../%s/%s", PLUGINS_DIR, name)
	if err := os.symlink(target, link); err != nil {
		fmt.printfln("[Editor] Enable plugin: symlink %s -> %s failed: %v", link, target, err)
		return
	}
	_plugin_after_change("Enabled", name)
}

// Only ever removes a symlink. A real directory in packages/ is someone's
// copy and stays.
@(private = "file")
_plugin_disable :: proc(name: string) {
	link := fmt.tprintf("%s/%s", _PROJECT_PACKAGES_PATH, name)
	info, lerr := os.lstat(link, context.temp_allocator)
	if lerr != nil || info.type != .Symlink do return
	if err := os.remove(link); err != nil {
		fmt.printfln("[Editor] Disable plugin: unlink %s failed: %v", link, err)
		return
	}
	_plugin_after_change("Disabled", name)
}

project_plugins_draw :: proc() {
	plugins := plugins_list()

	// Fixed top part: what the toggles do, and the way to apply them.
	im.TextDisabled("Adds/Removes plugin symlinks in `packages` folder")
	im.AlignTextToFramePadding()
	im.BeginDisabled(reload_editor_pending())
	reload_editor_button_clicked(im.Button(icons.ICON_MD_REFRESH + " Reload Editor"))
	im.EndDisabled()
	reload_editor_button_tooltip()
	im.SameLine()
	im.TextDisabled("to rebuild and apply changes")
	im.Spacing()

	if len(plugins) == 0 {
		im.TextDisabled("No folders in plugins/")
		return
	}

	// The list scrolls on its own below the fixed part. RowBg gives the
	// zebra stripes from the theme's TableRowBgAlt.
	flags := im.TableFlags_RowBg | im.TableFlags_ScrollY
	if im.BeginTable("##plugins", 1, flags, {0, 0}) {
		for p in plugins {
			im.PushID(strings.clone_to_cstring(p.name, context.temp_allocator))
			defer im.PopID()
			im.TableNextRow()
			im.TableNextColumn()

			on := p.state != .Off
			im.BeginDisabled(p.state == .Directory)
			if im.Checkbox(strings.clone_to_cstring(p.name, context.temp_allocator), &on) {
				if on do _plugin_enable(p.name)
				else do _plugin_disable(p.name)
			}
			im.EndDisabled()
			tip: cstring
			switch p.state {
			case .Linked:    tip = fmt.ctprintf("Enabled: packages/%s -> ../../plugins/%s", p.name, p.name)
			case .Off:       // nothing to say: no link exists
			case .Directory: tip = fmt.ctprintf("packages/%s is a real directory (a copy), not a link", p.name)
			}
			widgets.tooltip(tip, im.HoveredFlags_AllowWhenDisabled)
		}
		im.EndTable()
	}
}
