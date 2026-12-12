package editor

import "base:runtime"
import "core:slice"
import "core:strings"
import "core:strconv"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:sync"
import "core:thread"
import "core:time"
import im "moonhug:external/odin-imgui"
import wnd "moonhug:editor/window"
import "moonhug:editor/runconfig"
import "moonhug:editor/session"
import "moonhug:editor/simulate"
import "moonhug:libs/log"
import "moonhug:editor/icons"
import "moonhug:editor/widgets"

// The toolbar's own vertical padding. Tighter than WindowPadding so the bar
// hugs its buttons (Unity's toolbar), and the same in every theme.
TOOLBAR_PAD_Y :: 4

// One row of framed widgets plus the toolbar padding, from the live style and
// font so a theme's FramePadding or a font change never clips the buttons.
toolbar_height :: proc() -> f32 {
	return im.GetFrameHeight() + TOOLBAR_PAD_Y * 2
}

// Live-state play snapshot lives in library/ (never assets/): the AssetDB
// walk must not see it, or refresh would mint a guid for a transient file.
_PLAY_SCENE_SNAPSHOT_PATH :: "library/state_cache/play_scene_snapshot.scene"

_play_thread: ^thread.Thread

// Which stage the play thread is in, so the toolbar can say "Compiling" for the
// several seconds of `odin build` instead of claiming the game is already
// running. Written by the play thread, read by the UI thread every frame —
// atomic because that is a cross-thread scalar, not because the two ever race
// for a decision.
Play_Phase :: enum i32 {
    Idle,
    Compiling,
    Running,
}

_play_phase: Play_Phase

// The configs the Play list shows (build_profiles.odin lists them).
_run_configs: [dynamic]Run_Config

// Selected config, resolving the persisted id; empty selection prefers the
// debug config (call-stack capture for console logs), then the first.
_selected_run_config :: proc() -> ^Run_Config {
    for &rc in _run_configs {
        if rc.id == editor_settings.run_config do return &rc
    }
    for &rc in _run_configs {
        if strings.has_suffix(rc.id, "run_debug") do return &rc
    }
    if len(_run_configs) > 0 do return &_run_configs[0]
    return nil
}

_select_run_config :: proc(id: string) {
    if editor_settings.run_config != "" do delete(editor_settings.run_config)
    editor_settings.run_config = strings.clone(id)
}

// --- Composition -------------------------------------------------------------
//
// The toolbar is COMPOSED from registered items, not drawn by one proc:
//
//   @(toolbar={zone="center", order=0}) on proc()  -> a widget in that zone
//
// Three zones. Left starts at the window edge, center is centred on the bar,
// right ends at the window edge. Items sort by order inside a zone. Every
// control the editor ships is itself a registered item (simulate_toolbar.odin and
// below), so a plugin's button and the Play button reach the bar the same way,
// and there is no built-in list that a package would have to be spliced into.
//
// Zone widths are measured by drawing the items once off-screen per frame, the
// way the window tab bar does (window_chrome.odin). An item therefore declares no
// width, but it should keep its own width state-independent (size a button
// slot to its widest glyph) or the zone shifts as it changes.

Toolbar_Zone :: enum { Left, Center, Right }

Toolbar_Item :: struct {
    zone:   Toolbar_Zone,
    draw:   proc(),
    order:  int,
    // The @(toolbar) that created the item, as rendered by the generator.
    // Shown in the item's tooltip with debug tooltips on.
    origin: string,
}

@(private = "file") _toolbar_items: [dynamic]Toolbar_Item

