package version_stamp

// The game side of the version_stamp build step (build_steps/version_stamp.odin):
// a canvas over everything with one line of text on a dark see-through rect
// in the bottom right corner,
// "MoonHug <version>". The step adds this plugin to a build and sets the
// version, so a build without the step has no stamp.

import "core:fmt"
import "core:strings"
import "moonhug:packages/engine"
import mhgui "moonhug:packages/mhgui"
import text "moonhug:packages/text"

// Set by the step. Empty in the editor, which is not built through a profile.
ENGINE_VERSION :: #config(MH_ENGINE_VERSION, "")

@(private = "file") _HEIGHT :: f32(24)
@(private = "file") _CHAR_WIDTH :: f32(8.5) // a 16 px letter of the default font, on average
@(private = "file") _PADDING :: f32(8)
@(private = "file") _MARGIN :: f32(8)

// The stamp's canvas. It lives in the active scene, so it goes away with it:
// a dead handle is the signal to make it again.
@(private = "file") _canvas: engine.Transform_Handle

@(update={order=3})
version_stamp_tick :: proc(dt: f32) {
    if ENGINE_VERSION == "" do return
    if engine.pool_get(&engine.ctx_world().transforms, engine.Handle(_canvas)) != nil do return
    scene := engine.sm_scene_get_active()
    if scene == nil do return

    _canvas = engine.transform_new("Version Stamp", engine.Transform_Handle(scene.root.handle))
    _, cp := engine.transform_add_comp(_canvas, .Canvas)
    (cast(^engine.Canvas)cp).sort_order = 1000 // over the game's own canvases

    // The background: a dark see-through rect in the corner, so the text
    // reads over any scene. Its width follows the text's length.
    label := fmt.tprintf("MoonHug v%s", ENGINE_VERSION)
    back := engine.transform_new("Background", _canvas)
    _, brp := engine.transform_add_comp(back, .RectTransform)
    br := cast(^engine.RectTransform)brp
    br.size_delta = {f32(len(label)) * _CHAR_WIDTH + 2 * _PADDING, _HEIGHT}
    br.anchor_min = {1, 0}
    br.anchor_max = {1, 0}
    br.pivot = {1, 0}
    br.anchored_position = {-_MARGIN, _MARGIN, 0}
    engine.transform_add_comp(back, .CanvasRenderer)
    _, ip := engine.transform_add_comp(back, .Image)
    (cast(^mhgui.Image)ip).color = {0, 0, 0, 0.55}

    // The text fills the background.
    node := engine.transform_new(label, back)
    _, rtp := engine.transform_add_comp(node, .RectTransform)
    rt := cast(^engine.RectTransform)rtp
    rt.anchor_min = {0, 0}
    rt.anchor_max = {1, 1}
    rt.size_delta = {0, 0}
    engine.transform_add_comp(node, .CanvasRenderer)

    _, txp := engine.transform_add_comp(node, .Text)
    tx := cast(^text.Text)txp
    tx.text = strings.clone(label) // the component owns its string
    tx.font = engine.PPtr{guid = text.default_font_guid()}
    tx.material = engine.PPtr{guid = text.default_material_guid()}
    tx.font_size = 16
    tx.color = {0.96, 0.96, 0.96, 1}
    tx.horizontal_alignment = .Center
    tx.vertical_alignment = .Middle
}
