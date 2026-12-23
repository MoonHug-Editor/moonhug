#+build !darwin
#+build !linux
package crash_journal

import "base:runtime"

// Non-POSIX stub: the crash journal needs sigaction + an alternate signal
// stack (docs/general/CrashJournal.md). Windows would use SetUnhandledExceptionFilter.

init :: proc(version := "") {}
uninstall :: proc() {}
assertion_failure :: proc(prefix, message: string, loc: runtime.Source_Code_Location) -> ! {
	runtime.default_assertion_failure_proc(prefix, message, loc)
}
breadcrumb :: proc(text: string) {}
breadcrumb_clear :: proc() {}
write_test_entry :: proc(reason: string) {}
path :: proc() -> string { return "" }
test_crash :: proc() {}

Fault_Info :: struct {
	reason:  string,
	file:    string,
	line:    i32,
	proc_nm: string,
	addr:    rawptr,
	signal:  bool,
}

try_run :: proc(fn: proc()) -> (fault: Fault_Info, crashed: bool) {
	if fn != nil do fn()
	return {}, false
}

fault_format :: proc(f: Fault_Info, allocator := context.temp_allocator) -> string {
	return f.reason
}
