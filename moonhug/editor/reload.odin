package editor

// Reload: the editor starts again inside the same process, with new code.
//
// Under the loader (moonhug/host) the editor is a library and one run of
// editor_main is a session. A session that ends for a reload goes through the
// normal quit: unsaved files are asked about and the settings are saved. The
// loader then loads the library from disk again and starts the next session.
// Every global of the new session starts from zero, as in a new process, and
// the editor's state comes back from what the quit saved. The window and the
// GPU device are the exception: the next session takes them over (gfx.Kept).
//
// Relaunch ends in a reload here (relaunch.odin): mh builds the library, and
// the editor reloads where the program build quits for mh to start it again.
// File/Reload reloads the library on disk with no build.

import "core:sync"
import im "moonhug:external/odin-imgui"
import "moonhug:libs/log"
import "moonhug:editor/simulate"
import "menu"

// Whether this build is the library the loader runs.
RELOADABLE :: ODIN_BUILD_MODE == .Dynamic

// What a session returns to the loader for a reload. moonhug/host names the
// same value: the two programs share no package.
SESSION_RELOAD :: 1

@(private = "file")
_reload: struct {
	wanted:   bool,   // asked for, and waiting for a safe moment
	waits:    string, // what it waits for, as last logged
	quitting: bool,   // the quit under way ends in a reload
}

reload_available :: proc() -> bool {
	return RELOADABLE
}

// Asks for a reload. It starts at the first safe moment (reload_tick), and
// the quit prompt may still cancel it.
reload_request :: proc() {
	if !RELOADABLE do return
	_reload.wanted = true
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
	_reload = {quitting = true}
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

// The quit prompt's Cancel: the session goes on.
reload_quit_cancelled :: proc() {
	_reload = {}
}

@(menu_item={path="File/Reload", order=10, shortcut="", enabled=reload_available, help="Starts the editor again in the same process from the library on disk, asking about unsaved edits first. In Play it waits for Play to stop. Needs an editor started with RELOAD=1"})
file_reload_menu :: proc() { reload_request() }
