package editor

// The editor's progress sink: draws a pumped frame per report while
// blocking work runs on the main thread (startup init, import passes).
// Installed after imgui init and before EditorInit fires, so the window
// shows progress instead of a black square.
//
// Each pump is a complete minimal frame through the SAME begin/end path as
// the main loop — swapchain state stays consistent. Throttled so per-item
// reports cost nothing.

import "core:time"
import sdl "vendor:sdl3"
import gfx "moonhug:libs/gfx"
import im "moonhug:external/odin-imgui"
import im_sdl "moonhug:external/odin-imgui/imgui_impl_sdl3"
import im_sdlgpu "moonhug:external/odin-imgui/imgui_impl_sdlgpu3"
import "moonhug:editor/progress"
import "core:fmt"

@(private = "file")
_progress_last_pump: time.Tick

// True while the main loop has a frame in flight — a report from inside a
// frame must NOT pump (nested frame_begin corrupts the swapchain). The
// work still runs, only the redraw is skipped.
@(private = "file")
_in_main_frame: bool

progress_overlay_install :: proc() {
	progress.set_sink(_progress_pump)
}

// A frame of the startup screen drawn now, whatever the throttle says. The
// main loop's start calls it before and after it shows the window, so the
// window's first image is already in the theme's colours.
progress_overlay_first_frame :: proc() {
	_progress_last_pump = {}
	_progress_pump("Starting MoonHug", "", -1)
}

// What the main window is cleared to before imgui draws: the theme's window
// colour, so a frame with nothing over part of the window is still in theme.
theme_clear_color :: proc() -> [4]f32 {
	c := im.GetStyle().Colors[im.Col.WindowBg]
	return {c.x, c.y, c.z, 1}
}

progress_overlay_frame_scope :: proc(active: bool) {
	_in_main_frame = active
}

@(private = "file")
_progress_pump :: proc(title, info: string, fraction: f32) {
	if _in_main_frame do return
	now := time.tick_now()
	if time.tick_diff(_progress_last_pump, now) < 33 * time.Millisecond do return
	_progress_last_pump = now

	// Keep the OS responsive (no beachball) — the backend consumes the
	// events, input snapshots resume with the real loop.
	gfx.poll_events(proc(e: ^sdl.Event) { im_sdl.ProcessEvent(e) })

	if !gfx.frame_begin() do return
	im_sdlgpu.NewFrame()
	im_sdl.NewFrame()
	im.NewFrame()

	vp := im.GetMainViewport()
	im.SetNextWindowPos(
		im.Vec2{vp.Pos.x + vp.Size.x * 0.5, vp.Pos.y + vp.Size.y * 0.5},
		.Always, im.Vec2{0.5, 0.5},
	)
	im.SetNextWindowSize(im.Vec2{420, 0}, .Always)
	if im.Begin("##progress_overlay", nil,
		{.NoTitleBar, .NoResize, .NoMove, .NoCollapse, .NoSavedSettings, .NoDocking}) {
		im.TextUnformatted(fmt.ctprintf("%s", title))
		if fraction >= 0 {
			im.ProgressBar(clamp(fraction, 0, 1), im.Vec2{-1, 0})
		} else {
			// Indeterminate: imgui's moving-bar idiom for unknown totals.
			im.ProgressBar(-1 * f32(im.GetTime()), im.Vec2{-1, 0}, "")
		}
		im.TextDisabled("%s", fmt.ctprintf("%s", info))
	}
	im.End()

	im.Render()
	dd := im.GetDrawData()
	im_sdlgpu.PrepareDrawData(dd, gfx.command_buffer())
	// A reloaded session's startup work (the asset refresh) shows its progress
	// over the last frame of the session before instead of an empty window:
	// the old frame is the background, and the pass draws on it with no clear.
	// These frames do not count toward the frames the main loop shows it for.
	frozen := gfx.reload_frame_showing()
	clear: Maybe([4]f32) = theme_clear_color()
	if frozen do clear = nil
	if gfx.pass_begin_swapchain(clear, depth = false) {
		if frozen do gfx.reload_frame_show_under()
		gfx.pass_end(proc(cmd: ^sdl.GPUCommandBuffer, rp: ^sdl.GPURenderPass) {
			imgui_render_draw_data(im.GetDrawData(), cmd, rp)
		})
	}
	gfx.frame_end()
	imgui_platform_windows()
}
