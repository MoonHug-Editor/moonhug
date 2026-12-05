#+build !windows
package host

import "core:strings"
import "core:sys/posix"

// Whether a process with this pid exists. Signal 0 delivers nothing and only
// checks. A process of another user answers "not permitted", and it exists.
process_alive :: proc(pid: int) -> bool {
	return posix.kill(posix.pid_t(pid), posix.Signal(0)) == .OK || posix.errno() == .EPERM
}

// Replaces this process with a new run of `program`: the same pid, the same
// terminal, and nothing else of the old process. Returns only on failure.
restart_process :: proc(program: string, arguments: []cstring) {
	argv := make([dynamic]cstring, 0, len(arguments) + 1)
	append(&argv, ..arguments)
	append(&argv, nil)
	posix.execv(strings.clone_to_cstring(program), raw_data(argv))
}

// The alternate stack signal handlers run on, for the whole process. A session
// installs handlers that use one (libs/crash_journal) and keeps the one it
// finds. Without this the first session would give the main thread a buffer
// of its own library copy, and every later session's handlers would run on
// memory of the first.
@(private = "file")
_signal_stack: [1 << 18]u8

signal_stack_install :: proc() {
	stack := posix.stack_t{ss_sp = raw_data(_signal_stack[:]), ss_size = len(_signal_stack)}
	if posix.sigaltstack(&stack, nil) != .OK do panic("cannot set the signal stack")
}