// Adds a widget to the editor toolbar, in its left, center or right zone.
//
// `zone` is "left", "center" or "right", and `order` sorts items inside a zone.
// The proc draws the widget with imgui. Zones are measured by drawing their
// items off-screen once per frame, so an item declares no width but should keep
// it fixed across states. The simulate controls, run buttons and relaunch are
// registered the same way.
//
// Registered once at startup from window_chrome_generated.odin. Process-global,
// so never borrows the caller's allocator.
@(extension_point={attribute="toolbar", target="proc", fields="zone order"})
toolbar_add_item :: proc(zone: Toolbar_Zone, draw: proc(), order := 0, origin := "") {
    context.allocator = runtime.default_allocator()
    append(&_toolbar_items, Toolbar_Item{zone = zone, draw = draw, order = order, origin = origin})
}

toolbar_shutdown :: proc() {
    context.allocator = runtime.default_allocator()
    delete(_toolbar_items)
    _toolbar_items = nil
}

@(private = "file")
_toolbar_items_for :: proc(zone: Toolbar_Zone) -> []Toolbar_Item {
    out := make([dynamic]Toolbar_Item, context.temp_allocator)
    for it in _toolbar_items do if it.zone == zone && it.draw != nil do append(&out, it)
    slice.cold_sort_by(out[:], proc(a, b: Toolbar_Item) -> bool { return a.order < b.order })
    return out[:]
}

// Draws a zone's items from where the cursor is. Items are separated by
// ItemSpacing, and each draws under its origin so debug tooltips can name the
// attribute that registered it.
@(private = "file")
_toolbar_draw_items :: proc(items: []Toolbar_Item) {
    for it, i in items {
        if i > 0 do im.SameLine(0, im.GetStyle().ItemSpacing.x)
        prev := widgets.ui_origin_push(it.origin)
        it.draw()
        widgets.ui_origin_pop(prev)
    }
}

// Width of a zone, by drawing it once off-screen. Its own id scope, or every
// item exists twice under one id and imgui reports the conflict.
@(private = "file")
_toolbar_measure :: proc(items: []Toolbar_Item) -> f32 {
    if len(items) == 0 do return 0
    start := im.GetCursorPos()
    im.SetCursorPos(im.Vec2{-10000, start.y})
    im.PushID("##measure")
    im.BeginGroup()
    _toolbar_draw_items(items)
    im.EndGroup()
    w := im.GetItemRectSize().x
    im.PopID()
    im.SetCursorPos(start)
    return w
}

draw_tool_bar :: proc() {
    vp := im.GetMainViewport()
    im.SetNextWindowPos(vp.WorkPos, {}, {0, 0})
    im.SetNextWindowSize(im.Vec2{vp.WorkSize.x, toolbar_height()}, {})
    im.PushStyleVarImVec2(.WindowPadding, im.Vec2{wnd.WINDOW_PADDING, TOOLBAR_PAD_Y})
    open := im.Begin("##ToolBar", nil, {.NoTitleBar, .NoResize, .NoMove, .NoScrollbar, .NoDocking})
    im.PopStyleVar()
    if !open do return
    defer im.End()

    if len(_run_configs) == 0 do run_configs_scan(&_run_configs)

    style := im.GetStyle()
    avail := im.GetContentRegionAvail().x
    // GetContentRegionAvail is a WIDTH and SetCursorPosX takes a POSITION, so
    // the right edge is this start plus that width.
    content_x := im.GetCursorPosX()

    zones: [Toolbar_Zone][]Toolbar_Item
    widths: [Toolbar_Zone]f32
    for z in Toolbar_Zone {
        zones[z] = _toolbar_items_for(z)
        widths[z] = _toolbar_measure(zones[z])
    }

    // Center is centred on the bar, right ends at its edge. Both are clamped
    // to sit after whatever came before, so a narrow window degrades to "as
    // far along as fits" instead of overlapping.
    targets := [Toolbar_Zone]f32{
        .Left   = content_x,
        .Center = content_x + (avail - widths[.Center]) * 0.5,
        .Right  = content_x + avail - widths[.Right],
    }
    drew := false
    for z in Toolbar_Zone {
        if len(zones[z]) == 0 do continue
        x := targets[z]
        if drew {
            im.SameLine(0, 0)
            x = max(x, im.GetCursorPosX() + style.ItemSpacing.x)
        }
        im.SetCursorPosX(x)
        _toolbar_draw_items(zones[z])
        drew = true
    }
}

