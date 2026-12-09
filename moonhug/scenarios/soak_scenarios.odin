package scenarios

// The soak: one editor goes through the demo scenes twice. For each it opens
// the scene, plays it, stops, and reloads, so one process runs many sessions
// that each loaded and played real content. It takes minutes, so it is no
// part of `make test-scenarios`: `make test-scenarios SOAK=1` runs it alone.

// Required: without the soak compiled in, nothing in this file uses them.
@(require) import "core:fmt"
@(require) import "core:os"
@(require) import "core:strings"
@(require) import "core:testing"
@(require) import "core:time"

// `mh test-scenarios --soak` sets it.
SOAK :: #config(SCENARIOS_SOAK, false)

when SOAK {
	@(private = "file")
	SOAK_SCENES :: []string{
		"packages/rendering_sample/assets/demo_rendering/rendering_demo.scene",
		"packages/animation_sample/assets/animation_demo.scene",
		"packages/tween_sample/assets/tween_demo.scene",
		"packages/particles_sample/assets/particles_samples.scene",
		"packages/mhgui_sample/assets/ui_demo.scene",
		"packages/loading_sample/assets/demo_loading.scene",
		"packages/rigging_sample/assets/rigging_demo.scene",
		"packages/save_sample/assets/demo_save.scene",
	}

	@(private = "file")
	SOAK_PASSES :: 2

	@(test)
	soak_demo_scenes_play_and_reload :: proc(t: ^testing.T) {
		r := begin(t)
		testing.set_fail_timeout(t, 15 * time.Minute)
		project_from_repo(r)
		// A scene of a plugin that is not installed is left out.
		scenes := make([dynamic]string, context.temp_allocator)
		for scene in SOAK_SCENES do if os.exists(project_path(r, scene)) do append(&scenes, scene)
		if !testing.expect(t, len(scenes) > 0, "the project holds none of the demo scenes") do return

		editor_start(r)
		reloads := 0
		for pass in 1 ..= SOAK_PASSES {
			for scene in scenes {
				call(r, "open_scene", fmt.tprintf(`{{"path":%q}}`, scene))
				frames(r, 40)
				call(r, "invoke_menu", `{"path":"Edit/Play"}`)
				frames(r, 150)
				state := as_string(at(call(r, "editor_state"), "simulate"))
				testing.expectf(t, state == "Running", "pass %d, %s plays: simulate is %q", pass, scene, state)
				call(r, "invoke_menu", `{"path":"Edit/Play"}`)
				frames(r, 20)
				for message in log_errors(r) do testing.expectf(t, false, "pass %d, %s: the editor reported: %s", pass, scene, message)
				editor_reload(r)
				reloads += 1
				frames(r, 10)
			}
		}
		editor_quit(r)

		run_log, lerr := os.read_entire_file(project_path(r, "run.log"), context.temp_allocator)
		if !testing.expectf(t, lerr == nil, "run.log reads: %v", lerr) do return
		poisoned := 0
		text := string(run_log)
		for line in strings.split_lines_iterator(&text) {
			if strings.contains(line, "copy is inaccessible from here on") do poisoned += 1
			testing.expectf(t, !strings.has_prefix(line, "leak "), "nothing is left allocated at the quit: %s", line)
		}
		when ODIN_OS == .Darwin do testing.expectf(t, poisoned == reloads, "the copy of every session that ended for a reload is made inaccessible: %d of %d", poisoned, reloads)
		crashes, _ := os.read_all_directory_by_path(project_path(r, "logs"), context.temp_allocator)
		for c in crashes do testing.expectf(t, !strings.has_prefix(c.name, "crash_"), "the run left a crash journal: %s", c.name)
	}
}
