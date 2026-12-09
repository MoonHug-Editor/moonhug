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
// loaded, then quits.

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
FONT_SIZE :: 18
PAD :: 12
ROW :: 32
// The output panel keeps this many lines, the oldest drop first.
MAX_LINES :: 4000

// One project as `mh projects --json` reports it.
Project :: struct {
	name:   string,
	path:   string,
	state:  string,
	engine: string,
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

engine_root: string
mh_path: string
projects: [dynamic]Project
selected: c.int = -1
list_scroll: c.int
job: ^Job
log: [dynamic]u8 // finished jobs' output, the running job's follows it
log_scroll: rl.Vector2
log_follow := true
status: string
// New and Add: the folder box, which a folder dropped on the window also fills,
// and the template for New, from the engine's templates/.
folder_buf: [1024]u8
folder_edit: bool
templates: []string
template_index: c.int
template_edit: bool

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

	rl.SetConfigFlags({.WINDOW_RESIZABLE, .WINDOW_HIGHDPI, .MSAA_4X_HINT, .VSYNC_HINT})
	rl.InitWindow(960, 720, "MoonHug Hub")
	defer rl.CloseWindow()
	rl.SetTargetFPS(60)

	font_path := strings.clone_to_cstring(strings.concatenate({engine_root, "/moonhug/external/fonts/roboto/Roboto-Medium.ttf"}, context.temp_allocator))
	font := rl.LoadFontEx(font_path, FONT_SIZE * 2, nil, 0)
	defer rl.UnloadFont(font)
	rl.SetTextureFilter(font.texture, .BILINEAR)
	rl.GuiSetFont(font)
	rl.GuiSetStyle(.DEFAULT, c.int(rl.GuiDefaultProperty.TEXT_SIZE), FONT_SIZE)
	rl.GuiSetStyle(.LISTVIEW, c.int(rl.GuiListViewProperty.LIST_ITEMS_HEIGHT), ROW)

	// mh first: every other action runs it.
	start_job("Building mh", {"odin", "build", "tools/mh", fmt.tprintf("-out:%s", mh_path)}, refresh_projects)

	// --screenshot=<png>: saves the window once the first job is done and
	// quits, for checks without a person at the screen.
	screenshot := ""
	for a in os.args[1:] do if strings.has_prefix(a, "--screenshot=") do screenshot = a[len("--screenshot="):]
	frames_idle := 0

	for !rl.WindowShouldClose() {
		poll_job()
		if rl.IsFileDropped() {
			files := rl.LoadDroppedFiles()
			if files.count > 0 do set_folder(string(files.paths[0]))
			rl.UnloadDroppedFiles(files)
		}
		if screenshot != "" {
			frames_idle = frames_idle + 1 if job == nil else 0
			if frames_idle == 10 {
				rl.TakeScreenshot(strings.clone_to_cstring(screenshot, context.temp_allocator))
				break
			}
		}
		rl.BeginDrawing()
		rl.ClearBackground(rl.GetColor(u32(rl.GuiGetStyle(.DEFAULT, c.int(rl.GuiDefaultProperty.BACKGROUND_COLOR)))))
		draw(font)
		rl.EndDrawing()
		free_all(context.temp_allocator)
	}
}

