#+build !windows
package mcp_shim

import "core:sys/posix"

// Whether a process with this pid exists. Signal 0 delivers nothing and only
// checks, so a dead pid fails.
_process_alive :: proc(pid: int) -> bool {
	return posix.kill(posix.pid_t(pid), posix.Signal(0)) == .OK
}
