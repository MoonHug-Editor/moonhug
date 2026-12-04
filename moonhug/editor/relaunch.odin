package editor

// Relaunch: rebuild the editor the way it was built, and reload it.
//
// tools/mh launches the editor with MH_LAUNCH=<mode> ("run" or "debug"). The
// Relaunch button runs `odin run tools/mh -- build`, with `--debug` for a
// debug editor, and the editor keeps running while that builds. A build that
// succeeds leaves the new library on disk, and the editor reloads it
// (reload.odin): the session ends through the normal quit, with unsaved files
// asked about and the settings saved, and the next session starts in the same
// process. A failed build changes nothing: the editor stays up and the
// compiler output is in the terminal the editor runs in.
//
// Without MH_LAUNCH (the loader started by hand) the mode comes from how this
// library was compiled: ODIN_DEBUG picks the debug build.

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "moonhug:libs/log"

@(private = "file")
_relaunch: struct {
	pending: bool,
	process: os.Process,
}

// The mh mode the editor runs in: the one that started it, or, for a loader
// started by hand, the one matching its build.
relaunch_mode :: proc() -> string {
	if mode, ok := os.lookup_env("MH_LAUNCH", context.temp_allocator); ok && mode != "" {
		return mode
	}
	return "debug" when ODIN_DEBUG else "run"
}

// The exact command Relaunch runs, for the tooltip.
relaunch_command :: proc() -> string {
	return fmt.tprintf("odin run tools/mh -- build%s", " --debug" if relaunch_mode() == "debug" else "")
}

relaunch_pending :: proc() -> bool {
	return _relaunch.pending
}

// The repository root: the working directory is normalized to moonhug/ at
// startup, so the root is one level up.
@(private = "file")
_repo_root :: proc() -> string {
	cwd, err := os.get_working_directory(context.temp_allocator)
	if err != nil do return ".."
	return filepath.dir(cwd)
}

relaunch_request :: proc() {
	if _relaunch.pending do return
	command := make([dynamic]string, context.temp_allocator)
	append(&command, "odin", "run", "tools/mh", "--", "build")
	if relaunch_mode() == "debug" do append(&command, "--debug")
	process, err := os.process_start({
		working_dir = _repo_root(),
		command     = command[:],
		stdout      = os.stdout,
		stderr      = os.stderr,
	})
	if err != nil {
		log.errorf("[relaunch] cannot start `%s`: %v (is odin on PATH?)", relaunch_command(), err)
		return
	}
	_relaunch = {pending = true, process = process}
	log.infof("[relaunch] building with `%s`, the editor reloads when it succeeds", relaunch_command())
}

// Once per frame. Reloads when the build is done, or drops the request when it
// failed.
relaunch_tick :: proc() {
	if !_relaunch.pending do return
	state, err := os.process_wait(_relaunch.process, 0)
	if err != nil || !state.exited do return
	_relaunch = {}
	if state.exit_code != 0 {
		log.errorf("[relaunch] build failed (mh exit %d), the editor keeps running", state.exit_code)
		return
	}
	log.infof("[relaunch] build ready, reloading")
	reload_request()
}

@(menu_item={path="File/Relaunch", order=9, shortcut="", help="Rebuilds the editor and reloads it in the same process, asking about unsaved edits first"})
file_relaunch_menu :: proc() { relaunch_request() }