// --- The editor's own items ----------------------------------------------------
//
// Widths are state-independent: each button slot is sized to its widest glyph
// and the combo to its widest label, so the bar never shifts when a run starts
// or a config is picked.

MOD_HINT :: "\nRuns against the editor's assets.\nAlt: export the data and run the export\nShift: run the last build without building\nAlt+Shift: run the last export without building"
// The same for a web profile: a page reads only exported data.
WEB_MOD_HINT :: "\nBuilds the page and serves it in the browser until it is stopped.\nShift: serve the last build without building"
NO_CONFIGS :: cstring("No run configs")

// Explicit ### ids: the labels are icon-only, and imgui derives ids from
// labels, so a Simulate button showing the same glyph would share the id.
BUTTON_PLAY_TEXT :: cstring(icons.ICON_MD_RUN_CONFIG + "###RunConfigPlay")
BUTTON_SCENE_TEXT :: cstring(icons.ICON_MD_CONSTRUCTION + "###BuildRunCurrentScene")

@(private = "file")
_toolbar_button_size :: proc(label: cstring) -> im.Vec2 {
    style := im.GetStyle()
    // hide_text_after_double_hash: the ### id suffix is not drawn, so it must
    // not be measured either.
    size := im.CalcTextSize(label, nil, true, -1)
    size.x += style.FramePadding.x * 2
    size.y += style.FramePadding.y * 2
    return size
}

// Build & Run with the CURRENT scene state (the live snapshot, forwarded to
// the run only, the staged data is always the config's own build). Sits with
// the simulate controls: both act on the scene as it is now.
@(toolbar={zone="center", order=20})
_toolbar_build_run_scene :: proc() {
    sel := _selected_run_config()
    if im.Button(BUTTON_SCENE_TEXT) && sel != nil {
        run_config_launch(sel^, _run_mode_from_modifiers(), with_current_scene = true)
    }
    tip: cstring = "No build profiles found (packages/*/assets/**/*.buildprofile)"
    if sel != nil do tip = fmt.ctprintf("Build & Run with current scene state\n[%s] is used" + MOD_HINT, sel.label)
    widgets.tooltip(tip)
}

// The phase label sits LEFT of Play, so a long "(compiling)" grows inward
// instead of off the right edge. Then the config verbatim: its own pinned
// scene, the same build a bare launch produces.
@(toolbar={zone="right", order=0})
_toolbar_play :: proc() {
    phase_text: cstring = nil
    switch sync.atomic_load(&_play_phase) {
    case .Compiling: phase_text = "(compiling)"
    case .Running:   phase_text = "(running)"
    case .Idle:
    }
    if phase_text != nil {
        im.AlignTextToFramePadding()
        im.TextDisabledUnformatted(phase_text)
        im.SameLine(0, im.GetStyle().ItemSpacing.x)
        if im.Button(icons.ICON_MD_STOP + "##play_stop") do play_stop()
        widgets.tooltip("Stops the build or the run in progress. A web run serves its page until it is stopped")
        im.SameLine(0, im.GetStyle().ItemSpacing.x)
    }

    sel := _selected_run_config()
    if im.Button(BUTTON_PLAY_TEXT) && sel != nil {
        run_config_launch(sel^, _run_mode_from_modifiers())
    }
    tip: cstring = "No build profiles found (packages/*/assets/**/*.buildprofile)"
    if sel != nil && im.IsItemHovered() {
        hint: cstring = MOD_HINT
        if p, ok := runconfig.profile_read(sel.profile); ok && p.target == .Web do hint = WEB_MOD_HINT
        tip = fmt.ctprintf("Build & Run (%s)%s", sel.label, hint)
    }
    widgets.tooltip(tip)
}

