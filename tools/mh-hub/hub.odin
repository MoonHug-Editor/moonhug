package mh_hub

// mh-hub: a window over mh (docs/core/ProjectsRoadmap.md, step 6). It lists
// the projects mh knows, runs each project's command, and streams the output
// of every command into a tab of its own. It keeps no state of its own: the
// list, each project's command and whether it runs in an external terminal
// are in mh's projects.json, changed with mh commands.
//
// raylib and raygui ship with Odin (vendor:raylib), so the hub builds on a
// machine with nothing but Odin, before any engine dependency is set up.
//
//   make hub   (or mh hub-install for an app that runs it)
//
// --screenshot=<png> saves the window once mh is built and the list is
// loaded, then quits. --dialog=new or --dialog=add opens that dialog first,
// --expand-all opens every line, --show-tip shows the first problem's
// tooltip, and --run=<name> runs that project once the list is loaded.

import "core:c"
import "core:encoding/json"
import "core:fmt"
import "core:hash"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import rl "vendor:raylib"

EXE_SUFFIX :: ".exe" when ODIN_OS == .Windows else ""
// Where the output of running commands goes, in the hub's engine (log_path).
LOGS_DIR :: "builds/tools/hub-logs"
// An output tab keeps this many lines, the oldest drop first.
MAX_LINES :: 4000
// A project's command until it is changed. It runs in the project folder,
// whose Makefile hands it to the engine's mh.
DEFAULT_COMMAND :: "make run"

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
// The editor Console's warning and error colors (window_console.odin).
WARNING_COLOR :: rl.Color{244, 188, 2, 255}
ERROR_COLOR :: rl.Color{211, 34, 34, 255}
SCRIM :: rl.Color{0, 0, 0, 150}
// A running project's line: a blue wash under it and a bar at its left edge.
RUNNING_WASH :: rl.Color{0x26, 0x80, 0xEB, 38}
// Selected output text: blue400 at the theme's selection alpha.
SELECTION :: rl.Color{0x26, 0x80, 0xEB, 107}

// Layout, in points.
TOP_BAR :: 56
LIST_HEADER :: 34
PROJECT_ROW :: 44
PAD :: 16
BUTTON_H :: 36
ICON_BUTTON :: 32
DETAIL_LINE :: 24
TIP_WIDTH :: 380
MENU_W :: 220
MENU_ITEM :: 32

// Text sizes. Each has its own font atlas at the window's pixel scale, so text
// is drawn at the size it was rasterized at.
Text_Size :: enum {
	Small, // 13: captions, paths, output
	Body,  // 15
	Title, // 20: the window title
}
TEXT_PT := [Text_Size]f32{.Small = 13, .Body = 15, .Title = 20}
// Roboto's advances round down at small sizes, which sets the text too tight.
TEXT_SPACING := [Text_Size]f32{.Small = 0.5, .Body = 0.3, .Title = 0}
fonts: [Text_Size]rl.Font

// Icons: glyphs of Material Symbols, which the editor uses too. Only these are
// rasterized, at one size.
ICON_PT :: 18
ICON_ADD :: rune(0xe145)
ICON_FOLDER_OPEN :: rune(0xe2c8)
ICON_PLAY :: rune(0xe037)
ICON_STOP :: rune(0xe047)
ICON_REFRESH :: rune(0xe5d5)
ICON_REMOVE :: rune(0xeb80) // playlist_remove: off the list, the folder stays
ICON_COLLAPSED :: rune(0xe5cc) // chevron_right
ICON_EXPANDED :: rune(0xe5cf) // expand_more
ICON_ERROR :: rune(0xf8b6)
ICON_WARNING :: rune(0xf083)
ICON_TERMINAL :: rune(0xeb8e)
ICON_SETTINGS :: rune(0xe8b8)
ICON_EDIT :: rune(0xf097)
ICON_CLOSE :: rune(0xe5cd)
ICON_LINK :: rune(0xe250)
ICON_STORAGE :: rune(0xe1db)
ICON_DELETE :: rune(0xe872)
ICON_UPGRADE :: rune(0xf0fb)
ICONS := [?]rune {
	ICON_ADD, ICON_FOLDER_OPEN, ICON_PLAY, ICON_STOP, ICON_REFRESH, ICON_REMOVE, ICON_COLLAPSED, ICON_EXPANDED,
	ICON_ERROR, ICON_WARNING, ICON_TERMINAL, ICON_SETTINGS, ICON_EDIT, ICON_CLOSE, ICON_LINK,
	ICON_STORAGE, ICON_DELETE, ICON_UPGRADE,
}
icon_font: rl.Font

Button_Kind :: enum {
	Primary,   // blue, the main action of a view
	Secondary, // gray
	Quiet,     // no fill until hovered
	Danger,    // red, destructive confirmation
}

// One project as `mh projects --json` reports it.
Project :: struct {
	name:        string,
	path:        string,
	state:       string, // ok, missing, no engine
	engine:      string, // the version of the engine in use: its tag, else its short commit
	pinned:      string, // the version ProjectSettings/engine.json names, "" for none
	engine_link: string, // the engine checkout in use, "" when it is the project's own install
	imgui:       bool,   // the engine has its imgui library
	command:     string, // the shell line Run starts in the folder, "" for DEFAULT_COMMAND
	terminal:    bool,   // Run opens an external terminal, not an output tab
}

// What is wrong with a project. An error stops Run, a warning does not.
Problem :: enum {
	None,
	Warning,
	Error,
}

// A running command. Its output goes to a file under LOGS_DIR, which a reader
// thread follows. Not a pipe: a pipe closes with the hub, and the next line a
// project prints would then end it.
Job :: struct {
	key:       string, // its output tab: a project folder, "" for the hub's own
	title:     string,
	process:   os.Process,
	reader:    ^os.File, // the output file, read from its start
	thread:    ^thread.Thread,
	mutex:     sync.Mutex,
	output:    [dynamic]u8,
	done:      bool,
	exit_code: int,
	stopped:   bool,
	// Runs on the main thread once the command ends successfully.
	on_success: proc(),
}

// An output tab: the hub's own commands, or one project's runs.
Tab :: struct {
	key:    string, // a project folder, "" for the hub
	title:  string,
	log:    [dynamic]u8, // finished jobs' output, the running job's follows it
	scroll: f32,         // lines scrolled up from the bottom
	status: string,
	// The selected text, from the anchor where the drag began to its end, as
	// (line, byte) in the tab's lines. Equal ends select nothing.
	sel_anchor, sel_end: [2]int,
	selecting:           bool,
}

Dialog :: enum {
	None,
	New,          // a project from a template
	Add,          // an existing project folder
	Command,      // a project's command
	Engine,       // an engine checkout for a project
	Version,      // a project's engine version (tag or commit)
	Dirty_Engine, // confirm discarding uncommitted engine worktree changes
	Remove,       // an unused install or built dependency, from the Engines page
}

