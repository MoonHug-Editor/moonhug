#+build windows
package mcp_shim

import "core:os"

// Whether a process with this pid exists: reading a dead pid's info fails.
_process_alive :: proc(pid: int) -> bool {
	info, err := os.process_info_by_pid(pid, {.PPid}, context.temp_allocator)
	defer os.free_process_info(info, context.temp_allocator)
	return err == nil && .PPid in info.fields
}
