#+build darwin, linux
package crash_journal

// In-process recovery guard for editor Simulation: wraps game ticks and
// lifecycle hooks in a sigsetjmp/siglongjmp + assertion_failure_proc boundary
// so Odin asserts, panics, bounds checks, and hardware faults (SIGSEGV/SIGBUS/
// SIGFPE/SIGILL/SIGTRAP) inside game code stop Simulation and log to the
// Editor Console instead of crashing the editor.

import "base:runtime"
import "core:fmt"
import "core:strings"
import posix "core:sys/posix"

RECOVER_REASON_MAX :: 256
RECOVER_FILE_MAX   :: 256
RECOVER_PROC_MAX   :: 128

Fault_Info :: struct {
	reason:  string, // slices into static storage; valid until the next try_run call
	file:    string,
	line:    i32,
	proc_nm: string,
	addr:    rawptr,
	signal:  bool,
}

@(private = "file")
_recover: struct {
	active:       bool,
	temp_signals: bool,
	jmp:          posix.sigjmp_buf,
	prev_assert:  runtime.Assertion_Failure_Proc,
	prev_acts:    [len(SIGNALS)]posix.sigaction_t,
	reason_buf:   [RECOVER_REASON_MAX]byte,
	reason_len:   int,
	file_buf:     [RECOVER_FILE_MAX]byte,
	file_len:     int,
	proc_buf:     [RECOVER_PROC_MAX]byte,
	proc_len:     int,
	line:         i32,
	addr:         rawptr,
	is_signal:    bool,
}

@(private = "file")
_recover_copy_str :: proc "contextless" (dst: []byte, s: string) -> int {
	n := min(len(s), len(dst))
	for i in 0 ..< n do dst[i] = s[i]
	return n
}

@(private = "file")
_recover_append_str :: proc "contextless" (dst: []byte, cur: int, s: string) -> int {
	if cur >= len(dst) do return cur
	n := min(len(s), len(dst) - cur)
	for i in 0 ..< n do dst[cur + i] = s[i]
	return cur + n
}

@(private = "file")
_recover_assertion_failure :: proc(prefix, message: string, loc: runtime.Source_Code_Location) -> ! {
	if _recover.active {
		n := _recover_copy_str(_recover.reason_buf[:], prefix)
		if message != "" {
			n = _recover_append_str(_recover.reason_buf[:], n, ": ")
			n = _recover_append_str(_recover.reason_buf[:], n, message)
		}
		_recover.reason_len = n
		_recover.file_len = _recover_copy_str(_recover.file_buf[:], loc.file_path)
		_recover.proc_len = _recover_copy_str(_recover.proc_buf[:], loc.procedure)
		_recover.line = loc.line
		_recover.addr = nil
		_recover.is_signal = false
		posix.siglongjmp(&_recover.jmp, 1)
	}
	assertion_failure(prefix, message, loc)
}

// Called from _crash_signal_handler before dying. When a try_run guard is
// armed, records the signal details and longjmps back to try_run instead of
// terminating the process.
@(private)
_recover_handle_signal :: proc "c" (sig: posix.Signal, info: ^posix.siginfo_t) -> bool {
	if !_recover.active do return false
	reason: string
	#partial switch sig {
	case .SIGSEGV: reason = "SIGSEGV (invalid memory reference)"
	case .SIGBUS:  reason = "SIGBUS (bad memory access)"
	case .SIGILL:  reason = "SIGILL (illegal instruction)"
	case .SIGFPE:  reason = "SIGFPE (arithmetic error)"
	case .SIGABRT: reason = "SIGABRT (abort)"
	case SIGTRAP:  reason = "SIGTRAP (runtime trap / panic)"
	case:          reason = "unknown signal"
	}
	_recover.reason_len = _recover_copy_str(_recover.reason_buf[:], reason)
	_recover.file_len = 0
	_recover.proc_len = 0
	_recover.line = 0
	_recover.addr = info != nil ? info.si_addr : nil
	_recover.is_signal = true
	posix.siglongjmp(&_recover.jmp, 2)
}

// Runs `fn` under a crash-recovery boundary. Returns `crashed = true` with
// details if `fn` triggers an Odin assert/panic/bounds-check or a POSIX fault
// signal (SIGSEGV/SIGBUS/SIGFPE/SIGILL/SIGABRT/SIGTRAP). Nested calls run
// directly under the outer guard.
try_run :: proc(fn: proc()) -> (fault: Fault_Info, crashed: bool) {
	if fn == nil do return {}, false
	if _recover.active {
		fn()
		return {}, false
	}

	_recover.reason_len = 0
	_recover.file_len = 0
	_recover.proc_len = 0
	_recover.line = 0
	_recover.addr = nil
	_recover.is_signal = false

	_recover.prev_assert = context.assertion_failure_proc
	context.assertion_failure_proc = _recover_assertion_failure

	// If crash_journal.init(..., install=true) hasn't installed handlers
	// (e.g. inside unit tests), temporarily install them for this call.
	_recover.temp_signals = !_crash.installed
	if _recover.temp_signals {
		act: posix.sigaction_t
		act.sa_sigaction = _crash_signal_handler
		act.sa_flags = {.SIGINFO}
		posix.sigemptyset(&act.sa_mask)
		for sig, i in SIGNALS {
			posix.sigaction(sig, &act, &_recover.prev_acts[i])
		}
	}

	_recover.active = true
	jumped := posix.sigsetjmp(&_recover.jmp, true)
	if jumped == 0 {
		fn()
	}
	_recover.active = false

	if _recover.temp_signals {
		for sig, i in SIGNALS {
			posix.sigaction(sig, &_recover.prev_acts[i], nil)
		}
		_recover.temp_signals = false
	}
	context.assertion_failure_proc = _recover.prev_assert

	if jumped != 0 {
		fault = Fault_Info{
			reason  = string(_recover.reason_buf[:_recover.reason_len]),
			file    = string(_recover.file_buf[:_recover.file_len]),
			line    = _recover.line,
			proc_nm = string(_recover.proc_buf[:_recover.proc_len]),
			addr    = _recover.addr,
			signal  = _recover.is_signal,
		}
		return fault, true
	}
	return {}, false
}

// Formats a Fault_Info into a concise one-line message for the Editor Console.
fault_format :: proc(f: Fault_Info, allocator := context.temp_allocator) -> string {
	b: strings.Builder
	strings.builder_init(&b, allocator)
	if f.reason != "" {
		strings.write_string(&b, f.reason)
	} else {
		strings.write_string(&b, "unknown fault")
	}
	if f.file != "" {
		fmt.sbprintf(&b, " at %s:%d", f.file, f.line)
		if f.proc_nm != "" {
			fmt.sbprintf(&b, " (%s)", f.proc_nm)
		}
	} else if f.signal && f.addr != nil {
		fmt.sbprintf(&b, " (addr 0x%x)", uintptr(f.addr))
	}
	return strings.to_string(b)
}
