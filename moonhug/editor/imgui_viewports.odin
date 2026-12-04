package editor

// Floating windows: an editor window dragged outside the main window floats on its own
// (Dear ImGui multi-viewports, `io.ConfigFlags` .ViewportsEnable, set
// in main.odin). The SDL3 platform backend creates, moves and closes those
// windows and routes their input, and the SDLGPU3 renderer backend draws and
// presents each one with its own command buffer. A window dragged back over the
// main window merges into it again.
//
// The Odin binding does not declare the two calls that drive the windows each
// frame, so they are declared here against the same library.
//
// Each floating window draws through _render_floating_window instead of the
// backend's own handler. The backend takes the window's swapchain image with
// SDL_AcquireGPUSwapchainTexture, which never waits and skips the frame when
// SDL answers that the image is still in flight. SDL 3.4.14's Metal backend
// answers that question inverted (gfx.odin, fence_query_inverted), so after
// the first frame every frame is skipped and the window keeps its first image.
// The replacement waits for the image, as gfx does for the main window.

import "base:runtime"
import "core:fmt"
import sdl "vendor:sdl3"
import im "moonhug:external/odin-imgui"
import im_sdlgpu "moonhug:external/odin-imgui/imgui_impl_sdlgpu3"
import gfx "moonhug:libs/gfx"

when ODIN_OS == .Windows {
	foreign import _imgui_viewports_lib {"../external/odin-imgui/" + im.IMGUI_LIB_NAME}
} else {
	foreign import _imgui_viewports_lib {"../external/odin-imgui/" + im.IMGUI_LIB_NAME, "system:c++"}
}

@(default_calling_convention = "c")
foreign _imgui_viewports_lib {
	@(link_name = "ImGui_UpdatePlatformWindows")
	_imgui_update_platform_windows :: proc() ---
	@(link_name = "ImGui_RenderPlatformWindowsDefault")
	_imgui_render_platform_windows_default :: proc(platform_render_arg, renderer_render_arg: rawptr) ---
}

// Installs the floating windows' draw handler. Call after the SDLGPU3 backend
// is initialized, which installs its own.
imgui_viewports_init :: proc() {
	if .ViewportsEnable not_in im.GetIO().ConfigFlags do return

	pio := im.GetPlatformIO()
    pio.Renderer_CreateWindow = _claim_floating_window
    pio.Renderer_DestroyWindow = _release_floating_window
    pio.Renderer_RenderWindow = _render_floating_window
}

@(private = "file")
_claim_floating_window :: proc "c" (vp: ^im.Viewport) {
	context = runtime.default_context()
	vp.RendererUserData = nil

	id := sdl.WindowID(uintptr(vp.PlatformHandle))
	window := sdl.GetWindowFromID(id)

	if window == nil {
		fmt.eprintfln("[ImGui] SDL viewport window %d not found", id)
		return
	}

	if !sdl.ClaimWindowForGPUDevice(gfx.device(), window) {
		fmt.eprintfln("[ImGui] GPU claim failed for window %d: %s", id, sdl.GetError())
		return
	}

	if !sdl.SetGPUSwapchainParameters(gfx.device(), window, .SDR, .VSYNC) {
		fmt.eprintfln("[ImGui] Swapchain setup failed for window %d: %s", id, sdl.GetError())
		sdl.ReleaseWindowFromGPUDevice(gfx.device(), window)
		return
	}

	vp.RendererUserData = vp.PlatformHandle
}

@(private = "file")
_release_floating_window :: proc "c" (vp: ^im.Viewport) {
	context = runtime.default_context()

	if vp.RendererUserData == nil do return

	id := sdl.WindowID(uintptr(vp.PlatformHandle))
	window := sdl.GetWindowFromID(id)

	if window != nil {
		sdl.ReleaseWindowFromGPUDevice(gfx.device(), window)
	}

	vp.RendererUserData = nil
}

// Draws one floating window's frame into its swapchain image, waiting for the
// image, and submits it.
@(private = "file")
_render_floating_window :: proc "c" (vp: ^im.Viewport, render_arg: rawptr) {
	if vp.RendererUserData == nil do return

	context = runtime.default_context()
	window := sdl.GetWindowFromID(sdl.WindowID(uintptr(vp.PlatformHandle)))
	cmd := sdl.AcquireGPUCommandBuffer(gfx.device())
	if cmd == nil do return
	image: ^sdl.GPUTexture
	if sdl.WaitAndAcquireGPUSwapchainTexture(cmd, window, &image, nil, nil) && image != nil {
		im_sdlgpu.PrepareDrawData(vp.DrawData_, cmd)
        target := sdl.GPUColorTargetInfo{texture = image, clear_color = {0, 0, 0, 1}, load_op = .CLEAR, store_op = .STORE}
		pass := sdl.BeginGPURenderPass(cmd, &target, 1, nil)
		imgui_render_draw_data(vp.DrawData_, cmd, pass)
		sdl.EndGPURenderPass(pass)
	}
	_ = sdl.SubmitGPUCommandBuffer(cmd)
}

// Creates, moves, resizes and closes the floating windows, then
// draws and presents them. Called after every imgui frame is rendered and the
// main window presented: imgui asserts on the next frame when a frame skips it.
// The scene and Game windows' images, drawn into the main window's command
// buffer, are finished by then, since one GPU queue runs submissions in order.
imgui_platform_windows :: proc() {
	if .ViewportsEnable not_in im.GetIO().ConfigFlags do return
	_imgui_update_platform_windows()
	_imgui_render_platform_windows_default(nil, nil)
}

// Draws imgui's draw data `dd` in render pass `pass`: every call that draws
// imgui goes through here. A command that draws nothing is dropped first.
// imgui allows one ("very rare but can technically be manufactured by user
// code", its Metal backend's notes), and its Metal backend skips it, since
// Metal's validation stops the process on a draw with no indices. The SDL
// GPU backend draws every command, so on Metal one such command would end
// the editor.
imgui_render_draw_data :: proc(dd: ^im.DrawData, cmd: ^sdl.GPUCommandBuffer, pass: ^sdl.GPURenderPass) {
	if dd == nil do return
	for list in ([^]^im.DrawList)(dd.CmdLists.Data)[:dd.CmdLists.Size] {
		if list == nil do continue
		cmds := ([^]im.DrawCmd)(list.CmdBuffer.Data)[:list.CmdBuffer.Size]
		kept: i32 = 0
		for c in cmds {
			if c.ElemCount == 0 && c.UserCallback == nil do continue
			cmds[kept] = c
			kept += 1
		}
		list.CmdBuffer.Size = kept
	}
	im_sdlgpu.RenderDrawData(dd, cmd, pass)
}
