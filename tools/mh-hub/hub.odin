package mh_hub

// mh-hub: a window over mh (docs/core/ProjectsRoadmap.md, step 6). It lists
// the projects mh knows and runs mh commands, streaming their output into a
// panel. Every action is an mh command, the hub keeps no state of its own.
//
// raylib and raygui ship with Odin (vendor:raylib), so the hub builds on a
// machine with nothing but Odin, before any engine dependency is set up.
//
//   odin run tools/mh-hub -out:builds/tools/mh-hub
//
// --screenshot=<png> saves the window once mh is built and the list is
// loaded, then quits. --dialog=new or --dialog=add opens that dialog first,
// --expand-all opens every line, and --show-tip shows the first problem's
// tooltip.

import "core:c"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"
import rl "vendor:raylib"

EXE_SUFFIX :: ".exe" when ODIN_OS == .Windows else ""
// The output panel keeps this many lines, the oldest drop first.
MAX_LINES :: 4000

// The editor's Spectrum Dark palette (moonhug/editor/menu/theme_spectrum.odin).
GRAY50 :: rl.Color{0x25, 0x25, 0x25, 0xFF}
GRAY75 :: rl.Color{0x2F, 0x2F, 0x2F, 0xFF}
GRAY100 :: rl.Color{0x32, 0x32, 0x32, 0xFF}
GRAY200 :: rl.Color{0x39, 0x39, 0x39, 0xFF}
GRAY300 :: rl.Color{0x3E, 0x3E, 0x3E, 0xFF}
GRAY400 :: rl.Color{0x4D, 0x4D, 0x4D, 0xFF}
GRAY500 :: rl.Color{0x5C, 0x5C, 0x5C, 0xFF}
GRAY600 :: rl.Color{0x7B, 0x7B, 0x7B, 0xFF}
GRAY700 :: rl.Color{0x99, 0x99, 0x99, 0xFF}
GRAY800 :: rl.Color{0xCD, 0xCD, 0xCD, 0xFF}
GRAY900 :: rl.Color{0xFF, 0xFF, 0xFF, 0xFF}
BLUE400 :: rl.Color{0x26, 0x80, 0xEB, 0xFF}
BLUE500 :: rl.Color{0x37, 0x8E, 0xF0, 0xFF}
BLUE600 :: rl.Color{0x4B, 0x9C, 0xF5, 0xFF}
// The selection wash: blue400 at the theme's selection alpha.
SELECTION :: rl.Color{0x26, 0x80, 0xEB, 107}
// The editor Console's warning and error colors (window_console.odin).
WARNING_COLOR :: rl.Color{244, 188, 2, 255}
ERROR_COLOR :: rl.Color{211, 34, 34, 255}
SCRIM :: rl.Color{0, 0, 0, 150}

// Layout, in points.
TOP_BAR :: 56
LIST_HEADER :: 34
PROJECT_ROW :: 44
PAD :: 16
BUTTON_H :: 36

// Text sizes. Each has its own font atlas at the window's pixel scale, so text
// is drawn at the size it was rasterized at.
Text_Size :: enum {
	Small, // 13: captions, paths, output
	Body,  // 15
	Title, // 20: the window title
	Large, // 26: the selected project's name
}
TEXT_PT := [Text_Size]f32{.Small = 13, .Body = 15, .Title = 20, .Large = 26}
// Roboto's advances round down at small sizes, which sets the text too tight.
TEXT_SPACING := [Text_Size]f32{.Small = 0.5, .Body = 0.3, .Title = 0, .Large = 0}
fonts: [Text_Size]rl.Font

// Icons: glyphs of Material Symbols, which the editor uses too. Only these are
// rasterized, at one size.
ICON_PT :: 18
ICON_ADD :: rune(0xe145)
ICON_FOLDER_OPEN :: rune(0xe2c8)
ICON_PLAY :: rune(0xe037)
ICON_REFRESH :: rune(0xe5d5)
ICON_REMOVE :: rune(0xeb80) // playlist_remove: off the list, the folder stays
ICON_COLLAPSED :: rune(0xe5cc) // chevron_right
ICON_EXPANDED :: rune(0xe5cf) // expand_more
ICON_ERROR :: rune(0xf8b6)
ICON_WARNING :: rune(0xf083)
ICONS := [?]rune{ICON_ADD, ICON_FOLDER_OPEN, ICON_PLAY, ICON_REFRESH, ICON_REMOVE, ICON_COLLAPSED, ICON_EXPANDED, ICON_ERROR, ICON_WARNING}
icon_font: rl.Font

Button_Kind :: enum {
	Primary,   // blue, the main action of a view
	Secondary, // gray
	Quiet,     // no fill until hovered
}

// One project as `mh projects --json` reports it.
Project :: struct {
	name:        string,
	path:        string,
	state:       string, // ok, missing, no engine
	engine:      string, // the engine's short commit
	engine_link: string, // a linked engine's target, "" for a submodule
	imgui:       bool,   // the engine has its imgui library
}

