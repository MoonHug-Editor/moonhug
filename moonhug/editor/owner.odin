package editor

// The editor's owner: the process named by --owner-pid=<pid>, the driver that
// started this editor (a scenario run, a script). Once the owner is gone the
// editor quits, without asking about unsaved files: nobody is left to answer.
// An editor started without the argument has no owner.

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import "moonhug:libs/log"
import "moonhug:libs/process"

OWNER_ARG :: "--owner-pid="

@(private = "file")
OWNER_CHECK_EVERY :: time.Second

@(private = "file")
_owner: struct {
	pid:     int,
	checked: time.Tick,
}

// Reads the argument. A reload keeps the process and its arguments, and a
// restart passes them on, so every session reads the same owner.
owner_init :: proc() {
	for arg in os.args[1:] {
		if !strings.has_prefix(arg, OWNER_ARG) do continue
		pid, ok := strconv.parse_int(arg[len(OWNER_ARG):], 10)
		if !ok || pid <= 0 do fmt.panicf("%s takes a process id, got %q", OWNER_ARG, arg[len(OWNER_ARG):])
		_owner.pid = pid
	}
	_owner.checked = time.tick_now()
}

// Once a frame: asks for the quit when the owner is gone.
owner_tick :: proc() {
	if _owner.pid == 0 || time.tick_since(_owner.checked) < OWNER_CHECK_EVERY do return
	_owner.checked = time.tick_now()
	if process.alive(_owner.pid) do return
	log.infof("[editor] the owner process %d is gone, quitting", _owner.pid)
	_owner.pid = 0
	quit_now()
}
