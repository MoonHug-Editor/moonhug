package scenarios

// The loading sample (plugins/engine/samples/loading_sample) in Play, which
// counts and frees assets the way a build does: the demo scene loads level
// A, a level starts with one enemy, E spawns more and K destroys them, Space
// switches levels. The loaded
// asset table (the loaded_assets tool) shows the enemy's assets leave with
// its last instance, each level's own assets leave with the level, and the
// number of loaded files and their bytes come back to the same value every
// time a level comes back.

import "core:encoding/json"
import "core:fmt"
import "core:strings"
import "core:testing"
import "core:time"

@(private = "file")
_Table :: struct {
	files: i64,
	bytes: i64,
	// The sample's assets by file name, with their count.
	sample: map[string]i64,
}

@(private = "file")
_table :: proc(r: ^Run) -> (tb: _Table) {
	v := call(r, "loaded_assets")
	tb.files = as_int(at(v, "files"))
	tb.bytes = as_int(at(v, "bytes"))
	tb.sample = make(map[string]i64, context.temp_allocator)
	if list, ok := at(v, "assets").(json.Array); ok {
		for a in list {
			path := as_string(at(a, "path"))
			if !strings.contains(path, "loading_sample") do continue
			name := path[strings.last_index_byte(path, '/') + 1:]
			tb.sample[name] = as_int(at(a, "count"))
		}
	}
	return
}

// A level switch: the load, then the project's unload delay for what the
// level left behind.
@(private = "file")
_settle :: proc(r: ^Run) {
	frames(r, 20)
	time.sleep(500 * time.Millisecond)
	frames(r, 5)
}