// What is wrong with a project. An error stops Run, a warning does not.
Problem :: enum {
	None,
	Warning,
	Error,
}

// A running mh command. A reader thread appends its output and sets done.
Job :: struct {
	title:     string,
	process:   os.Process,
	reader:    ^os.File,
	thread:    ^thread.Thread,
	mutex:     sync.Mutex,
	output:    [dynamic]u8,
	done:      bool,
	exit_code: int,
	// Runs on the main thread once the command ends successfully.
	on_success: proc(),
}

Dialog :: enum {
	None,
	New, // a project from a template
	Add, // an existing project folder
}

engine_root: string
mh_path: string
projects: [dynamic]Project
// The expanded lines, by project folder. Kept across a refresh.
expanded: map[string]bool
list_scroll: f32
// The problem icon under the mouse, its tooltip shown after a short hover.
tip_text: string
tip_anchor: rl.Rectangle
tip_since: f64
// --expand-all: every line opens on each refresh, for screenshots.
expand_all: bool
// --show-tip: the first problem's tooltip shows without a hover, for screenshots.
show_tip: bool
job: ^Job
log: [dynamic]u8 // finished jobs' output, the running job's follows it
log_scroll: f32 // lines scrolled up from the bottom
status: string
// New and Add: the folder box, which a folder dropped on the window also fills,
// and the template for New, from the engine's templates/.
dialog: Dialog
folder_buf: [1024]u8
folder_edit: bool
templates: []string
template_index: int
// Input: widgets under an open dialog take none. A click counts when the
// button is pressed and released over the same widget.
input_open := true
press_pos: rl.Vector2
hand_cursor: bool

