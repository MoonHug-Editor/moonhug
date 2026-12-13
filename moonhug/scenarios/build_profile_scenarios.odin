package scenarios

// Build profiles in the editor (docs/core/Plugins.md, "Build profiles"): the
// Build Profiles window lists the project's profiles, the Project Inspector
// edits one in the format the runner reads, and the toolbar's Play list shows
// it. No scenario starts a build: they check the listing and the files.

import "core:encoding/json"
import "core:fmt"
import "core:testing"

@(private = "file")
_PKG :: "bp_game"

@(private = "file")
_DESK :: "packages/" + _PKG + "/assets/build/desk_main.buildprofile"

@(private = "file")
_PAGE :: "packages/" + _PKG + "/assets/build/page_main.buildprofile"

// A profile with the given target (0 Desktop, 1 Web) and output.
@(private = "file")
_profile :: proc(target: int, out: string) -> string {
	return fmt.tprintf(`{{
  "__type_guid": "5265c5c7-f89d-41cd-9577-128c04618be8",
  "target": %d,
  "scenes": [],
  "out": %q,
  "optimization": 0,
  "flags": [],
  "plugins": [],
  "settings": [],
  "web_page": {{"guid": "00000000-0000-0000-0000-000000000000", "local_id": 0}},
  "web_frame": {{"guid": "00000000-0000-0000-0000-000000000000", "local_id": 0}}
}}`, target, out)
}

// A package that holds two profiles and nothing else: a desktop one and a web
// one, each with a guid of its own.
@(private = "file")
_project :: proc(r: ^Run) {
	project_write(r, _DESK, _profile(0, "builds/desk_out"))
	project_write(r, _DESK + ".meta", `{"guid": "b9f0e000-0000-4000-8000-0000000000a1"}`)
	project_write(r, _PAGE, _profile(1, "builds/page_out"))
	project_write(r, _PAGE + ".meta", `{"guid": "b9f0e000-0000-4000-8000-0000000000a2"}`)
}

// Every rectangle item_rect finds for `label` in `window` (temp).
@(private = "file")
_rects :: proc(r: ^Run, window, label: string) -> [][4]f64 {
	res, code, _ := call_raw(r, "item_rect", fmt.tprintf(`{{"window":%q,"label":%q}}`, window, label))
	if code != "" do return nil
	matches, _ := at(res, "matches").(json.Array)
	out := make([dynamic][4]f64, context.temp_allocator)
	for m in matches do append(&out, [4]f64{as_f64(at(m, "x")), as_f64(at(m, "y")), as_f64(at(m, "width")), as_f64(at(m, "height"))})
	return out[:]
}

// Whether `window` shows `label` on the same row as `on_row`: their text
// rectangles overlap vertically.
@(private = "file")
_same_row :: proc(r: ^Run, window, on_row, label: string) -> bool {
	for a in _rects(r, window, on_row) {
		for b in _rects(r, window, label) {
			if b.y < a.y + a[3] && a.y < b.y + b[3] do return true
		}
	}
	return false
}

// The Build Profiles window opens from its menu and lists each profile of the
// project, with its target and its output, and "-" for a build never made.
@(test)
build_profiles_window_lists_profiles :: proc(t: ^testing.T) {
	r := begin(t)
	_project(r)
	editor_start(r)
	call(r, "invoke_menu", `{"path":"Window/General/Build Profiles"}`)
	frames(r, 3)
	if !testing.expect(t, window_is_open(r, "Build Profiles"), "Window/General/Build Profiles opens the window") do return
	call(r, "window_resize", `{"window":"Build Profiles","width":760,"height":260}`)
	frames(r, 3)

	testing.expect(t, _same_row(r, "Build Profiles", "desk_main", "Desktop"), "desk_main is a Desktop profile")
	testing.expect(t, _same_row(r, "Build Profiles", "page_main", "Web"), "page_main is a Web profile")
	testing.expect(t, _same_row(r, "Build Profiles", "desk_main", "builds/desk_out"), "desk_main's row shows its output")
	_, package_shown := item_rect(r, "Build Profiles", _PKG)
	testing.expect(t, package_shown, "the package dropdown shows the profiles' package")
	testing.expect(t, _same_row(r, "Build Profiles", "desk_main", "Build"), "a row has a Build button")
	_, has_size := item_rect(r, "Build Profiles", "Last Build")
	testing.expect(t, has_size, "the window has a Last Build column")

	// A double click on a profile's name selects its asset. One click only
	// shows where it is.
	if name, ok := item_rect(r, "Build Profiles", "page_main"); testing.expect(t, ok, "the page_main row") {
		call(r, "input", fmt.tprintf(`{{"steps":[{{"type":"move","x":%v,"y":%v}},{{"type":"wait","frames":1}},{{"type":"down"}},{{"type":"up"}},{{"type":"down"}},{{"type":"up"}},{{"type":"wait","frames":3}}]}}`, name.x + 4, name.y + name[3] / 2))
		frames(r, 3)
		// The Project window's footer names the selected file.
		_, named := item_rect(r, "Project", _PAGE)
		testing.expect(t, named, "the double click selects page_main.buildprofile")
	}

	call(r, "screenshot", `{"target":"window","window":"Build Profiles","max_size":900}`)
	frames(r, 3)
	for message in log_errors(r) do testing.expectf(t, false, "the editor reported: %s", message)
	editor_quit(r)
}

