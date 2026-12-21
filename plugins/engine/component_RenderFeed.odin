package engine

import gfx "moonhug:libs/gfx"

DEFAULT_CLEAR_COLOR :: [4]f32{0.19, 0.30, 0.47, 1.0}

Render_Feed_Output :: enum u8 {
	Screen,
	Render_Texture,
}

// A render pass output: draws the active camera (or blended view) of a named
// `render_feed` either to the main Screen (stacked ascending by `order`) or
// into an offscreen RenderTexture (for 3D-in-UI, minimaps, portals, security cams).
//
// When a scene has no enabled Screen RenderFeed, `render_world_cameras` runs
// one implicit Screen pass for `"Main"`, so simple scenes with 1+ Cameras work
// out of the box with 1 render pass.
@(component={max=16, menu="Rendering/RenderFeed", icon="VIEW_QUILT"})
@(typ_guid={guid = "d4e81f2a-6b3c-4a91-9e5d-1c7f8a2b4e60"})
RenderFeed :: struct {
	using base:        CompData `inspect:"-"`,
	// Feed name to draw (targeted by vcam_switch and TrackCamera). Empty is Main.
	render_feed:       string `decor:tooltip(desc="Feed name (targeted by vcam_switch and TrackCamera). Empty uses Main.")`,
	// Default / live Camera for this feed. Editable in the Inspector; vcam layers,
	// vcam_switch, and Sequencer can still blend away from it.
	camera:            Ref_Local `ref:"Camera" decor:tooltip(desc="Default / live Camera for this feed. Empty picks the first enabled Camera in the scene.")`,
	// Render pipeline lane to execute (defined in the active .renderpipeline asset). Empty is Main.
	render_lane:       string `decor:tooltip(desc="Render pipeline lane to execute (defined in the active .renderpipeline asset). Empty uses Main.")`,
	// Render layers this feed draws (Transform.render_layer bits).
	render_layer_mask: u32 `decor:layers(domain="render") decor:tooltip(desc="Which object render layers this feed draws.")`,
	// Clear color buffer before drawing. Turn off for stacked overlay feeds.
	clear:             bool `decor:tooltip(desc="Clear the target before drawing. Disable on stacked overlay feeds.")`,
	// Background color used when `clear` is enabled.
	clear_color:       [4]f32 `show_if:"clear=true" decor:color() decor:tooltip(desc="Background color used when Clear is enabled.")`,
	// Where this feed outputs: Screen (stacked by order) or an offscreen RenderTexture.
	output:            Render_Feed_Output `decor:tooltip(desc="Where this feed renders: Screen (stacked by order) or an offscreen RenderTexture.")`,
	// Draw order when stacking multiple Screen feeds (lower draws first).
	order:             i32 `show_if:"output=Screen" decor:tooltip(desc="Draw order when stacking multiple Screen feeds (lower draws first).")`,
	rt_width:          i32 `show_if:"output=Render_Texture" decor:min(1) decor:tooltip(desc="Offscreen RenderTexture width in pixels.")`,
	rt_height:         i32 `show_if:"output=Render_Texture" decor:min(1) decor:tooltip(desc="Offscreen RenderTexture height in pixels.")`,
	rt:                ^gfx.Render_Target `json:"-" inspect:"-"`,
}

type_reset_RenderFeed :: proc(rf: ^RenderFeed) {
	rf.render_layer_mask = 0xFFFFFFFF
	rf.clear = true
	rf.clear_color = DEFAULT_CLEAR_COLOR
	rf.output = .Screen
	rf.order = 0
	rf.rt_width = 512
	rf.rt_height = 512
}

type_cleanup_RenderFeed :: proc(rf: ^RenderFeed) {
	delete(rf.render_feed)
	delete(rf.render_lane)
	if rf.rt != nil {
		render_view_pool_destroy(rf.rt)
		gfx.rt_destroy(rf.rt)
		rf.rt = nil
	}
	comp_zero(rf)
}

// Returns the color texture of an offscreen RenderFeed (for UI Images or
// materials). Returns false if this feed outputs to Screen or hasn't rendered yet.
render_feed_texture :: proc(rf: ^RenderFeed) -> (gfx.Texture, bool) {
	if rf == nil || rf.output != .Render_Texture || rf.rt == nil do return {}, false
	return gfx.rt_color_texture(rf.rt), true
}

// Ensures an offscreen RenderFeed has a Render_Target matching rt_width/rt_height.
@(private = "package")
_render_feed_ensure_rt :: proc(rf: ^RenderFeed) -> ^gfx.Render_Target {
	w := max(rf.rt_width, i32(1))
	h := max(rf.rt_height, i32(1))
	if rf.rt == nil {
		rf.rt = gfx.rt_create(w, h, .Display)
	} else if rf.rt.width != w || rf.rt.height != h {
		gfx.rt_resize(rf.rt, w, h)
	}
	return rf.rt
}
