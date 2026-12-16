package scenarios

// Reload (moonhug/host, editor/reload.odin): the MCP tool reload ends the session and
// the loader starts the next one in the same process. What a quit saves comes
// back, a reload with unsaved edits asks first, a reload asked for in Play
// waits for Play to stop, the window and the GPU device pass to the next
// session, and no session leaves an allocation behind.

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"

@(private = "file")
_GUID :: "4e10ad00-0000-4000-8000-00000000000a"

@(private = "file")
_ZERO :: `{"pptr": {"local_id": 0, "guid": "00000000-0000-0000-0000-000000000000"}}`

@(private = "file")
_ref :: proc(lid: int) -> string {
	return fmt.tprintf(`{{"pptr": {{"local_id": %d, "guid": "00000000-0000-0000-0000-000000000000"}}}}`, lid)
}

@(private = "file")
_object :: proc(lid: int, name: string, parent: string, children: string) -> string {
	return fmt.tprintf(`{{"local_id": %d, "name": %q, "is_active": true, "position": [0,0,0], "rotation": [0,0,0,1], "scale": [1,1,1], "render_layer": 1, "parent": %s, "children": [%s], "components": []}}`, lid, name, parent, children)
}

// The scene, the selection and the open windows, as the editor reports them.
@(private = "file")
_state :: proc(r: ^Run) -> string {
	state := call(r, "editor_state")
	names := make([dynamic]string, context.temp_allocator)
	if windows, ok := at(call(r, "window_list"), "windows").(json.Array); ok {
		for w in windows do append(&names, as_string(at(w, "id")))
	}
	return fmt.tprintf("scene %s, selection %v, windows %v", as_string(at(state, "scene")), at(state, "selection"), names[:])
}

