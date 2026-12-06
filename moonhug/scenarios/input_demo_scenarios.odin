package scenarios

// The input actions sample (plugins/input_actions/samples/input_actions_sample)
// in Play: the capsule walks by the Move action, the text at the top names
// the controls of the keyboard, and the controls screen gives Jump another
// key, which the prompt shows and the user file keeps. A finger on the
// on-screen stick walks the capsule and the prompts name the touch screen.
// Left out when the sample is not installed.

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"

@(test)
input_demo_moves_and_rebinds_a_control :: proc(t: ^testing.T) {
	if !os.exists("moonhug/packages/input_actions_sample") {
		skip(t, "the input_actions_sample plugin is not installed")
		return
	}
	r := begin(t)
	sample :: "plugins/input_actions/samples/input_actions_sample/assets/"
	for f in ([]string{"demo_input.scene", "demo_input.scene.meta", "InputDemo.asset", "InputDemo.asset.meta", "materials.meta"}) {
		project_copy(r, fmt.tprintf("%s%s", sample, f), fmt.tprintf("assets/%s", f))
	}
	for m in ([]string{"Player", "Floor"}) {
		project_copy(r, fmt.tprintf("%smaterials/%s.mat", sample, m), fmt.tprintf("assets/materials/%s.mat", m))
		project_copy(r, fmt.tprintf("%smaterials/%s.mat.meta", sample, m), fmt.tprintf("assets/materials/%s.mat.meta", m))
	}
	// What the canvas text draws with, by guid: the metas travel with the files.
	for file in ([]string{"plugins/text/assets/Roboto-Medium.ttf", "plugins/text/assets/shaders/text_sdf.glsl", "plugins/text/assets/materials/TextSDF.mat"}) {
		name := file[len("plugins/"):]
		project_copy(r, file, fmt.tprintf("assets/%s", name))
		project_copy(r, fmt.tprintf("%s.meta", file), fmt.tprintf("assets/%s.meta", name))
	}
	// What the on-screen stick and button draw with: mhgui's shape material.
	for file in ([]string{"white.png", "shaders/ui_shape.glsl", "materials/UiShape.mat"}) {
		project_copy(r, fmt.tprintf("plugins/mhgui/assets/%s", file), fmt.tprintf("assets/%s", file))
		project_copy(r, fmt.tprintf("plugins/mhgui/assets/%s.meta", file), fmt.tprintf("assets/%s.meta", file))
	}
	for m in ([]string{"Cube", "Capsule"}) {
		project_copy(r, fmt.tprintf("plugins/essentials/assets/meshes/%s.glb", m), fmt.tprintf("assets/%s.glb", m))
		project_copy(r, fmt.tprintf("plugins/essentials/assets/meshes/%s.glb.meta", m), fmt.tprintf("assets/%s.glb.meta", m))
	}
	editor_start(r)
	call(r, "open_scene", `{"path":"assets/demo_input.scene"}`)
	frames(r, 5)
	call(r, "invoke_menu", `{"path":"Window/General/Game"}`)
	call(r, "invoke_menu", `{"path":"Edit/Play"}`)
	frames(r, 10)
	// The first click gives the Game window the keyboard.
	game, shown := window_rect(r, "Game")
	if !testing.expect(t, shown, "the Game window is open") do return
	click(r, game.x + game[2] / 2, game.y + game[3] / 2)

	// Holds a key for `held` frames, then waits a few with it up.
	key :: proc(r: ^Run, name: string, held := 2) {
		call(r, "input", fmt.tprintf(`{{"steps":[{{"type":"key","name":%q}},{{"type":"wait","frames":%d}},{{"type":"key","name":%q,"down":false}},{{"type":"wait","frames":6}}]}}`, name, held, name))
	}
	text :: proc(r: ^Run, object: string) -> string {
		return as_string(at(call(r, "get_property", fmt.tprintf(`{{"name":%q,"component":"Text","path":"text"}}`, object)), "value"))
	}
	player_x :: proc(r: ^Run) -> f64 {
		v, _ := at(call(r, "get_property", `{"name":"Player","path":"position[0]"}`), "value").(f64)
		return v
	}

	testing.expect(t, strings.contains(text(r, "Prompts"), "Device: keyboard and mouse"), "the prompts name the device in use")
	testing.expect(t, strings.contains(text(r, "Prompts"), "Move: W S A D"), "the prompts list the keys of Move")
	testing.expect(t, strings.contains(text(r, "Prompts"), "Jump: Space"), "the prompts name the key of Jump")
	testing.expect_value(t, text(r, "Rows"), "")

	key(r, "D", 20)
	testing.expectf(t, player_x(r) > 0.5, "D walks the capsule to the right: x is %v", player_x(r))

	// The controls screen takes every control: the capsule stands.
	key(r, "Tab")
	testing.expect(t, strings.contains(text(r, "Rows"), "> Move Up: W"), "the screen lists the mappings, the first one picked")
	x := player_x(r)
	key(r, "D", 20)
	testing.expect_value(t, player_x(r), x)

	// Jump is the sixth row: four keys and the stick of Move come first.
	for _ in 0 ..< 5 do key(r, "DownArrow")
	testing.expect(t, strings.contains(text(r, "Rows"), "> Jump: Space"), "Down picks the mapping of Jump")
	key(r, "Enter")
	testing.expect_value(t, text(r, "Status"), "Press the new control for Jump, Escape cancels")
	key(r, "K")
	testing.expect_value(t, text(r, "Status"), "Jump is now K")
	testing.expect(t, strings.contains(text(r, "Rows"), "> Jump: K  (changed)"), "the row shows the new key")
	testing.expect(t, strings.contains(text(r, "Prompts"), "Jump: K"), "and so does the prompt")
	call(r, "screenshot", `{"target":"game","max_size":900}`)

	// A key another mapping reads is refused.
	key(r, "Enter")
	key(r, "W")
	testing.expect_value(t, text(r, "Status"), "W is taken by Move Up")
	testing.expect(t, strings.contains(text(r, "Rows"), "> Jump: K  (changed)"), "the mapping keeps its key")

	// The rebind is in the user file by the time the screen closes.
	key(r, "Tab")
	testing.expect_value(t, text(r, "Rows"), "")
	saved, rerr := os.read_entire_file(project_path(r, "UserSettings/user_data/input.json"), context.temp_allocator)
	testing.expectf(t, rerr == nil && strings.contains(string(saved), "key:K"), "the user file holds the rebind: %v %s", rerr, string(saved))

	key(r, "Tab")
	key(r, "Backspace")
	testing.expect_value(t, text(r, "Status"), "Jump is Space again")
	testing.expect(t, strings.contains(text(r, "Prompts"), "Jump: Space"), "a reset gives the default key back")
	key(r, "Tab")
	testing.expect_value(t, text(r, "Rows"), "")

	// A finger on the on-screen stick, 170 units right of the picture's left
	// edge and 190 up from its bottom (the canvas has no scaler, a unit is a
	// point), drags right past half the stick's range: the capsule walks
	// right and the prompts name the touch screen.
	sx, sy := game.x + 170, game.y + game[3] - 190
	x = player_x(r)
	call(r, "input", fmt.tprintf(`{{"steps":[{{"type":"touch","id":5,"phase":"down","x":%v,"y":%v}},{{"type":"wait","frames":3}},{{"type":"touch","id":5,"phase":"move","x":%v,"y":%v}},{{"type":"wait","frames":3}},{{"type":"touch","id":5,"phase":"move","x":%v,"y":%v}},{{"type":"wait","frames":20}}]}}`, sx, sy, sx + 25, sy, sx + 50, sy))
	testing.expect(t, strings.contains(text(r, "Prompts"), "Device: touch"), "a drag on the stick makes touch the device in use")
	testing.expectf(t, player_x(r) > x + 0.3, "the stick walks the capsule to the right: x went from %v to %v", x, player_x(r))
	call(r, "screenshot", `{"target":"game","max_size":900}`)
	call(r, "input", fmt.tprintf(`{{"steps":[{{"type":"touch","id":5,"phase":"up","x":%v,"y":%v}},{{"type":"wait","frames":4}}]}}`, sx + 50, sy))
	x = player_x(r)
	frames(r, 5)
	testing.expect_value(t, player_x(r), x)

	for message in log_errors(r) do testing.expectf(t, false, "the editor reported: %s", message)
	call(r, "invoke_menu", `{"path":"Edit/Play"}`)
	frames(r, 5)
}