engine_root: string
mh_path: string
projects: [dynamic]Project
// The expanded lines, by project folder. Kept across a refresh.
expanded: map[string]bool
list_scroll: f32
jobs: [dynamic]^Job
tabs: [dynamic]^Tab // tabs[0] is the hub's
active_tab: int
// The widget under the mouse with a tooltip, shown after a short hover.
frame_tip: string
frame_tip_anchor: rl.Rectangle
tip_text: string
tip_anchor: rl.Rectangle
tip_since: f64
// --expand-all: every line opens on each refresh, for screenshots.
expand_all: bool
// --show-tip: the first problem's tooltip shows without a hover, for screenshots.
show_tip: bool
// --run=<name>: runs that project once the list is loaded.
run_at_start: string
// --page=engines: opens on that page once mh is built.
page_at_start: Page
// --dialog=remove: opens the Remove dialog on the first unused dependency.
remove_at_start: bool
// The project Run starts once its engine is installed, by folder.
run_after_install: string
// The cog menu: the project it is open for, "" when closed.
menu_for: string
menu_anchor: rl.Rectangle
menu_fresh: bool
// New and Add: the folder box, which a folder dropped on the window also fills,
// and the template for New, from the engine's templates/. Command: the
// project's command line.
dialog: Dialog
dialog_project: Project
folder_buf: [1024]u8
command_buf: [1024]u8
text_edit: bool
templates: []string
template_index: int
// Input: widgets under an open dialog or menu take none. A click counts when
// the button is pressed and released over the same widget.
input_open := true
press_pos: rl.Vector2
hand_cursor: bool
text_cursor: bool // over the output text, which takes the I-beam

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
	append(&tabs, new_tab("", "Hub"))

	rl.SetTraceLogLevel(.WARNING)
	rl.SetConfigFlags({.WINDOW_RESIZABLE, .WINDOW_HIGHDPI, .MSAA_4X_HINT, .VSYNC_HINT})
	rl.InitWindow(1000, 680, "MoonHug Hub")
	defer rl.CloseWindow()
	rl.SetWindowMinSize(820, 520)
	rl.SetTargetFPS(60)
	// Esc closes a dialog, not the window.
	rl.SetExitKey(.KEY_NULL)

	load_fonts()
	defer for f in fonts do rl.UnloadFont(f)
	defer rl.UnloadFont(icon_font)
	style_raygui()

	// mh first: listing, adding and removing projects run it.
	start_job("", "Building mh", {"odin", "build", "tools/mh", fmt.tprintf("-out:%s", mh_path)}, engine_root, refresh_projects)

	// --screenshot=<png>: saves the window once the first job is done and
	// quits, for checks without a person at the screen.
	screenshot := ""
	for a in os.args[1:] {
		if strings.has_prefix(a, "--screenshot=") do screenshot = a[len("--screenshot="):]
		if a == "--dialog=new" do open_dialog(.New)
		if a == "--dialog=add" do open_dialog(.Add)
		if a == "--dialog=version" do version_at_start = true
		if a == "--dialog=dirty" do dirty_at_start = true
		if a == "--expand-all" do expand_all = true
		if a == "--show-tip" do show_tip = true
		if strings.has_prefix(a, "--run=") do run_at_start = a[len("--run="):]
		if a == "--page=engines" do page_at_start = .Engines
		if a == "--dialog=remove" {
			page_at_start = .Engines
			remove_at_start = true
		}
	}
	frames_idle := 0

	for !rl.WindowShouldClose() {
		poll_jobs()
		poll_versions_fetch()
		if version_at_start && len(projects) > 0 && dialog == .None {
			version_at_start = false
			open_version_dialog(projects[0])
		}
		if dirty_at_start && len(projects) > 0 && dialog == .None {
			dirty_at_start = false
			open_dirty_dialog_preview(projects[0])
		}
		if page_at_start != .Projects && job_of("") == nil {
			set_page(page_at_start)
			page_at_start = .Projects
			if remove_at_start {
				for e in engines.external do if e.kind == "built" && !e.in_use {
					ask_remove(e.name, true)
					break
				}
			}
		}
		if run_at_start != "" && job_of("") == nil {
			for p in projects do if p.name == run_at_start do run_project(p)
			run_at_start = ""
		}
		if rl.IsFileDropped() {
			files := rl.LoadDroppedFiles()
			if files.count > 0 && dialog != .Remove {
				set_folder(string(files.paths[0]))
				if dialog == .None {
					page = .Projects
					open_dialog(.Add)
				}
			}
			rl.UnloadDroppedFiles(files)
		}
		if screenshot != "" {
			frames_idle = frames_idle + 1 if job_of("") == nil else 0
			if frames_idle == 10 {
				rl.TakeScreenshot(strings.clone_to_cstring(screenshot, context.temp_allocator))
				break
			}
		}
		if rl.IsMouseButtonPressed(.LEFT) do press_pos = rl.GetMousePosition()
		hand_cursor = false
		text_cursor = false
		rl.BeginDrawing()
		rl.ClearBackground(GRAY100)
		draw()
		rl.EndDrawing()
		rl.SetMouseCursor(.POINTING_HAND if hand_cursor else .IBEAM if text_cursor else .DEFAULT)
		free_all(context.temp_allocator)
	}
	// Projects still running keep running: the hub only watched them, and
	// their output still goes to their files (log_path).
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

// raygui draws only the text boxes. It takes the palette and the body font.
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
	hub_busy := job_of("") != nil
	input_open = dialog == .None && menu_for == ""
	frame_tip = ""

	// Top bar: the title and the two ways to list a project.
	rl.DrawRectangleRec({0, 0, w, TOP_BAR}, GRAY50)
	rl.DrawRectangleRec({0, TOP_BAR - 1, w, 1}, GRAY300)
	text_at("MoonHug Hub", .Title, {PAD + 4, (TOP_BAR - TEXT_PT[.Title]) / 2}, GRAY900)
	new_rect := rl.Rectangle{w - PAD - 160, (TOP_BAR - BUTTON_H) / 2, 160, BUTTON_H}
	add_rect := rl.Rectangle{new_rect.x - 10 - 160, new_rect.y, 160, BUTTON_H}
	if page == .Projects {
		if button(new_rect, "New project", .Primary, !hub_busy, ICON_ADD) do open_dialog(.New)
		if button(add_rect, "Add existing", .Secondary, !hub_busy, ICON_FOLDER_OPEN) do open_dialog(.Add)
	}

	// The pages at the left edge, then the page over the output tabs.
	draw_rail(h)
	output_h := max(170, (h - TOP_BAR) * 0.32)
	list_top := f32(TOP_BAR + PAD)
	list := rl.Rectangle{RAIL_W + PAD, list_top, w - RAIL_W - 2 * PAD, h - list_top - PAD - output_h - PAD}
	switch page {
	case .Projects: draw_project_list(list, hub_busy)
	case .Engines: draw_engines_page(list, hub_busy)
	}
	draw_output({RAIL_W + PAD, h - PAD - output_h, w - RAIL_W - 2 * PAD, output_h})

	if menu_for != "" do draw_menu(hub_busy)

	// A tooltip shows once the mouse rests on a widget that has one.
	if frame_tip == "" {
		tip_text = ""
	} else if frame_tip != tip_text {
		tip_text = frame_tip
		tip_anchor = frame_tip_anchor
		tip_since = rl.GetTime()
	}
	if tip_text != "" && (show_tip || rl.GetTime() - tip_since > 0.4) do draw_tooltip(tip_text, tip_anchor, w, h)

	if dialog != .None do draw_dialog(w, h, hub_busy)
}

// Gives `r` a tooltip for this frame when the mouse is over it.
tip :: proc(r: rl.Rectangle, text: string) {
	if input_open && rl.CheckCollisionPointRec(rl.GetMousePosition(), r) {
		frame_tip = text
		frame_tip_anchor = r
	}
}

// The error or warning of a project and the text that explains it.
problem_of :: proc(p: Project) -> (Problem, string) {
	switch p.state {
	case "missing":
		return .Error, "The project folder is gone. Remove it from the list, or move the folder back."
	case "no engine":
		if p.pinned != "" do return .Warning, fmt.tprintf("The engine %s is not installed on this machine yet. Run installs it first.", p.pinned)
		return .Error, "The project names no engine version (ProjectSettings/engine.json) and has no engine. Use engine checkout in the cog menu gives it one."
	}
	if !p.imgui {
		return .Warning, "The engine has no imgui library, so the editor build fails. make setup in the project folder builds it, once per machine (Install, Build and Run)."
	}
	if engine_behind(p) {
		return .Warning, fmt.tprintf("The project names the engine %s and its installed engine is at %s. Use pinned engine in the cog menu brings it to %s.", p.pinned, p.engine, p.pinned)
	}
	return .None, ""
}

