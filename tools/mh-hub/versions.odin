package mh_hub

// Changing and updating a project's engine version: reads release tags from
// `mh engines --versions --json` (fast local read, plus an async `--fetch`
// button to pull newly published tags), shows a subtle update indicator on
// older projects in the Projects table, and opens a version picker dialog.

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"
import rl "vendor:raylib"

Engine_Version_Entry :: struct {
	tag:    string,
	commit: string,
	date:   string,
}

Engine_Versions_Report :: struct {
	versions: []Engine_Version_Entry,
}

Engine_Dirty_Report :: struct {
	worktree: string,
	dirty:    bool,
	files:    []string,
}

engine_versions: []Engine_Version_Entry
versions_arena: virtual.Arena
versions_loaded: bool
versions_fetching: bool
version_buf: [256]u8
version_scroll: f32
version_at_start: bool

dirty_arena: virtual.Arena
dirty_files: []string
dirty_worktree: string
dirty_target_version: string
dirty_scroll: f32
dirty_at_start: bool

@(private = "file")
_versions_mutex: sync.Mutex
@(private = "file")
_versions_thread: ^thread.Thread
@(private = "file")
_versions_pending_json: []u8
@(private = "file")
_versions_pending_err: string
@(private = "file")
_versions_pending_done: bool

// Fast local tag list from the engine store and checkout.
refresh_versions :: proc() {
	if mh_path == "" do return
	state, out, errout, err := os.process_exec({command = {mh_path, "engines", "--versions", "--json"}, working_dir = engine_root}, context.temp_allocator)
	if err != nil || state.exit_code != 0 {
		if len(tabs) > 0 do append_log(tabs[0], fmt.tprintf("hub: mh engines --versions failed: %v %s\n", err, string(errout)))
		return
	}
	_apply_versions_json(out)
}

@(private = "file")
_apply_versions_json :: proc(data: []u8) {
	virtual.arena_free_all(&versions_arena)
	engine_versions = nil
	report: Engine_Versions_Report
	if uerr := json.unmarshal(data, &report, allocator = virtual.arena_allocator(&versions_arena)); uerr != nil {
		if len(tabs) > 0 do append_log(tabs[0], fmt.tprintf("hub: mh engines --versions --json does not parse: %v\n", uerr))
		return
	}
	engine_versions = report.versions
	versions_loaded = true
}

// Fetches remote tags on a background thread so the dialog stays responsive.
fetch_versions_async :: proc() {
	if versions_fetching || mh_path == "" do return
	versions_fetching = true
	t := thread.create(proc(th: ^thread.Thread) {
		state, out, errout, err := os.process_exec({command = {mh_path, "engines", "--versions", "--fetch", "--json"}, working_dir = engine_root}, runtime.default_allocator())
		sync.mutex_lock(&_versions_mutex)
		defer sync.mutex_unlock(&_versions_mutex)
		if err != nil || state.exit_code != 0 {
			delete(out)
			_versions_pending_err = fmt.aprintf("hub: fetch engine versions failed: %v %s\n", err, string(errout))
			delete(errout)
		} else {
			delete(errout)
			_versions_pending_json = out
		}
		_versions_pending_done = true
	})
	_versions_thread = t
	thread.start(t)
}

// Called each frame on the main thread to apply a finished background fetch.
poll_versions_fetch :: proc() {
	if !versions_fetching do return
	done := false
	data: []u8
	err_msg: string
	{
		sync.mutex_lock(&_versions_mutex)
		defer sync.mutex_unlock(&_versions_mutex)
		if _versions_pending_done {
			done = true
			data = _versions_pending_json
			err_msg = _versions_pending_err
			_versions_pending_json = nil
			_versions_pending_err = ""
			_versions_pending_done = false
		}
	}
	if !done do return
	if _versions_thread != nil {
		thread.join(_versions_thread)
		thread.destroy(_versions_thread)
		_versions_thread = nil
	}
	versions_fetching = false
	if err_msg != "" {
		if len(tabs) > 0 do append_log(tabs[0], err_msg)
		delete(err_msg)
		return
	}
	if data != nil {
		_apply_versions_json(data)
		delete(data)
	}
}

latest_engine_version :: proc() -> string {
	if len(engine_versions) == 0 do return ""
	return engine_versions[0].tag
}

