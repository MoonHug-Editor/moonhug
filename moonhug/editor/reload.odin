package editor

// Reload: the editor starts again inside the same process, with new code.
//
// The editor is a library, the loader (moonhug/host) runs it, and one run of
// editor_main is a session. A session that ends for a reload goes through the
// normal quit: unsaved files are asked about and the settings are saved. The
// loader then loads the library from disk again and starts the next session.
// Every global of the new session starts from zero, as in a new process, and
// the editor's state comes back from what the quit saved. The window and the
// GPU device are the exception: the next session takes them over (gfx.Kept).
//
// The process outlives a session, so a session leaves nothing behind in it.
// What a quit would have taken with it is released at shutdown: threads are
// joined, sockets closed, and what was made in a library the whole process
// shares (SDL, the mixer, a physics world) is destroyed.
//
// Reload Editor builds the library and ends in a reload (reload_editor.odin). The MCP
// tool `reload` reloads the library on disk with no build, for scenarios and
// agents. The next session logs a report on the reload (reload_report.odin).
//
// The Reload user setting "restart process" makes a reload a restart: the
// session ends the same way, and the loader then starts itself again in place
// of the running process. Nothing passes to the new process, so nothing a
// session forgot to release can reach it. Its setting "restart every" makes
// the reload after that many sessions in one process a restart, since each
// session in the process leaves memory only the process end gives back
// (docs/general/InstallBuildAndRun.md). A Reload Editor button clicked with Alt
// held does the opposite, once. The choice is made when the
// reload is asked for, and the session's entry returns it (reload_exit_code).

import "core:encoding/json"
import "core:os"
import "core:strconv"
import "core:sync"
import im "moonhug:external/odin-imgui"
import "moonhug:libs/log"
import mcp "moonhug:editor/mcp"
import "moonhug:editor/simulate"
import "moonhug:editor/reload_settings"
import "menu"

// What a session returns to the loader for a reload, and for one that starts
// a new process. moonhug/host names the same values: the two programs share
// no package.
SESSION_RELOAD :: 1
SESSION_RESTART :: 2

// The environment variable the loader sets to the session's number in the
// running process, 1 for the first.
SESSION_ENV :: "MH_SESSION"

@(private = "file")
_reload: struct {
	wanted:   bool,   // asked for, and waiting for a safe moment
	waits:    string, // what it waits for, as last logged
	quitting: bool,   // the quit under way ends in a reload
	restart:  bool,   // it starts a new process (reload_restarts, when asked)
}

// Whether a reload asked for now starts a new process: the Reload user setting
// "restart process", or its opposite with `flip` (a Reload Editor button clicked
// with Alt held).
reload_restarts :: proc(flip := false) -> bool {
	return (reload_settings.settings.restart_process || reload_count_reached()) != flip
}

// This session's number in the running process: 1 for the first, and 1 again
// after a restart. 1 when the loader did not set it.
reload_session_number :: proc() -> int {
	value := os.get_env(SESSION_ENV, context.temp_allocator)
	n, ok := strconv.parse_int(value)
	return n if ok && n > 0 else 1
}

// Whether the Reload setting "restart every" makes this session's reload a
// restart: as many sessions as it says have run in this process.
reload_count_reached :: proc() -> bool {
	every := reload_settings.settings.restart_every
	return every > 0 && reload_session_number() >= every
}

// What a reload does, for a tooltip.
reload_result_text :: proc(restart: bool) -> string {
	return "restarts the process, the window opens again" if restart else "reloads in this process, the window stays"
}

// Asks for a reload. It starts at the first safe moment (reload_tick), and
// the quit prompt may still cancel it. `restart` is decided by the caller when
// the reload is asked for (reload_restarts), not when it starts. `reason` names
// what asked, for the next session's report.
reload_request :: proc(restart: bool, reason: string) {
	_reload.wanted = true
	_reload.restart = restart
	reload_report_reason(reason)
	if restart && !reload_settings.settings.restart_process && reload_count_reached() {
		log.infof("[reload] session %d of this process: the reload starts a new process (Reload setting, restart every %d)", reload_session_number(), reload_settings.settings.restart_every)
	}
}

// Once per frame, between two frames. A reload that was asked for ends the
// session here, at a moment when the state a quit saves is the whole state:
// - not in Play, and not while a run configuration compiles or runs. Play
//   does not survive a reload, so the reload waits for it to stop.
// - not while the scenes of the last run are still loading.
// - not during a gesture: a held mouse button (a drag, a gizmo, a slider) or
//   a text field being typed in.
// Asset jobs need no wait: a quit discards them (engine asset_jobs.odin).
reload_tick :: proc() {
	if !_reload.wanted do return
	if waits := _reload_waits_for(); waits != "" {
		if waits != _reload.waits do log.infof("[reload] waits for %s", waits)
		_reload.waits = waits
		return
	}
	_reload = {quitting = true, restart = _reload.restart}
	reload_report_quit()
	menu.quit_requested = true
}

@(private = "file")
_reload_waits_for :: proc() -> string {
	if simulate.is_active() || simulate.start_pending() do return "Play to stop"
	if sync.atomic_load(&_play_phase) != .Idle do return "the run configuration to finish"
	if len(_pending_scene_loads) > 0 do return "the scenes to load"
	GESTURE :: "the mouse button or the text field to be let go"
	if im.IsAnyItemActive() do return GESTURE
	for down in im.GetIO().MouseDown do if down do return GESTURE
	return ""
}

// Whether the quit under way ends in a reload.
reload_quitting :: proc() -> bool {
	return _reload.quitting
}

// Whether the quit under way hands the window and the GPU device to the next
// session: a reload in the same process.
reload_keeps_window :: proc() -> bool {
	return _reload.quitting && !_reload.restart
}

// What the session returns to the loader.
reload_exit_code :: proc() -> i32 {
	if !_reload.quitting do return 0
	return SESSION_RESTART if _reload.restart else SESSION_RELOAD
}

// Whether a popup is open this frame: a menu, a picker or a modal question
// (widgets/dialog.odin). The frozen frame a reload leaves leaves them out.
@(private)
_popup_open :: proc() -> bool {
	ctx := im.GetCurrentContext()
	return ctx != nil && ctx.OpenPopupStack.Size > 0
}

// The quit prompt's Cancel: the session goes on.
reload_quit_cancelled :: proc() {
	_reload = {}
}

@(mcp_tool={description="Starts the editor again from the library on disk, with no build: after `make build` in a terminal, or for a fresh session on the same code. The answer comes before the reload, which starts at the first safe moment (not in Play, not during a gesture) and asks about unsaved edits first. The bridge then closes and the next session's bridge opens. The next session logs a report on the reload (one [reload] entry).",
	param_restart="boolean:true starts a new process, false reloads in this process. Absent: the Reload user settings decide"})
mcp_tool_reload :: proc(id: i64, params: json.Object) -> (string, mcp.Tool_Error) {
	restart := reload_restarts()
	if v, has := params["restart"]; has {
		b, is_bool := v.(json.Boolean)
		if !is_bool do return mcp.tool_fail("bad_args", "restart must be true or false")
		restart = bool(b)
	}
	reload_request(restart, "the MCP tool reload")
	return mcp.tool_ok(struct {
		restart: bool,
	}{restart = restart})
}
