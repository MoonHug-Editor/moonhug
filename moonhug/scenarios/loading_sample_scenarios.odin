package scenarios

// The loading sample (plugins/engine/samples/loading_sample) in Play, which
// counts and frees assets the way a build does: the boot scene loads level
// A, E spawns enemies and K destroys them, Space switches levels. The loaded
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
	into :: "assets/loading_sample/"
	files := []string{
		"boot.scene", "level_a.scene", "level_b.scene", "enemy.scene", "materials", "textures",
		"materials/LevelA.mat", "materials/LevelB.mat", "materials/Enemy.mat",
		"textures/level_a.png", "textures/level_b.png", "textures/enemy.png",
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
		project_copy(r, fmt.tprintf("plugins/essentials/assets/meshes/%s.glb", m), fmt.tprintf("assets/%s.glb", m))
		project_copy(r, fmt.tprintf("plugins/essentials/assets/meshes/%s.glb.meta", m), fmt.tprintf("assets/%s.glb.meta", m))
	}
	// A short wait at a count of 0, so the frees land within a few frames.
	project_write(r, "ProjectSettings/assets.json", `{"unload_delay": 0.3}`)
	editor_start(r)
	call(r, "open_scene", `{"path":"assets/loading_sample/boot.scene"}`)
	frames(r, 5)
	call(r, "invoke_menu", `{"path":"Window/General/Game"}`)
	call(r, "invoke_menu", `{"path":"Edit/Play"}`)
	frames(r, 30)
	scene :: proc(r: ^Run) -> string {
		return as_string(at(call(r, "editor_state"), "scene"))
	}
	testing.expect(t, strings.has_suffix(scene(r), "level_a.scene"), "the boot scene loads level A")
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
	testing.expect(t, "LevelB.mat" not_in a.sample && "Enemy.mat" not_in a.sample, "nothing of level B or the enemy is loaded")

	// Three enemies: one count of the prefab each, which counts its material.
	key(r, "E")
	key(r, "E")
	key(r, "E")
	spawned := _table(r)
	testing.expectf(t, spawned.sample["enemy.scene"] == 3, "three instances count the prefab three times, got %v", spawned.sample)
	testing.expectf(t, spawned.sample["Enemy.mat"] == 1 && spawned.sample["enemy.png"] == 1, "the prefab counts its material once, got %v", spawned.sample)

	// Destroying them frees the prefab and what only it names, once they
	// waited the project's unload delay at a count of 0.
	call(r, "input", `{"steps":[{"type":"key","name":"K"},{"type":"wait","frames":2},{"type":"key","name":"K","down":false},{"type":"wait","frames":2}]}`)
	waiting := _table(r)
	testing.expectf(t, waiting.sample["Enemy.mat"] == 0 && "Enemy.mat" in waiting.sample, "right after the last enemy goes, its material waits at 0, got %v", waiting.sample)
	time.sleep(500 * time.Millisecond)
	frames(r, 5)
	killed := _table(r)
	for name in ([]string{"enemy.scene", "Enemy.mat", "enemy.png"}) {
		testing.expectf(t, name not_in killed.sample, "%s leaves memory with the last enemy, got %v", name, killed.sample)
	}

	// Level B in place of A: A's own material and texture leave.
	key(r, "Space")
	_settle(r)
	testing.expect(t, strings.has_suffix(scene(r), "level_b.scene"), "Space loads level B")
	b := _table(r)
	testing.expectf(t, b.sample["LevelB.mat"] == 1 && "LevelA.mat" not_in b.sample && "level_a.png" not_in b.sample, "level A's own assets leave with it, got %v", b.sample)

	// Back and forth: each level comes back to the same memory. The first
	// round loads what stays loaded for good (the primitive meshes the
	// essentials plugin keeps), so the rounds after it compare with it.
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
	testing.expectf(t, len(log_errors(r)) == 0, "no error in the log, got %v", log_errors(r))
}