// The project uses its own install, and it is not at the version the project names.
engine_behind :: proc(p: Project) -> bool {
	if p.pinned == "" || p.engine == "" || p.engine_link != "" do return false
	return !strings.has_prefix(p.pinned, p.engine) && !strings.has_prefix(p.engine, p.pinned)
}

// The column layout of the list, from its left edge and width.
Columns :: struct {
	chevron, icon, name, folder, engine, command, terminal, run, cog: f32,
	name_w, folder_w, engine_w, command_w:                             f32,
}

columns :: proc(x, w: f32) -> Columns {
	c: Columns
	c.chevron = x + 10
	c.icon = c.chevron + 26
	c.name = c.icon + 26
	c.cog = x + w - 8 - ICON_BUTTON
	c.run = c.cog - 2 - ICON_BUTTON
	c.terminal = c.run - 2 - ICON_BUTTON
	c.command_w = 150
	c.command = c.terminal - 12 - c.command_w
	c.engine_w = 110
	c.engine = c.command - 16 - c.engine_w
	rest := c.engine - 16 - c.name
	c.name_w = rest * 0.4
	c.folder = c.name + c.name_w + 16
	c.folder_w = c.engine - 16 - c.folder
	return c
}

// The projects as a table of lines, each expanding to its details.
draw_project_list :: proc(at: rl.Rectangle, hub_busy: bool) {
	rl.DrawRectangleRounded(at, 0.02, 8, GRAY75)
	col := columns(at.x, at.width)
	mouse := rl.GetMousePosition()

	// Header: the column names, and refresh at the right end.
	hy := at.y + (LIST_HEADER - TEXT_PT[.Small]) / 2
	text_at("NAME", .Small, {col.name, hy}, GRAY600)
	text_at("FOLDER", .Small, {col.folder, hy}, GRAY600)
	text_at("ENGINE", .Small, {col.engine, hy}, GRAY600)
	text_at("COMMAND", .Small, {col.command, hy}, GRAY600)
	refresh := rl.Rectangle{col.cog + 2, at.y + 3, 28, 28}
	if button(refresh, "", .Quiet, !hub_busy, ICON_REFRESH) do refresh_projects()
	tip(refresh, "Read the project list again.")
	rl.DrawRectangleRec({at.x, at.y + LIST_HEADER - 1, at.width, 1}, GRAY300)

	body := rl.Rectangle{at.x, at.y + LIST_HEADER, at.width, at.height - LIST_HEADER - 6}
	if len(projects) == 0 {
		text_at("No projects yet. Make one with New project, or list a folder with Add existing.", .Body, {col.name, body.y + 14}, GRAY600)
		return
	}
	content_h: f32
	for p in projects do content_h += PROJECT_ROW + (details_height(p, at.width) if expanded[p.path] else 0)
	if input_open && rl.CheckCollisionPointRec(mouse, body) do list_scroll -= rl.GetMouseWheelMove() * PROJECT_ROW
	list_scroll = clamp(list_scroll, 0, max(0, content_h - body.height))

	rl.BeginScissorMode(i32(body.x), i32(body.y), i32(body.width), i32(body.height))
	defer rl.EndScissorMode()
	y := body.y - list_scroll
	in_body := rl.CheckCollisionPointRec(mouse, body)
	shown_tip := false
	for p in projects {
		is_open := expanded[p.path]
		detail_h := details_height(p, at.width) if is_open else 0
		line := rl.Rectangle{body.x, y, body.width, PROJECT_ROW}
		defer y += PROJECT_ROW + detail_h
		if y > body.y + body.height || y + PROJECT_ROW + detail_h < body.y do continue

		kind, why := problem_of(p)
		running := job_of(p.path) != nil
		mid := y + PROJECT_ROW / 2
		button_y := mid - ICON_BUTTON / 2
		terminal_rect := rl.Rectangle{col.terminal, button_y, ICON_BUTTON, ICON_BUTTON}
		run_rect := rl.Rectangle{col.run, button_y, ICON_BUTTON, ICON_BUTTON}
		cog_rect := rl.Rectangle{col.cog, button_y, ICON_BUTTON, ICON_BUTTON}
		eng_hit := rl.Rectangle{col.engine - 6, mid - 14, col.engine_w + 4, 28}
		over_button := rl.CheckCollisionPointRec(mouse, {col.terminal, button_y, col.cog + ICON_BUTTON - col.terminal, ICON_BUTTON}) || (can_change_engine(p, hub_busy) && rl.CheckCollisionPointRec(mouse, eng_hit))
		pressed_button := rl.CheckCollisionPointRec(press_pos, {col.terminal, button_y, col.cog + ICON_BUTTON - col.terminal, ICON_BUTTON}) || (can_change_engine(p, hub_busy) && rl.CheckCollisionPointRec(press_pos, eng_hit))

		hovered := input_open && in_body && rl.CheckCollisionPointRec(mouse, line)
		if is_open {
			rl.DrawRectangleRec({line.x, y, line.width, PROJECT_ROW + detail_h}, GRAY100)
		} else if hovered {
			rl.DrawRectangleRec(line, GRAY200)
		}
		if running {
			rl.DrawRectangleRec({line.x, y, line.width, PROJECT_ROW + detail_h}, RUNNING_WASH)
			rl.DrawRectangleRec({line.x, y + 4, 3, PROJECT_ROW + detail_h - 8}, BLUE500)
		}
		// A click on the line, not on its buttons, opens or closes it.
		if hovered && !over_button {
			hand_cursor = true
			if rl.IsMouseButtonReleased(.LEFT) && rl.CheckCollisionPointRec(press_pos, line) && !pressed_button {
				set_expanded(p.path, !is_open)
			}
		}

		icon_at(ICON_EXPANDED if is_open else ICON_COLLAPSED, {col.chevron, mid}, GRAY700)
		if kind != .None {
			icon_rect := rl.Rectangle{col.icon - 11, mid - 11, 22, 22}
			icon_at(ICON_ERROR if kind == .Error else ICON_WARNING, {col.icon, mid}, ERROR_COLOR if kind == .Error else WARNING_COLOR)
			if in_body do tip(icon_rect, why)
			if show_tip && !shown_tip {
				frame_tip = why
				frame_tip_anchor = icon_rect
				shown_tip = true
			}
		}
		text_y := mid - TEXT_PT[.Body] * 0.37
		text_at(elide_right(p.name, .Body, col.name_w), .Body, {col.name, text_y}, BLUE600 if running else GRAY900)
		folder := p.path if p.state != "missing" else fmt.tprintf("%s (missing)", p.path)
		text_at(elide_left(folder, .Body, col.folder_w), .Body, {col.folder, text_y}, ERROR_COLOR if kind == .Error else GRAY700)
		engine := p.engine if p.engine != "" else (p.pinned if p.pinned != "" else "none")
		latest_up, has_up := project_has_update(p)
		extra_w := f32(0)
		if p.engine_link != "" do extra_w += ICON_PT + 6
		if has_up do extra_w += ICON_PT + 6
		engine = elide_right(engine, .Body, col.engine_w - extra_w)
		eng_rect := rl.Rectangle{col.engine - 6, mid - 14, min(col.engine_w + 4, measure(engine, .Body) + extra_w + 14), 28}
		can_eng := can_change_engine(p, hub_busy)
		eng_hovered := in_body && can_eng && rl.CheckCollisionPointRec(mouse, eng_rect)
		if eng_hovered {
			rl.DrawRectangleRounded(eng_rect, 0.2, 8, GRAY200)
			hand_cursor = true
			if rl.IsMouseButtonReleased(.LEFT) && rl.CheckCollisionPointRec(press_pos, eng_rect) {
				open_version_dialog(p)
			}
		}
		text_at(engine, .Body, {col.engine, text_y}, GRAY900 if eng_hovered else GRAY700)
		icon_cur_x := col.engine + measure(engine, .Body) + 6
		if p.engine_link != "" {
			link_x := icon_cur_x + ICON_PT / 2
			icon_at(ICON_LINK, {link_x, mid}, GRAY700)
			if in_body do tip({link_x - 11, mid - 11, 22, 22}, fmt.tprintf("The project uses the engine checkout at %s, not its own install of %s.", p.engine_link, p.pinned if p.pinned != "" else "a version"))
			icon_cur_x += ICON_PT + 6
		}
		if has_up {
			up_x := icon_cur_x + ICON_PT / 2
			icon_at(ICON_UPGRADE, {up_x, mid}, BLUE600)
			if in_body do tip({up_x - 11, mid - 11, 22, 22}, fmt.tprintf("%s is available. Click to change engine version.", latest_up))
		} else if eng_hovered && p.engine_link == "" {
			tip(eng_rect, "Click to change engine version.")
		}
		text_at(elide_right(command_of(p), .Body, col.command_w), .Body, {col.command, text_y}, GRAY800)

		if toggle(terminal_rect, ICON_TERMINAL, p.terminal) do set_project(p, {"--terminal=off" if p.terminal else "--terminal=on"})
		if in_body do tip(terminal_rect, "Run opens an external terminal. Click to show the output in a tab instead." if p.terminal else "Run shows the output in a tab. Click to open an external terminal instead.")
		if running {
			if button(run_rect, "", .Quiet, true, ICON_STOP) do stop_project(p)
			if in_body do tip(run_rect, "Stop the command and everything it started.")
		} else {
			if button(run_rect, "", .Quiet, kind != .Error, ICON_PLAY) do run_project(p)
			if in_body do tip(run_rect, fmt.tprintf("Run %s in the project folder.", command_of(p)))
		}
		if button(cog_rect, "", .Quiet, true, ICON_SETTINGS) do open_menu(p.path, cog_rect)
		rl.DrawRectangleRec({line.x + 8, y + PROJECT_ROW + detail_h - 1, line.width - 16, 1}, GRAY300)

		if is_open do draw_details(p, kind, why, {col.name, y + PROJECT_ROW, line.width - (col.name - line.x) - 24, detail_h}, hub_busy)
	}
}

