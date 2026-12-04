#+build windows
package mh

import "core:os"

// process_alive reports whether a process with this pid exists: opening a
// handle to a dead pid fails.
process_alive :: proc(pid: int) -> bool {
    info, err := os.process_info_by_pid(pid, {.PPid}, context.temp_allocator)
    defer os.free_process_info(info, context.temp_allocator)

    return .PPid in info.fields && err == nil
}
