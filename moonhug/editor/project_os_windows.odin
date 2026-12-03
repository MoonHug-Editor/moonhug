
#+build windows
package editor

// Windows file-manager integration for the Project window.
// Trash is recoverable through the Windows Recycle Bin.

import "core:fmt"
import "core:os"
import "core:path/filepath"
import win "core:sys/windows"

// Resolves project-relative paths before passing them to Windows shell APIs.
_project_os_absolute_path :: proc(path: string) -> (string, bool) {
	abs, err := filepath.abs(path, context.temp_allocator)
	if err != nil do return "", false
	return abs, true
}

// Moves a file or directory into the Windows Recycle Bin.
file_move_to_trash :: proc(path: string) -> bool {
	if !os.exists(path) do return false

	abs := _project_os_absolute_path(path) or_return

	// SHFileOperationW requires a double-null-terminated UTF-16 path list.
	utf16 := win.utf8_to_utf16(abs, context.temp_allocator)
	if len(utf16) == 0 do return false

	double_null := make([]u16, len(utf16) + 2, context.temp_allocator)
	if double_null == nil do return false

	copy(double_null, utf16)
	double_null[len(utf16)] = 0
	double_null[len(utf16) + 1] = 0

	operation := win.SHFILEOPSTRUCTW {
		wFunc  = win.FO_DELETE,
		pFrom  = cstring16(raw_data(double_null)),
		fFlags = win.FILEOP_FLAGS(
			win.FOF_ALLOWUNDO | win.FOF_NOCONFIRMATION | win.FOF_SILENT | win.FOF_WANTNUKEWARNING,
		),
	}

	result := win.SHFileOperationW(&operation)
	return result == 0 && !operation.fAnyOperationsAborted
}

// Opens the file with its OS-associated application.
file_open_in_os :: proc(path: string) -> bool {
	if !os.exists(path) do return false

	abs := _project_os_absolute_path(path) or_return
	verb := win.utf8_to_wstring("open", context.temp_allocator)
	target := win.utf8_to_wstring(abs, context.temp_allocator)

	if verb == nil || target == nil do return false

	result := win.ShellExecuteW(nil, verb, target, nil, nil, win.SW_SHOWNORMAL)

	// ShellExecuteW succeeds when its result is greater than 32.
	return uintptr(result) > 32
}

// Opens Explorer and selects the requested file or directory.
file_reveal_in_os :: proc(path: string) -> bool {
	if !os.exists(path) do return false

	abs := _project_os_absolute_path(path) or_return
	verb := win.utf8_to_wstring("open", context.temp_allocator)
	explorer := win.utf8_to_wstring("explorer.exe", context.temp_allocator)
	params := win.utf8_to_wstring(fmt.tprintf("/select,\"%s\"", abs), context.temp_allocator)

	if verb == nil || explorer == nil || params == nil do return false

	result := win.ShellExecuteW(nil, verb, explorer, params, nil, win.SW_SHOWNORMAL)

	return uintptr(result) > 32
}

// A folder's modification time in nanoseconds.
project_dir_mtime_ns :: proc(path: string) -> i64 {
	info, err := os.stat(path, context.temp_allocator)
	if err != nil do return 0
	defer os.file_info_delete(info, context.temp_allocator)
	return info.modification_time._nsec
}
