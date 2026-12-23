#+build darwin, linux
package crash_journal

import "core:strings"
import "core:testing"

@(test)
test_try_run_catches_panic_and_assert :: proc(t: ^testing.T) {
	// Normal execution succeeds without crashing.
	ran := false
	_normal_flag = &ran
	defer _normal_flag = nil
	fault, crashed := try_run(proc() {
		_normal_flag^ = true
	})
	testing.expect(t, !crashed, "normal proc should not report crash")
	testing.expect(t, ran, "normal proc should run")
	_ = fault

	// Explicit panic() is caught and reports message + source location.
	fault, crashed = try_run(proc() {
		panic("boom from game tick")
	})
	testing.expect(t, crashed, "panic should be caught by try_run")
	testing.expect(t, !fault.signal, "panic should be caught via assertion_failure_proc, not signal")
	testing.expect(t, strings.contains(fault.reason, "boom from game tick"), "fault reason should contain panic message")
	testing.expect(t, fault.line > 0, "fault should record source line")

	// Bounds check failure is caught cleanly.
	fault, crashed = try_run(proc() {
		arr := [3]int{1, 2, 3}
		idx := _oob_index()
		_ = arr[idx]
	})
	testing.expect(t, crashed, "bounds check failure should be caught by try_run")
	testing.expect(t, strings.contains(fault.reason, "out of range"), "fault reason should mention bounds check")
}

@(test)
test_try_run_catches_nil_deref_sigsegv :: proc(t: ^testing.T) {
	fault, crashed := try_run(proc() {
		p := _nil_int_ptr()
		p^ = 42
	})
	testing.expect(t, crashed, "nil pointer deref should be caught by try_run")
	testing.expect(t, fault.signal, "nil pointer deref should be caught as a hardware signal")
	testing.expect(t, strings.contains(fault.reason, "SIGSEGV") || strings.contains(fault.reason, "SIGBUS"), "reason should name SIGSEGV/SIGBUS")

	// Guard must disarm cleanly so subsequent calls run normally.
	ok_flag := false
	_normal_flag = &ok_flag
	defer _normal_flag = nil
	_, crashed2 := try_run(proc() {
		_normal_flag^ = true
	})
	testing.expect(t, !crashed2 && ok_flag, "subsequent try_run after SIGSEGV recovery should succeed")
}

@(private = "file") _normal_flag: ^bool

@(private = "file")
@(optimization_mode = "none")
_oob_index :: proc() -> int {
	return 9
}

@(private = "file")
@(optimization_mode = "none")
_nil_int_ptr :: proc() -> ^int {
	return nil
}