// The height of an expanded line's details: the folder, the engine, the
// command, and the problem's text when there is one. The actions are on the
// line and in its cog menu.
details_height :: proc(p: Project, list_w: f32) -> f32 {
	h := f32(3 * DETAIL_LINE + 10)
	if kind, why := problem_of(p); kind != .None {
		h += f32(len(wrap(why, .Body, list_w - 120))) * DETAIL_LINE + 6
	}
	return h + 8
}

// An expanded line: plain text, no columns.
draw_details :: proc(p: Project, kind: Problem, why: string, at: rl.Rectangle, hub_busy: bool) {
	y := at.y
	KEY_W :: 80
	value_w := at.width - KEY_W
	detail :: proc(x, y, value_w: f32, key, value: string) {
		text_at(key, .Small, {x, y + 2}, GRAY600)
		text_at(elide_left(value, .Body, value_w), .Body, {x + KEY_W, y}, GRAY800)
	}
	detail(at.x, y, value_w, "Folder", p.path)
	y += DETAIL_LINE
	engine := "none"
	switch {
	case p.engine == "" && p.pinned != "":
		engine = fmt.tprintf("%s, not installed", p.pinned)
	case p.engine_link != "":
		engine = fmt.tprintf("%s, the checkout at %s", p.engine, p.engine_link)
		if p.pinned != "" do engine = fmt.tprintf("%s (the project names %s)", engine, p.pinned)
	case p.engine != "":
		engine = fmt.tprintf("%s, its own install", p.engine)
	}
	detail(at.x, y, value_w, "Engine", engine)
	y += DETAIL_LINE
	runs_in := "in an external terminal" if p.terminal else "in its output tab"
	detail(at.x, y, value_w, "Command", fmt.tprintf("%s, %s", command_of(p), runs_in))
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
}

// The system's file manager on the project folder.
SHOW_FOLDER_LABEL :: "Show in Finder" when ODIN_OS == .Darwin else "Show in Explorer" when ODIN_OS == .Windows else "Open folder"

show_folder :: proc(p: Project) {
	// The project's own tab takes the error, so this is not open_folder.
	opener := "open" when ODIN_OS == .Darwin else "explorer" when ODIN_OS == .Windows else "xdg-open"
	// explorer exits with 1 even when it opens the folder, so only a failed
	// start is an error.
	_, _, _, err := os.process_exec({command = {opener, p.path}}, context.temp_allocator)
	if err != nil {
		append_log(tab_for(p.path, p.name), fmt.tprintf("hub: cannot run %s: %v\n", opener, err))
	}
}

// An icon button that stays lit while `on`. True on a click.
toggle :: proc(r: rl.Rectangle, icon: rune, on: bool) -> bool {
	mouse := rl.GetMousePosition()
	hovered := input_open && rl.CheckCollisionPointRec(mouse, r)
	held := hovered && rl.IsMouseButtonDown(.LEFT) && rl.CheckCollisionPointRec(press_pos, r)
	if held {
		rl.DrawRectangleRounded(r, 0.25, 8, GRAY300)
	} else if hovered {
		rl.DrawRectangleRounded(r, 0.25, 8, GRAY200)
	}
	ink := BLUE600 if on else (GRAY800 if hovered else GRAY600)
	icon_at(icon, {r.x + r.width / 2, r.y + r.height / 2}, ink)
	if hovered do hand_cursor = true
	return hovered && rl.IsMouseButtonReleased(.LEFT) && rl.CheckCollisionPointRec(press_pos, r)
}

open_menu :: proc(path: string, anchor: rl.Rectangle) {
	delete(menu_for)
	menu_for = strings.clone(path)
	menu_anchor = anchor
	menu_fresh = true
}

close_menu :: proc() {
	delete(menu_for)
	menu_for = ""
}

// The cog menu under its button.
draw_menu :: proc(hub_busy: bool) {
	p, found := project_of(menu_for)
	if !found {
		close_menu()
		return
	}
	input_open = true
	Item :: struct {
		label:   string,
		icon:    rune,
		enabled: bool,
	}
	items := [?]Item {
		{SHOW_FOLDER_LABEL, ICON_FOLDER_OPEN, p.state != "missing"},
		{"Change command...", ICON_EDIT, true},
		{"Change engine version...", ICON_UPGRADE, can_change_engine(p, hub_busy)},
		{"Use engine checkout...", ICON_LINK, can_change_engine(p, hub_busy)},
		{"Use pinned engine", ICON_REFRESH, can_change_engine(p, hub_busy) && p.pinned != "" && (p.engine_link != "" || p.engine == "" || engine_behind(p))},
		{"Remove from list", ICON_REMOVE, can_remove(p, hub_busy)},
	}
	box := rl.Rectangle{menu_anchor.x + menu_anchor.width - MENU_W, menu_anchor.y + menu_anchor.height + 4, MENU_W, f32(len(items)) * MENU_ITEM + 8}
	if box.y + box.height > f32(rl.GetScreenHeight()) - PAD do box.y = menu_anchor.y - 4 - box.height
	rl.DrawRectangleRounded(box, 0.08, 8, GRAY100)
	rl.DrawRectangleRoundedLinesEx(box, 0.08, 8, 1, GRAY400)
	mouse := rl.GetMousePosition()
	chosen := -1
	for item, i in items {
		r := rl.Rectangle{box.x + 4, box.y + 4 + f32(i) * MENU_ITEM, box.width - 8, MENU_ITEM}
		hovered := item.enabled && rl.CheckCollisionPointRec(mouse, r)
		if hovered {
			rl.DrawRectangleRounded(r, 0.2, 8, GRAY300)
			hand_cursor = true
			if rl.IsMouseButtonReleased(.LEFT) && rl.CheckCollisionPointRec(press_pos, r) do chosen = i
		}
		ink := GRAY900 if hovered else (GRAY800 if item.enabled else GRAY500)
		icon_at(item.icon, {r.x + 18, r.y + r.height / 2}, ink)
		text_at(item.label, .Body, {r.x + 36, r.y + r.height / 2 - TEXT_PT[.Body] * 0.37 - 4}, ink)
	}
	// The click that opened the menu ends on the cog, not outside it.
	outside := !menu_fresh && rl.IsMouseButtonReleased(.LEFT) && !rl.CheckCollisionPointRec(press_pos, box)
	menu_fresh = false
	switch chosen {
	case 0:
		close_menu()
		show_folder(p)
	case 1:
		close_menu()
		open_command_dialog(p)
	case 2:
		close_menu()
		open_version_dialog(p)
	case 3:
		close_menu()
		open_engine_dialog(p)
	case 4:
		close_menu()
		request_use_pinned(p)
	case 5:
		close_menu()
		remove_project(p)
	case:
		if outside || rl.IsKeyPressed(.ESCAPE) do close_menu()
	}
	input_open = false
}

