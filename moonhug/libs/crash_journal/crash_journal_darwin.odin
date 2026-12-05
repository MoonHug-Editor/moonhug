#+build darwin
package crash_journal

import "core:c"
import darwin "core:sys/darwin"

// The trap frame breaks the frame-pointer chain, so libc backtrace inside a
// handler cannot see the faulting function — its walk starts at the handler.
// The real PC/LR live in the signal's ucontext, so read them and prepend.
// Minimal darwin layout: only the mcontext pointer's position matters.
@(private = "file")
_Ucontext :: struct {
	onstack:  c.int,
	sigmask:  u32,
	ss_sp:    rawptr,
	ss_size:  c.size_t,
	ss_flags: c.int,
	link:     rawptr,
	mcsize:   c.size_t,
	mcontext: rawptr, // ^_Mcontext_Arm64
}

// _STRUCT_MCONTEXT64: exception state first, then the thread state.
@(private = "file")
_Mcontext_Arm64 :: struct #packed {
	es_far: u64,
	es_esr: u32,
	es_exc: u32,
	thread: darwin.arm_thread_state64_t,
}

@(private)
_crash_fault_pc :: proc "contextless" (ctx: rawptr) -> (pc: rawptr, lr: rawptr) {
	if ctx == nil do return nil, nil
	uc := (^_Ucontext)(ctx)
	if uc.mcontext == nil do return nil, nil
	when ODIN_ARCH == .arm64 {
		mc := (^_Mcontext_Arm64)(uc.mcontext)
		return rawptr(uintptr(mc.thread.pc)), rawptr(uintptr(mc.thread.lr))
	} else {
		return nil, nil
	}
}

foreign import libsystem "system:System"

@(private = "file")
_Dl_Info :: struct {
	fname: cstring,
	fbase: rawptr,
	sname: cstring,
	saddr: rawptr,
}

@(default_calling_convention = "c")
@(private = "file")
foreign libsystem {
	dladdr :: proc(addr: rawptr, info: ^_Dl_Info) -> c.int ---
}

// The file name of the loaded library `addr` is in, when that is a copy of
// the editor's library other than the running one: the editor's loader runs
// each session in a copy named session_<pid>_<n>, never unloads one, and
// makes the copy of a session that has ended inaccessible (moonhug/host
// poison_darwin.odin). "" for any other address.
@(private)
_crash_other_copy :: proc "contextless" (addr: rawptr) -> string {
	there, here: _Dl_Info
	here_proc := _crash_other_copy
	if dladdr(addr, &there) == 0 || dladdr(rawptr(here_proc), &here) == 0 do return ""
	if there.fbase == here.fbase || there.fname == nil do return ""
	path := string(there.fname)
	name := path
	for i := len(path) - 1; i >= 0; i -= 1 do if path[i] == '/' {
		name = path[i + 1:]
		break
	}
	PREFIX :: "session_"
	return name if len(name) > len(PREFIX) && name[:len(PREFIX)] == PREFIX else ""
}
