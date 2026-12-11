#+build wasm32
package mh_log

import "core:time"

// The wall-clock time of a timestamp. A browser build has no C library
// localtime to ask, so this is UTC.
local_clock_from_time :: proc(t: time.Time) -> (hour, min, sec: int) {
	return time.clock_from_time(t)
}