// True when the project pins a version that is older than the newest known tag.
project_has_update :: proc(p: Project) -> (latest: string, ok: bool) {
	latest = latest_engine_version()
	if latest == "" || p.pinned == "" do return "", false
	if p.pinned == latest do return "", false
	return latest, true
}

set_version_text :: proc(text: string) {
	version_buf = {}
	copy(version_buf[:len(version_buf) - 1], text)
}

version_text :: proc() -> string {
	return strings.trim_space(string(cstring(&version_buf[0])))
}

open_version_dialog :: proc(p: Project) {
	free_project(dialog_project)
	dialog_project = clone_project(p)
	if !versions_loaded do refresh_versions()
	if latest, has_up := project_has_update(p); has_up {
		set_version_text(latest)
	} else {
		set_version_text(p.pinned if p.pinned != "" else latest_engine_version())
	}
	version_scroll = 0
	open_dialog(.Version)
	text_edit = false
}

// Queries `mh engines --dirty=<project> [--target=<ver>] --json` for uncommitted
// changes that would block switching the project's store worktree to `target_version`.
check_engine_dirty :: proc(p: Project, target_version := "") -> bool {
	virtual.arena_free_all(&dirty_arena)
	dirty_files = nil
	dirty_worktree = ""
	if mh_path == "" do return false
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, mh_path, "engines", fmt.tprintf("--dirty=%s", p.path))
	if target_version != "" do append(&cmd, fmt.tprintf("--target=%s", target_version))
	append(&cmd, "--json")
	state, out, _, err := os.process_exec({command = cmd[:], working_dir = engine_root}, context.temp_allocator)
	if err != nil || state.exit_code != 0 do return false
	report: Engine_Dirty_Report
	if uerr := json.unmarshal(out, &report, allocator = virtual.arena_allocator(&dirty_arena)); uerr != nil do return false
	dirty_files = report.files
	dirty_worktree = report.worktree
	return report.dirty && len(report.files) > 0
}

// Updates ProjectSettings/engine.json and brings the project's engine to `version`.
set_engine_version :: proc(p: Project, version: string, discard := false) {
	title := fmt.tprintf("Engine of %s: %s", p.name, version)
	if discard {
		start_job("", title, {mh_path, "projects-config", p.path, fmt.tprintf("--version=%s", version), "--discard"}, engine_root, refresh_projects)
	} else {
		start_job("", title, {mh_path, "projects-config", p.path, fmt.tprintf("--version=%s", version)}, engine_root, refresh_projects)
	}
	active_tab = 0
}

// Checks for uncommitted engine changes before updating. Returns true if it
// opened the Dirty_Engine confirmation dialog instead of starting immediately.
request_engine_version :: proc(p: Project, version: string) -> bool {
	if check_engine_dirty(p, version) {
		delete(dirty_target_version)
		dirty_target_version = strings.clone(version)
		dirty_scroll = 0
		open_dialog(.Dirty_Engine)
		text_edit = false
		return true
	}
	set_engine_version(p, version, false)
	return false
}

// Checks for uncommitted engine changes before switching back to the pinned engine.
request_use_pinned :: proc(p: Project) {
	if check_engine_dirty(p) {
		free_project(dialog_project)
		dialog_project = clone_project(p)
		delete(dirty_target_version)
		dirty_target_version = ""
		dirty_scroll = 0
		open_dialog(.Dirty_Engine)
		text_edit = false
		return
	}
	use_engine(p, "")
}

// Runs the pending engine update or switch with --discard after user confirms.
confirm_discard_engine :: proc() {
	if dirty_target_version != "" {
		set_engine_version(dialog_project, dirty_target_version, true)
	} else {
		title := fmt.tprintf("Engine of %s: the pinned version", dialog_project.name)
		start_job("", title, {mh_path, "projects-config", dialog_project.path, "--engine=pinned", "--discard"}, engine_root, refresh_projects)
		active_tab = 0
	}
}

// Opens the Dirty_Engine dialog for `--dialog=dirty` screenshot verification.
open_dirty_dialog_preview :: proc(p: Project) {
	free_project(dialog_project)
	dialog_project = clone_project(p)
	delete(dirty_target_version)
	dirty_target_version = strings.clone(latest_engine_version() if latest_engine_version() != "" else "v0.196.0")
	if !check_engine_dirty(p) {
		virtual.arena_free_all(&dirty_arena)
		sample := make([]string, 3, virtual.arena_allocator(&dirty_arena))
		sample[0] = " M moonhug/editor/window_project.odin"
		sample[1] = " D plugins/physics3d/component_colliders.odin"
		sample[2] = "?? moonhug/core/scratch.odin"
		dirty_files = sample
	}
	dirty_scroll = 0
	open_dialog(.Dirty_Engine)
	text_edit = false
}

