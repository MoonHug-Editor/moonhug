#+build !windows
package host

import "core:sys/posix"

// Whether a process with this pid exists. Signal 0 delivers nothing and only
// checks. A process of another user answers "not permitted", and it exists.
process_alive :: proc(pid: int) -> bool {
	return posix.kill(posix.pid_t(pid), posix.Signal(0)) == .OK || posix.errno() == .EPERM
}
