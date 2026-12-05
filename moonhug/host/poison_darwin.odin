#+build darwin
package host

// Poison: the copy of the library a session ran in is made inaccessible once
// the session has ended, when the session asked for it (a debug editor does,
// POISON_ENV).
//
// A copy is never unloaded, so what a session leaves pointing into it would
// go on working without a sign: a callback another library still holds runs
// the old session's code against its globals, a string it gave away is still
// read. With the copy inaccessible the first touch is a fault, and the
// running session's crash journal names it (libs/crash_journal).
//
// What is made inaccessible is the copy's code, constants and globals, by
// section. The rest of the image stays readable, since the system reads it:
// the header and the load commands when the next library loads, the unwind
// tables for a stack trace, the symbol table.
//
// The protection is lifted before the process ends: a copy's own exit code
// (@(fini)) runs then.

import "base:intrinsics"
import "core:c"
import "core:fmt"
import "core:sys/posix"

foreign import libsystem "system:System"

@(private = "file")
Dl_Info :: struct {
	fname: cstring,
	fbase: rawptr,
	sname: cstring,
	saddr: rawptr,
}

@(default_calling_convention = "c")
@(private = "file")
foreign libsystem {
	dladdr :: proc(addr: rawptr, info: ^Dl_Info) -> c.int ---
}

// mach-o/loader.h, 64-bit.
@(private = "file")
Mach_Header :: struct {
	magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved: u32,
}
@(private = "file")
Load_Command :: struct {
	cmd, cmdsize: u32,
}
@(private = "file")
LC_SEGMENT_64 :: 0x19
@(private = "file")
Segment_Command :: struct {
	cmd, cmdsize:               u32,
	segname:                    [16]u8,
	vmaddr, vmsize:             u64,
	fileoff, filesize:          u64,
	maxprot, initprot:          i32,
	nsects, flags:              u32,
}
@(private = "file")
Section :: struct {
	sectname, segname:          [16]u8,
	addr, size:                 u64,
	offset, align, reloff, nreloc, flags, reserved1, reserved2, reserved3: u32,
}

// The sections made inaccessible, and the protection each gets back.
@(private = "file")
POISONED := [?]struct {
	segment, section: string,
	prot:             posix.Prot_Flags,
} {
	{"__TEXT", "__text", {.READ, .EXEC}},
	{"__TEXT", "__const", {.READ, .EXEC}},
	{"__TEXT", "__cstring", {.READ, .EXEC}},
	{"__DATA", "__data", {.READ, .WRITE}},
	{"__DATA", "__bss", {.READ, .WRITE}},
	{"__DATA", "__common", {.READ, .WRITE}},
	{"__DATA_CONST", "__const", {.READ}},
}

@(private = "file")
Range :: struct {
	at:   rawptr,
	size: uint,
	prot: posix.Prot_Flags,
}

@(private = "file")
_ranges: [dynamic]Range

// Makes the image that holds `inside` inaccessible. The session that ran in
// it has returned, so no thread runs its code.
poison_copy :: proc(inside: rawptr, session: int) {
	info: Dl_Info
	if dladdr(inside, &info) == 0 || info.fbase == nil do panic("the session's entry is in no loaded library")
	header := (^Mach_Header)(info.fbase)
	page := uintptr(posix.sysconf(._PAGESIZE))
	slide: uintptr
	total: uint
	command := (^Load_Command)(uintptr(header) + size_of(Mach_Header))
	for _ in 0 ..< header.ncmds {
		defer command = (^Load_Command)(uintptr(command) + uintptr(command.cmdsize))
		if command.cmd != LC_SEGMENT_64 do continue
		segment := (^Segment_Command)(command)
		if _name(&segment.segname) == "__TEXT" do slide = uintptr(header) - uintptr(segment.vmaddr)
		sections := ([^]Section)(uintptr(segment) + size_of(Segment_Command))
		for &section in sections[:segment.nsects] {
			for wanted in POISONED {
				if _name(&section.segname) != wanted.segment || _name(&section.sectname) != wanted.section do continue
				// Whole pages inside the section only: a page it shares with
				// a section that stays readable stays readable.
				from := (uintptr(section.addr) + slide + page - 1) &~ (page - 1)
				to := (uintptr(section.addr) + slide + uintptr(section.size)) &~ (page - 1)
				if to <= from do continue
				r := Range{rawptr(from), uint(to - from), wanted.prot}
				if posix.mprotect(r.at, r.size, {}) != .OK do fmt.panicf("cannot make %s,%s of session %d's copy inaccessible", wanted.segment, wanted.section, session)
				append(&_ranges, r)
				total += r.size
			}
		}
	}
	// A copy with none of the sections is a change of the build's layout:
	// the list above no longer fits it.
	if total == 0 do fmt.panicf("session %d's copy has none of the sections poison covers", session)
	fmt.eprintfln("[loader] session %d's copy is inaccessible from here on (%.1f MB): a touch is a leftover of that session", session, f64(total) / (1024 * 1024))
}

// What the process exits with when poison_test's read faulted, as it must.
POISON_TEST_EXIT :: 86

// Reads the poisoned copy that holds `inside` and exits: with
// POISON_TEST_EXIT when the read faulted, by a panic when it went through.
// The fault is caught here and ends in an exit, so the system writes no crash
// report for a run that went as it should.
poison_test :: proc(inside: rawptr) -> ! {
	act: posix.sigaction_t
	act.sa_sigaction = proc "c" (sig: posix.Signal, info: ^posix.siginfo_t, ctx: rawptr) {
		message := "[loader] poison test: the read of session 1's copy faulted, as it must\n"
		posix.write(2, raw_data(message), len(message))
		posix._exit(POISON_TEST_EXIT)
	}
	act.sa_flags = {.SIGINFO}
	posix.sigemptyset(&act.sa_mask)
	posix.sigaction(.SIGBUS, &act, nil)
	posix.sigaction(.SIGSEGV, &act, nil)
	value := intrinsics.volatile_load((^u8)(inside))
	fmt.panicf("poison test: the read of session 1's copy went through (%d), the copy is not inaccessible", value)
}

// Before the process ends.
poison_lift :: proc() {
	for r in _ranges do posix.mprotect(r.at, r.size, r.prot)
	clear(&_ranges)
}

@(private = "file")
_name :: proc(raw: ^[16]u8) -> string {
	n := 0
	for n < 16 && raw[n] != 0 do n += 1
	return string(raw[:n])
}