@(toolbar={zone="right", order=10})
_toolbar_run_config :: proc() {
    style := im.GetStyle()
    sel := _selected_run_config()
    preview := NO_CONFIGS
    if sel != nil do preview = sel.label

    // Sized to the WIDEST config, not the selected one, so switching configs
    // never shifts the toolbar. GetFrameHeight is the combo's square arrow box.
    combo_w := im.CalcTextSize(NO_CONFIGS, nil, false, -1).x
    for &rc in _run_configs {
        combo_w = max(combo_w, im.CalcTextSize(rc.label, nil, false, -1).x)
    }
    combo_w += style.FramePadding.x * 2 + im.GetFrameHeight()

    im.SetNextItemWidth(combo_w)
    if im.BeginCombo("##run_config", preview, {}) {
        // Rescan on open to pick up new/removed configs. That frees every label
        // and id, so `sel` points into released memory until it is recomputed.
        if im.IsWindowAppearing() {
            run_configs_scan(&_run_configs)
            sel = _selected_run_config()
        }
        for &rc in _run_configs {
            if im.Selectable(rc.label, sel != nil && sel.id == rc.id) {
                _select_run_config(rc.id)
            }
        }
        im.EndCombo()
    }
    widgets.tooltip("Run configuration")
}

// Relaunch: rebuild the editor the way it was built and reload it
// (editor/relaunch.odin). The separator keeps it apart from the run configs,
// which build and run the GAME. Last in the zone, so it is the far-right item.
@(toolbar={zone="right", order=20})
_toolbar_relaunch :: proc() {
    im.SeparatorEx({.Vertical})
    im.SameLine(0, im.GetStyle().ItemSpacing.x)
    im.BeginDisabled(relaunch_pending())
    relaunch_button_clicked(im.Button(icons.ICON_MD_REFRESH, _toolbar_button_size(BUTTON_PLAY_TEXT)))
    im.EndDisabled()
    relaunch_button_tooltip()
}

RunPlayData :: struct {
    alloc:         mem.Allocator,
    run_dir:       string,
    build_command: []string, // compile the run config
    run_command:   []string, // then execute it, with the scene snapshot appended
}

_destroy_run_play_data :: proc(data: ^RunPlayData) {
    a := data.alloc
    delete(data.run_dir, a)
    _delete_command(data.build_command, a)
    _delete_command(data.run_command, a)
    free(data, a)
}

// Commands cross a thread boundary and outlive the frame that built them, so
// every element is owned rather than borrowed from temp storage.
@(private="file")
_clone_command :: proc(parts: []string, a: mem.Allocator) -> []string {
    out, err := make([]string, len(parts), a)
    if err != nil do return nil
    for p, i in parts {
        out[i], _ = strings.clone(p, a)
    }
    return out
}

@(private="file")
_delete_command :: proc(cmd: []string, a: mem.Allocator) {
    for s in cmd do delete(s, a)
    delete(cmd, a)
}

// The child the play thread waits for now, {} for none: what quitting the
// editor stops.
@(private="file") _play_child:      os.Process
@(private="file") _play_child_lock: sync.Mutex
// Set on quit: the thread starts no further child.
@(private="file") _play_quitting:   bool

@(private="file")
_play_child_set :: proc(p: os.Process) {
    sync.guard(&_play_child_lock)
    _play_child = p
}

// Runs one child to completion on the given pipe write-ends, returning its exit
// code (negative when it never started).
@(private="file")
_run_child :: proc(run_dir: string, command: []string, out_w, err_w: ^os.File) -> int {
    if sync.atomic_load(&_play_quitting) do return -1
    process, err := os.process_start({
        working_dir = run_dir,
        command     = command,
        stdout      = out_w,
        stderr      = err_w,
    })
    if err != nil {
        output_window_append_line(fmt.tprintf("run error: %v (%v)", err, command))
        return -1
    }
    _play_child_set(process)
    defer _play_child_set({})
    // Quit came while this child was starting: it was not there to stop yet.
    if sync.atomic_load(&_play_quitting) do process_stop(process)
    state, wait_err := os.process_wait(process)
    if wait_err != nil {
        output_window_append_line(fmt.tprintf("--- wait error: %v ---", wait_err))
        return -1
    }
    return state.exit_code
}

