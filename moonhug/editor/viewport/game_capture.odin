package viewport

// A recording's picture (plugins/recorder). While one is set, the Game window
// shows this target fitted into its area instead of rendering the game at its
// own size: the game draws once per frame, at the recording's size, and its
// UI lays out for that size.

import gfx "moonhug:libs/gfx"

@(private = "file")
_game_capture: ^gfx.Render_Target

// Sets the target the Game window shows, nil to render the game again.
game_capture_set :: proc(target: ^gfx.Render_Target) {
	_game_capture = target
}

// The target the Game window shows, nil when it renders the game itself.
game_capture :: proc() -> ^gfx.Render_Target {
	return _game_capture
}
