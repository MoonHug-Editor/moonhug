package scenarios

// The input actions sample (plugins/input_actions/samples/input_actions_sample)
// in Play: the capsule walks by the Move action, the text at the top names
// the controls of the keyboard, and the controls screen rebinds: by keys, by
// a click on a row, through a conflict that swaps two controls, on both
// tabs, with a reset of a row. The user file keeps the rebinds. A finger on
// the on-screen stick walks the capsule and the prompts name the touch
// screen. The second player's capsule waits, inactive, under a line that asks
// for a button on another device: the runner sends no gamepad input, so no
// second player joins. Left out when the sample is not installed.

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
		project_copy(r, fmt.tprintf("%s%s", sample, f), fmt.tprintf("packages/game/assets/%s", f))
	}
	for m in ([]string{"Player", "Player2", "Floor"}) {
		project_copy(r, fmt.tprintf("%smaterials/%s.mat", sample, m), fmt.tprintf("packages/game/assets/materials/%s.mat", m))
		project_copy(r, fmt.tprintf("%smaterials/%s.mat.meta", sample, m), fmt.tprintf("packages/game/assets/materials/%s.mat.meta", m))
	}
	// What the canvas text draws with, by guid: the metas travel with the files.
	for file in ([]string{"plugins/text/assets/resources/Roboto-Medium.ttf", "plugins/text/assets/shaders/text_sdf.glsl", "plugins/text/assets/resources/materials/TextSDF.mat"}) {
		name := file[len("plugins/"):]
		project_copy(r, file, fmt.tprintf("packages/game/assets/%s", name))
		project_copy(r, fmt.tprintf("%s.meta", file), fmt.tprintf("packages/game/assets/%s.meta", name))
	}
	// What the on-screen stick and button draw with: mhgui's shape material.
	for file in ([]string{"resources/white.png", "shaders/ui_shape.glsl", "resources/materials/UiShape.mat"}) {
		project_copy(r, fmt.tprintf("plugins/mhgui/assets/%s", file), fmt.tprintf("packages/game/assets/%s", file))
		project_copy(r, fmt.tprintf("plugins/mhgui/assets/%s.meta", file), fmt.tprintf("packages/game/assets/%s.meta", file))
	}
	for m in ([]string{"Cube", "Capsule"}) {
		project_copy(r, fmt.tprintf("plugins/essentials/assets/meshes/%s.glb", m), fmt.tprintf("packages/game/assets/%s.glb", m))
		project_copy(r, fmt.tprintf("plugins/essentials/assets/meshes/%s.glb.meta", m), fmt.tprintf("packages/game/assets/%s.glb.meta", m))
	}
	editor_start(r)
	call(r, "open_scene", `{"path":"packages/game/assets/demo_input.scene"}`)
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
	active :: proc(r: ^Run, object: string) -> bool {
		return as_bool(at(call(r, "get_property", fmt.tprintf(`{{"name":%q,"path":"is_active"}}`, object)), "value"))
	}
	player_x :: proc(r: ^Run) -> f64 {
		v, _ := at(call(r, "get_property", `{"name":"Player","path":"position[0]"}`), "value").(f64)
		return v
	}
	// The canvas is laid out for 1920 x 1080 and its CanvasScaler matches the
	// height: the picture under the Game window's toolbar is 1080 canvas
	// units tall at any window size. `spot` takes canvas units from the
	// picture's centre, y up, and gives the point there.
	TOOLBAR :: 36
	spot :: proc(game: [4]f64, x, y: f64) -> (f64, f64) {
		unit := (game[3] - TOOLBAR) / 1080
		return game.x + game[2] / 2 + x * unit, game.y + TOOLBAR + (game[3] - TOOLBAR) / 2 - y * unit
	}
	// The panel is 1040 x 880 around (0, 30): its rows hang from y 270, one
	// every 64 units, 58 tall. A row's left half is clear of its Reset button.
	row_spot :: proc(game: [4]f64, row: int) -> (f64, f64) {
		return spot(game, -250, 270 - f64(row - 1) * 64 - 29)
	}

	testing.expect(t, strings.contains(text(r, "Prompts"), "Device: keyboard and mouse"), "the prompts name the device in use")
	testing.expect(t, strings.contains(text(r, "Prompts"), "Move: W S A D"), "the prompts list the keys of Move")
	testing.expect(t, strings.contains(text(r, "Prompts"), "Jump: Space"), "the prompts name the key of Jump")
	testing.expect(t, !active(r, "Controls Screen"), "the controls screen starts hidden")
	testing.expect(t, !active(r, "Player 2"), "the second player's capsule waits inactive")
	testing.expect_value(t, text(r, "Join Hint"), "Press a button on another device to join")

	key(r, "D", 20)
	testing.expectf(t, player_x(r) > 0.5, "D walks the capsule to the right: x is %v", player_x(r))
	// The stick and the button at this window size, to compare with the
	// touch picture at the end, taken at another width.
	call(r, "screenshot", `{"target":"game","max_size":900}`)

	// The mouse rests where the panel's title comes: a row under it would
	// take the pick when the screen opens.
	mx, my := spot(game, 0, 430)
	call(r, "input", fmt.tprintf(`{{"steps":[{{"type":"move","x":%v,"y":%v}},{{"type":"wait","frames":3}}]}}`, mx, my))

	// The controls screen takes every control: the capsule stands. The
	// keyboard was used last, so its tab is open: six rows, the four keys of
	// Move, Jump and Controls.
	key(r, "Tab")
	testing.expect(t, active(r, "Controls Screen"), "Tab opens the controls screen")
	testing.expect(t, !active(r, "Stick") && !active(r, "Jump Button"), "the on-screen controls hide while it is open")
	testing.expect_value(t, text(r, "Row 1 Action"), "Move Up")
	testing.expect_value(t, text(r, "Row 1 Control"), "W")
	testing.expect_value(t, text(r, "Row 5 Action"), "Jump")
	testing.expect_value(t, text(r, "Row 5 Control"), "Space")
	testing.expect_value(t, text(r, "Row 6 Action"), "Controls")
	testing.expect(t, active(r, "Row 6 Back") && !active(r, "Row 7 Back"), "the tab shows a row per mapping and hides the rest")
	testing.expect(t, strings.contains(text(r, "Hint"), "Return  rebind"), "the hint line names the keys of the device in use")
	x := player_x(r)
	key(r, "D", 20)
	testing.expect_value(t, player_x(r), x)
	call(r, "screenshot", `{"target":"game","max_size":900}`)

	// The same layout at another window width: the canvas scales with the
	// picture's height, so every spot below is computed from the new rect.
	call(r, "window_resize", fmt.tprintf(`{{"window":"Game","width":%v}}`, game[2] - 260))
	frames(r, 5)
	game, shown = window_rect(r, "Game")
	if !testing.expect(t, shown, "the Game window is still open") do return
	call(r, "screenshot", `{"target":"game","max_size":900}`)

	// Jump by keys: Down four times, Confirm listens, K is taken.
	for _ in 0 ..< 4 do key(r, "DownArrow")
	key(r, "Enter")
	testing.expect(t, active(r, "Listen Frame"), "Confirm opens the listen box")
	testing.expect_value(t, text(r, "Listen Message"), "Press a control for Jump")
	testing.expect_value(t, text(r, "Listen Hint"), "Escape cancels")
	call(r, "screenshot", `{"target":"game","max_size":900}`)
	key(r, "K")
	testing.expect(t, !active(r, "Listen Frame"), "the heard key closes the listen box")
	testing.expect_value(t, text(r, "Status"), "Jump is now K")
	testing.expect_value(t, text(r, "Row 5 Control"), "K")
	testing.expect(t, active(r, "Row 5 Reset"), "a rebound row shows its Reset button")
	testing.expect(t, strings.contains(text(r, "Prompts"), "Jump: K"), "and the prompt shows the new key")

	// A click on the second row listens for Move Down: X is taken.
	rx, ry := row_spot(game, 2)
	click(r, rx, ry)
	testing.expect_value(t, text(r, "Listen Message"), "Press a control for Move Down")
	key(r, "X")
	testing.expect_value(t, text(r, "Status"), "Move Down is now X")
	testing.expect_value(t, text(r, "Row 2 Control"), "X")

	// W is Move Up's: the conflict box offers a swap. Right and Left move the
	// pick between its buttons, a click on Swap swaps.
	jx, jy := row_spot(game, 5)
	click(r, jx, jy)
	testing.expect_value(t, text(r, "Listen Message"), "Press a control for Jump")
	key(r, "W")
	testing.expect(t, active(r, "Conflict Frame"), "a key another mapping reads opens the conflict box")
	testing.expect_value(t, text(r, "Conflict Message"), "W is used by Move Up")
	key(r, "RightArrow")
	key(r, "LeftArrow")
	call(r, "screenshot", `{"target":"game","max_size":900}`)
	sx, sy := spot(game, -140, 30 - 62)
	click(r, sx, sy)
	testing.expect(t, !active(r, "Conflict Frame"), "Swap closes the conflict box")
	testing.expect_value(t, text(r, "Row 5 Control"), "W")
	testing.expect_value(t, text(r, "Row 1 Control"), "K")
	testing.expect_value(t, text(r, "Status"), "Jump is now W, Move Up is now K")

	// E opens the Gamepad tab: the stick of Move, Jump and Controls.
	key(r, "E")
	testing.expect_value(t, text(r, "Row 1 Action"), "Move")
	testing.expect_value(t, text(r, "Row 1 Control"), "Pad Left Stick")
	testing.expect_value(t, text(r, "Row 2 Control"), "Pad South")
	testing.expect(t, active(r, "Row 3 Back") && !active(r, "Row 4 Back"), "the gamepad tab has three rows")
	// A click on the other tab goes back, with its first row picked.
	kx, ky := spot(game, -210, 470 - 112 - 32)
	click(r, kx, ky)
	testing.expect_value(t, text(r, "Row 1 Action"), "Move Up")

	// Reset gives the picked row its key back, the Reset button its row.
	key(r, "Backspace")
	testing.expect_value(t, text(r, "Status"), "Move Up is W again")
	testing.expect_value(t, text(r, "Row 1 Control"), "W")
	bx, by := spot(game, 490 - 14 - 320 - 16 - 60, 270 - 4 * 64 - 29)
	click(r, bx, by)
	testing.expect_value(t, text(r, "Status"), "Jump is Space again")
	testing.expect(t, !active(r, "Row 5 Reset"), "a row back on its default hides its Reset button")

	// The rebind left is in the user file by the time the screen closes.
	key(r, "Tab")
	testing.expect(t, !active(r, "Controls Screen"), "Tab closes the screen")
	testing.expect(t, active(r, "Stick") && active(r, "Jump Button"), "the on-screen controls come back")
	saved, rerr := os.read_entire_file(project_path(r, "UserSettings/user_data/input.json"), context.temp_allocator)
	testing.expectf(t, rerr == nil && strings.contains(string(saved), "key:X") && !strings.contains(string(saved), "key:K"), "the user file holds the rebind of Move Down only: %v %s", rerr, string(saved))

	// A finger on the on-screen stick (inside LayoutL -> Aspect: 274x274 square
	// centered at x=187 from left, y=187 from bottom) drags right past half
	// the stick's 100 unit range: the capsule walks right and the prompts
	// name the touch screen.
	unit := (game[3] - TOOLBAR) / 1080
	tx, ty := game.x + 187 * unit, game.y + game[3] - 187 * unit
	x = player_x(r)
	call(r, "input", fmt.tprintf(`{{"steps":[{{"type":"touch","id":5,"phase":"down","x":%v,"y":%v}},{{"type":"wait","frames":3}},{{"type":"touch","id":5,"phase":"move","x":%v,"y":%v}},{{"type":"wait","frames":3}},{{"type":"touch","id":5,"phase":"move","x":%v,"y":%v}},{{"type":"wait","frames":20}}]}}`, tx, ty, tx + 40 * unit, ty, tx + 80 * unit, ty))
	testing.expect(t, strings.contains(text(r, "Prompts"), "Device: touch"), "a drag on the stick makes touch the device in use")
	testing.expectf(t, player_x(r) > x + 0.3, "the stick walks the capsule to the right: x went from %v to %v", x, player_x(r))
	call(r, "screenshot", `{"target":"game","max_size":900}`)
	call(r, "input", fmt.tprintf(`{{"steps":[{{"type":"touch","id":5,"phase":"up","x":%v,"y":%v}},{{"type":"wait","frames":4}}]}}`, tx + 80 * unit, ty))
	x = player_x(r)
	frames(r, 5)
	testing.expect_value(t, player_x(r), x)

	// The keyboard and mouse were used first: they stay player 0's, so nothing
	// above joined a second player.
	testing.expect(t, !active(r, "Player 2"), "no second player joined")
	for message in log_errors(r) do testing.expectf(t, false, "the editor reported: %s", message)
	call(r, "invoke_menu", `{"path":"Edit/Play"}`)
	frames(r, 5)
}