_run_play_thread_proc :: proc(user_data: rawptr) {
    data := (^RunPlayData)(user_data)
    a := data.alloc
    run_dir := data.run_dir
    build_command := data.build_command
    run_command := data.run_command
    free(data, a)
    defer delete(run_dir, a)
    defer _delete_command(build_command, a)
    defer _delete_command(run_command, a)
    // Every exit path clears the phase, including the pipe failures below.
    defer sync.atomic_store(&_play_phase, Play_Phase.Idle)

    // The config binary is a build artifact of this one launch, so it is removed
    // at both ends: before the build so a crashed editor can never leave one
    // behind, and after the run so builds/ does not collect one per config
    // forever. Removing it first also means a build that reports success without
    // writing its output fails loudly at spawn instead of silently re-running the
    // previous binary. run_command[0] is that path.
    config_exe := run_command[0] if len(run_command) > 0 else ""
    if config_exe != "" do os.remove(config_exe)
    defer if config_exe != "" do os.remove(config_exe)

    stdout_r, stdout_w, stdout_err := os.pipe()
    if stdout_err != nil {
        output_window_append_line("Failed to create stdout pipe")
        return
    }
    defer os.close(stdout_r)

    stderr_r, stderr_w, stderr_err := os.pipe()
    if stderr_err != nil {
        os.close(stdout_w)
        output_window_append_line("Failed to create stderr pipe")
        return
    }
    defer os.close(stderr_r)

    // BOTH streams drain on their own threads, for the whole session and across
    // both children. Two reasons, and each alone would force it:
    //   - waiting on a child while nothing reads its pipe deadlocks the moment
    //     the child fills the buffer, and an `odin build` error page easily does.
    //   - alternating BLOCKING reads on one thread starve stdout whenever stderr
    //     is silent, which used to make app logs arrive in late bursts.
    // output_window_append is mutex-guarded and log.intake_remote is queued, so
    // both readers are safe off the main thread.
    stderr_thread := thread.create_and_start_with_poly_data(stderr_r, proc(fd: ^os.File) {
        buf: [4096]byte
        for {
            n, read_err := os.read(fd, buf[:])
            if n > 0 {
                output_window_append(nil, buf[:n])
                _play_line_set(string(buf[:n]))
            }
            if read_err != nil || n == 0 do return
        }
    })

    // stdout is consumed line-wise: the app's mh_log prints a machine-tagged
    // format that routes into the editor console, untagged lines go to Output.
    stdout_thread := thread.create_and_start_with_poly_data(stdout_r, proc(fd: ^os.File) {
        linebuf := make([dynamic]byte)
        defer delete(linebuf)
        buf: [4096]byte
        for {
            n, read_err := os.read(fd, buf[:])
            if n > 0 {
                _play_consume_stdout(&linebuf, buf[:n])
            }
            if read_err != nil || n == 0 {
                if len(linebuf) > 0 {
                    _play_dispatch_line(string(linebuf[:]))
                }
                return
            }
        }
    })

    // Compile the run config, then run it. A config that fails to compile never
    // launches, and its diagnostics are already in the console by then.
    //
    // The config itself builds the game before launching it, so Running covers
    // that second compile too — the editor cannot see where one ends and the
    // other begins without the config reporting it.
    code := _run_child(run_dir, build_command, stdout_w, stderr_w)
    build_ok := code == 0
    if build_ok {
        sync.atomic_store(&_play_phase, Play_Phase.Running)
        code = _run_child(run_dir, run_command, stdout_w, stderr_w)
    }

    // Dropping the parent's write ends is what gives the readers EOF. Join
    // before reporting so the exit line lands after the output it describes.
    os.close(stdout_w)
    os.close(stderr_w)
    if stdout_thread != nil {
        thread.join(stdout_thread)
        thread.destroy(stdout_thread)
    }
    if stderr_thread != nil {
        thread.join(stderr_thread)
        thread.destroy(stderr_thread)
    }

    if build_ok {
        output_window_append_line(fmt.tprintf("--- exit code %d ---", code))
    } else {
        output_window_append_line(fmt.tprintf("--- run config failed to build (exit code %d) ---", code))
    }
    // A failure is a console error too: the status bar shows it, and the
    // Output window is rarely in view.
    _play_last_seconds = time.duration_seconds(time.since(_play_started))
    if sync.atomic_load(&_play_stopped) {
        sync.atomic_store(&_play_last_code, 0)
        log.intake_remote(.Info, {}, "", 0, "", fmt.tprintf("Stopped after %.0f s", _play_last_seconds))
        return
    }
    sync.atomic_store(&_play_last_code, i32(code))
    if code == 0 {
        log.intake_remote(.Info, {}, "", 0, "", fmt.tprintf("Finished in %.0f s: %s", _play_last_seconds, strings.trim_prefix(play_progress_line(), "run config: ")))
    }
    if code != 0 {
        what := "The build or the run it started failed" if build_ok else "The run config program failed to compile"
        log.intake_remote(.Error, {}, "", 0, "", fmt.tprintf("%s (exit code %d). The Output window has the full text.", what, code))
    }
}