// A small box under the anchor, kept inside the window.
draw_tooltip :: proc(text: string, anchor: rl.Rectangle, w, h: f32) {
	lines := wrap(text, .Body, TIP_WIDTH - 24)
	// As wide as its longest line: a folder is one word and does not wrap.
	width := f32(0)
	for line in lines do width = max(width, measure(line, .Body) + 24)
	box := rl.Rectangle{anchor.x, anchor.y + anchor.height + 6, width, f32(len(lines)) * 20 + 18}
	box.x = clamp(box.x, PAD, w - PAD - box.width)
	if box.y + box.height > h - PAD do box.y = anchor.y - 6 - box.height
	rl.DrawRectangleRounded(box, 0.08, 8, GRAY50)
	rl.DrawRectangleRoundedLinesEx(box, 0.08, 8, 1, GRAY400)
	for line, i in lines do text_at(line, .Body, {box.x + 12, box.y + 9 + f32(i) * 20}, GRAY800)
}

// The output tabs: the hub's own commands, then one per project that ran.
draw_output :: proc(at: rl.Rectangle) {
	HEADER :: 32
	active_tab = clamp(active_tab, 0, len(tabs) - 1)
	mouse := rl.GetMousePosition()
	x := at.x
	close_index := -1
	for t, i in tabs {
		running := job_of(t.key) != nil
		label_w := measure(t.title, .Small)
		closable := i > 0 && !running
		tab_w := label_w + 24 + (14 if running else 0) + (18 if closable else 0)
		r := rl.Rectangle{x, at.y, tab_w, HEADER - 4}
		hovered := input_open && rl.CheckCollisionPointRec(mouse, r)
		if i == active_tab {
			rl.DrawRectangleRounded(r, 0.25, 8, GRAY300)
		} else if hovered {
			rl.DrawRectangleRounded(r, 0.25, 8, GRAY200)
		}
		tx := x + 12
		if running {
			rl.DrawCircleV({tx + 3, r.y + r.height / 2}, 3.5, BLUE500)
			tx += 14
		}
		text_at(t.title, .Small, {tx, r.y + (r.height - TEXT_PT[.Small]) / 2}, GRAY900 if i == active_tab else GRAY700)
		close_rect := rl.Rectangle{tx + label_w + 2, r.y + (r.height - 18) / 2, 18, 18}
		over_close := closable && rl.CheckCollisionPointRec(mouse, close_rect)
		if closable && (hovered || i == active_tab) {
			rl.DrawTextCodepoint(icon_font, ICON_CLOSE, {close_rect.x + 2, close_rect.y + 2}, 14, GRAY900 if over_close else GRAY600)
		}
		if hovered {
			hand_cursor = true
			if rl.IsMouseButtonReleased(.LEFT) && rl.CheckCollisionPointRec(press_pos, r) {
				if over_close do close_index = i
				else do active_tab = i
			}
		}
		x += tab_w + 4
	}
	if close_index > 0 do close_tab(close_index)

	t := tabs[active_tab]
	status_w := measure(t.status, .Small)
	if x + 16 < at.x + at.width - status_w {
		text_at(t.status, .Small, {at.x + at.width - status_w - 2, at.y + (HEADER - 4 - TEXT_PT[.Small]) / 2}, BLUE600 if job_of(t.key) != nil else GRAY700)
	}
	body := rl.Rectangle{at.x, at.y + HEADER, at.width, at.height - HEADER}
	rl.DrawRectangleRounded(body, 0.02, 8, GRAY50)

	lines := log_lines(t)
	line_h := TEXT_PT[.Small] + 6
	visible := int((body.height - 16) / line_h)
	max_scroll := f32(max(0, len(lines) - visible))
	over_body := input_open && rl.CheckCollisionPointRec(mouse, body)
	if over_body {
		t.scroll += rl.GetMouseWheelMove() * 3
		text_cursor = true
	}
	// A drag past the top or bottom edge scrolls on.
	if t.selecting {
		if mouse.y < body.y do t.scroll += 1
		if mouse.y > body.y + body.height do t.scroll -= 1
	}
	t.scroll = clamp(t.scroll, 0, max_scroll)
	last := len(lines) - int(t.scroll)
	first := max(0, last - visible)
	text_x := body.x + 12
	text_y := body.y + 8

	// Selecting: press in the text, drag, release. Cmd+C (Ctrl+C) copies,
	// Cmd+A (Ctrl+A) selects the whole tab.
	if len(lines) > 0 {
		hit :: proc(lines: []string, first: int, text_x, text_y, line_h: f32, mouse: rl.Vector2) -> [2]int {
			li := clamp(first + int(floor_f32((mouse.y - text_y) / line_h)), 0, len(lines) - 1)
			line := lines[li]
			x := mouse.x - text_x
			col := len(line)
			for i in 0 ..< len(line) {
				// The byte whose middle is past the mouse.
				if measure(line[:i], .Small) + measure(line[i:i + 1], .Small) / 2 > x {
					col = i
					break
				}
			}
			return {li, col}
		}
		if over_body && rl.IsMouseButtonPressed(.LEFT) {
			at := hit(lines, first, text_x, text_y, line_h, mouse)
			t.sel_anchor, t.sel_end = at, at
			t.selecting = true
		}
		if t.selecting {
			if rl.IsMouseButtonDown(.LEFT) {
				t.sel_end = hit(lines, first, text_x, text_y, line_h, mouse)
			} else {
				t.selecting = false
			}
		}
		command_key := rl.IsKeyDown(.LEFT_SUPER) || rl.IsKeyDown(.RIGHT_SUPER) || rl.IsKeyDown(.LEFT_CONTROL) || rl.IsKeyDown(.RIGHT_CONTROL)
		if input_open && command_key && rl.IsKeyPressed(.A) {
			t.sel_anchor = {0, 0}
			t.sel_end = {len(lines) - 1, len(lines[len(lines) - 1])}
		}
		if input_open && command_key && rl.IsKeyPressed(.C) && t.sel_anchor != t.sel_end {
			rl.SetClipboardText(strings.clone_to_cstring(selected_text(t, lines), context.temp_allocator))
		}
	}

	rl.BeginScissorMode(i32(body.x), i32(body.y), i32(body.width), i32(body.height))
	from, to := selection_range(t)
	for i in max(first, from[0]) ..= min(last - 1, to[0]) {
		if from == to do break
		line := lines[i]
		start := from[1] if i == from[0] else 0
		end := to[1] if i == to[0] else len(line)
		start = min(start, len(line))
		end = min(end, len(line))
		x0 := text_x + measure(line[:start], .Small)
		x1 := text_x + measure(line[:end], .Small)
		// A selected line break shows as a little space after the line.
		if i != to[0] do x1 += 6
		rl.DrawRectangleRec({x0, text_y + f32(i - first) * line_h - 2, x1 - x0, line_h}, SELECTION)
	}
	for i in first ..< last {
		col := GRAY700
		if strings.has_prefix(lines[i], "> ") do col = GRAY900
		if strings.has_prefix(lines[i], "hub: ") do col = BLUE600
		text_at(lines[i], .Small, {text_x, text_y + f32(i - first) * line_h}, col)
	}
	rl.EndScissorMode()
}

