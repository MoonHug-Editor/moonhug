// Window, event pump, and frame timing on SDL3. Input state lives in the
// libs/input package — poll_events feeds it events, call sites read it
// through `import "moonhug:libs/input"` and never touch SDL directly.
//
// gfx never imports engine: it knows nothing about assets, scenes, or
// components. See plugins/engine/docs/SDL3Renderer.md.
package gfx

import "core:c"
import "core:strings"
import sdl "vendor:sdl3"
import "moonhug:libs/input"

_platform: struct {
	window:         ^sdl.Window,
	adopted:        bool, // the window is the session's before (gfx.Kept)
	quit_requested: bool,
	perf_freq:      f64,
	last_counter:   u64,
	awake_until:    u64, // performance counter: keep_awake's deadline
	delta:          f32,
}

// Creates the SDL window (hidden when show=false so the caller can apply
// saved geometry first, then show_window). GPU device setup lives in
// init() in gfx.odin, which calls this.
//
// With `adopt`, the window the session before left (gfx.Kept), SDL is already
// initialized and the window keeps its place, size and visibility.
_platform_init :: proc(title: cstring, width, height: i32, show := true, adopt: ^sdl.Window = nil) -> bool {
	if adopt != nil {
		_platform.window = adopt
		_platform.adopted = true
		_ = sdl.SetWindowTitle(adopt, title)
	} else {
		if !sdl.Init({.VIDEO, .GAMEPAD}) {
			return false
		}
		// The click that gives the window focus is delivered as a click too, as
		// a game expects (macOS swallows it by default).
		_ = sdl.SetHint(sdl.HINT_MOUSE_FOCUS_CLICKTHROUGH, "1")
		flags := sdl.WindowFlags{.RESIZABLE, .HIGH_PIXEL_DENSITY}
		if !show do flags += {.HIDDEN}
		// In a browser the canvas takes the whole page and follows its size.
		when ODIN_ARCH == .wasm32 do flags += {.FILL_DOCUMENT}
		_platform.window = sdl.CreateWindow(title, width, height, flags)
		if _platform.window == nil {
			sdl.Quit()
			return false
		}
	}
	input.attach_window(_platform.window, adopted = adopt != nil)
	_platform.perf_freq = f64(sdl.GetPerformanceFrequency())
	_platform.last_counter = sdl.GetPerformanceCounter()
	return true
}

// With `keep` the window and SDL stay for the next session (gfx.Kept).
_platform_shutdown :: proc(keep := false) {
	input.detach_window()
	if keep {
		_platform = {}
		return
	}
	if _platform.window != nil {
		sdl.DestroyWindow(_platform.window)
		_platform.window = nil
	}
	sdl.Quit()
}

// Escape hatch for the editor's imgui platform backend init.
window :: proc() -> ^sdl.Window {
	return _platform.window
}

// Whether the window is the one the session before left (gfx.Kept): it is
// already placed, sized and shown.
window_adopted :: proc() -> bool {
	return _platform.adopted
}

show_window :: proc() {
	// A window that is on screen already stays where it is in the window
	// order: a reload must not take the focus from another program.
	if _platform.adopted && .HIDDEN not_in sdl.GetWindowFlags(_platform.window) do return
	sdl.ShowWindow(_platform.window)
	// ShowWindow maps the window but doesn't activate the app (macOS): a
	// window created HIDDEN (editor: saved geometry applies before first
	// present) would start behind everything. RaiseWindow activates + focuses.
	_ = sdl.RaiseWindow(_platform.window)
}

// Drains the SDL event queue once per frame: updates the input snapshot and
// forwards every event to event_cb (the editor passes imgui's ProcessEvent).
// Drains the event queue. `wait_ms` first waits that long in the kernel,
// never spinning: `wake_on_event` ends the wait at the first event (an idle
// editor answers input at once), otherwise the wait runs its full length (a
// frame-rate cap). Returns whether any event arrived.
poll_events :: proc(event_cb: proc(e: ^sdl.Event) = nil, wait_ms: u32 = 0, wake_on_event := true) -> (had_event: bool) {
	input.frame_reset()
	ws := window_size()
	input.default_viewport({f32(ws.x), f32(ws.y)})
	handle :: proc(e: ^sdl.Event, event_cb: proc(e: ^sdl.Event)) {
		if event_cb != nil do event_cb(e)
		#partial switch e.type {
		case .QUIT:
			_platform.quit_requested = true
		case .WINDOW_CLOSE_REQUESTED:
			// Only the main window quits. Other windows (the editor's
			// floating views) close through their owner, which got the event
			// from event_cb.
			if e.window.windowID == sdl.GetWindowID(_platform.window) do _platform.quit_requested = true
		case:
			input.apply_event(e)
		}
	}
	e: sdl.Event
	if wait_ms > 0 {
		if wake_on_event {
			if sdl.WaitEventTimeout(&e, i32(wait_ms)) {
				handle(&e, event_cb)
				had_event = true
			}
		} else {
			// A browser paces the frames itself, and a frame there must not block.
			when ODIN_ARCH != .wasm32 do sdl.Delay(wait_ms)
		}
	}
	for sdl.PollEvent(&e) {
		handle(&e, event_cb)
		had_event = true
	}
	input.sync_global_mouse()
	return
}

