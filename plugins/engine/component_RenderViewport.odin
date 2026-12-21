package engine

import gfx "moonhug:libs/gfx"

// A render pass output: draws a camera (or channel view) either to the main
// screen (stacked ascending by `order`) or into an offscreen RenderTexture
// (for 3D objects in UI, minimaps, portals, security cameras).
//
// When a scene has no enabled RenderViewport, `render_world_cameras` runs one
// implicit Screen viewport on channel "Main", so simple scenes with 1+ Cameras
// work out of the box with 1 render pass.
@(component={max=16, menu="Rendering/RenderViewport", icon="VIEW_QUILT"})
@(typ_guid={guid = "d4e81f2a-6b3c-4a91-9e5d-1c7f8a2b4e60"})
RenderViewport :: struct {
	using base:         CompData `inspect:"-"`,
	// Draw order when stacking multiple Screen viewports (lower draws first).
	order:              i32 `decor:tooltip(desc="Draw order when stacking multiple Screen viewports (lower draws first).")`,
	// Render pipeline lane override. Empty uses the resolved camera's lane (or Main).
	render_lane:        string `decor:tooltip(desc="Render pipeline lane override (defined in the active .renderpipeline asset). Empty uses the camera's lane or Main.")`,
	// Viewport group to resolve when `camera` is empty. Empty is Main.
	viewport_id:        string `decor:tooltip(desc="Viewport group to resolve when Camera is unset (matched against Camera.viewport_id). Empty uses Main.")`,
	// Optional explicit camera. When set, renders this camera directly
	// (ignoring channel selection — ideal for UI 3D portraits or overlays).
	camera:             Ref_Local `ref:"Camera" decor:tooltip(desc="Optional explicit Camera to render directly, bypassing viewport_id selection (ideal for 3D-in-UI or overlays).")`,
	// Clear color buffer before drawing. Turn off for stacked overlay viewports.
	clear:              bool `decor:tooltip(desc="Clear the target before drawing. Disable on stacked overlay viewports.")`,
	// Render into an offscreen RenderTexture instead of the Screen.
	use_render_texture: bool `decor:tooltip(desc="Render into an offscreen RenderTexture instead of the Screen (for 3D-in-UI, minimaps, portals).")`,
	rt_width:           i32 `show_if:"use_render_texture=true" decor:min(1) decor:tooltip(desc="Offscreen RenderTexture width in pixels.")`,
	rt_height:          i32 `show_if:"use_render_texture=true" decor:min(1) decor:tooltip(desc="Offscreen RenderTexture height in pixels.")`,
	rt:                 ^gfx.Render_Target `json:"-" inspect:"-"`,
}

type_reset_RenderViewport :: proc(vp: ^RenderViewport) {
	vp.order = 0
	vp.clear = true
	vp.use_render_texture = false
	vp.rt_width = 512
	vp.rt_height = 512
}

type_cleanup_RenderViewport :: proc(vp: ^RenderViewport) {
	delete(vp.render_lane)
	delete(vp.viewport_id)
	if vp.rt != nil {
		render_view_pool_destroy(vp.rt)
		gfx.rt_destroy(vp.rt)
		vp.rt = nil
	}
	comp_zero(vp)
}

// Returns the color texture of an offscreen RenderViewport (for UI Images or
// materials). Returns false if this viewport renders to Screen or hasn't
// rendered yet.
render_viewport_texture :: proc(vp: ^RenderViewport) -> (gfx.Texture, bool) {
	if vp == nil || !vp.use_render_texture || vp.rt == nil do return {}, false
	return gfx.rt_color_texture(vp.rt), true
}

// Ensures an offscreen RenderViewport has a Render_Target matching rt_width/rt_height.
@(private = "package")
_render_viewport_ensure_rt :: proc(vp: ^RenderViewport) -> ^gfx.Render_Target {
	w := max(vp.rt_width, i32(1))
	h := max(vp.rt_height, i32(1))
	if vp.rt == nil {
		vp.rt = gfx.rt_create(w, h, .Display)
	} else if vp.rt.width != w || vp.rt.height != h {
		gfx.rt_resize(vp.rt, w, h)
	}
	return vp.rt
}