// The exit code of the last build or run the play thread ended, 0 before the
// first and after a good one.
_play_last_code: i32

// Progress of the build the play thread runs: when it started, how long the
// last one took, and the last line it printed. The line is written by the
// reader threads and read by the windows, under the mutex.
_play_started:      time.Time
_play_last_seconds: f64
_play_line_mutex:   sync.Mutex
_play_line_buf:     [200]byte
_play_line_len:     int

// Keeps the last non-empty line of `text` as the build's progress line.
_play_line_set :: proc(text: string) {
    t := strings.trim_right(text, "\r\n \t")
    if i := strings.last_index_byte(t, '\n'); i >= 0 do t = t[i + 1:]
    t = strings.trim_space(t)
    if t == "" do return
    sync.mutex_lock(&_play_line_mutex)
    defer sync.mutex_unlock(&_play_line_mutex)
    _play_line_len = copy(_play_line_buf[:], t)
}

// The last line the running build printed. Temp.
play_progress_line :: proc() -> string {
    sync.mutex_lock(&_play_line_mutex)
    defer sync.mutex_unlock(&_play_line_mutex)
    return strings.clone(string(_play_line_buf[:_play_line_len]), context.temp_allocator)
}

// Seconds since the running build started.
play_elapsed_seconds :: proc() -> f64 {
    return time.duration_seconds(time.since(_play_started))
}

// How long the last ended build or run took.
play_last_seconds :: proc() -> f64 {
    return _play_last_seconds
}

play_last_code :: proc() -> int {
    return int(sync.atomic_load(&_play_last_code))
}

// Append a stdout chunk and dispatch every complete line in the buffer.
_play_consume_stdout :: proc(linebuf: ^[dynamic]byte, chunk: []byte) {
    append(linebuf, ..chunk)
    for {
        nl := -1
        for b, i in linebuf {
            if b == '\n' {
                nl = i
                break
            }
        }
        if nl < 0 do break
        _play_dispatch_line(string(linebuf[:nl]))
        remove_range(linebuf, 0, nl + 1)
    }
}

