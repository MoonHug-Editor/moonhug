package editor

// Project Settings window — Unity's Edit ▸ Project Settings: left pane lists
// sections, right pane draws the selected one through the inspector.
//
// A section is a package-level struct var marked
// @(project_settings={name="..."}) — the data IS the registration
// (project_settings_gen emits settings_add_tab calls). A var marked
// @(user_settings={name="...", tab="..."}) is a section too, saved per
// developer in UserSettings/ instead (user_settings_gen emits
// settings_add_user_tab), and so is a @(system_settings) with `tab`, saved
// once for every project on the machine (settings_add_system_tab). The
// window owns what every tab would otherwise hand-roll:
//   - drawing: inspector reflection, so decorators, custom property drawers
//     and collection editing all apply. A fully custom pane is a
//     @(property_drawer) registered for the settings type.
//   - undo: the tab's struct is a Raw owner, so field edits and array ops land
//     in the global undo history like any inspector edit.
//   - persistence: the selected tab diff-saves to ProjectSettings/<slug>.json,
//     UserSettings/<slug>.json for a user setting, or the machine's
//     <config dir>/MoonHug/<slug>.json for a system setting, when no widget
//     is active; everything saves again at editor shutdown.
// Owners consume their vars by polling, so an edit — typed, undone or redone —
// reaches the runtime with no editor coupling.

import "core:c"
import "core:slice"
import "core:strings"
import im "moonhug:external/odin-imgui"
import core "moonhug:libs/core"
import "inspector"
import "undo"
import wnd "moonhug:editor/window"
import "moonhug:editor/widgets"

// Where a tab's struct is saved.
@(private = "file")
_Settings_Level :: enum {
	Project, // ProjectSettings/, committed, read by the game
	User,    // UserSettings/, this developer in this project
	System,  // the OS config folder, this developer on this machine
}

@(private = "file")
_Settings_Tab :: struct {
	name:      string,
	ptr:       rawptr,
	tid:       typeid,
	last_json: []byte, // last persisted state, so saves happen only on change
	// A tab that draws itself instead of a settings struct (the Plugins tab,
	// whose state is the filesystem). No undo owner, nothing persisted.
	draw:      proc(),
	// The @(project_settings) that created the tab, with its file and line, as
	// rendered by the generator. Shown in the tab row's tooltip with debug tooltips on.
	// A hand-registered tab (settings_add_custom_tab) has none.
	origin:    string,
	level:     _Settings_Level,
	// A user or system tab's file name, its attribute's `name`. A project
	// tab's file is named after `name`, which is also its label.
	file:      string,
}

@(private = "file")
_settings_tabs: [dynamic]_Settings_Tab

@(private = "file")
_settings_filter: [64]byte

// Left pane's share of the window width, dragged via the pane splitter.
@(private = "file")
_settings_split_ratio: f32 = 0.28

// Adds a section to the Project Settings window, editing a package-level struct
// variable.
//
// `name` titles the section and names its file, ProjectSettings/<slug>.json,
// which is committed and shared by the team. The window edits the variable
// through the inspector, with undo. The system that owns the variable loads the
// file itself with core.project_settings_load, so the game reads the same
// values.
//
// Registers one tab. The generated _register_project_settings loads the var's
// persisted values (a typed core.project_settings_load) right before this
// call, so the editor session starts from the file.
@(extension_point={attribute="project_settings", target="var", fields="name"})
settings_add_tab :: proc(name: string, ptr: rawptr, tid: typeid, origin := "") {
	append(&_settings_tabs, _Settings_Tab{
		name = name, ptr = ptr, tid = tid, origin = origin,
		last_json = undo.capture_json(ptr, tid),
	})
	slice.cold_sort_by(_settings_tabs[:], proc(a, b: _Settings_Tab) -> bool {
		return a.name < b.name
	})
}

// Registers a tab for a @(user_settings) var with `tab`. The same as
// settings_add_tab, but labelled `tab` and saved to UserSettings/<file slug>.json,
// which is per developer and not committed. The generated _load_user_settings
// calls it right after loading the var.
settings_add_user_tab :: proc(tab, file: string, ptr: rawptr, tid: typeid, origin := "") {
	append(&_settings_tabs, _Settings_Tab{
		name = tab, file = file, ptr = ptr, tid = tid, origin = origin, level = .User,
		last_json = undo.capture_json(ptr, tid),
	})
	slice.cold_sort_by(_settings_tabs[:], proc(a, b: _Settings_Tab) -> bool {
		return a.name < b.name
	})
}

// Registers a tab for a @(system_settings) var with `tab`. The same as
// settings_add_user_tab, but saved to the machine's <config dir>/MoonHug/
// <file slug>.json, one file for every project. The generated
// _load_system_settings calls it right after loading the var.
settings_add_system_tab :: proc(tab, file: string, ptr: rawptr, tid: typeid, origin := "") {
	append(&_settings_tabs, _Settings_Tab{
		name = tab, file = file, ptr = ptr, tid = tid, origin = origin, level = .System,
		last_json = undo.capture_json(ptr, tid),
	})
	slice.cold_sort_by(_settings_tabs[:], proc(a, b: _Settings_Tab) -> bool {
		return a.name < b.name
	})
}