// Draws the body of the Dirty_Engine confirmation dialog.
draw_dirty_engine_dialog_body :: proc(x, y, inner: f32) {
	cur_y := y
	intro := fmt.tprintf("Updating %s to %s cannot proceed while these files in its engine install have uncommitted changes:", dialog_project.name, dirty_target_version) if dirty_target_version != "" else fmt.tprintf("Switching %s to its pinned engine cannot proceed while these files in its engine install have uncommitted changes:", dialog_project.name)
	for line in wrap(intro, .Body, inner) {
		text_at(line, .Body, {x, cur_y}, GRAY700)
		cur_y += 22
	}
	cur_y += 8

	// Scrollable changed files list.
	LIST_H :: f32(176)
	ROW_H :: f32(26)
	list_rect := rl.Rectangle{x, cur_y, inner, LIST_H}
	rl.DrawRectangleRounded(list_rect, 0.04, 8, GRAY50)
	rl.DrawRectangleRoundedLinesEx(list_rect, 0.04, 8, 1, GRAY300)

	mouse := rl.GetMousePosition()
	in_list := rl.CheckCollisionPointRec(mouse, list_rect)
	total_h := f32(len(dirty_files)) * ROW_H + 8
	max_scroll := max(0, total_h - LIST_H)
	if in_list {
		dirty_scroll = clamp(dirty_scroll - rl.GetMouseWheelMove() * 26, 0, max_scroll)
	}

	rl.BeginScissorMode(i32(list_rect.x + 1), i32(list_rect.y + 1), i32(list_rect.width - 2), i32(list_rect.height - 2))
	ry := list_rect.y + 4 - dirty_scroll
	for entry in dirty_files {
		if ry + ROW_H >= list_rect.y && ry <= list_rect.y + list_rect.height {
			code := ""
			path := entry
			if len(entry) >= 3 && entry[2] == ' ' {
				code = strings.trim_space(entry[:2])
				path = entry[3:]
			}
			col := GRAY700
			switch {
			case code == "D" || strings.contains_rune(code, 'D'):
				col = ERROR_COLOR
			case code == "M" || strings.contains_rune(code, 'M') || strings.contains_rune(code, 'R'):
				col = WARNING_COLOR
			case code == "??" || strings.contains_rune(code, 'A'):
				col = BLUE500
			}
			ty := ry + (ROW_H - TEXT_PT[.Small]) / 2 + 1
			if code != "" {
				text_at(code, .Small, {list_rect.x + 12, ty}, col)
			}
			path_x := list_rect.x + 42
			text_at(elide_left(path, .Small, list_rect.width - 54), .Small, {path_x, ty}, GRAY800)
		}
		ry += ROW_H
	}
	rl.EndScissorMode()

	cur_y += LIST_H + 10
	count_note := fmt.tprintf("%d changed file%s. Discarding resets the engine install only; your project files are not affected.", len(dirty_files), "" if len(dirty_files) == 1 else "s")
	for line in wrap(count_note, .Small, inner) {
		text_at(line, .Small, {x, cur_y}, GRAY600)
		cur_y += 18
	}
}