// A selected .buildprofile shows its fields in the Project Inspector, and an
// edit of `out` saved there is what the runner's reader reads: the Build
// Profiles window lists each profile through builder.profile_read.
@(test)
build_profile_inspector_edit_reads_back :: proc(t: ^testing.T) {
	r := begin(t)
	_project(r)
	editor_start(r)
	select_asset(r, _DESK)
	window_open(r, "Project Inspector")
	frames(r, 3)
	for field in ([]string{"target", "scenes", "out", "settings"}) {
		_, shown := item_rect(r, "Project Inspector", field)
		testing.expectf(t, shown, "the Project Inspector draws the %s row", field)
	}

	out, shown := item_rect(r, "Project Inspector", "out")
	if !testing.expect(t, shown, "the out row") do return
	call(r, "input", fmt.tprintf(`{{"steps":[{{"type":"move","x":%v,"y":%v}},{{"type":"wait","frames":1}},{{"type":"down"}},{{"type":"up"}},{{"type":"wait","frames":2}},{{"type":"key","name":"%s"}},{{"type":"key","name":"a"}},{{"type":"key","name":"a","down":false}},{{"type":"key","name":"%s","down":false}},{{"type":"wait","frames":1}},{{"type":"text","text":"builds/edited_out"}},{{"type":"wait","frames":2}},{{"type":"key","name":"enter"}},{{"type":"key","name":"enter","down":false}},{{"type":"wait","frames":3}}]}}`, out.x + out[2] / 2, out.y + out[3] / 2, SHORTCUT_KEY, SHORTCUT_KEY))
	call(r, "invoke_menu", `{"path":"File/Save"}`)
	frames(r, 3)
	testing.expectf(t, as_string(at(project_json(r, _DESK), "out")) == "builds/edited_out", "the saved file holds the new out, got %v", at(project_json(r, _DESK), "out"))

	window_open(r, "Build Profiles")
	call(r, "window_resize", `{"window":"Build Profiles","width":760,"height":260}`)
	frames(r, 3)
	testing.expect(t, _same_row(r, "Build Profiles", "desk_main", "builds/edited_out"), "profile_read reads the new out from the saved file")
	testing.expect(t, _same_row(r, "Build Profiles", "desk_main", "Desktop"), "and the target it had")

	for message in log_errors(r) do testing.expectf(t, false, "the editor reported: %s", message)
	editor_quit(r)
}

// The toolbar has no list of profiles: the Active radio button in the Build
// Profiles window picks the profile the toolbar's scene button builds, and
// Cmd+B opens the window.
@(test)
build_profiles_pick_the_toolbar_profile :: proc(t: ^testing.T) {
	r := begin(t)
	_project(r)
	editor_start(r)
	frames(r, 3)
	_, listed := item_rect(r, "toolbar", _PKG + ": desk_main")
	testing.expect(t, !listed, "the toolbar shows no list of profiles")

	call(r, "input", `{"steps":[{"type":"key","name":"cmd"},{"type":"key","name":"b"},{"type":"key","name":"b","down":false},{"type":"key","name":"cmd","down":false},{"type":"wait","frames":3}]}`)
	frames(r, 3)
	if !testing.expect(t, window_is_open(r, "Build Profiles"), "Cmd+B opens the Build Profiles window") do return
	call(r, "window_resize", `{"window":"Build Profiles","width":760,"height":260}`)
	frames(r, 3)
	// A click on a profile's name only shows it: the active profile stays.
	if name, ok := item_rect(r, "Build Profiles", "page_main"); testing.expect(t, ok, "the page_main row") {
		click(r, name.x + 4, name.y + name[3] / 2)
		frames(r, 3)
		before, _ := call(r, "editor_setting", `{}`).(json.Object)
		was, _ := before["active_profile"].(json.String)
		testing.expect(t, was != _PKG + "/page_main", "a click on the name does not make page_main active")
		// The Active column's radio button makes it active.
		if header, hok := item_rect(r, "Build Profiles", "Active"); testing.expect(t, hok, "the Active column") {
			click(r, header.x + 8, name.y + name[3] / 2)
			frames(r, 3)
		}
	}
	settings, _ := call(r, "editor_setting", `{}`).(json.Object)
	picked, _ := settings["active_profile"].(json.String)
	testing.expect_value(t, picked, _PKG + "/page_main")

	for message in log_errors(r) do testing.expectf(t, false, "the editor reported: %s", message)
	editor_quit(r)
}

