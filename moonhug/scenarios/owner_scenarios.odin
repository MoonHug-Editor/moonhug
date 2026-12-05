package scenarios

import "core:os"
import "core:strings"
import "core:testing"

// --owner-pid: an editor whose owner process is gone quits by itself, with
// exit code 0. The owner here is a process that has already ended.
@(test)
owner_gone_quits_the_editor :: proc(t: ^testing.T) {
	r := begin(t)
	gone, serr := os.process_start({command = {"odin", "version"}})
	if !testing.expectf(t, serr == nil, "a short process starts: %v", serr) do return
	_, werr := os.process_wait(gone)
	if !testing.expectf(t, werr == nil, "the short process ends: %v", werr) do return
	r.owner = gone.pid
	editor_start(r)
	state := editor_ended(r)
	testing.expectf(t, state.exit_code == 0, "the editor quits cleanly: %v", state)
	run_log, lerr := os.read_entire_file(project_path(r, "run.log"), context.temp_allocator)
	if !testing.expectf(t, lerr == nil, "run.log reads: %v", lerr) do return
	testing.expect(t, strings.contains(string(run_log), "is gone, quitting"), "the editor says why it quit")
}
