#+build wasm32
package engine

import "base:runtime"
import "core:sys/wasm/wasi"
import "moonhug:libs/core"

// The browser build of the standalone player. A page owns the frame loop, so
// the generated mh_web_start and mh_web_frame exports call these with the
// game's __standalone_start and __standalone_frame.

@(private = "file")
_web_context: runtime.Context

// Nothing calls Odin's entry point in an object build, so the global
// initializers and @(init) procedures run here, before the game starts.
web_start :: proc "c" (start: proc() -> bool) -> bool {
	context = runtime.default_context()
	_web_args()
	runtime._startup_runtime()
	_web_context = context
	if !start() do return false
	_web_context.user_ptr = core.user_context
	return true
}

web_frame :: proc "c" (frame: proc() -> bool) -> bool {
	context = _web_context
	return frame()
}

// The program arguments, which Odin's own entry point reads before anything
// else. The page supplies them.
@(private = "file")
_web_args :: proc() {
	count, size, err := wasi.args_sizes_get()
	if err != .SUCCESS || count == 0 do return
	args := make([]cstring, count)
	buf := make([]byte, size)
	if wasi.args_get(raw_data(args), raw_data(buf)) != .SUCCESS do return
	runtime.args__ = args
}