// A build report the window reads: desk_main's last build, written where the
// runner writes it, <out>_report.json.
@(private = "file")
_REPORT :: `{
  "name": "packages/bp_game/assets/build/desk_main.buildprofile",
  "target": "desktop",
  "optimization": "default",
  "time": "2026-12-12T10:00:00Z",
  "seconds": 9.5,
  "out": "builds/desk_out",
  "data": "builds/desk_out_data",
  "plugins": [
    {"name": "bp_game", "why": "the game"},
    {"name": "probe_physics", "why": "a guid of it in scene packages/bp_game/assets/probe.scene"}
  ],
  "native_libraries": [{"file": "probe_native.a", "plugin": "probe_physics"}],
  "totals": {"binary": 3145728, "data": 2097152, "total": 5242880, "wasm_gzip": 0},
  "assets_left_out": 3,
  "files": [
    {"path": "builds/desk_out", "size": 3145728, "gzip": 0, "asset": "", "packed": ""},
    {"path": "builds/desk_out_data/artifacts/ab/abcdef.bin", "size": 2097152, "gzip": 0, "asset": "packages/bp_game/assets/probe_texture.png", "packed": ""}
  ],
  "functions": [{"name": "bp_game::probe_function_name", "size": 20480}],
  "functions_note": "sizes are the distance from each function to the next symbol of the binary"
}`

// A row picked in the Build Profiles window shows its last build's report
// below the table: the plugins with why each is there, the largest files and
// the largest functions. Last Build reads the report's total.
@(test)
build_profiles_window_shows_report :: proc(t: ^testing.T) {
	r := begin(t)
	_project(r)
	project_write(r, "builds/desk_out_report.json", _REPORT)
	editor_start(r)
	call(r, "invoke_menu", `{"path":"Window/General/Build Profiles"}`)
	frames(r, 3)
	call(r, "window_place", `{"window":"Build Profiles","x":40,"y":40,"width":900,"height":640}`)
	frames(r, 3)
	testing.expect(t, _same_row(r, "Build Profiles", "desk_main", "5.0 MB"), "Last Build shows the report's total")

	name, ok := item_rect(r, "Build Profiles", "desk_main")
	if !testing.expect(t, ok, "the desk_main row") do return
	click(r, name.x + 4, name.y + name[3] / 2)
	frames(r, 3)

	_, header := item_rect(r, "Build Profiles", "Plugins (2)")
	testing.expect(t, header, "the report's plugin list is drawn")
	testing.expect(t, _same_row(r, "Build Profiles", "probe_physics", "a guid of it in scene packages/bp_game/assets/probe.scene"), "a plugin is drawn with its reason")
	testing.expect(t, _same_row(r, "Build Profiles", "probe_physics", "links probe_native.a"), "and the native library it links")
	// The files and the functions are below the plugins: the report scrolls
	// to them when the window is short.
	file_drawn := false
	for _ in 0 ..< 8 {
		file_drawn = _same_row(r, "Build Profiles", "packages/bp_game/assets/probe_texture.png", "2.00 MB")
		if file_drawn do break
		call(r, "input", fmt.tprintf(`{{"steps":[{{"type":"move","x":%v,"y":%v}},{{"type":"wait","frames":1}},{{"type":"wheel","x":0,"y":-2}},{{"type":"wait","frames":3}}]}}`, name.x + 4, name.y + 60))
	}
	testing.expect(t, file_drawn, "a file is drawn with its size")
	// The functions are last: the report scrolls to them when the window is
	// short.
	if files, has_files := item_rect(r, "Build Profiles", "Largest files"); has_files {
		call(r, "input", fmt.tprintf(`{{"steps":[{{"type":"move","x":%v,"y":%v}},{{"type":"wait","frames":1}},{{"type":"wheel","x":0,"y":-20}},{{"type":"wait","frames":3}}]}}`, files.x + 4, files.y + files[3] / 2))
	}
	_, function := item_rect(r, "Build Profiles", "bp_game::probe_function_name")
	testing.expect(t, function, "a function is drawn")

	call(r, "screenshot", `{"target":"window","window":"Build Profiles","max_size":900}`)
	frames(r, 3)
	for message in log_errors(r) do testing.expectf(t, false, "the editor reported: %s", message)
	editor_quit(r)
}