@(test)
reload_starts_the_next_session_in_the_same_process :: proc(t: ^testing.T) {
	r := begin(t)
	project_write(r, "packages/game/assets/Reload.scene", fmt.tprintf(`{{"root": 1, "next_local_id": 3, "transforms": [%s, %s], "nested_scenes": [], "breadcrumbs": [], "components": []}}`,
		_object(1, "Root", _ZERO, _ref(2)), _object(2, "Kid", _ref(1), "")))
	project_write(r, "packages/game/assets/Reload.scene.meta", `{"guid": "` + _GUID + `"}`)
	editor_start(r)
	call(r, "open_scene", `{"path":"packages/game/assets/Reload.scene"}`)
	frames(r, 5)
	call(r, "select", `{"name":"Kid"}`)
	call(r, "set_transform", `{"name":"Kid","field":"position","x":3,"y":4,"z":5}`)
	call(r, "invoke_menu", `{"path":"File/Save"}`)
	frames(r, 3)
	before := _state(r)
	if !testing.expectf(t, strings.contains(before, "Kid"), "Kid is selected before the reload: %s", before) do return

	// Reloads in a row: the state a quit saves is back each time. Eight of
	// them, because a library that shares a global with the loader fails at
	// its eighth load (tools/mh/build.odin LIB_EXPORTS).
	for round in 1 ..= 8 {
		editor_reload(r)
		frames(r, 10)
		after := _state(r)
		testing.expectf(t, after == before, "reload %d keeps the scene, the selection and the windows:\n  before %s\n  after  %s", round, before, after)
		kid := call(r, "get_property", `{"name":"Kid","component":"Transform","path":"position"}`)
		testing.expectf(t, strings.contains(fmt.tprint(at(kid, "value")), "3") && strings.contains(fmt.tprint(at(kid, "value")), "5"), "reload %d keeps the saved position: %v", round, kid)
	}

	// An unsaved edit: the reload asks first, and Cancel keeps the session,
	// which still answers on the same connection.
	call(r, "rename_object", `{"name":"Kid","new_name":"Renamed"}`)
	call(r, "reload")
	frames(r, 3)
	asked := call(r, "dialog")
	if !testing.expectf(t, as_bool(at(asked, "open")) && strings.contains(as_string(at(asked, "title")), "reloading"), "a reload with an unsaved file asks: %v", asked) do return
	call(r, "dialog", `{"press":"Cancel"}`)
	frames(r, 5)
	renamed := call(r, "list_objects", `{"name":"Renamed"}`)
	testing.expectf(t, strings.contains(fmt.tprint(renamed), "Renamed"), "Cancel keeps the session and its unsaved edit: %v", renamed)

	// Don't Save lets the reload through, and the edit is gone.
	editor_reload_answering(r, "Don't Save")
	frames(r, 10)
	kid := call(r, "list_objects", `{"name":"Kid"}`)
	testing.expectf(t, strings.contains(fmt.tprint(kid), "Kid"), "the unsaved rename is dropped by Don't Save: %v", kid)

	// In Play a reload waits: the session goes on, playing, and the reload
	// starts when Play stops.
	call(r, "invoke_menu", `{"path":"Edit/Play"}`)
	frames(r, 5)
	session := editor_session(r)
	call(r, "reload")
	frames(r, 10)
	playing := call(r, "editor_state")
	testing.expectf(t, editor_session(r) == session && as_string(at(playing, "simulate")) == "Running", "a reload asked for in Play waits, and Play goes on: %v", playing)
	call(r, "invoke_menu", `{"path":"Edit/Play"}`)
	editor_next_session(r, session)
	frames(r, 10)
	stopped := call(r, "editor_state")
	testing.expectf(t, as_string(at(stopped, "simulate")) == "Stopped", "the session after the reload is out of Play: %v", stopped)

	editor_quit(r)
	// The debug editor lists what a session did not free.
	run_log, lerr := os.read_entire_file(project_path(r, "run.log"), context.temp_allocator)
	if !testing.expectf(t, lerr == nil, "run.log reads: %v", lerr) do return
	adopted, poisoned := 0, 0
	for line in strings.split_lines(string(run_log), context.temp_allocator) {
		testing.expectf(t, !strings.has_prefix(line, "leak ") && !strings.has_prefix(line, "bad free "), "a session left memory behind: %s", line)
		if strings.contains(line, "kept: the window and the GPU device") do adopted += 1
		if strings.contains(line, "copy is inaccessible from here on") do poisoned += 1
	}
	// Ten reloads: each next session took over the window, none made its own.
	testing.expectf(t, adopted == 10, "every session after the first keeps the window of the one before: %d of 10", adopted)
	// Each ended session's library copy was made inaccessible, and the run
	// got here: no session left anything that reads or calls into its copy
	// (moonhug/host poison_darwin.odin).
	when ODIN_OS == .Darwin do testing.expectf(t, poisoned == 10, "the copy of every session that ended for a reload is made inaccessible: %d of 10", poisoned)
}

// Poison still works: with MH_POISON_TEST the loader reads the copy of the
// first session after making it inaccessible, the read faults, and the loader
// exits with 86 (moonhug/host POISON_TEST_EXIT). Without this a build whose layout the poison no longer fits would
// pass every other scenario with nothing guarded.
when ODIN_OS == .Darwin {
	@(test)
	reload_poison_faults_on_a_touch_of_an_ended_sessions_copy :: proc(t: ^testing.T) {
		r := begin(t)
		r.env = {"MH_POISON_TEST=1"}
		editor_start(r)
		frames(r, 5)
		call(r, "reload", `{"restart":false}`)
		state := editor_ended(r)
		testing.expectf(t, state.exit_code == 86, "the loader's read of the poisoned copy faults: %v", state)
		run_log, lerr := os.read_entire_file(project_path(r, "run.log"), context.temp_allocator)
		if !testing.expectf(t, lerr == nil, "run.log reads: %v", lerr) do return
		testing.expect(t, strings.contains(string(run_log), "poison test: the read of session 1's copy faulted"), "the loader's read faulted")
		testing.expect(t, !strings.contains(string(run_log), "[reload] session 2 "), "no second session started")
	}
}