@(test)
loading_sample_frees_what_leaves_and_comes_back_to_the_same_memory :: proc(t: ^testing.T) {
	r := begin(t)
	sample :: "plugins/engine/samples/loading_sample/assets/"
	// A folder of its own: the Project window draws thumbnails of the files
	// it shows, and an asset loaded when Play starts stays loaded for the run.
	into :: "packages/game/assets/loading_sample/"
	files := []string{
		"demo_loading.scene", "level_a.scene", "level_b.scene", "enemy.scene", "materials", "textures",
		"materials/LevelA.mat", "materials/LevelB.mat", "materials/Enemy.mat",
		"textures/level_a.png", "textures/level_b.png", "textures/enemy.png",
		"materials/SkinRed.mat", "materials/SkinGreen.mat", "materials/SkinBlue.mat",
		"textures/skin_red.png", "textures/skin_green.png", "textures/skin_blue.png",
	}
	// What the status line draws with, by guid: the metas travel with the files.
	for file in ([]string{"plugins/text/assets/resources/Roboto-Medium.ttf", "plugins/text/assets/shaders/text_sdf.glsl", "plugins/text/assets/resources/materials/TextSDF.mat"}) {
		name := file[len("plugins/"):]
		project_copy(r, file, fmt.tprintf("packages/game/assets/%s", name))
		project_copy(r, fmt.tprintf("%s.meta", file), fmt.tprintf("packages/game/assets/%s.meta", name))
	}
	for f in files {
		if !strings.contains(f, ".") {
			project_copy(r, fmt.tprintf("%s%s.meta", sample, f), fmt.tprintf("%s%s.meta", into, f))
			continue
		}
		project_copy(r, fmt.tprintf("%s%s", sample, f), fmt.tprintf("%s%s", into, f))
		project_copy(r, fmt.tprintf("%s%s.meta", sample, f), fmt.tprintf("%s%s.meta", into, f))
	}
	for m in ([]string{"Cube", "Sphere", "Capsule"}) {
		project_copy(r, fmt.tprintf("plugins/essentials/assets/meshes/%s.glb", m), fmt.tprintf("packages/game/assets/%s.glb", m))
		project_copy(r, fmt.tprintf("plugins/essentials/assets/meshes/%s.glb.meta", m), fmt.tprintf("packages/game/assets/%s.glb.meta", m))
	}
	// A short wait at a count of 0, so the frees land within a few frames.
	project_write(r, "ProjectSettings/assets.json", `{"unload_delay": 0.3}`)
	editor_start(r)
	call(r, "open_scene", `{"path":"packages/game/assets/loading_sample/demo_loading.scene"}`)
	frames(r, 5)
	call(r, "invoke_menu", `{"path":"Window/General/Game"}`)
	call(r, "invoke_menu", `{"path":"Edit/Play"}`)
	frames(r, 30)
	scene :: proc(r: ^Run) -> string {
		return as_string(at(call(r, "editor_state"), "scene"))
	}
	testing.expect(t, strings.has_suffix(scene(r), "level_a.scene"), "the demo scene loads level A")
	testing.expect(t, as_bool(at(call(r, "loaded_assets"), "counting")), "Play mode counts")

	// The first click gives the Game window the keyboard.
	game, shown := window_rect(r, "Game")
	if !testing.expect(t, shown, "the Game window is open") do return
	click(r, game.x + game[2] / 2, game.y + game[3] / 2)
	key :: proc(r: ^Run, name: string) {
		call(r, "input", fmt.tprintf(`{{"steps":[{{"type":"key","name":%q}},{{"type":"wait","frames":2}},{{"type":"key","name":%q,"down":false}},{{"type":"wait","frames":20}}]}}`, name, name))
	}

	a := _table(r)
	testing.expectf(t, a.sample["LevelA.mat"] == 1 && a.sample["level_a.png"] == 1, "level A's file counts its material, which counts its texture, got %v", a.sample)
	testing.expect(t, "LevelB.mat" not_in a.sample, "nothing of level B is loaded")
	testing.expectf(t, a.sample["enemy.scene"] == 1 && a.sample["Enemy.mat"] == 1, "the level starts with one enemy, got %v", a.sample)

	// Two more enemies: one count of the prefab each, which counts its material.
	key(r, "E")
	key(r, "E")
	spawned := _table(r)
	testing.expectf(t, spawned.sample["enemy.scene"] == 3, "three instances count the prefab three times, got %v", spawned.sample)
	testing.expectf(t, spawned.sample["Enemy.mat"] == 1 && spawned.sample["enemy.png"] == 1, "the prefab counts its material once, got %v", spawned.sample)

	// The wardrobe's skins are Lazy fields: the level loaded none of them.
	status :: proc(r: ^Run) -> string {
		return as_string(at(call(r, "get_property", `{"name":"Status","component":"Text","path":"text"}`), "value"))
	}
	for name in ([]string{"SkinRed.mat", "SkinGreen.mat", "SkinBlue.mat"}) {
		testing.expectf(t, name not_in spawned.sample, "%s is not loaded with the level, got %v", name, spawned.sample)
	}
	testing.expect_value(t, status(r), "Skins: Red not loaded · Green not loaded · Blue not loaded")

	// 1 puts red on: loaded and counted by the wardrobe, on the enemies.
	key(r, "1")
	red := _table(r)
	testing.expectf(t, red.sample["SkinRed.mat"] == 1 && red.sample["skin_red.png"] == 1, "the red skin and its texture are loaded and counted, got %v", red.sample)
	testing.expect(t, "SkinGreen.mat" not_in red.sample && "SkinBlue.mat" not_in red.sample, "the other skins are not")
	testing.expect_value(t, status(r), "Skins: Red worn · Green not loaded · Blue not loaded")
	bodies, _ := at(call(r, "list_objects", `{"name":"Body"}`), "objects").(json.Array)
	if !testing.expect(t, len(bodies) == 3, "three enemy bodies") do return
	body := fmt.tprint(at(call(r, "get_property", fmt.tprintf(`{{"local_id":%d,"component":"MeshRenderer","path":"materials"}}`, as_int(at(bodies[0], "local_id")))), "value"))
	testing.expectf(t, strings.contains(body, "74d113d1-381f-4297-bc83-24e7997396b9"), "an enemy wears the red material, got %s", body)

	// 2 puts green on: red waits at 0, then leaves memory.
	call(r, "input", `{"steps":[{"type":"key","name":"2"},{"type":"wait","frames":2},{"type":"key","name":"2","down":false},{"type":"wait","frames":2}]}`)
	switched := _table(r)
	testing.expectf(t, switched.sample["SkinGreen.mat"] == 1 && switched.sample["SkinRed.mat"] == 0, "green is counted and red waits at 0, got %v", switched.sample)
	testing.expectf(t, strings.has_prefix(status(r), "Skins: Red freed in 1 s · Green worn"), "the status line counts down, got %q", status(r))
	freed: _Table
	unload: Wait
	for waiting(r, &unload, 5 * time.Second) {
		if freed = _table(r); "SkinRed.mat" not_in freed.sample do break
	}
	testing.expectf(t, "SkinRed.mat" not_in freed.sample && "skin_red.png" not_in freed.sample, "red left memory with its texture, got %v", freed.sample)
	testing.expect_value(t, status(r), "Skins: Red not loaded · Green worn · Blue not loaded")

	// Destroying them frees the prefab and what only it names, once they
	// waited the project's unload delay at a count of 0.
	call(r, "input", `{"steps":[{"type":"key","name":"K"},{"type":"wait","frames":2},{"type":"key","name":"K","down":false},{"type":"wait","frames":2}]}`)
	at_zero := _table(r)
	testing.expectf(t, at_zero.sample["Enemy.mat"] == 0 && "Enemy.mat" in at_zero.sample, "right after the last enemy goes, its material waits at 0, got %v", at_zero.sample)
	killed: _Table
	unload = {}
	for waiting(r, &unload, 5 * time.Second) {
		if killed = _table(r); "enemy.scene" not_in killed.sample do break
	}
	for name in ([]string{"enemy.scene", "Enemy.mat", "enemy.png"}) {
		testing.expectf(t, name not_in killed.sample, "%s leaves memory with the last enemy, got %v", name, killed.sample)
	}

	// Level B in place of A: A's own material and texture leave.
	key(r, "Space")
	_settle(r)
	testing.expect(t, strings.has_suffix(scene(r), "level_b.scene"), "Space loads level B")
	b := _table(r)
	testing.expectf(t, b.sample["LevelB.mat"] == 1 && "LevelA.mat" not_in b.sample && "level_a.png" not_in b.sample, "level A's own assets leave with it, got %v", b.sample)

	// Back and forth: each level comes back to the same memory as in the
	// first round.
	first_a, first_b: _Table
	for round in 0 ..< 3 {
		key(r, "Space")
		_settle(r)
		again_a := _table(r)
		testing.expectf(t, again_a.sample["LevelA.mat"] == 1 && "LevelB.mat" not_in again_a.sample, "round %d: level B's own assets left, got %v", round, again_a.sample)
		key(r, "Space")
		_settle(r)
		again_b := _table(r)
		testing.expectf(t, again_b.sample["LevelB.mat"] == 1 && "LevelA.mat" not_in again_b.sample, "round %d: level A's own assets left, got %v", round, again_b.sample)
		if round == 0 {
			first_a, first_b = again_a, again_b
			continue
		}
		testing.expectf(t, again_a.files == first_a.files && again_a.bytes == first_a.bytes, "round %d: level A holds %d files, %d bytes, as in round 0 %d files, %d bytes", round, again_a.files, again_a.bytes, first_a.files, first_a.bytes)
		testing.expectf(t, again_b.files == first_b.files && again_b.bytes == first_b.bytes, "round %d: level B holds %d files, %d bytes, as in round 0 %d files, %d bytes", round, again_b.files, again_b.bytes, first_b.files, first_b.bytes)
	}
	// Stop brings back the scene Play started from, which the levels
	// replaced, and gives back every count the run took.
	call(r, "invoke_menu", `{"path":"Edit/Play"}`)
	frames(r, 10)
	testing.expectf(t, strings.has_suffix(scene(r), "demo_loading.scene"), "Stop restores the demo scene, got %s", scene(r))
	stopped := _table(r)
	for name, count in stopped.sample {
		testing.expectf(t, count == 0, "after Stop %s has no count left, got %d", name, count)
	}
	testing.expectf(t, len(log_errors(r)) == 0, "no error in the log, got %v", log_errors(r))
}
