#+build windows
package process

import win32 "core:sys/windows"

// GetExitCodeProcess's code for a process that has not exited (core:sys/windows
// does not name it).
@(private = "file")
STILL_ACTIVE :: 259

// Whether a process with this pid is running. A process of another user may
// refuse to be opened, and it exists.
alive :: proc(pid: int) -> bool {
	h := win32.OpenProcess(win32.PROCESS_QUERY_LIMITED_INFORMATION, false, win32.DWORD(pid))
	if h == nil do return win32.GetLastError() == win32.ERROR_ACCESS_DENIED
	defer win32.CloseHandle(h)
	code: win32.DWORD
	if !win32.GetExitCodeProcess(h, &code) do return true
	return code == STILL_ACTIVE
}
