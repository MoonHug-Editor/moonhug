package scenarios

// The save sample (plugins/save/samples/save_sample) in Play: the capsule
// walks the grid and lights the cells it steps onto, F5 saves, the capsule
// walks on, and F9 puts it and every cell back as they were saved. The save
// is a file in the project's user data folder. Function keys reach the game
// through the input tool.

import "core:fmt"
import "core:os"
import "core:testing"

@(test)
save_demo_saves_and_loads_the_grid :: proc(t: ^testing.T) {
	r := begin(t)
	sample :: "plugins/save/samples/save_sample/assets/"
	for f in ([]string{"demo_save.scene", "demo_save.scene.meta", "materials.meta"}) {
		project_copy(r, fmt.tprintf("%s%s", sample, f), fmt.tprintf("packages/game/assets/%s", f))
	}
	for m in ([]string{"CellOff", "CellOn", "Lamp", "LampSaved", "LampLoaded", "LampDeleted", "Player", "Floor"}) {
		project_copy(r, fmt.tprintf("%smaterials/%s.mat", sample, m), fmt.tprintf("packages/game/assets/materials/%s.mat", m))
		project_copy(r, fmt.tprintf("%smaterials/%s.mat.meta", sample, m), fmt.tprintf("packages/game/assets/materials/%s.mat.meta", m))
	}
	// What the canvas text draws with, by guid: the metas travel with the files.
	for file in ([]string{"plugins/text/assets/resources/Roboto-Medium.ttf", "plugins/text/assets/shaders/text_sdf.glsl", "plugins/text/assets/resources/materials/TextSDF.mat"}) {
		name := file[len("plugins/"):]
		project_copy(r, file, fmt.tprintf("packages/game/assets/%s", name))
		project_copy(r, fmt.tprintf("%s.meta", file), fmt.tprintf("packages/game/assets/%s.meta", name))
	}
	for m in ([]string{"Cube", "Capsule"}) {
		project_copy(r, fmt.tprintf("plugins/essentials/assets/meshes/%s.glb", m), fmt.tprintf("packages/game/assets/%s.glb", m))
		project_copy(r, fmt.tprintf("plugins/essentials/assets/meshes/%s.glb.meta", m), fmt.tprintf("packages/game/assets/%s.glb.meta", m))
	}
	editor_start(r)
	call(r, "open_scene", `{"path":"packages/game/assets/demo_save.scene"}`)
	frames(r, 5)
	call(r, "invoke_menu", `{"path":"Window/General/Game"}`)
	call(r, "invoke_menu", `{"path":"Edit/Play"}`)
	frames(r, 10)
	// The first click gives the Game window the keyboard.
	game, shown := window_rect(r, "Game")
	if !testing.expect(t, shown, "the Game window is open") do return
	click(r, game.x + game[2] / 2, game.y + game[3] / 2)

	key :: proc(r: ^Run, name: string) {
		call(r, "input", fmt.tprintf(`{{"steps":[{{"type":"key","name":%q}},{{"type":"wait","frames":2}},{{"type":"key","name":%q,"down":false}},{{"type":"wait","frames":20}}]}}`, name, name))
	}
	cell :: proc(r: ^Run) -> string {
		return fmt.tprint(at(call(r, "get_property", `{"name":"Player","component":"SaveDemoPlayer","path":"cell"}`), "value"))
	}
	status :: proc(r: ^Run) -> string {
		return as_string(at(call(r, "get_property", `{"name":"Status","component":"Text","path":"text"}`), "value"))
	}
	lit :: proc(r: ^Run, name: string) -> string {
		return fmt.tprint(at(call(r, "get_property", fmt.tprintf(`{{"name":%q,"component":"SaveDemoCell","path":"lit"}}`, name)), "value"))
	}

	testing.expect_value(t, cell(r), "[2, 2]")
	testing.expect_value(t, status(r), "No save")
	key(r, "F9")
	testing.expect_value(t, status(r), "No save")
	key(r, "RightArrow")
	key(r, "RightArrow")
	key(r, "UpArrow")
	testing.expect_value(t, cell(r), "[4, 1]")
	testing.expect(t, lit(r, "Cell 3,2") == "true" && lit(r, "Cell 4,2") == "true" && lit(r, "Cell 4,1") == "true", "each cell walked onto is lit")
	testing.expect_value(t, lit(r, "Cell 2,2"), "false")

	key(r, "F5")
	testing.expect(t, os.exists(project_path(r, "UserSettings/user_data/saves/demo.json")), "the save is a file in the project's user data folder")
	testing.expect_value(t, status(r), "Saved")

	key(r, "LeftArrow")
	key(r, "LeftArrow")
	key(r, "DownArrow")
	testing.expect_value(t, cell(r), "[2, 2]")
	testing.expect(t, lit(r, "Cell 3,1") == "true" && lit(r, "Cell 2,2") == "true", "the cells walked onto after the save are lit")

	key(r, "F9")
	testing.expect_value(t, cell(r), "[4, 1]")
	testing.expect(t, lit(r, "Cell 3,1") == "false" && lit(r, "Cell 2,2") == "false", "a load puts the cells back as saved")
	testing.expect(t, lit(r, "Cell 3,2") == "true" && lit(r, "Cell 4,1") == "true", "and keeps the ones saved lit")
	testing.expect_value(t, status(r), "Loaded")
	call(r, "screenshot", `{"target":"game","max_size":900}`)

	// R puts the capsule and the cells back as the scene starts, and keeps the save.
	key(r, "R")
	testing.expect_value(t, cell(r), "[2, 2]")
	testing.expect(t, lit(r, "Cell 3,2") == "false" && lit(r, "Cell 4,1") == "false", "a reset unlights the cells")
	testing.expect_value(t, status(r), "Reset")
	testing.expect(t, os.exists(project_path(r, "UserSettings/user_data/saves/demo.json")), "a reset keeps the save")
	key(r, "F9")
	testing.expect_value(t, cell(r), "[4, 1]")

	key(r, "F8")
	testing.expect(t, !os.exists(project_path(r, "UserSettings/user_data/saves/demo.json")), "F8 deletes the save file")
	testing.expect_value(t, status(r), "Deleted")

	for message in log_errors(r) do testing.expectf(t, false, "the editor reported: %s", message)
	call(r, "invoke_menu", `{"path":"Edit/Play"}`)
	frames(r, 5)
}