// Tagged mh_log lines become console entries (via the thread-safe intake
// queue); everything else goes to the Output window.
_play_dispatch_line :: proc(line: string) {
    l := line
    if len(l) > 0 && l[len(l)-1] == '\r' {
        l = l[:len(l)-1]
    }
    if strings.has_prefix(l, log.STDOUT_TAG) {
        rest := l[len(log.STDOUT_TAG):]
        parts := strings.split_n(rest, "|", 7, context.temp_allocator)
        if len(parts) == 7 {
            lvl_i, lvl_ok := strconv.parse_int(parts[0])
            t_ns, _ := strconv.parse_i64(parts[1]) // 0 on failure -> intake stamps now()
            line_no, line_ok := strconv.parse_int(parts[3])
            if lvl_ok && line_ok && lvl_i >= 0 && lvl_i <= int(max(log.Level)) {
                // Stack field: frames joined by STACK_SEP; empty when the app
                // wasn't a debug build.
                frames: []string
                if parts[5] != "" {
                    frames = strings.split(parts[5], log.STACK_SEP, context.temp_allocator)
                }
                log.intake_remote(log.Level(lvl_i), time.Time{_nsec = t_ns}, parts[2], line_no, parts[4], parts[6], frames)
                return
            }
        }
    }
    output_window_append_line(l)
    _play_line_set(l)
}

// Compiles the given run config (an Odin program, see Run_Config) and runs it —
// bare for Play (the config's own scene), with the live-scene snapshot path for
// the Build button. `id` only names the config binary, so two packages can each
// ship a run.odin without colliding.
// Toolbar modifier state at click time, forwarded to the config as flags the
// rc procs honor (runconfig.FLAGS). A click is the everyday test run: build
// and run against the editor's assets, nothing staged. Alt is the shipping
// shape: export the data dir and run the export.
Run_Mode :: enum {
	Dev,           // click: build, run against the live library catalog, no export
	Build_And_Run, // Alt: build, export, run the export
	Run_Only,      // Shift: run the last build against the live catalog, no compile
	Run_Export,    // Alt+Shift: run the last build against its export, no compile, no staging
	Build_Only,    // the Build Profiles window's Build: build and stage, run nothing
}

_run_mode_from_modifiers :: proc() -> Run_Mode {
	io := im.GetIO()
	if io.KeyAlt && io.KeyShift do return .Run_Export
	if io.KeyAlt do return .Build_And_Run
	if io.KeyShift do return .Run_Only
	return .Dev
}

