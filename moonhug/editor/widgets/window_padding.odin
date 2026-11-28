package widgets

import im "moonhug:external/odin-imgui"

// The padding of the window being drawn, as it was at its Begin. The
// style's own padding is the popups' (menu.POPUP_PADDING), and an editor
// window has its own (window.WINDOW_PADDING), so code that lays out against
// the window's edges asks here, not the style.
window_padding :: proc() -> im.Vec2 {
	w := im.GetCurrentWindow()
	if w == nil do return im.GetStyle().WindowPadding
	return w.WindowPadding
}