// Registers a tab drawn by `draw`, for state that is not a settings struct.
settings_add_custom_tab :: proc(name: string, draw: proc()) {
	append(&_settings_tabs, _Settings_Tab{name = name, draw = draw})
	slice.cold_sort_by(_settings_tabs[:], proc(a, b: _Settings_Tab) -> bool {
		return a.name < b.name
	})
}

// Persists every tab that differs from its last saved state. Called at editor
// shutdown, so changes made outside the window's diff-save (an undo after the
// window closed) still land on disk.
settings_save_all :: proc() {
	for &tab in _settings_tabs {
		_settings_persist(&tab)
	}
}

settings_shutdown :: proc() {
	for &tab in _settings_tabs {
		delete(tab.last_json)
	}
	delete(_settings_tabs)
	_settings_tabs = nil
}

@(private = "file")
_settings_persist :: proc(tab: ^_Settings_Tab) {
	if tab.draw != nil do return
	cur := undo.capture_json(tab.ptr, tab.tid)
	if cur == nil do return
	if slice.equal(cur, tab.last_json) {
		delete(cur)
		return
	}
	switch tab.level {
	case .Project: core.project_settings_save(tab.name, tab.ptr, tab.tid)
	case .User:    core.user_settings_save(tab.file, tab.ptr, tab.tid)
	case .System:  core.system_settings_save(tab.file, tab.ptr, tab.tid)
	}
	delete(tab.last_json)
	tab.last_json = cur
}

@(editor_window={id="project_settings", title="Project Settings", icon="SETTINGS", width=720, height=440})
project_settings_window_draw :: proc(w: ^wnd.Window) {
	if len(_settings_tabs) == 0 {
		im.TextDisabled("No project settings registered")
		return
	}

	// Draggable pane split.
	avail := im.GetContentRegionAvail()
	split_total := avail.x - widgets.SPLITTER_SIZE
	MIN_LEFT :: f32(120)
	MIN_RIGHT :: f32(160)
	left_w := split_total * _settings_split_ratio
	if left_w < MIN_LEFT do left_w = MIN_LEFT
	if left_w > split_total - MIN_RIGHT do left_w = split_total - MIN_RIGHT
	right_w := split_total - left_w

	im.BeginChild("##ps_sections", im.Vec2{left_w, 0}, {}, {})
	im.SetNextItemWidth(-1)
	im.InputTextWithHint("##ps_filter", "Filter", cstring(raw_data(_settings_filter[:])), c.size_t(len(_settings_filter)), {})
	filter := widgets.search_terms(string(cstring(raw_data(_settings_filter[:]))))

	selected := _settings_selected_tab()
	for &tab in _settings_tabs {
		if !widgets.search_match(tab.name, filter) {
			continue
		}
		// A tab row has no tooltip of its own, so the empty text below draws
		// nothing outside debug tooltips.
		prev := widgets.ui_origin_push(tab.origin)
		if im.Selectable(
			strings.clone_to_cstring(tab.name, context.temp_allocator),
			selected != nil && selected.name == tab.name,
		) {
			// Owned: the loaded name and every later pick are the settings' own.
			delete(editor_settings.project_settings_tab)
			editor_settings.project_settings_tab = strings.clone(tab.name)
			selected = &tab
		}
		widgets.tooltip("")
		widgets.ui_origin_pop(prev)
	}
	im.EndChild()

	im.SameLine(0, 0)
	if widgets.splitter("##ps_split", true, &left_w, &right_w, MIN_LEFT, MIN_RIGHT) {
		_settings_split_ratio = left_w / split_total
	}
	im.SameLine(0, 0)
	im.BeginChild("##ps_section", im.Vec2{0, 0}, {}, {})
	if selected != nil {
		im.SeparatorText(strings.clone_to_cstring(selected.name, context.temp_allocator))
		if selected.draw != nil {
			selected.draw()
		} else {
			undo.push_raw_owner(selected.ptr, selected.tid)
			inspector.draw_inspector(any{selected.ptr, selected.tid})
			undo.pop_owner()
			// Diff-save once the edit is over — not per keystroke or drag frame.
			if !im.IsAnyItemActive() {
				_settings_persist(selected)
			}
		}
	}
	im.EndChild()
}

// The persisted selection when it still exists, the first tab otherwise.
@(private = "file")
_settings_selected_tab :: proc() -> ^_Settings_Tab {
	for &tab in _settings_tabs {
		if tab.name == editor_settings.project_settings_tab do return &tab
	}
	if len(_settings_tabs) > 0 do return &_settings_tabs[0]
	return nil
}

@(menu_separator={path="Edit", order=99})
@(menu_item={path="Edit/Project Settings...", order=100, shortcut="Ctrl+,", help="Opens the settings window"})
open_project_settings :: proc() {
	wnd.open("project_settings")
}
