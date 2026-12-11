#+build !wasm32
package mh_log

import "core:c/libc"
import "core:sync"
import "core:time"

// libc localtime returns a buffer shared by every caller on macOS and Linux.
@(private)
_localtime_mutex: sync.Mutex

// Converts an absolute timestamp into the machine's local wall-clock time.
// Uses the C library's localtime, not core:time/timezone: on Windows that
// package links icu.lib, which Windows SDKs before 10.0.18362 lack.
local_clock_from_time :: proc(t: time.Time) -> (hour, min, sec: int) {
	secs := libc.time_t(time.to_unix_seconds(t))

	sync.mutex_lock(&_localtime_mutex)
	defer sync.mutex_unlock(&_localtime_mutex)

	if lt := libc.localtime(&secs); lt != nil {
		return int(lt.tm_hour), int(lt.tm_min), int(lt.tm_sec)
	}
	// Fall back to UTC if the C library cannot convert the time.
	return time.clock_from_time(t)
}