// The selection's ends in reading order.
selection_range :: proc(t: ^Tab) -> (from, to: [2]int) {
	a, b := t.sel_anchor, t.sel_end
	if b[0] < a[0] || (b[0] == a[0] && b[1] < a[1]) do a, b = b, a
	return a, b
}

// The selected text, lines joined with newlines. Temp.
selected_text :: proc(t: ^Tab, lines: []string) -> string {
	from, to := selection_range(t)
	if from[0] >= len(lines) do return ""
	to[0] = min(to[0], len(lines) - 1)
	b := strings.builder_make(context.temp_allocator)
	for i in from[0] ..= to[0] {
		line := lines[i]
		start := min(from[1] if i == from[0] else 0, len(line))
		end := min(to[1] if i == to[0] else len(line), len(line))
		strings.write_string(&b, line[start:end])
		if i != to[0] do strings.write_byte(&b, '\n')
	}
	return strings.to_string(b)
}

floor_f32 :: proc(x: f32) -> f32 {
	i := f32(int(x))
	return i - 1 if i > x else i
}

open_dialog :: proc(d: Dialog) {
	dialog = d
	text_edit = true
}

open_command_dialog :: proc(p: Project) {
	free_project(dialog_project)
	dialog_project = clone_project(p)
	command_buf = {}
	copy(command_buf[:len(command_buf) - 1], command_of(p))
	open_dialog(.Command)
}

// Asks for the engine checkout a project uses, the hub's own engine first.
open_engine_dialog :: proc(p: Project) {
	free_project(dialog_project)
	dialog_project = clone_project(p)
	set_folder(p.engine_link if p.engine_link != "" else engine_root)
	open_dialog(.Engine)
}

