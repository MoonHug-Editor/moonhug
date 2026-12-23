package simulate

import core "moonhug:libs/core"
import "core:testing"

@(private = "file") _restored_count: int
@(private = "file") _dummy_snap := [3]byte{1, 2, 3}

@(test)
test_simulate_tick_panic_recovers_and_stops :: proc(t: ^testing.T) {
	prev_world := _world
	prev_hosts := _hosts
	prev_host := _host
	prev_hooks := _hooks
	defer {
		_world = prev_world
		_hosts = prev_hosts
		_host = prev_host
		_hooks = prev_hooks
		_state = .Stopped
		_snapshot = nil
	}

	_restored_count = 0
	set_world({
		capture = proc() -> ([]byte, core.Scene_Ref, bool) {
			return _dummy_snap[:], core.Scene_Ref{id = 1}, true
		},
		restore = proc(snapshot: []byte) -> (core.Scene_Ref, bool) {
			_restored_count += 1
			return core.Scene_Ref{id = 1}, true
		},
	})
	hosts_buf := [1]Host{
		{
			name = "crash_test",
			tick = proc(dt: f32, step: bool) {
				panic("simulated gameplay crash")
			},
		},
	}
	set_hosts(hosts_buf[:])
	_host = 0

	testing.expect(t, start(), "simulate.start should succeed")
	testing.expect(t, is_active(), "simulate should be active before crashing tick")

	// Crashing tick must not kill the process: it must auto-stop and restore.
	tick(1.0 / 60.0)
	testing.expect(t, !is_active(), "simulate should auto-stop after a crashing tick")
	testing.expect_value(t, _restored_count, 1)
}