run_app_play :: proc(id: string, source: string, with_current_scene := false, mode := Run_Mode.Dev, profile := "", clash := false) {
    if _play_thread != nil && !thread.is_done(_play_thread) {
        return
    }
    if clash {
        log.errorf("Play: several build profiles are named %s, rename all but one", id)
        return
    }
    if _play_thread != nil {
        thread.join(_play_thread)
        thread.destroy(_play_thread)
        _play_thread = nil
    }
    console_clear_on_play()
    // Configs run from the engine root, the one canonical build cwd. They
    // find the project in MH_PROJECT, which the editor set at startup.
    repo_root := engine_root()

    // Config binaries sit in builds/ beside the game binaries they produce.
    // Always rebuilt, so there is no staleness to invalidate and nothing to
    // clean up. -file compiles the single config source, and the attributes
    // flag lets a config import engine or editor packages.
    safe_id, _ := strings.replace_all(id, "/", "_", context.temp_allocator)
    config_exe := fmt.tprintf("builds/run_config_%s%s%s", "profile_" if profile != "" else "", safe_id, runconfig.EXE_SUFFIX)
    build_parts := []string{
        "odin", "build", source, "-file",
        runconfig.attributes_flag(repo_root), "-collection:moonhug=moonhug",
        fmt.tprintf("-out:%s", config_exe),
    }

    // The binary to RUN must be an absolute path. os.process_start resolves
    // command[0] in the PARENT, before the child chdir's to working_dir: a bare
    // name goes through PATH, but anything containing a '/' is opened relative to
    // the EDITOR's cwd (the project), not the engine root. Only `odin` and `sh` got
    // away with being relative, because PATH resolved them.
    config_exe_abs, _ := filepath.join({repo_root, config_exe}, context.temp_allocator)

    // The Play button passes NOTHING: a run config works with its own pinned
    // scene, so its build reproduces bare launches exactly. The Build button
    // passes the LIVE scene state (a snapshot of the in-memory scene written
    // outside assets/, so refresh never mints a guid for it) — unsaved edits
    // run as-is, like Unity entering play mode with a dirty scene. The rc run
    // procs forward it to the game; nested prefabs still resolve by guid.
    run_parts := make([dynamic]string, context.temp_allocator)
    append(&run_parts, config_exe_abs)
    if profile != "" do append(&run_parts, fmt.tprintf("--profile=%s", profile))
    // A config that names no package builds the active Sim Host's.
    if host, ok := simulate.active_host(); ok do append(&run_parts, fmt.tprintf("--host=%s", host.path))
    if with_current_scene {
        if scene_path, snapshot, open := session.document_snapshot_active(); open {
            play_path := scene_path
            if snapshot != nil {
                defer delete(snapshot)
                os.make_directory("library") // library/ is gitignored; fresh clones lack it
                os.make_directory("library/state_cache")
                if os.write_entire_file(_PLAY_SCENE_SNAPSHOT_PATH, snapshot) == nil {
                    play_path = _PLAY_SCENE_SNAPSHOT_PATH
                }
            }
            if len(play_path) > 0 do append(&run_parts, play_path)
        }
    }
    switch mode {
    case .Dev:        append(&run_parts, "--dev")
    case .Run_Export: append(&run_parts, "--run-only")
    case .Run_Only:   append(&run_parts, "--run-only", "--dev")
    case .Build_Only: append(&run_parts, "--build-only")
    case .Build_And_Run:
    }

    pa := runtime.default_allocator()
    data, derr := new(RunPlayData, pa)
    if derr != nil {
        return
    }
    data.alloc = pa
    rd, cerr := strings.clone(repo_root, pa)
    if cerr != nil {
        free(data, pa)
        return
    }
    data.run_dir = rd
    data.build_command = _clone_command(build_parts, pa)
    data.run_command = _clone_command(run_parts[:], pa)
    if data.build_command == nil || data.run_command == nil {
        _destroy_run_play_data(data)
        return
    }

    // Set before the spawn, not inside the thread, so there is no frame where the
    // thread is alive but the toolbar still reads Idle.
    _play_started = time.now()
    sync.atomic_store(&_play_stopped, false)
    _play_line_len = 0
    sync.atomic_store(&_play_phase, Play_Phase.Compiling)
    _play_thread = thread.create_and_start_with_data(data, _run_play_thread_proc)
    if _play_thread == nil {
        sync.atomic_store(&_play_phase, Play_Phase.Idle)
        _destroy_run_play_data(data)
    }
}

// Stops the build or the run the play thread waits for: a web run serves its
// page until it is stopped, and a game runs until its window closes. The
// thread then ends on its own and the buttons come back.
play_stop :: proc() {
    sync.atomic_store(&_play_stopped, true)
    sync.guard(&_play_child_lock)
    if _play_child.pid != 0 do process_stop(_play_child)
}

// The user stopped the last build or run, so its exit code is no failure.
_play_stopped: bool

// On quit. The thread waits for the build or the game it started, so that
// child is stopped first: the join would otherwise last until the user closes
// the game.
join_play_thread :: proc() {
    sync.atomic_store(&_play_quitting, true)
    {
        sync.guard(&_play_child_lock)
        if _play_child.pid != 0 do process_stop(_play_child)
    }
    if _play_thread != nil {
        thread.join(_play_thread)
        thread.destroy(_play_thread)
        _play_thread = nil
    }
    run_config_launch_shutdown()
}
