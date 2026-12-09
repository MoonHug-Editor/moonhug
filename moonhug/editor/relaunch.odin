package editor

// Relaunch: rebuild the editor the way it was built, and reload it.
//
// tools/mh launches the editor with MH_LAUNCH=<mode> ("run" or "debug"). The
// Relaunch button runs `mh build`, with `--debug` for a debug editor, through
// the mh `make` uses (MAKE_MH), so a Relaunch builds as `make build` does,
// and the editor keeps running while that builds. When that mh is not built
// or is older than its sources, it runs `odin run tools/mh -- build` instead
// (mh built to RELAUNCH_MH): there `make` would rebuild mh first. A build that
// succeeds leaves the new library on disk, and the editor reloads it
// (reload.odin): the session ends through the normal quit, with unsaved files
// asked about and the settings saved, and the next session starts in the same
// process. A failed build changes nothing: the editor stays up and the
// compiler output is in the terminal the editor runs in.
//
// The no-plugins editor (a loader named MoonHug-noplugins) relaunches with
// `mh build --no-plugins`, which builds its own library and puts the installed
// generated state back.
//
// Without MH_LAUNCH (the loader started by hand) the mode comes from how this
// library was compiled: ODIN_DEBUG picks the debug build.
//
// A reload stays in the process or starts a new one, by the Reload user
// setting (reload.odin). A Relaunch button clicked with Alt held does the
// other one, and its tooltip says which one a click does now.

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:time"
import im "moonhug:external/odin-imgui"
import "moonhug:editor/widgets"
import "moonhug:libs/log"

@(private = "file")
_relaunch: struct {
	pending: bool,
	process: os.Process,
	restart: bool, // the reload after the build starts a new process
	started: time.Tick, // when the build started
}

// The mh mode the editor runs in: the one that started it, or, for a loader
// started by hand, the one matching its build.
relaunch_mode :: proc() -> string {
	if mode, ok := os.lookup_env("MH_LAUNCH", context.temp_allocator); ok && mode != "" {
		return mode
	}
	return "debug" when ODIN_DEBUG else "run"
}

// Where Relaunch's `odin run` puts mh, relative to the repository root. Not the
// default, mh beside the working directory: on Windows a running program
// cannot be written, and the repository root's mh may be running (an editor
// started with `odin run tools/mh -- run`, the MCP server .mcp.json starts).
// Only a Relaunch runs this one, and one at a time.
RELAUNCH_MH :: "builds/relaunch_mh" + (".exe" when ODIN_OS == .Windows else "")

// The mh `make` builds and runs (the Makefile's MH_BIN), relative to the
// repository root. Running it while another mh from it runs is fine on
// Windows too, where only writing a running program is not.
MAKE_MH :: "builds/tools/mh" + (".exe" when ODIN_OS == .Windows else "")

// The command Relaunch runs, from the repository root: make's mh when it is
// built and as new as every source of tools/mh, as `make build` would run
// it, else `odin run`. Temp.
@(private = "file")
_relaunch_argv :: proc() -> []string {
	command := make([dynamic]string, context.temp_allocator)
	if _make_mh_current() {
		append(&command, filepath.join({engine_root(), MAKE_MH}, context.temp_allocator) or_else MAKE_MH, "build")
	} else {
		append(&command, "odin", "run", "tools/mh", "-out:" + RELAUNCH_MH, "--", "build")
	}
	if _no_plugins_editor() do append(&command, "--no-plugins")
	if relaunch_mode() == "debug" do append(&command, "--debug")
	return command[:]
}

// Whether make's mh is built and no source of tools/mh is newer than it.
@(private = "file")
_make_mh_current :: proc() -> bool {
	root := engine_root()
	built, err := os.modification_time_by_path(filepath.join({root, MAKE_MH}, context.temp_allocator) or_else "")
	if err != nil do return false
	// mh imports the prebuild's gen_core and libs/runnable, as the Makefile's MH_BIN rule says.
	for sub in ([]string{"tools/mh", "moonhug/prebuild/gen_core", "moonhug/libs/runnable"}) {
		dir := filepath.join({root, sub}, context.temp_allocator) or_else ""
		handle, oerr := os.open(dir)
		if oerr != nil do return false
		defer os.close(handle)
		entries, rerr := os.read_dir(handle, -1, context.temp_allocator)
		if rerr != nil do return false
		for e in entries {
			if filepath.ext(e.name) == ".odin" && time.diff(built, e.modification_time) > 0 do return false
		}
	}
	return true
}