// The Reload user setting "restart process": a reload ends the session the
// same way, and the loader starts itself again in a new process with the same
// pid. Nothing passes to it, and what a quit saves comes back.
@(test)
reload_restarts_the_process_when_the_setting_says_so :: proc(t: ^testing.T) {
	r := begin(t)
	project_write(r, "packages/game/assets/Reload.scene", fmt.tprintf(`{{"root": 1, "next_local_id": 3, "transforms": [%s, %s], "nested_scenes": [], "breadcrumbs": [], "components": []}}`,
		_object(1, "Root", _ZERO, _ref(2)), _object(2, "Kid", _ref(1), "")))
	project_write(r, "packages/game/assets/Reload.scene.meta", `{"guid": "` + _GUID + `"}`)
	project_write(r, "UserSettings/reload.json", `{"restart_process": true}`)
	editor_start(r)
	call(r, "open_scene", `{"path":"packages/game/assets/Reload.scene"}`)
	frames(r, 5)
	call(r, "select", `{"name":"Kid"}`)
	before := _state(r)

	// editor_reload fails when the process exits: a restart keeps the pid.
	for round in 1 ..= 2 {
		editor_reload(r)
		frames(r, 10)
		after := _state(r)
		testing.expectf(t, after == before, "restart %d keeps the scene, the selection and the windows:\n  before %s\n  after  %s", round, before, after)
	}

	editor_quit(r)
	run_log, lerr := os.read_entire_file(project_path(r, "run.log"), context.temp_allocator)
	if !testing.expectf(t, lerr == nil, "run.log reads: %v", lerr) do return
	restarts, adopted := 0, 0
	for line in strings.split_lines(string(run_log), context.temp_allocator) {
		testing.expectf(t, !strings.has_prefix(line, "leak ") && !strings.has_prefix(line, "bad free "), "a session left memory behind: %s", line)
		if strings.contains(line, "[loader] the editor starts again in a new process") do restarts += 1
		if strings.contains(line, "kept: the window and the GPU device") do adopted += 1
	}
	testing.expectf(t, restarts == 2, "each reload started a new process: %d of 2", restarts)
	testing.expectf(t, adopted == 0, "no session of a new process takes over a window: %d", adopted)
}

// The Reload setting "restart every": with 3, the third session of a process
// ends in a restart, and the new process counts from 1 again. Four reloads
// make one restart, and three of the sessions take over the window.
@(test)
reload_restarts_the_process_every_n_sessions :: proc(t: ^testing.T) {
	r := begin(t)
	project_write(r, "UserSettings/reload.json", `{"restart_every": 3}`)
	editor_start(r)
	frames(r, 5)
	for _ in 1 ..= 4 {
		editor_reload(r)
		frames(r, 10)
	}
	editor_quit(r)
	run_log, lerr := os.read_entire_file(project_path(r, "run.log"), context.temp_allocator)
	if !testing.expectf(t, lerr == nil, "run.log reads: %v", lerr) do return
	restarts, adopted, counted := 0, 0, 0
	for line in strings.split_lines(string(run_log), context.temp_allocator) {
		testing.expectf(t, !strings.has_prefix(line, "leak ") && !strings.has_prefix(line, "bad free "), "a session left memory behind: %s", line)
		if strings.contains(line, "[loader] the editor starts again in a new process") do restarts += 1
		if strings.contains(line, "kept: the window and the GPU device") do adopted += 1
		if strings.contains(line, "restart every 3)") do counted += 1
	}
	testing.expectf(t, restarts == 1, "one of four reloads started a new process: %d", restarts)
	testing.expectf(t, counted == 1, "the restart says the setting asked for it: %d", counted)
	testing.expectf(t, adopted == 3, "sessions 2 and 3 of the first process and 2 of the second take over the window: %d", adopted)
}
