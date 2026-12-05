package tests

// The Console turns each call-stack line into a link to its file and line
// (editor window_console.odin): the line format is libs/log _frames_name.

import "core:testing"
import "moonhug:libs/log"

@(test)
test_log_stack_line_location :: proc(t: ^testing.T) {
	name, file, at, ok := log.stack_line_location("editor::scene_open  /repo/moonhug/editor/scene.odin:42")
	testing.expect(t, ok && name == "editor::scene_open" && file == "/repo/moonhug/editor/scene.odin" && at == 42, "a posix path")

	name, file, at, ok = log.stack_line_location(`editor::scene_open  C:\repo\moonhug\editor\scene.odin:7`)
	testing.expect(t, ok && file == `C:\repo\moonhug\editor\scene.odin` && at == 7, "a Windows path keeps its drive colon")

	_, _, _, ok = log.stack_line_location("editor::scene_open")
	testing.expect(t, !ok, "a frame with no file has no location")

	_, _, _, ok = log.stack_line_location("editor::scene_open  /repo/x.odin:0")
	testing.expect(t, !ok, "line 0 is no location")
}