// Asks a host that throttles idle frames (the editor) to keep drawing at its
// full rate for `seconds`. Anything that changes on screen without input
// calls it every frame it runs: a playing preview, a run in progress.
keep_awake :: proc(seconds: f32 = 0.5) {
	until := sdl.GetPerformanceCounter() + u64(f64(seconds) * _platform.perf_freq)
	if until > _platform.awake_until do _platform.awake_until = until
}

// Whether keep_awake's deadline is still ahead.
awake :: proc() -> bool {
	return sdl.GetPerformanceCounter() < _platform.awake_until
}

// Seconds since `counter`, a value of perf_counter().
seconds_since :: proc(counter: u64) -> f64 {
	return f64(sdl.GetPerformanceCounter() - counter) / _platform.perf_freq
}

perf_counter :: proc() -> u64 {
	return sdl.GetPerformanceCounter()
}

quit_requested :: proc() -> bool {
	return _platform.quit_requested
}

request_quit :: proc() {
	_platform.quit_requested = true
}

// Withdraws a quit the window or the system asked for, when the editor asks
// about unsaved files first and the answer is Cancel.
cancel_quit :: proc() {
	_platform.quit_requested = false
}

// Computes the frame's dt (called from frame_begin in gfx.odin). Frame pacing
// itself comes from swapchain vsync — there is no SetTargetFPS equivalent;
// dt-based logic handles 120Hz fine.
_platform_frame_tick :: proc() {
	now := sdl.GetPerformanceCounter()
	_platform.delta = f32(f64(now - _platform.last_counter) / _platform.perf_freq)
	_platform.last_counter = now
	// Clamp huge gaps (debugger pause, window drag) so dt-driven logic
	// doesn't explode.
	if _platform.delta > 0.25 do _platform.delta = 0.25
}

delta_time :: proc() -> f32 {
	return _platform.delta
}

window_size :: proc() -> [2]i32 {
	w, h: i32
	sdl.GetWindowSize(_platform.window, &w, &h)
	return {w, h}
}

// Framebuffer pixels (differs from window_size on HiDPI).
pixel_size :: proc() -> [2]i32 {
	w, h: i32
	sdl.GetWindowSizeInPixels(_platform.window, &w, &h)
	return {w, h}
}

window_position :: proc() -> [2]i32 {
	x, y: i32
	sdl.GetWindowPosition(_platform.window, &x, &y)
	return {x, y}
}

set_window_geometry :: proc(x, y, w, h: i32) {
	sdl.SetWindowSize(_platform.window, w, h)
	sdl.SetWindowPosition(_platform.window, x, y)
}

// Usable bounds (x, y, w, h) of every connected display, in the coordinates
// window positions use. A display left of or above the main one has negative
// coordinates. Temp-allocated by default.
displays_usable_bounds :: proc(allocator := context.temp_allocator) -> [][4]i32 {
	count: c.int
	ids := sdl.GetDisplays(&count)
	if ids == nil do return nil
	defer sdl.free(ids)
	out := make([dynamic][4]i32, 0, int(count), allocator)
	for i in 0 ..< int(count) {
		rect: sdl.Rect
		if sdl.GetDisplayUsableBounds(ids[i], &rect) do append(&out, [4]i32{rect.x, rect.y, rect.w, rect.h})
	}
	return out[:]
}

// True while the window is minimized: its position and size then say nothing
// worth saving.
window_minimized :: proc() -> bool {
	return .MINIMIZED in sdl.GetWindowFlags(_platform.window)
}

// Usable bounds (excluding menu bar/dock) of the display the window is on.
display_usable_bounds :: proc() -> (x, y, w, h: i32) {
	display := sdl.GetDisplayForWindow(_platform.window)
	rect: sdl.Rect
	if sdl.GetDisplayUsableBounds(display, &rect) {
		return rect.x, rect.y, rect.w, rect.h
	}
	return 0, 0, 1280, 800
}

// The folder the platform gives this user for an application's own files,
// made when missing, with no separator at the end: `%APPDATA%\org\app` on
// Windows, `~/Library/Application Support/org/app` on macOS, `~/.local/share/org/app`
// on Linux. An empty org is left out of the path. Temp-allocated, "" when the
// platform gives none.
pref_path :: proc(org, app: string) -> string {
	raw := sdl.GetPrefPath(strings.clone_to_cstring(org, context.temp_allocator), strings.clone_to_cstring(app, context.temp_allocator))
	if raw == nil do return ""
	defer sdl.free(raw)
	path := strings.clone(string(cstring(raw)), context.temp_allocator)
	return strings.trim_right(path, "/\\")
}