// Draws the body of the Version dialog (between the title and the bottom buttons).
draw_version_dialog_body :: proc(box: rl.Rectangle, x, y, inner: f32, hub_busy: bool) {
	// "Check for updates" button aligned right on the title row.
	fetch_w := f32(154)
	fetch_rect := rl.Rectangle{box.x + box.width - 24 - fetch_w, box.y + 18, fetch_w, 30}
	fetch_label := "Checking..." if versions_fetching else "Check for updates"
	if button(fetch_rect, fetch_label, .Secondary, !versions_fetching && !hub_busy, ICON_REFRESH) {
		fetch_versions_async()
	}

	cur_y := y
	text_at("Available releases", .Small, {x, cur_y}, GRAY600)
	cur_y += 20

	// Scrollable tag list.
	LIST_H :: f32(186)
	ROW_H :: f32(34)
	list_rect := rl.Rectangle{x, cur_y, inner, LIST_H}
	rl.DrawRectangleRounded(list_rect, 0.04, 8, GRAY50)
	rl.DrawRectangleRoundedLinesEx(list_rect, 0.04, 8, 1, GRAY300)

	mouse := rl.GetMousePosition()
	in_list := rl.CheckCollisionPointRec(mouse, list_rect)
	total_h := f32(len(engine_versions)) * ROW_H + 8
	max_scroll := max(0, total_h - LIST_H)
	if in_list {
		version_scroll = clamp(version_scroll - rl.GetMouseWheelMove() * 34, 0, max_scroll)
	}

	selected := version_text()
	rl.BeginScissorMode(i32(list_rect.x + 1), i32(list_rect.y + 1), i32(list_rect.width - 2), i32(list_rect.height - 2))
	if len(engine_versions) == 0 {
		msg := "Checking for releases..." if versions_fetching else "No release tags found locally. Click Check for updates or type a tag/commit below."
		for line, i in wrap(msg, .Small, inner - 24) {
			text_at(line, .Small, {list_rect.x + 12, list_rect.y + 14 + f32(i) * 18}, GRAY600)
		}
	} else {
		ry := list_rect.y + 4 - version_scroll
		for v, i in engine_versions {
			row := rl.Rectangle{list_rect.x + 4, ry, list_rect.width - 8, ROW_H - 2}
			ry += ROW_H
			if row.y + row.height < list_rect.y || row.y > list_rect.y + list_rect.height do continue

			is_sel := v.tag == selected
			hovered := in_list && rl.CheckCollisionPointRec(mouse, row)
			if is_sel {
				rl.DrawRectangleRounded(row, 0.16, 8, RUNNING_WASH)
				rl.DrawRectangleRoundedLinesEx(row, 0.16, 8, 1, BLUE500)
			} else if hovered {
				rl.DrawRectangleRounded(row, 0.16, 8, GRAY200)
			}
			if hovered {
				hand_cursor = true
				if rl.IsMouseButtonReleased(.LEFT) && rl.CheckCollisionPointRec(press_pos, row) {
					set_version_text(v.tag)
					text_edit = false
				}
			}

			text_y := row.y + (row.height - TEXT_PT[.Body]) / 2 + 1
			text_at(v.tag, .Body, {row.x + 12, text_y}, GRAY900 if is_sel else GRAY800)

			// Pills: "latest" on row 0, "current" on the project's pinned version.
			pill_x := row.x + 12 + measure(v.tag, .Body) + 10
			if i == 0 {
				pill_x = _draw_pill(pill_x, row.y + (row.height - 20) / 2, "latest", BLUE400, GRAY900) + 6
			}
			if dialog_project.pinned != "" && v.tag == dialog_project.pinned {
				_draw_pill(pill_x, row.y + (row.height - 20) / 2, "current", GRAY300, GRAY800)
			}

			// Right-aligned date + short commit.
			meta := fmt.tprintf("%s  %s", v.date, v.commit) if v.date != "" else v.commit
			if meta != "" {
				mw := measure(meta, .Small)
				text_at(meta, .Small, {row.x + row.width - 12 - mw, row.y + (row.height - TEXT_PT[.Small]) / 2 + 1}, GRAY600)
			}
		}
	}
	rl.EndScissorMode()

	cur_y += LIST_H + 14
	text_at("Version or commit", .Small, {x, cur_y}, GRAY600)
	cur_y += 20
	if rl.GuiTextBox({x, cur_y, inner, 36}, cstring(&version_buf[0]), len(version_buf), text_edit) do text_edit = !text_edit
	cur_y += 36 + 8
	hint := "Updates ProjectSettings/engine.json and switches from the checkout to the pinned install." if dialog_project.engine_link != "" else "Updates ProjectSettings/engine.json and brings the project's engine to this version."
	text_at(hint, .Small, {x, cur_y}, GRAY600)
}

@(private = "file")
_draw_pill :: proc(x, y: f32, label: string, bg, fg: rl.Color) -> f32 {
	w := measure(label, .Small) + 14
	r := rl.Rectangle{x, y, w, 20}
	rl.DrawRectangleRounded(r, 0.5, 8, bg)
	text_at(label, .Small, {x + 7, y + (20 - TEXT_PT[.Small]) / 2 + 1}, fg)
	return x + w
}