draw :: proc(font: rl.Font) {
	w := f32(rl.GetScreenWidth())
	h := f32(rl.GetScreenHeight())
	busy := job != nil
	// An open dropdown takes the input until it closes.
	if template_edit do rl.GuiLock()

	// Left: the project list.
	list_w := f32(300)
	rl.GuiLabel({PAD, PAD, list_w, ROW}, "Projects")
	items := make([dynamic]string, context.temp_allocator)
	for p in projects {
		append(&items, p.name if p.state == "ok" else fmt.tprintf("%s (%s)", p.name, p.state))
	}
	text := strings.clone_to_cstring(strings.join(items[:], ";", context.temp_allocator), context.temp_allocator)
	top := f32(PAD + ROW)
	list_h := max(h * 0.55 - top, 9 * ROW)
	rl.GuiListView({PAD, top, list_w, list_h}, text, &list_scroll, &selected)
	if busy do rl.GuiDisable()
	if rl.GuiButton({PAD, top + list_h + PAD, list_w, ROW}, "Refresh") do refresh_projects()
	rl.GuiEnable()

	// Right: the selected project and its actions.
	x := PAD + list_w + PAD
	right_w := w - x - PAD
	if selected >= 0 && int(selected) < len(projects) {
		p := projects[selected]
		y := top
		label :: proc(x, y, w: f32, s: string) {
			rl.GuiLabel({x, y, w, ROW}, strings.clone_to_cstring(s, context.temp_allocator))
		}
		label(x, y, right_w, p.name); y += ROW
		label(x, y, right_w, p.path); y += ROW
		label(x, y, right_w, fmt.tprintf("Engine %s", p.engine) if p.engine != "" else "No engine"); y += ROW
		label(x, y, right_w, fmt.tprintf("State: %s", p.state)); y += ROW + PAD
		if busy || p.state != "ok" do rl.GuiDisable()
		if rl.GuiButton({x, y, 160, ROW}, "Run") {
			start_job(fmt.tprintf("Running %s", p.name), {mh_path, "open", p.name}, nil)
		}
		rl.GuiEnable()
		// Takes the project off the list, the folder stays.
		if busy do rl.GuiDisable()
		if rl.GuiButton({x + 160 + PAD, y, 200, ROW}, "Remove from list") {
			start_job(fmt.tprintf("Removing %s", p.name), {mh_path, "remove", p.name}, refresh_projects)
		}
		rl.GuiEnable()
	} else {
		rl.GuiLabel({x, top, right_w, ROW}, "Select a project")
	}

	// Right, below: a new project from a template, or an existing folder.
	LABEL_W :: 100
	ny := top + list_h - 3 * ROW - PAD
	rl.GuiLine({x, ny - PAD - ROW, right_w, ROW}, "New or add a project")
	rl.GuiLabel({x, ny, LABEL_W, ROW}, "Folder")
	if rl.GuiTextBox({x + LABEL_W, ny, right_w - LABEL_W, ROW}, cstring(&folder_buf[0]), len(folder_buf), folder_edit) do folder_edit = !folder_edit
	ny += ROW + PAD
	template_box := rl.Rectangle{x + LABEL_W, ny, 160, ROW}
	rl.GuiLabel({x, ny, LABEL_W, ROW}, "Template")
	folder := folder_path()
	if busy || folder == "" do rl.GuiDisable()
	if rl.GuiButton({x + LABEL_W + 160 + PAD, ny, 120, ROW}, "New") && len(templates) > 0 {
		start_job(fmt.tprintf("Making %s", folder), {mh_path, "new", folder, fmt.tprintf("--template=%s", templates[template_index])}, refresh_projects)
	}
	if rl.GuiButton({x + LABEL_W + 160 + PAD + 120 + PAD, ny, 160, ROW}, "Add existing") {
		start_job(fmt.tprintf("Adding %s", folder), {mh_path, "add", folder}, refresh_projects)
	}
	rl.GuiEnable()
	ny += ROW
	rl.GuiLabel({x, ny, right_w, ROW}, "Drop a folder on the window to fill the box.")

	// Bottom: the output of mh commands.
	log_top := top + list_h + PAD + ROW + PAD
	status_h := f32(ROW)
	draw_log(font, {PAD, log_top, w - 2 * PAD, h - log_top - PAD - status_h})
	rl.GuiStatusBar({0, h - status_h, w, status_h}, strings.clone_to_cstring(status, context.temp_allocator))

	// Last, so its open list draws over the rest.
	rl.GuiUnlock()
	if busy do rl.GuiDisable()
	names := strings.clone_to_cstring(strings.join(templates, ";", context.temp_allocator), context.temp_allocator)
	if rl.GuiDropdownBox(template_box, names, &template_index, template_edit) != 0 do template_edit = !template_edit
	rl.GuiEnable()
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

draw_log :: proc(font: rl.Font, bounds: rl.Rectangle) {
	lines := log_lines()
	line_h := f32(FONT_SIZE + 4)
	content := rl.Rectangle{0, 0, bounds.width - 20, f32(len(lines)) * line_h + PAD}
	max_scroll := min(0, bounds.height - content.height - 24)
	if log_follow do log_scroll.y = max_scroll
	view: rl.Rectangle
	rl.GuiScrollPanel(bounds, "Output", content, &log_scroll, &view)
	// Following stops when the user scrolls up, and starts again at the bottom.
	log_follow = log_scroll.y <= max_scroll + 1
	rl.BeginScissorMode(i32(view.x), i32(view.y), i32(view.width), i32(view.height))
	defer rl.EndScissorMode()
	first := max(0, int(-log_scroll.y / line_h))
	last := min(len(lines), first + int(view.height / line_h) + 2)
	color := rl.GetColor(u32(rl.GuiGetStyle(.DEFAULT, c.int(rl.GuiControlProperty.TEXT_COLOR_NORMAL))))
	for i in first ..< last {
		pos := rl.Vector2{view.x + 6, view.y + log_scroll.y + f32(i) * line_h + 4}
		rl.DrawTextEx(font, strings.clone_to_cstring(lines[i], context.temp_allocator), pos, FONT_SIZE, 0, color)
	}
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
		delete(p.name); delete(p.path); delete(p.state); delete(p.engine)
	}
	delete(projects)
	projects = fresh
	if int(selected) >= len(projects) do selected = -1
	if selected < 0 && len(projects) > 0 do selected = 0
	set_status(fmt.tprintf("%d projects", len(projects)))
}
