package mh_hub

// The Engines page: what the machine's engine store holds, as mh engines
// --json reports it. The engines the hub installs for projects (Hub Managed),
// the engine checkouts projects use (Manually Managed), and the cached
// external dependencies, each with its size. An install or a built
// dependency nothing uses has a Remove button.

import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strings"
import rl "vendor:raylib"

Page :: enum {
	Projects,
	Engines,
}

Engine_Install :: struct {
	name:    string,
	path:    string,
	version: string,
	project: string,
	in_use:  bool,
	linked:  bool,
	size:    i64,
}

Engine_Checkout :: struct {
	path:          string,
	version:       string,
	projects:      []string,
	project_paths: []string,
}

External_Entry :: struct {
	name:   string,
	kind:   string, // "built" or "downloads"
	in_use: bool,
	size:   i64,
}

Engines_Report :: struct {
	store:     string,
	size:      i64,
	installs:  []Engine_Install,
	checkouts: []Engine_Checkout,
	external:  []External_Entry,
}

page: Page
engines: Engines_Report
// The report's strings and slices, freed as one on each refresh.
engines_arena: virtual.Arena
engines_loaded: bool
engines_scroll: f32
// The Remove dialog: what it removes, by the name mh engines takes.
remove_name: string
remove_external: bool

RAIL_W :: 76
RAIL_ITEM :: 60
ENGINE_ROW :: 36
SECTION_HEAD :: 40

// The page buttons at the window's left edge.
draw_rail :: proc(h: f32) {
	rl.DrawRectangleRec({0, TOP_BAR, RAIL_W, h - TOP_BAR}, GRAY50)
	rl.DrawRectangleRec({RAIL_W - 1, TOP_BAR, 1, h - TOP_BAR}, GRAY300)
	Item :: struct {
		page:  Page,
		label: string,
		icon:  rune,
		tip:   string,
	}
	items := [?]Item {
		{.Projects, "Projects", ICON_FOLDER_OPEN, "The projects on this machine."},
		{.Engines, "Engines", ICON_STORAGE, "The engines installed for projects and the dependencies they share, with their sizes."},
	}
	mouse := rl.GetMousePosition()
	for item, i in items {
		r := rl.Rectangle{6, TOP_BAR + 8 + f32(i) * (RAIL_ITEM + 4), RAIL_W - 13, RAIL_ITEM}
		current := page == item.page
		hovered := input_open && rl.CheckCollisionPointRec(mouse, r)
		if current {
			rl.DrawRectangleRounded(r, 0.15, 8, GRAY200)
			rl.DrawRectangleRec({0, r.y + 8, 3, r.height - 16}, BLUE500)
		} else if hovered {
			rl.DrawRectangleRounded(r, 0.15, 8, GRAY100)
			hand_cursor = true
		}
		ink := GRAY900 if current else (GRAY800 if hovered else GRAY700)
		icon_at(item.icon, {r.x + r.width / 2, r.y + 21}, ink)
		text_at(item.label, .Small, {r.x + (r.width - measure(item.label, .Small)) / 2, r.y + 36}, ink)
		if hovered && rl.IsMouseButtonReleased(.LEFT) && rl.CheckCollisionPointRec(press_pos, r) do set_page(item.page)
		tip(r, item.tip)
	}
}

set_page :: proc(p: Page) {
	page = p
	if p == .Engines do refresh_engines()
}

// Reads the store again. Sizes are counted file by file, so this is asked
// for: on opening the page, with its refresh button, and after a removal.
refresh_engines :: proc() {
	hub := tabs[0]
	state, out, errout, err := os.process_exec({command = {mh_path, "engines", "--json"}, working_dir = engine_root}, context.temp_allocator)
	if err != nil || state.exit_code != 0 {
		append_log(hub, fmt.tprintf("hub: mh engines failed: %v %s\n", err, string(errout)))
		return
	}
	virtual.arena_free_all(&engines_arena)
	engines = {}
	if uerr := json.unmarshal(out, &engines, allocator = virtual.arena_allocator(&engines_arena)); uerr != nil {
		append_log(hub, fmt.tprintf("hub: mh engines --json does not parse: %v\n", uerr))
		engines = {}
		return
	}
	engines_loaded = true
}

size_text :: proc(bytes: i64) -> string {
	if bytes >= 1 << 30 do return fmt.tprintf("%.1f GB", f64(bytes) / f64(1 << 30))
	if bytes >= 1 << 20 do return fmt.tprintf("%.0f MB", f64(bytes) / f64(1 << 20))
	return fmt.tprintf("%.1f MB", f64(bytes) / f64(1 << 20))
}