// New, Add, Command or Engine over a scrim.
draw_dialog :: proc(w, h: f32, hub_busy: bool) {
	input_open = true
	rl.DrawRectangleRec({0, 0, w, h}, SCRIM)
	dh := f32(230)
	if dialog == .New do dh = 300
	if dialog == .Version do dh = 436
	if dialog == .Dirty_Engine do dh = 408
	box := rl.Rectangle{(w - 560) / 2, (h - dh) / 2, 560, dh}
	rl.DrawRectangleRounded(box, 0.04, 8, GRAY100)
	rl.DrawRectangleRoundedLinesEx(box, 0.04, 8, 1, GRAY300)
	x := box.x + 24
	y := box.y + 22
	inner := box.width - 48
	title: string
	switch dialog {
	case .New: title = "New project"
	case .Add: title = "Add an existing project"
	case .Command: title = fmt.tprintf("Command for %s", dialog_project.name)
	case .Engine: title = fmt.tprintf("Engine checkout for %s", dialog_project.name)
	case .Version: title = fmt.tprintf("Engine version for %s", dialog_project.name)
	case .Dirty_Engine: title = "Engine has uncommitted changes"
	case .Remove: title = "Remove from the engine store"
	case .None:
	}
	title_w := inner - 166 if dialog == .Version else inner
	text_at(elide_right(title, .Title, title_w), .Title, {x, y}, GRAY900)
	y += 42

	if dialog == .Version {
		draw_version_dialog_body(box, x, y, inner, hub_busy)
	} else if dialog == .Dirty_Engine {
		draw_dirty_engine_dialog_body(x, y, inner)
	} else if dialog == .Remove {
		text_at(elide_right(remove_name, .Body, inner), .Body, {x, y}, GRAY900)
		y += 32
		note := "A built dependency. The next engine that needs it builds it again, which can take minutes and a download." if remove_external else "An engine installed for a project. The project installs it again on its next run."
		for line in wrap(note, .Body, inner) {
			text_at(line, .Body, {x, y}, GRAY700)
			y += DETAIL_LINE
		}
	} else if dialog == .Command {
		text_at("Command", .Small, {x, y}, GRAY600)
		y += 20
		if rl.GuiTextBox({x, y, inner, 38}, cstring(&command_buf[0]), len(command_buf), text_edit) do text_edit = !text_edit
		y += 38 + 8
		text_at(fmt.tprintf("A shell line, run in the project folder. Empty is %s.", DEFAULT_COMMAND), .Small, {x, y}, GRAY600)
	} else {
		text_at("Folder", .Small, {x, y}, GRAY600)
		y += 20
		if rl.GuiTextBox({x, y, inner, 38}, cstring(&folder_buf[0]), len(folder_buf), text_edit) do text_edit = !text_edit
		y += 38 + 8
		hint := "Drop a folder on the window to fill the box."
		if dialog == .Engine do hint = "An engine checkout on this machine, for engine work. Use pinned engine goes back."
		text_at(hint, .Small, {x, y}, GRAY600)
		y += 30
	}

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
	ok_label := "Save"
	ok_enabled := true
	ok_kind := Button_Kind.Primary
	ok_w := f32(110)
	allow_enter := true
	switch dialog {
	case .New:
		ok_label = "Create"
		ok_enabled = !hub_busy && folder != "" && len(templates) > 0
	case .Add:
		ok_label = "Add"
		ok_enabled = !hub_busy && folder != ""
	case .Engine:
		ok_label = "Use"
		ok_enabled = folder != "" && can_change_engine(dialog_project, hub_busy)
	case .Version:
		ver := version_text()
		ok_label = "Update" if ver != "" && ver == latest_engine_version() && dialog_project.pinned != ver else "Switch"
		ok_enabled = ver != "" && can_change_engine(dialog_project, hub_busy)
	case .Dirty_Engine:
		ok_label = "Discard all"
		ok_enabled = can_change_engine(dialog_project, hub_busy)
		ok_kind = .Danger
		ok_w = 128
		allow_enter = false
	case .Remove:
		ok_label = "Remove"
		ok_enabled = !hub_busy
	case .Command, .None:
	}
	ok := rl.Rectangle{box.x + box.width - 24 - ok_w, box.y + box.height - 22 - BUTTON_H, ok_w, BUTTON_H}
	cancel := rl.Rectangle{ok.x - 10 - 110, ok.y, 110, BUTTON_H}
	confirmed := button(ok, ok_label, ok_kind, ok_enabled) || (allow_enter && ok_enabled && rl.IsKeyPressed(.ENTER))
	if button(cancel, "Cancel", .Secondary, true) || rl.IsKeyPressed(.ESCAPE) {
		dialog = .None
		return
	}
	if confirmed {
		switch dialog {
		case .New:
			start_job("", fmt.tprintf("Making %s", folder), {mh_path, "projects-new", folder, fmt.tprintf("--template=%s", templates[template_index])}, engine_root, refresh_projects)
			active_tab = 0
		case .Add:
			start_job("", fmt.tprintf("Adding %s", folder), {mh_path, "projects-add", folder}, engine_root, refresh_projects)
			active_tab = 0
		case .Command:
			command := strings.trim_space(string(cstring(&command_buf[0])))
			set_project(dialog_project, {fmt.tprintf("--command=%s", command)})
		case .Engine:
			use_engine(dialog_project, folder)
		case .Version:
			if request_engine_version(dialog_project, version_text()) do return
		case .Dirty_Engine:
			confirm_discard_engine()
		case .Remove:
			remove_confirmed()
		case .None:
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
	case .Danger:
		fill = rl.Color{165, 25, 25, 255} if held else rl.Color{230, 52, 52, 255} if hovered else ERROR_COLOR
		ink = GRAY900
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

// An icon centered on `center`.
icon_at :: proc(icon: rune, center: rl.Vector2, col: rl.Color) {
	rl.DrawTextCodepoint(icon_font, icon, {f32(int(center.x - ICON_PT / 2 + 0.5)), f32(int(center.y - ICON_PT / 2 + 0.5))}, ICON_PT, col)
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

// Projects.

project_of :: proc(path: string) -> (Project, bool) {
	for p in projects do if p.path == path do return p, true
	return {}, false
}

clone_project :: proc(p: Project) -> Project {
	return {
		name = strings.clone(p.name), path = strings.clone(p.path), state = strings.clone(p.state),
		engine = strings.clone(p.engine), pinned = strings.clone(p.pinned), engine_link = strings.clone(p.engine_link),
		imgui = p.imgui, command = strings.clone(p.command), terminal = p.terminal,
	}
}

free_project :: proc(p: Project) {
	delete(p.name); delete(p.path); delete(p.state); delete(p.engine); delete(p.pinned); delete(p.engine_link); delete(p.command)
}

command_of :: proc(p: Project) -> string {
	return p.command if p.command != "" else DEFAULT_COMMAND
}

// Changes how a project runs with mh projects-config, which keeps it in mh's project
// list, then reads the list again. Quick, so it runs on the main thread.
set_project :: proc(p: Project, flags: []string) {
	command := make([dynamic]string, context.temp_allocator)
	append(&command, mh_path, "projects-config", p.path)
	append(&command, ..flags)
	state, _, errout, err := os.process_exec({command = command[:], working_dir = engine_root}, context.temp_allocator)
	if err != nil || state.exit_code != 0 {
		append_log(tabs[0], fmt.tprintf("hub: mh projects-config failed: %v %s\n", err, string(errout)))
		active_tab = 0
		return
	}
	refresh_projects()
}

set_expanded :: proc(path: string, open: bool) {
	if open {
		if path not_in expanded do expanded[strings.clone(path)] = true
		return
	}
	for k in expanded do if k == path {
		delete_key(&expanded, path)
		delete(k)
		return
	}
}

// A project's engine changes only while nothing of it runs.
can_change_engine :: proc(p: Project, hub_busy: bool) -> bool {
	return !hub_busy && p.state != "missing" && job_of(p.path) == nil
}

// Points the project at an engine checkout, or with "" at its own install of
// the version it names, installed when missing (mh projects-config --engine).
use_engine :: proc(p: Project, checkout: string) {
	what := fmt.tprintf("--engine=%s", checkout if checkout != "" else "pinned")
	title := fmt.tprintf("Engine of %s: %s", p.name, checkout if checkout != "" else "the pinned version")
	start_job("", title, {mh_path, "projects-config", p.path, what}, engine_root, refresh_projects)
	active_tab = 0
}

can_remove :: proc(p: Project, hub_busy: bool) -> bool {
	return !hub_busy && job_of(p.path) == nil
}

remove_project :: proc(p: Project) {
	start_job("", fmt.tprintf("Removing %s", p.name), {mh_path, "projects-remove", p.path}, engine_root, refresh_projects)
	active_tab = 0
}

// Runs the project's command in its folder: in its output tab, or in an
// external terminal the hub does not watch.
run_project :: proc(p: Project) {
	command := command_of(p)
	t := tab_for(p.path, p.name)
	// No engine yet, as after a clone: install the version the project names,
	// then run. The install is the hub's own job, so Run waits for it.
	if p.state == "no engine" && p.pinned != "" {
		if job_of("") != nil do return
		delete(run_after_install)
		run_after_install = strings.clone(p.path)
		start_job("", fmt.tprintf("Installing the engine %s for %s", p.pinned, p.name), {mh_path, "projects-config", p.path, "--engine=pinned"}, engine_root, proc() {
			refresh_projects()
			path := run_after_install
			run_after_install = ""
			defer delete(path)
			if installed, found := project_of(path); found && installed.state != "no engine" do run_project(installed)
		})
		return
	}
	if p.terminal {
		open_terminal(t, p.path, command)
		return
	}
	shell := []string{"cmd", "/c", command} when ODIN_OS == .Windows else []string{"sh", "-c", command}
	start_job(p.path, fmt.tprintf("Running %s", command), shell, p.path, nil, command)
}

// Stops a project's command and every process it started: make, mh and the
// editor run as its children.
stop_project :: proc(p: Project) {
	j := job_of(p.path)
	if j == nil do return
	j.stopped = true
	when ODIN_OS == .Windows {
		_, _, _, _ = os.process_exec({command = {"taskkill", "/T", "/F", "/PID", fmt.tprint(j.process.pid)}}, context.temp_allocator)
	} else {
		pids := make([dynamic]string, context.temp_allocator)
		collect_tree(j.process.pid, &pids)
		command := make([dynamic]string, context.temp_allocator)
		append(&command, "kill", "-TERM")
		append(&command, ..pids[:])
		_, _, _, _ = os.process_exec({command = command[:]}, context.temp_allocator)
	}
}

// `pid` and its descendants, children first, from pgrep.
collect_tree :: proc(pid: int, out: ^[dynamic]string) {
	_, stdout, _, err := os.process_exec({command = {"pgrep", "-P", fmt.tprint(pid)}}, context.temp_allocator)
	if err == nil {
		for line in strings.split_lines(strings.trim_space(string(stdout)), context.temp_allocator) {
			child := strings.trim_space(line)
			if child == "" do continue
			n, _ := strconv_int(child)
			collect_tree(n, out)
		}
	}
	append(out, fmt.tprint(pid))
}

strconv_int :: proc(s: string) -> (int, bool) {
	n := 0
	for ch in s {
		if ch < '0' || ch > '9' do return 0, false
		n = n * 10 + int(ch - '0')
	}
	return n, true
}

// Opens the system terminal in `folder`, running `command`.
open_terminal :: proc(t: ^Tab, folder, command: string) {
	append_log(t, fmt.tprintf("> %s (in an external terminal)\n", command))
	err: os.Error
	when ODIN_OS == .Darwin {
		// Terminal.app runs the line. The line is quoted for
		// the shell, then for AppleScript.
		line := fmt.tprintf("cd %s && %s", shell_quote(folder), command)
		line, _ = strings.replace_all(line, "\\", "\\\\", context.temp_allocator)
		line, _ = strings.replace_all(line, "\"", "\\\"", context.temp_allocator)
		state: os.Process_State
		stderr: []u8
		// Terminal opens a window when it starts. A command sent to a Terminal
		// that was not running goes into that window, not a second one.
		script := []string {
			"osascript",
			"-e", "set was_running to application \"Terminal\" is running",
			"-e", "tell application \"Terminal\"",
			"-e", "if was_running then",
			"-e", fmt.tprintf("do script \"%s\"", line),
			"-e", "else",
			"-e", fmt.tprintf("do script \"%s\" in window 1", line),
			"-e", "end if",
			"-e", "activate",
			"-e", "end tell",
		}
		state, _, stderr, err = os.process_exec({command = script}, context.temp_allocator)
		if err == nil && state.exit_code != 0 {
			append_log(t, fmt.tprintf("hub: osascript failed: %s\n", string(stderr)))
			return
		}
	} else when ODIN_OS == .Windows {
		_, _, _, err = os.process_exec({command = {"cmd", "/c", "start", "", "cmd", "/k", command}, working_dir = folder}, context.temp_allocator)
	} else {
		_, err = os.process_start({command = {"x-terminal-emulator", "-e", "sh", "-c", command}, working_dir = folder})
	}
	if err != nil do append_log(t, fmt.tprintf("hub: cannot open a terminal: %v\n", err))
}

// `s` in single quotes for sh. Temp.
shell_quote :: proc(s: string) -> string {
	escaped, _ := strings.replace_all(s, "'", "'\\''", context.temp_allocator)
	return strings.concatenate({"'", escaped, "'"}, context.temp_allocator)
}

// Output tabs and jobs.

new_tab :: proc(key, title: string) -> ^Tab {
	t := new(Tab)
	t.key = strings.clone(key)
	t.title = strings.clone(title)
	return t
}

// The tab of `key`, made when missing, and brought to the front.
tab_for :: proc(key, title: string) -> ^Tab {
	for t, i in tabs do if t.key == key {
		active_tab = i
		return t
	}
	append(&tabs, new_tab(key, title))
	active_tab = len(tabs) - 1
	return tabs[active_tab]
}

tab_of :: proc(key: string) -> ^Tab {
	for t in tabs do if t.key == key do return t
	return nil
}

close_tab :: proc(i: int) {
	t := tabs[i]
	delete(t.key); delete(t.title); delete(t.log); delete(t.status)
	free(t)
	ordered_remove(&tabs, i)
	if active_tab >= i do active_tab = max(0, active_tab - 1)
}

job_of :: proc(key: string) -> ^Job {
	for j in jobs do if j.key == key do return j
	return nil
}

// The tab's log and its running job's output so far, as lines. Temp.
log_lines :: proc(t: ^Tab) -> []string {
	text := string(t.log[:])
	if j := job_of(t.key); j != nil {
		sync.mutex_lock(&j.mutex)
		text = strings.concatenate({text, string(j.output[:])}, context.temp_allocator)
		sync.mutex_unlock(&j.mutex)
	}
	text, _ = strings.replace_all(text, "\t", "    ", context.temp_allocator)
	lines := strings.split_lines(strings.trim_right(text, "\n"), context.temp_allocator)
	if len(lines) > MAX_LINES do lines = lines[len(lines) - MAX_LINES:]
	return lines
}

// Starts `command` in `folder`, its output into the tab of `key`. One job per
// key: the hub's own commands share "", each project has its own.
// The log shows `shown` for the command when it is given.
start_job :: proc(key, title: string, command: []string, folder: string, on_success: proc(), shown := "") {
	assert(job_of(key) == nil, "a job of this tab is already running")
	t := tab_of(key)
	assert(t != nil, "a job needs its tab")
	path := log_path(key, t.title)
	{
		context.allocator = context.temp_allocator
		_ = os.make_directory_all(filepath.dir(path))
	}
	// Appends, so the command and everything it starts write at the end. The
	// reader has its own handle, and so its own place in the file.
	w, werr := os.open(path, {.Write, .Create, .Trunc, .Append}, os.Permissions_Default_File)
	if werr != nil {
		append_log(t, fmt.tprintf("hub: cannot write %s: %v\n", path, werr))
		return
	}
	r, rerr := os.open(path)
	if rerr != nil {
		os.close(w)
		append_log(t, fmt.tprintf("hub: cannot read %s: %v\n", path, rerr))
		return
	}
	cmd := make([]string, len(command))
	for s, i in command do cmd[i] = strings.clone(s)
	append_log(t, fmt.tprintf("> %s\n", shown if shown != "" else strings.join(command, " ", context.temp_allocator)))
	process, err := os.process_start({command = cmd, working_dir = folder, stdout = w, stderr = w})
	os.close(w)
	if err != nil {
		os.close(r)
		append_log(t, fmt.tprintf("hub: cannot start %s: %v\n", command[0], err))
		return
	}
	j := new(Job)
	j.key = strings.clone(key)
	j.title = strings.clone(title)
	j.process = process
	j.reader = r
	j.on_success = on_success
	set_status(t, j.title)
	j.thread = thread.create_and_start_with_poly_data(j, read_job)
	append(&jobs, j)
}

// The reader thread: follows the output file until the command ends, then
// reads what is left and keeps the exit code.
read_job :: proc(j: ^Job) {
	drain :: proc(j: ^Job) {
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
	}
	state: os.Process_State
	for {
		drain(j)
		err: os.Error
		state, err = os.process_wait(j.process, 50 * time.Millisecond)
		if err != .Timeout do break
	}
	drain(j)
	sync.mutex_lock(&j.mutex)
	j.exit_code = state.exit_code
	j.done = true
	sync.mutex_unlock(&j.mutex)
}

// The file a tab's running command writes: builds/tools/hub-logs/<title>-<hash
// of the key>.log in the hub's engine, one per tab, started again by each run.
// It keeps filling when the hub closes before the command ends. Temp.
log_path :: proc(key, title: string) -> string {
	name := strings.builder_make(context.temp_allocator)
	for r in title {
		switch r {
		case 'a' ..= 'z', 'A' ..= 'Z', '0' ..= '9', '-', '_', '.':
			strings.write_rune(&name, r)
		case:
			strings.write_byte(&name, '_')
		}
	}
	return fmt.tprintf("%s/%s/%s-%08x.log", engine_root, LOGS_DIR, strings.to_string(name), hash.fnv32a(transmute([]u8)key))
}

// On the main thread: a finished job's output moves to its tab's log, and its
// success action runs.
poll_jobs :: proc() {
	for i := len(jobs) - 1; i >= 0; i -= 1 {
		j := jobs[i]
		sync.mutex_lock(&j.mutex)
		done := j.done
		sync.mutex_unlock(&j.mutex)
		if !done do continue
		thread.join(j.thread)
		thread.destroy(j.thread)
		os.close(j.reader)
		ordered_remove(&jobs, i)
		t := tab_of(j.key)
		if t != nil {
			append(&t.log, ..j.output[:])
			if j.stopped {
				set_status(t, fmt.tprintf("%s: stopped", j.title))
				append_log(t, "hub: stopped\n")
			} else if j.exit_code == 0 {
				set_status(t, fmt.tprintf("%s: done", j.title))
			} else {
				set_status(t, fmt.tprintf("%s: failed with exit code %d", j.title, j.exit_code))
				append_log(t, fmt.tprintf("hub: %s failed with exit code %d\n", j.title, j.exit_code))
			}
		}
		if j.exit_code == 0 && !j.stopped && j.on_success != nil do j.on_success()
		delete(j.output); delete(j.key); delete(j.title)
		free(j)
	}
}

// A tab's status owns its text.
set_status :: proc(t: ^Tab, s: string) {
	delete(t.status)
	t.status = strings.clone(s)
}

append_log :: proc(t: ^Tab, s: string) {
	append(&t.log, ..transmute([]u8)s)
}

// The list from `mh projects --json`. Quick, so it runs on the main thread.
refresh_projects :: proc() {
	hub := tabs[0]
	state, out, errout, err := os.process_exec({command = {mh_path, "projects", "--json"}, working_dir = engine_root}, context.temp_allocator)
	if err != nil || state.exit_code != 0 {
		append_log(hub, fmt.tprintf("hub: mh projects failed: %v %s\n", err, string(errout)))
		return
	}
	fresh: [dynamic]Project
	if uerr := json.unmarshal(out, &fresh); uerr != nil {
		append_log(hub, fmt.tprintf("hub: mh projects --json does not parse: %v\n", uerr))
		return
	}
	for p in projects do free_project(p)
	delete(projects)
	projects = fresh
	// Expanded lines stay open, those of projects off the list are dropped.
	gone := make([dynamic]string, context.temp_allocator)
	for k in expanded {
		_, listed := project_of(k)
		if !listed do append(&gone, k)
	}
	for k in gone do set_expanded(k, false)
	if expand_all do for p in projects do set_expanded(p.path, true)
	if !versions_loaded do refresh_versions()
	set_status(hub, fmt.tprintf("%d projects", len(projects)))
}
