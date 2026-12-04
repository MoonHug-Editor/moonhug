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