// The exact command Relaunch runs, for the tooltip.
relaunch_command :: proc() -> string {
	argv := _relaunch_argv()
	if argv[0] != "odin" do argv[0] = MAKE_MH // the repository-relative name
	return strings.join(argv, " ", context.temp_allocator)
}

relaunch_pending :: proc() -> bool {
	return _relaunch.pending
}

// The library the loader runs, <repo>/builds/lib<name>, from MH_LIBRARY.
@(private = "file")
_loader_library :: proc() -> string {
	return os.lookup_env("MH_LIBRARY", context.temp_allocator) or_else ""
}

// Whether this editor is the no-plugins one, whose library is named after
// the loader mh builds for it (NOPLUGINS_BIN in tools/mh/noplugins.odin).
@(private = "file")
_no_plugins_editor :: proc() -> bool {
	return strings.has_prefix(filepath.base(_loader_library()), "libMoonHug-noplugins")
}

// The engine root: the folder above the loader's builds/ folder. A loader
// started by hand without MH_LIBRARY falls back to the checkout this editor
// was compiled from. The working directory is the project's, never the
// engine's.
engine_root :: proc() -> string {
	if lib := _loader_library(); lib != "" do return filepath.dir(filepath.dir(lib))
	context.allocator = context.temp_allocator
	// #directory ends with a separator.
	return filepath.dir(filepath.dir(strings.trim_right(#directory, "/\\")))
}

// `flip` does the opposite of the Reload setting after the build.
relaunch_request :: proc(flip := false) {
	if _relaunch.pending do return
	process, err := os.process_start({
		working_dir = engine_root(),
		command     = _relaunch_argv(),
		stdout      = os.stdout,
		stderr      = os.stderr,
	})
	if err != nil {
		log.errorf("[relaunch] cannot start `%s`: %v (is odin on PATH?)", relaunch_command(), err)
		return
	}
	_relaunch = {pending = true, process = process, restart = reload_restarts(flip), started = time.tick_now()}
	log.infof("[relaunch] building with `%s`. When it succeeds the editor %s", relaunch_command(), reload_result_text(_relaunch.restart))
}

// Once per frame. Reloads when the build is done, or drops the request when it
// failed.
relaunch_tick :: proc() {
	if !_relaunch.pending do return
	state, err := os.process_wait(_relaunch.process, 0)
	if err != nil || !state.exited do return
	restart := _relaunch.restart
	build := time.duration_seconds(time.tick_since(_relaunch.started))
	_relaunch = {}
	if state.exit_code != 0 {
		log.errorf("[relaunch] build failed (mh exit %d), the editor keeps running", state.exit_code)
		return
	}
	log.infof("[relaunch] build ready, the editor %s", reload_result_text(restart))
	reload_request(restart, fmt.tprintf("Relaunch (build %.1f s)", build))
}

// A Relaunch button: a click with Alt held does the opposite of the Reload
// setting. Call relaunch_button_tooltip right after the button.
relaunch_button_clicked :: proc(clicked: bool) {
	if clicked do relaunch_request(flip = im.GetIO().KeyAlt)
}

// Says what a click does now: the command, and what follows the build with
// the Alt key as it is held this frame. While a build runs, what was chosen.
relaunch_button_tooltip :: proc() {
	text: cstring
	if _relaunch.pending {
		text = fmt.ctprintf("Relaunch Editor\nbuilding: %s\nthen %s", relaunch_command(), reload_result_text(_relaunch.restart))
	} else if im.GetIO().KeyAlt {
		text = fmt.ctprintf("Relaunch Editor\n%s\nthen %s\nAlt is held: the opposite of the Reload setting", relaunch_command(), reload_result_text(reload_restarts(flip = true)))
	} else {
		text = fmt.ctprintf("Relaunch Editor\n%s\nthen %s\nHold Alt: %s", relaunch_command(), reload_result_text(reload_restarts()), reload_result_text(reload_restarts(flip = true)))
	}
	widgets.tooltip(text, im.HoveredFlags_AllowWhenDisabled)
}

@(menu_item={path="File/Relaunch", order=9, shortcut="", help="Rebuilds the editor and reloads it in the same process, asking about unsaved edits first"})
file_relaunch_menu :: proc() { relaunch_request() }