main :: proc() {
	{
		context.allocator = context.temp_allocator
		here := strings.trim_right(#directory, "/\\")
		engine_root = strings.clone(filepath.dir(filepath.dir(here)), context.allocator)
	}
	engine_root = strings.clone(engine_root)
	mh_path = strings.concatenate({engine_root, "/builds/tools/mh", EXE_SUFFIX})
	templates = load_templates()
	{
		context.allocator = context.temp_allocator
		set_folder(filepath.join({filepath.dir(engine_root), "my-game"}) or_else "")
	}

	rl.SetTraceLogLevel(.WARNING)
	rl.SetConfigFlags({.WINDOW_RESIZABLE, .WINDOW_HIGHDPI, .MSAA_4X_HINT, .VSYNC_HINT})
	rl.InitWindow(1000, 680, "MoonHug Hub")
	defer rl.CloseWindow()
	rl.SetWindowMinSize(760, 520)
	rl.SetTargetFPS(60)
	// Esc closes a dialog, not the window.
	rl.SetExitKey(.KEY_NULL)

	load_fonts()
	defer for f in fonts do rl.UnloadFont(f)
	defer rl.UnloadFont(icon_font)
	style_raygui()

	// mh first: every other action runs it.
	start_job("Building mh", {"odin", "build", "tools/mh", fmt.tprintf("-out:%s", mh_path)}, refresh_projects)

	// --screenshot=<png>: saves the window once the first job is done and
	// quits, for checks without a person at the screen.
	screenshot := ""
	for a in os.args[1:] {
		if strings.has_prefix(a, "--screenshot=") do screenshot = a[len("--screenshot="):]
		if a == "--dialog=new" do open_dialog(.New)
		if a == "--dialog=add" do open_dialog(.Add)
		if a == "--expand-all" do expand_all = true
		if a == "--show-tip" do show_tip = true
	}
	frames_idle := 0

	for !rl.WindowShouldClose() {
		poll_job()
		if rl.IsFileDropped() {
			files := rl.LoadDroppedFiles()
			if files.count > 0 {
				set_folder(string(files.paths[0]))
				if dialog == .None do open_dialog(.Add)
			}
			rl.UnloadDroppedFiles(files)
		}
		if screenshot != "" {
			frames_idle = frames_idle + 1 if job == nil else 0
			if frames_idle == 10 {
				rl.TakeScreenshot(strings.clone_to_cstring(screenshot, context.temp_allocator))
				break
			}
		}
		if rl.IsMouseButtonPressed(.LEFT) do press_pos = rl.GetMousePosition()
		hand_cursor = false
		rl.BeginDrawing()
		rl.ClearBackground(GRAY100)
		draw()
		rl.EndDrawing()
		rl.SetMouseCursor(.POINTING_HAND if hand_cursor else .DEFAULT)
		free_all(context.temp_allocator)
	}
}

// One atlas per text size at the window's pixel scale, ASCII only.
load_fonts :: proc() {
	path := strings.clone_to_cstring(strings.concatenate({engine_root, "/moonhug/external/fonts/roboto/Roboto-Medium.ttf"}, context.temp_allocator), context.temp_allocator)
	scale := max(rl.GetWindowScaleDPI().x, 1)
	for &f, size in fonts {
		f = rl.LoadFontEx(path, c.int(TEXT_PT[size] * scale + 0.5), nil, 0)
		rl.SetTextureFilter(f.texture, .BILINEAR)
	}
	icon_path := strings.clone_to_cstring(strings.concatenate({engine_root, "/moonhug/external/fonts/material/MaterialSymbolsOutlined.ttf"}, context.temp_allocator), context.temp_allocator)
	icon_font = rl.LoadFontEx(icon_path, c.int(ICON_PT * scale + 0.5), &ICONS[0], c.int(len(ICONS)))
	rl.SetTextureFilter(icon_font.texture, .BILINEAR)
}

// raygui draws only the folder box. It takes the palette and the body font.
style_raygui :: proc() {
	set :: proc(p: rl.GuiControlProperty, col: rl.Color) {
		rl.GuiSetStyle(.DEFAULT, c.int(p), c.int(i32(rl.ColorToInt(col))))
	}
	rl.GuiSetFont(fonts[.Body])
	rl.GuiSetStyle(.DEFAULT, c.int(rl.GuiDefaultProperty.TEXT_SIZE), c.int(TEXT_PT[.Body]))
	set(.BORDER_COLOR_NORMAL, GRAY400)
	set(.BASE_COLOR_NORMAL, GRAY50)
	set(.TEXT_COLOR_NORMAL, GRAY800)
	set(.BORDER_COLOR_FOCUSED, GRAY600)
	set(.BASE_COLOR_FOCUSED, GRAY50)
	set(.TEXT_COLOR_FOCUSED, GRAY900)
	set(.BORDER_COLOR_PRESSED, BLUE400)
	set(.BASE_COLOR_PRESSED, GRAY50)
	set(.TEXT_COLOR_PRESSED, GRAY900)
	set(.BORDER_COLOR_DISABLED, GRAY300)
	set(.BASE_COLOR_DISABLED, GRAY75)
	set(.TEXT_COLOR_DISABLED, GRAY500)
	rl.GuiSetStyle(.TEXTBOX, c.int(rl.GuiControlProperty.TEXT_PADDING), 10)
	rl.GuiSetStyle(.DEFAULT, c.int(rl.GuiControlProperty.BORDER_WIDTH), 1)
}

draw :: proc() {
	w := f32(rl.GetScreenWidth())
	h := f32(rl.GetScreenHeight())
	busy := job != nil
	input_open = dialog == .None

	// Top bar: the title and the two ways to list a project.
	rl.DrawRectangleRec({0, 0, w, TOP_BAR}, GRAY50)
	rl.DrawRectangleRec({0, TOP_BAR - 1, w, 1}, GRAY300)
	text_at("MoonHug Hub", .Title, {PAD + 4, (TOP_BAR - TEXT_PT[.Title]) / 2}, GRAY900)
	new_rect := rl.Rectangle{w - PAD - 160, (TOP_BAR - BUTTON_H) / 2, 160, BUTTON_H}
	add_rect := rl.Rectangle{new_rect.x - 10 - 160, new_rect.y, 160, BUTTON_H}
	if button(new_rect, "New project", .Primary, !busy, ICON_ADD) do open_dialog(.New)
	if button(add_rect, "Add existing", .Secondary, !busy, ICON_FOLDER_OPEN) do open_dialog(.Add)

	// The projects over the output of mh commands.
	output_h := max(170, (h - TOP_BAR) * 0.32)
	list_top := f32(TOP_BAR + PAD)
	list := rl.Rectangle{PAD, list_top, w - 2 * PAD, h - list_top - PAD - output_h - PAD}
	hovered_tip := draw_project_list(list, busy)
	draw_output({PAD, h - PAD - output_h, w - 2 * PAD, output_h})

	// A tooltip shows once the mouse rests on a problem icon.
	if hovered_tip == "" {
		tip_text = ""
	} else if hovered_tip != tip_text {
		tip_text = hovered_tip
		tip_since = rl.GetTime()
	}
	if tip_text != "" && (show_tip || rl.GetTime() - tip_since > 0.4) do draw_tooltip(tip_text, tip_anchor, w, h)

	if dialog != .None do draw_dialog(w, h, busy)
}

// The error or warning of a project and the text that explains it.
problem_of :: proc(p: Project) -> (Problem, string) {
	switch p.state {
	case "missing":
		return .Error, "The project folder is gone. Remove it from the list, or move the folder back."
	case "no engine":
		return .Error, "The project has no engine: engine/ is absent, or its submodule is not checked out. Run git submodule update --init engine in the project folder."
	}
	if !p.imgui {
		return .Warning, "The engine has no imgui library, so the editor build fails. Build it once with python3 build.py in engine/moonhug/external/odin-imgui (Install, Build and Run)."
	}
	return .None, ""
}

// The column layout of the list, from its inner left edge and width.
Columns :: struct {
	chevron, icon, name, folder, engine, action: f32,
	name_w, folder_w, engine_w:                 f32,
}

columns :: proc(x, w: f32) -> Columns {
	c: Columns
	c.chevron = x + 10
	c.icon = c.chevron + 26
	c.name = c.icon + 26
	c.action = x + w - 12 - 32
	c.engine_w = 190
	c.engine = c.action - 16 - c.engine_w
	rest := c.engine - 16 - c.name
	c.name_w = rest * 0.4
	c.folder = c.name + c.name_w + 16
	c.folder_w = c.engine - 16 - c.folder
	return c
}

// The projects as a table of lines, each expanding to its details. Returns
// the text of the problem icon under the mouse, "" for none.
draw_project_list :: proc(at: rl.Rectangle, busy: bool) -> string {
	rl.DrawRectangleRounded(at, 0.02, 8, GRAY75)
	col := columns(at.x, at.width)
	mouse := rl.GetMousePosition()

	// Header: the column names, and refresh at the right end.
	hy := at.y + (LIST_HEADER - TEXT_PT[.Small]) / 2
	text_at("NAME", .Small, {col.name, hy}, GRAY600)
	text_at("FOLDER", .Small, {col.folder, hy}, GRAY600)
	text_at("ENGINE", .Small, {col.engine, hy}, GRAY600)
	if button({col.action + 2, at.y + 3, 28, 28}, "", .Quiet, !busy, ICON_REFRESH) do refresh_projects()
	rl.DrawRectangleRec({at.x, at.y + LIST_HEADER - 1, at.width, 1}, GRAY300)

	body := rl.Rectangle{at.x, at.y + LIST_HEADER, at.width, at.height - LIST_HEADER - 6}
	if len(projects) == 0 {
		text_at("No projects yet. Make one with New project, or list a folder with Add existing.", .Body, {col.name, body.y + 14}, GRAY600)
		return ""
	}
	content_h: f32
	for p in projects do content_h += PROJECT_ROW + (details_height(p, at.width) if expanded[p.path] else 0)
	if input_open && rl.CheckCollisionPointRec(mouse, body) do list_scroll -= rl.GetMouseWheelMove() * PROJECT_ROW
	list_scroll = clamp(list_scroll, 0, max(0, content_h - body.height))

	tip := ""
	rl.BeginScissorMode(i32(body.x), i32(body.y), i32(body.width), i32(body.height))
	defer rl.EndScissorMode()
	y := body.y - list_scroll
	in_body := rl.CheckCollisionPointRec(mouse, body)
	for p in projects {
		is_open := expanded[p.path]
		detail_h := details_height(p, at.width) if is_open else 0
		line := rl.Rectangle{body.x, y, body.width, PROJECT_ROW}
		defer y += PROJECT_ROW + detail_h
		if y > body.y + body.height || y + PROJECT_ROW + detail_h < body.y do continue

		kind, why := problem_of(p)
		run_rect := rl.Rectangle{col.action, y + (PROJECT_ROW - 32) / 2, 32, 32}
		hovered := input_open && in_body && rl.CheckCollisionPointRec(mouse, line)
		if is_open {
			rl.DrawRectangleRec({line.x, y, line.width, PROJECT_ROW + detail_h}, GRAY100)
		} else if hovered {
			rl.DrawRectangleRec(line, GRAY200)
		}
		// A click on the line, not on its Run, opens or closes it.
		if hovered && !rl.CheckCollisionPointRec(mouse, run_rect) {
			hand_cursor = true
			if rl.IsMouseButtonReleased(.LEFT) && rl.CheckCollisionPointRec(press_pos, line) && !rl.CheckCollisionPointRec(press_pos, run_rect) {
				set_expanded(p.path, !is_open)
			}
		}

		mid := y + PROJECT_ROW / 2
		icon_at(ICON_EXPANDED if is_open else ICON_COLLAPSED, {col.chevron, mid}, GRAY700)
		if kind != .None {
			icon_rect := rl.Rectangle{col.icon - 2, mid - 11, 22, 22}
			icon_at(ICON_ERROR if kind == .Error else ICON_WARNING, {col.icon, mid}, ERROR_COLOR if kind == .Error else WARNING_COLOR)
			if (input_open && in_body && rl.CheckCollisionPointRec(mouse, icon_rect)) || (show_tip && tip == "") {
				tip = why
				tip_anchor = icon_rect
			}
		}
		body_text_y := mid - TEXT_PT[.Body] * 0.37
		text_at(elide_right(p.name, .Body, col.name_w), .Body, {col.name, body_text_y}, GRAY900)
		folder_col := GRAY700 if kind != .Error else ERROR_COLOR
		folder := p.path if p.state != "missing" else fmt.tprintf("%s (missing)", p.path)
		text_at(elide_left(folder, .Body, col.folder_w), .Body, {col.folder, body_text_y}, folder_col)
		engine := p.engine if p.engine != "" else "none"
		if p.engine_link != "" do engine = fmt.tprintf("%s  link", engine)
		text_at(elide_right(engine, .Body, col.engine_w), .Body, {col.engine, body_text_y}, GRAY700)
		if button(run_rect, "", .Quiet, !busy && kind != .Error, ICON_PLAY) do run_project(p)
		rl.DrawRectangleRec({line.x + 8, y + PROJECT_ROW + detail_h - 1, line.width - 16, 1}, GRAY300)

		if is_open do draw_details(p, kind, why, {col.name, y + PROJECT_ROW, line.width - (col.name - line.x) - 24, detail_h}, busy)
	}
	return tip
}

DETAIL_LINE :: 24
TIP_WIDTH :: 380

// The height of an expanded line's details: the folder, the engine, the
// problem's text when there is one, and the buttons.
details_height :: proc(p: Project, list_w: f32) -> f32 {
	h := f32(2 * DETAIL_LINE + 10)
	if kind, why := problem_of(p); kind != .None {
		h += f32(len(wrap(why, .Body, list_w - 120))) * DETAIL_LINE + 6
	}
	return h + BUTTON_H + 18
}

// An expanded line: plain text, no columns.
draw_details :: proc(p: Project, kind: Problem, why: string, at: rl.Rectangle, busy: bool) {
	y := at.y
	KEY_W :: 70
	value_w := at.width - KEY_W
	text_at("Folder", .Small, {at.x, y + 2}, GRAY600)
	text_at(elide_left(p.path, .Body, value_w), .Body, {at.x + KEY_W, y}, GRAY800)
	y += DETAIL_LINE
	engine := "none"
	if p.engine != "" {
		engine = fmt.tprintf("%s, submodule", p.engine) if p.engine_link == "" else fmt.tprintf("%s, link to %s", p.engine, p.engine_link)
	}
	text_at("Engine", .Small, {at.x, y + 2}, GRAY600)
	text_at(elide_left(engine, .Body, value_w), .Body, {at.x + KEY_W, y}, GRAY800)
	y += DETAIL_LINE + 10
	if kind != .None {
		color := ERROR_COLOR if kind == .Error else WARNING_COLOR
		icon_at(ICON_ERROR if kind == .Error else ICON_WARNING, {at.x + 8, y + TEXT_PT[.Body] / 2}, color)
		for line in wrap(why, .Body, at.width - 48) {
			text_at(line, .Body, {at.x + 26, y}, GRAY800)
			y += DETAIL_LINE
		}
		y += 6
	}
	if button({at.x, y, 100, BUTTON_H}, "Run", .Primary, !busy && kind != .Error, ICON_PLAY) do run_project(p)
	// Takes the project off the list, the folder stays.
	if button({at.x + 110, y, 190, BUTTON_H}, "Remove from list", .Secondary, !busy, ICON_REMOVE) {
		start_job(fmt.tprintf("Removing %s", p.name), {mh_path, "remove", p.name}, refresh_projects)
	}
}

run_project :: proc(p: Project) {
	start_job(fmt.tprintf("Running %s", p.name), {mh_path, "open", p.name}, nil)
}

set_expanded :: proc(path: string, open: bool) {
	if open {
		if path not_in expanded do expanded[strings.clone(path)] = true
	} else if key, _, ok := map_entry_key(path); ok {
		delete_key(&expanded, path)
		delete(key)
	}
}

// The owned key the map holds for `path`.
map_entry_key :: proc(path: string) -> (string, bool, bool) {
	for k, v in expanded do if k == path do return k, v, true
	return "", false, false
}

// A small box under the anchor, kept inside the window.
draw_tooltip :: proc(text: string, anchor: rl.Rectangle, w, h: f32) {
	lines := wrap(text, .Body, TIP_WIDTH - 24)
	box := rl.Rectangle{anchor.x, anchor.y + anchor.height + 6, TIP_WIDTH, f32(len(lines)) * 20 + 18}
	box.x = clamp(box.x, PAD, w - PAD - box.width)
	if box.y + box.height > h - PAD do box.y = anchor.y - 6 - box.height
	rl.DrawRectangleRounded(box, 0.08, 8, GRAY50)
	rl.DrawRectangleRoundedLinesEx(box, 0.08, 8, 1, GRAY400)
	for line, i in lines do text_at(line, .Body, {box.x + 12, box.y + 9 + f32(i) * 20}, GRAY800)
}

// `s` broken at spaces into lines that fit `width`. Temp.
wrap :: proc(s: string, size: Text_Size, width: f32) -> []string {
	out := make([dynamic]string, context.temp_allocator)
	line := ""
	for word in strings.split(s, " ", context.temp_allocator) {
		next := word if line == "" else strings.concatenate({line, " ", word}, context.temp_allocator)
		if line != "" && measure(next, size) > width {
			append(&out, line)
			line = word
		} else {
			line = next
		}
	}
	if line != "" do append(&out, line)
	return out[:]
}

// An icon centered on `center`.
icon_at :: proc(icon: rune, center: rl.Vector2, col: rl.Color) {
	rl.DrawTextCodepoint(icon_font, icon, {f32(int(center.x - ICON_PT / 2 + 0.5)), f32(int(center.y - ICON_PT / 2 + 0.5))}, ICON_PT, col)
}

// The output of mh commands, following the end until scrolled up.
draw_output :: proc(at: rl.Rectangle) {
	HEADER :: 30
	text_at("OUTPUT", .Small, {at.x + 2, at.y + 8}, GRAY600)
	status_w := measure(status, .Small)
	text_at(status, .Small, {at.x + at.width - status_w - 2, at.y + 8}, BLUE600 if job != nil else GRAY700)
	body := rl.Rectangle{at.x, at.y + HEADER, at.width, at.height - HEADER}
	rl.DrawRectangleRounded(body, 0.02, 8, GRAY50)

	lines := log_lines()
	line_h := TEXT_PT[.Small] + 6
	visible := int((body.height - 16) / line_h)
	max_scroll := f32(max(0, len(lines) - visible))
	if input_open && rl.CheckCollisionPointRec(rl.GetMousePosition(), body) {
		log_scroll += rl.GetMouseWheelMove() * 3
	}
	log_scroll = clamp(log_scroll, 0, max_scroll)
	last := len(lines) - int(log_scroll)
	first := max(0, last - visible)
	rl.BeginScissorMode(i32(body.x), i32(body.y), i32(body.width), i32(body.height))
	for i in first ..< last {
		col := GRAY700
		if strings.has_prefix(lines[i], "> ") do col = GRAY900
		if strings.has_prefix(lines[i], "hub: ") do col = BLUE600
		text_at(lines[i], .Small, {body.x + 12, body.y + 8 + f32(i - first) * line_h}, col)
	}
	rl.EndScissorMode()
}

open_dialog :: proc(d: Dialog) {
	dialog = d
	folder_edit = true
}

// New or Add over a scrim: the folder, the template for New, and the actions.
draw_dialog :: proc(w, h: f32, busy: bool) {
	input_open = true
	rl.DrawRectangleRec({0, 0, w, h}, SCRIM)
	dh := f32(300 if dialog == .New else 230)
	box := rl.Rectangle{(w - 560) / 2, (h - dh) / 2, 560, dh}
	rl.DrawRectangleRounded(box, 0.04, 8, GRAY100)
	rl.DrawRectangleRoundedLinesEx(box, 0.04, 8, 1, GRAY300)
	x := box.x + 24
	y := box.y + 22
	inner := box.width - 48
	text_at("New project" if dialog == .New else "Add an existing project", .Title, {x, y}, GRAY900)
	y += 42

	text_at("Folder", .Small, {x, y}, GRAY600)
	y += 20
	if rl.GuiTextBox({x, y, inner, 38}, cstring(&folder_buf[0]), len(folder_buf), folder_edit) do folder_edit = !folder_edit
	y += 38 + 8
	text_at("Drop a folder on the window to fill the box.", .Small, {x, y}, GRAY600)
	y += 30

	if dialog == .New {
		text_at("Template", .Small, {x, y}, GRAY600)
		y += 20
		bx := x
		for name, i in templates {
			r := rl.Rectangle{bx, y, 84, BUTTON_H}
			if button(r, name, .Primary if i == template_index else .Secondary, true) do template_index = i
			bx += 84 + 8
		}
		y += BUTTON_H
	}

	folder := folder_path()
	ok_label := "Create" if dialog == .New else "Add"
	ok_enabled := !busy && folder != "" && (dialog == .Add || len(templates) > 0)
	ok := rl.Rectangle{box.x + box.width - 24 - 110, box.y + box.height - 22 - BUTTON_H, 110, BUTTON_H}
	cancel := rl.Rectangle{ok.x - 10 - 110, ok.y, 110, BUTTON_H}
	confirmed := button(ok, ok_label, .Primary, ok_enabled) || (ok_enabled && rl.IsKeyPressed(.ENTER))
	if button(cancel, "Cancel", .Secondary, true) || rl.IsKeyPressed(.ESCAPE) {
		dialog = .None
		return
	}
	if confirmed {
		if dialog == .New {
			start_job(fmt.tprintf("Making %s", folder), {mh_path, "new", folder, fmt.tprintf("--template=%s", templates[template_index])}, refresh_projects)
		} else {
			start_job(fmt.tprintf("Adding %s", folder), {mh_path, "add", folder}, refresh_projects)
		}
		dialog = .None
	}
}

// A hand-drawn button. True on a click: pressed and released over it.
button :: proc(r: rl.Rectangle, label: string, kind: Button_Kind, enabled: bool, icon: rune = 0) -> bool {
	mouse := rl.GetMousePosition()
	live := enabled && input_open
	hovered := live && rl.CheckCollisionPointRec(mouse, r)
	held := hovered && rl.IsMouseButtonDown(.LEFT) && rl.CheckCollisionPointRec(press_pos, r)
	fill, ink: rl.Color
	switch kind {
	case .Primary:
		fill = BLUE600 if held else BLUE500 if hovered else BLUE400
		ink = GRAY900
	case .Secondary:
		fill = GRAY500 if held else GRAY400 if hovered else GRAY300
		ink = GRAY900 if hovered else GRAY800
	case .Quiet:
		fill = GRAY300 if held else GRAY200 if hovered else rl.BLANK
		ink = GRAY800 if hovered else GRAY700
	}
	if !enabled {
		fill = GRAY200 if kind != .Quiet else rl.BLANK
		ink = GRAY500
	}
	if fill.a > 0 do rl.DrawRectangleRounded(r, 0.25, 8, fill)
	// The icon before the label, the pair centered. An icon alone is centered too.
	ICON_GAP :: 6
	tw := measure(label, .Body)
	iw := f32(ICON_PT) if icon != 0 else 0
	gap := f32(ICON_GAP) if icon != 0 && label != "" else 0
	left := r.x + (r.width - iw - gap - tw) / 2
	// Icon and label share one middle line: the middle of the label's
	// capitals. Roboto draws its capitals' middle CAP_MIDDLE of the size below
	// the drawing point, the line box above them holds the accents. Material
	// Symbols draws an icon's middle half its size below.
	CAP_MIDDLE :: 0.37
	ICON_MIDDLE :: 0.5
	middle := r.y + r.height / 2 + 0.5
	if icon != 0 {
		rl.DrawTextCodepoint(icon_font, icon, {f32(int(left)), f32(int(middle - ICON_PT * ICON_MIDDLE + 0.5))}, ICON_PT, ink)
	}
	if label != "" do text_at(label, .Body, {left + iw + gap, middle - TEXT_PT[.Body] * CAP_MIDDLE}, ink)
	if hovered do hand_cursor = true
	return hovered && rl.IsMouseButtonReleased(.LEFT) && rl.CheckCollisionPointRec(press_pos, r)
}

// Text at whole-point positions, so the atlas maps onto the pixels.
text_at :: proc(s: string, size: Text_Size, pos: rl.Vector2, col: rl.Color) {
	cs := strings.clone_to_cstring(s, context.temp_allocator)
	rl.DrawTextEx(fonts[size], cs, {f32(int(pos.x)), f32(int(pos.y))}, TEXT_PT[size], TEXT_SPACING[size], col)
}

measure :: proc(s: string, size: Text_Size) -> f32 {
	return rl.MeasureTextEx(fonts[size], strings.clone_to_cstring(s, context.temp_allocator), TEXT_PT[size], TEXT_SPACING[size]).x
}

// `s` cut from the left to fit `width`, with "..." in front: a path keeps its end. Temp.
elide_left :: proc(s: string, size: Text_Size, width: f32) -> string {
	if measure(s, size) <= width do return s
	for i in 1 ..< len(s) {
		t := strings.concatenate({"...", s[i:]}, context.temp_allocator)
		if measure(t, size) <= width do return t
	}
	return "..."
}

// `s` cut from the right to fit `width`, with "..." after it. Temp.
elide_right :: proc(s: string, size: Text_Size, width: f32) -> string {
	if measure(s, size) <= width do return s
	for i := len(s) - 1; i > 0; i -= 1 {
		t := strings.concatenate({s[:i], "..."}, context.temp_allocator)
		if measure(t, size) <= width do return t
	}
	return "..."
}

// The engine's templates, the default 3d first.
load_templates :: proc() -> []string {
	entries, err := os.read_all_directory_by_path(strings.concatenate({engine_root, "/templates"}, context.temp_allocator), context.temp_allocator)
	if err != nil do return nil
	out := make([dynamic]string)
	for e in entries do if e.type == .Directory do append(&out, strings.clone(e.name))
	slice.sort(out[:])
	for name, i in out do if name == "3d" {
		out[0], out[i] = out[i], out[0]
		break
	}
	return out[:]
}

set_folder :: proc(path: string) {
	folder_buf = {}
	copy(folder_buf[:len(folder_buf) - 1], path)
}

// The folder box as an absolute path: ~ is the home folder, and a relative
// path is next to the engine checkout. Temp.
folder_path :: proc() -> string {
	text := strings.trim_space(string(cstring(&folder_buf[0])))
	if text == "" do return ""
	if strings.has_prefix(text, "~") {
		home := os.get_env("HOME", context.temp_allocator)
		text = strings.concatenate({home, text[1:]}, context.temp_allocator)
	}
	if filepath.is_abs(text) do return text
	context.allocator = context.temp_allocator
	return filepath.join({filepath.dir(engine_root), text}) or_else text
}

// The log and the running job's output so far, as lines. Temp.
log_lines :: proc() -> []string {
	text := string(log[:])
	if job != nil {
		sync.mutex_lock(&job.mutex)
		text = strings.concatenate({text, string(job.output[:])}, context.temp_allocator)
		sync.mutex_unlock(&job.mutex)
	}
	text, _ = strings.replace_all(text, "\t", "    ", context.temp_allocator)
	lines := strings.split_lines(strings.trim_right(text, "\n"), context.temp_allocator)
	if len(lines) > MAX_LINES do lines = lines[len(lines) - MAX_LINES:]
	return lines
}

// Starts `command` in the engine folder, its output into the log. One job at a time.
start_job :: proc(title: string, command: []string, on_success: proc()) {
	assert(job == nil, "a job is already running")
	r, w, perr := os.pipe()
	if perr != nil {
		append_log(fmt.tprintf("hub: cannot make a pipe: %v\n", perr))
		return
	}
	cmd := make([]string, len(command))
	for s, i in command do cmd[i] = strings.clone(s)
	append_log(fmt.tprintf("> %s\n", strings.join(command, " ", context.temp_allocator)))
	process, err := os.process_start({command = cmd, working_dir = engine_root, stdout = w, stderr = w})
	os.close(w)
	if err != nil {
		os.close(r)
		append_log(fmt.tprintf("hub: cannot start %s: %v\n", command[0], err))
		return
	}
	job = new(Job)
	job.title = strings.clone(title)
	job.process = process
	job.reader = r
	job.on_success = on_success
	set_status(job.title)
	job.thread = thread.create_and_start_with_poly_data(job, read_job)
}

// The reader thread: output until the pipe closes, then the exit code.
read_job :: proc(j: ^Job) {
	buf: [4096]u8
	for {
		n, err := os.read(j.reader, buf[:])
		if n > 0 {
			sync.mutex_lock(&j.mutex)
			append(&j.output, ..buf[:n])
			sync.mutex_unlock(&j.mutex)
		}
		if err != nil || n == 0 do break
	}
	state, _ := os.process_wait(j.process)
	sync.mutex_lock(&j.mutex)
	j.exit_code = state.exit_code
	j.done = true
	sync.mutex_unlock(&j.mutex)
}

// On the main thread: a finished job's output moves to the log, and its
// success action runs.
poll_job :: proc() {
	if job == nil do return
	sync.mutex_lock(&job.mutex)
	done := job.done
	sync.mutex_unlock(&job.mutex)
	if !done do return
	thread.join(job.thread)
	thread.destroy(job.thread)
	os.close(job.reader)
	append(&log, ..job.output[:])
	finished := job^
	delete(job.output)
	free(job)
	job = nil
	if finished.exit_code == 0 {
		set_status(fmt.tprintf("%s: done", finished.title))
		if finished.on_success != nil do finished.on_success()
	} else {
		set_status(fmt.tprintf("%s: failed with exit code %d", finished.title, finished.exit_code))
		append_log(fmt.tprintf("hub: %s failed with exit code %d\n", finished.title, finished.exit_code))
	}
	delete(finished.title)
}

// The status bar owns its text.
set_status :: proc(s: string) {
	delete(status)
	status = strings.clone(s)
}

append_log :: proc(s: string) {
	append(&log, ..transmute([]u8)s)
}

// The list from `mh projects --json`. Quick, so it runs on the main thread.
refresh_projects :: proc() {
	state, out, errout, err := os.process_exec({command = {mh_path, "projects", "--json"}, working_dir = engine_root}, context.temp_allocator)
	if err != nil || state.exit_code != 0 {
		append_log(fmt.tprintf("hub: mh projects failed: %v %s\n", err, string(errout)))
		return
	}
	fresh: [dynamic]Project
	if uerr := json.unmarshal(out, &fresh); uerr != nil {
		append_log(fmt.tprintf("hub: mh projects --json does not parse: %v\n", uerr))
		return
	}
	for p in projects {
		delete(p.name); delete(p.path); delete(p.state); delete(p.engine); delete(p.engine_link)
	}
	delete(projects)
	projects = fresh
	// Expanded lines stay open, those of projects off the list are dropped.
	gone := make([dynamic]string, context.temp_allocator)
	for k in expanded {
		listed := false
		for p in projects do if p.path == k do listed = true
		if !listed do append(&gone, k)
	}
	for k in gone do set_expanded(k, false)
	if expand_all do for p in projects do set_expanded(p.path, true)
	set_status(fmt.tprintf("%d projects", len(projects)))
}