// The system's file manager on a folder.
open_folder :: proc(path: string) {
	opener := "open" when ODIN_OS == .Darwin else "explorer" when ODIN_OS == .Windows else "xdg-open"
	_, _, _, err := os.process_exec({command = {opener, path}}, context.temp_allocator)
	if err != nil do append_log(tabs[0], fmt.tprintf("hub: cannot run %s: %v\n", opener, err))
}

draw_engines_page :: proc(at: rl.Rectangle, hub_busy: bool) {
	rl.DrawRectangleRounded(at, 0.02, 8, GRAY75)
	mouse := rl.GetMousePosition()
	left := at.x + 20
	right := at.x + at.width - 12

	// Header: the store's folder and size, Show in Finder and refresh.
	hy := at.y + (LIST_HEADER - TEXT_PT[.Small]) / 2
	refresh := rl.Rectangle{right - 28, at.y + 3, 28, 28}
	show := rl.Rectangle{refresh.x - 4 - 28, at.y + 3, 28, 28}
	if button(refresh, "", .Quiet, !hub_busy, ICON_REFRESH) do refresh_engines()
	tip(refresh, "Read the engine store again.")
	if button(show, "", .Quiet, engines.store != "", ICON_FOLDER_OPEN) do open_folder(engines.store)
	tip(show, SHOW_FOLDER_LABEL)
	head := "ENGINE STORE"
	text_at(head, .Small, {left, hy}, GRAY600)
	if engines_loaded {
		total := size_text(engines.size)
		total_x := show.x - 16 - measure(total, .Small)
		text_at(total, .Small, {total_x, hy}, GRAY800)
		path_x := left + measure(head, .Small) + 16
		text_at(elide_left(engines.store, .Small, total_x - 16 - path_x), .Small, {path_x, hy}, GRAY700)
	}
	rl.DrawRectangleRec({at.x, at.y + LIST_HEADER - 1, at.width, 1}, GRAY300)

	body := rl.Rectangle{at.x, at.y + LIST_HEADER, at.width, at.height - LIST_HEADER - 6}
	if !engines_loaded {
		text_at("Reading the engine store...", .Body, {left, body.y + 14}, GRAY600)
		return
	}
	rows := max(len(engines.installs), 1) + len(engines.checkouts) + max(len(engines.external), 1)
	sections := 2 + (1 if len(engines.checkouts) > 0 else 0)
	content_h := f32(rows) * ENGINE_ROW + f32(sections) * SECTION_HEAD + 8
	if input_open && rl.CheckCollisionPointRec(mouse, body) do engines_scroll -= rl.GetMouseWheelMove() * ENGINE_ROW
	engines_scroll = clamp(engines_scroll, 0, max(0, content_h - body.height))

	rl.BeginScissorMode(i32(body.x), i32(body.y), i32(body.width), i32(body.height))
	defer rl.EndScissorMode()
	in_body := rl.CheckCollisionPointRec(mouse, body)

	// Columns: what it is, what it is for, then state, size and Remove at the right.
	remove_x := right - 28
	size_x := remove_x - 12 - 70
	state_x := size_x - 12 - 90
	// An engine's version is short, a dependency's name is long.
	version_w := f32(110)
	name_w := f32(300)

	y := body.y - engines_scroll
	section :: proc(title: string, x: f32, y: ^f32, at: rl.Rectangle) {
		text_at(title, .Small, {x, y^ + SECTION_HEAD - TEXT_PT[.Small] - 8}, GRAY600)
		y^ += SECTION_HEAD
	}
	// One line. True when its Remove button was clicked.
	row :: proc(y: ^f32, at: rl.Rectangle, in_body: bool, first, second, state, size: string, first_x, first_w, second_x, second_w, state_x, size_x, remove_x: f32, removable, can_remove: bool, remove_tip, second_tip: string) -> (clicked: bool) {
		line := rl.Rectangle{at.x, y^, at.width, ENGINE_ROW}
		defer y^ += ENGINE_ROW
		mouse := rl.GetMousePosition()
		if in_body && input_open && rl.CheckCollisionPointRec(mouse, line) do rl.DrawRectangleRec(line, GRAY200)
		ty := y^ + (ENGINE_ROW - TEXT_PT[.Body]) / 2
		text_at(elide_right(first, .Body, first_w), .Body, {first_x, ty}, GRAY900)
		// A folder keeps its end, a sentence its start.
		is_path := strings.has_prefix(second, "/") || (len(second) > 2 && second[1] == ':')
		text_at(elide_left(second, .Body, second_w) if is_path else elide_right(second, .Body, second_w), .Body, {second_x, ty}, GRAY700)
		if in_body && second_tip != "" do tip({second_x, y^, second_w, ENGINE_ROW}, second_tip)
		text_at(state, .Body, {state_x, ty}, GRAY800 if state != "unused" else WARNING_COLOR)
		text_at(size, .Body, {size_x + 70 - measure(size, .Body), ty}, GRAY800)
		if removable {
			r := rl.Rectangle{remove_x, y^ + (ENGINE_ROW - 28) / 2, 28, 28}
			// Drawn always, clicked only where the list shows it.
			clicked = button(r, "", .Quiet, can_remove, ICON_DELETE) && in_body
			if in_body do tip(r, remove_tip)
		}
		rl.DrawRectangleRec({at.x + 8, y^ + ENGINE_ROW - 1, at.width - 16, 1}, GRAY300)
		return
	}

	section("HUB MANAGED", left, &y, body)
	if len(engines.installs) == 0 {
		text_at("None. A project gets one on its first run, or with Use pinned engine.", .Body, {left, y + (ENGINE_ROW - TEXT_PT[.Body]) / 2}, GRAY600)
		y += ENGINE_ROW
	}
	for i in engines.installs {
		used_by := "No recorded project."
		switch {
		case i.linked:
			used_by = fmt.tprintf("Used by %s", i.project)
		case i.in_use:
			used_by = fmt.tprintf("Pinned for %s, which uses a manually managed engine now.", i.project)
		case i.project != "":
			used_by = fmt.tprintf("Installed for %s, which is gone or uses another engine.", i.project)
		}
		why := "Remove this install. Its project is gone, or uses another engine." if !i.in_use else "In use by its project, so it stays."
		if row(&y, body, in_body, i.version, i.path, "in use" if i.in_use else "unused", size_text(i.size), left, version_w, left + version_w + 16, state_x - 32 - left - version_w, state_x, size_x, remove_x, true, !i.in_use && !hub_busy, why, used_by) {
			ask_remove(i.name, false)
		}
	}

	if len(engines.checkouts) > 0 {
		section("MANUALLY MANAGED", left, &y, body)
		for c in engines.checkouts {
			users := strings.join(c.project_paths if len(c.project_paths) > 0 else c.projects, ", ", context.temp_allocator)
			row(&y, body, in_body, c.version, c.path, fmt.tprintf("%d project%s", len(c.projects), "" if len(c.projects) == 1 else "s"), "", left, version_w, left + version_w + 16, state_x - 32 - left - version_w, state_x, size_x, remove_x, false, false, "", fmt.tprintf("Used by %s", users))
		}
	}

	section("EXTERNAL DEPENDENCIES", left, &y, body)
	if len(engines.external) == 0 {
		text_at("None yet. make setup in a project builds what the engine needs.", .Body, {left, y + (ENGINE_ROW - TEXT_PT[.Body]) / 2}, GRAY600)
		y += ENGINE_ROW
	}
	for e in engines.external {
		downloads := e.kind == "downloads"
		name := "downloads" if downloads else e.name
		what := "The source of every dependency, read by each installed engine." if downloads else "Built once, linked by every engine that needs it."
		why := "Remove this built dependency. The next engine that needs it builds it again." if !e.in_use else "In use by an engine on this machine, so it stays."
		if row(&y, body, in_body, name, what, "shared" if downloads else ("in use" if e.in_use else "unused"), size_text(e.size), left, name_w, left + name_w + 16, state_x - 32 - left - name_w, state_x, size_x, remove_x, !downloads, !e.in_use && !hub_busy, why, "") {
			ask_remove(e.name, true)
		}
	}
}

ask_remove :: proc(name: string, external: bool) {
	delete(remove_name)
	remove_name = strings.clone(name)
	remove_external = external
	open_dialog(.Remove)
	text_edit = false
}

// Removes the install or the built dependency the Remove dialog names. mh
// refuses one that is in use.
remove_confirmed :: proc() {
	flag := "--remove-external" if remove_external else "--remove"
	start_job("", fmt.tprintf("Removing %s", remove_name), {mh_path, "engines", fmt.tprintf("%s=%s", flag, remove_name)}, engine_root, refresh_engines)
	active_tab = 0
}
