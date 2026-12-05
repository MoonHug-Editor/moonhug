package gfx

// A reload's frozen frame (editor/reload.odin). A session that ends for a
// reload in the same process leaves its last frame to the next session,
// which shows it for its first RELOAD_FRAME_FRAMES frames while its windows
// lay out, instead of the window showing the new session build itself.
//
// - The ending session renders its UI once more into a texture the window's
//   size (reload_frame_capture), as the editor's full-window screenshot does:
//   the window's own image cannot be read on Metal.
// - The texture belongs to the GPU device, which outlives the session (Kept),
//   and passes to the next session as a property of the window, so the loader
//   (moonhug/host) carries nothing new.
// - The next session draws its frames as usual and copies the old frame over
//   the window's image before each one is shown (reload_frame_show), then
//   releases the texture.
// A reload that starts a new process closes the window, and nothing passes.

import sdl "vendor:sdl3"

// How many frames the next session shows the old frame for. Its windows lay
// out over its first frames (docked windows take a few to settle). The editor
// draws them at its full rate (keep_awake), about half a second at 60.
RELOAD_FRAME_FRAMES :: 30

@(private = "file") _PROP_TEXTURE :: "moonhug.reload_frame"
@(private = "file") _PROP_W :: "moonhug.reload_frame.w"
@(private = "file") _PROP_H :: "moonhug.reload_frame.h"

@(private = "file")
_reload_frame: struct {
	tex:   ^sdl.GPUTexture,
	w, h:  u32,
	shows: int, // frames left to show it, in the session that took it over
}

// Renders `draw` (the frame's UI) into the frozen frame, at the window's size.
// Call after the window's pass of a frame that may be the session's last, while
// the frame's command buffer is open. The last call before shutdown wins.
reload_frame_capture :: proc(clear: [4]f32, draw: proc(cmd: ^sdl.GPUCommandBuffer, rp: ^sdl.GPURenderPass)) {
	assert(!_pass.active, "reload_frame_capture runs between passes")
	swap, w, h := _swapchain_frame()
	if _gfx.cmd == nil || swap == nil || w == 0 || h == 0 do return
	// A frame taken over and still on show is not this session's to keep.
	_reload_frame.shows = 0
	if _reload_frame.tex != nil && (_reload_frame.w != w || _reload_frame.h != h) {
		sdl.ReleaseGPUTexture(_gfx.device, _reload_frame.tex)
		_reload_frame.tex = nil
	}
	if _reload_frame.tex == nil {
		// The window's format: the UI's pipelines draw to it, and the bytes are
		// copied onto the window as they are.
		_reload_frame.tex = sdl.CreateGPUTexture(_gfx.device, sdl.GPUTextureCreateInfo{
			type                 = .D2,
			format               = _gfx.swapchain_format,
			usage                = {.COLOR_TARGET, .SAMPLER},
			width                = w,
			height               = h,
			layer_count_or_depth = 1,
			num_levels           = 1,
		})
		if _reload_frame.tex == nil do return
		_reload_frame.w, _reload_frame.h = w, h
	}
	color := sdl.GPUColorTargetInfo{
		texture     = _reload_frame.tex,
		clear_color = {clear[0], clear[1], clear[2], clear[3]},
		load_op     = .CLEAR,
		store_op    = .STORE,
	}
	rp := sdl.BeginGPURenderPass(_gfx.cmd, &color, 1, nil)
	if rp == nil do return
	_stats_pass()
	draw(_gfx.cmd, rp)
	sdl.EndGPURenderPass(rp)
}

// Copies the frame the session before left over this frame's window image,
// for the first RELOAD_FRAME_FRAMES frames of a session that took over the
// window. Call after the frame's last pass, before frame_end. True when it did.
// A frame drawn during startup work (a progress overlay) passes `count` false:
// it shows the old frame without using up one of the frames it is shown for.
reload_frame_show :: proc(count := true) -> bool {
	assert(!_pass.active, "reload_frame_show runs between passes")
	if !_reload_frame_blit() do return false
	if !count do return true
	_reload_frame.shows -= 1
	// The frames go by at the full rate, not the idle one: the count is a
	// length of time.
	keep_awake()
	if _reload_frame.shows == 0 {
		// SDL releases it once the frames that copy it are done.
		sdl.ReleaseGPUTexture(_gfx.device, _reload_frame.tex)
		_reload_frame = {}
	}
	return true
}

// Puts the frame the session before left on the window as the background of
// a pass that draws over it: call between pass_begin_swapchain with no clear
// colour and its pass_end, which then draws on top (a progress window over
// the old frame). Does not count as one of the frames it is shown for.
reload_frame_show_under :: proc() -> bool {
	assert(_pass.active && _pass.clear == nil, "reload_frame_show_under runs inside pass_begin_swapchain(nil) and pass_end")
	return _reload_frame_blit()
}

// Whether this session still shows the frame of the session before.
reload_frame_showing :: proc() -> bool {
	return _reload_frame.shows > 0
}

// Copies the old frame onto this frame's window image, scaled to the window:
// it may have been resized since. Encoded outside any render pass: gfx opens
// a pass's render pass only at pass_end.
@(private = "file")
_reload_frame_blit :: proc() -> bool {
	if _reload_frame.shows <= 0 || _reload_frame.tex == nil do return false
	swap, w, h := _swapchain_frame()
	if _gfx.cmd == nil || swap == nil || w == 0 || h == 0 do return false
	sdl.BlitGPUTexture(_gfx.cmd, sdl.GPUBlitInfo{
		source      = {texture = _reload_frame.tex, w = _reload_frame.w, h = _reload_frame.h},
		destination = {texture = swap, w = w, h = h},
		load_op     = .DONT_CARE,
		filter      = .LINEAR,
	})
	return true
}

// At shutdown, with the device still there: a session that keeps the window
// for the next one leaves its frozen frame on the window, any other releases
// it.
_reload_frame_shutdown :: proc(keep: bool) {
	props := sdl.GetWindowProperties(_platform.window) if _platform.window != nil else 0
	if keep && _reload_frame.tex != nil && _reload_frame.shows == 0 && props != 0 {
		_ = sdl.SetPointerProperty(props, _PROP_TEXTURE, _reload_frame.tex)
		_ = sdl.SetNumberProperty(props, _PROP_W, sdl.Sint64(_reload_frame.w))
		_ = sdl.SetNumberProperty(props, _PROP_H, sdl.Sint64(_reload_frame.h))
	} else if _reload_frame.tex != nil {
		sdl.ReleaseGPUTexture(_gfx.device, _reload_frame.tex)
	}
	_reload_frame = {}
}

// At init of a session that took over the window: the frame the session
// before left on it, shown over this session's first frames.
_reload_frame_take_over :: proc() {
	props := sdl.GetWindowProperties(_platform.window)
	if props == 0 do return
	tex := (^sdl.GPUTexture)(sdl.GetPointerProperty(props, _PROP_TEXTURE, nil))
	if tex == nil do return
	_reload_frame = {
		tex   = tex,
		w     = u32(sdl.GetNumberProperty(props, _PROP_W, 0)),
		h     = u32(sdl.GetNumberProperty(props, _PROP_H, 0)),
		shows = RELOAD_FRAME_FRAMES,
	}
	_ = sdl.ClearProperty(props, _PROP_TEXTURE)
	_ = sdl.ClearProperty(props, _PROP_W)
	_ = sdl.ClearProperty(props, _PROP_H)
	if _reload_frame.w == 0 || _reload_frame.h == 0 {
		sdl.ReleaseGPUTexture(_gfx.device, tex)
		_reload_frame = {}
	}
}
