#+build windows
package host

import "core:os"
import win32 "core:sys/windows"

// Whether a process with this pid is running. A process of another user may
// refuse to be opened, and it exists.
process_alive :: proc(pid: int) -> bool {
	h := win32.OpenProcess(win32.PROCESS_QUERY_LIMITED_INFORMATION, false, win32.DWORD(pid))
	if h == nil do return win32.GetLastError() == win32.ERROR_ACCESS_DENIED
	defer win32.CloseHandle(h)
	code: win32.DWORD
	if !win32.GetExitCodeProcess(h, &code) do return true
	return code == STILL_ACTIVE
}

// GetExitCodeProcess's code for a process that has not exited (core:sys/windows
// does not name it).
@(private = "file")
STILL_ACTIVE :: 259

// Windows has no exec, so the new run is a child of this process: the same
// arguments, environment, working folder and console. This process waits for
// it and exits with its code, so whoever started the editor (mh, a terminal)
// still waits on the process it started. The child has a pid of its own and
// names its copies by it. Returns only when the child could not start.
restart_process :: proc(program: string, arguments: []cstring) {
	command := make([dynamic]string, 0, len(arguments))
	append(&command, program)
	for a in arguments[1:] do append(&command, string(a))
	p, err := os.process_start({command = command[:], stdin = os.stdin, stdout = os.stdout, stderr = os.stderr})
	if err != nil do return
	state, _ := os.process_wait(p)
	os.exit(state.exit_code)
}

// Windows has no alternate signal stack to set (process_posix.odin).
signal_stack_install :: proc() {}
