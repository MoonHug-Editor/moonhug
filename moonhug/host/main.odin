package host

// The program that runs the editor (docs/general/InstallBuildAndRun.md,
// "Reload"). The editor itself is a library, and this loader runs it session
// after session inside one process:
//
//     MoonHug [editor arguments]
//
// The library sits beside the loader and carries its name: builds/MoonHug
// runs builds/libMoonHug.dylib (libMoonHug.dll on Windows). For each session
// the loader copies the library to a new name, loads the copy and calls its
// entry. A build writes the library while a copy of it runs, which Windows
// allows since only the copy is loaded. A session that returns SESSION_RELOAD
// is followed by the next one, from the library that is on disk by then. A
// session that returns SESSION_RESTART is followed by a new process: the
// loader starts itself again with the same arguments, in place of the running
// one (macOS, Linux) or as its child (Windows, process_windows.odin). Any
// other value is the program's exit code.
//
// Each session runs in its own copy of the library, so its globals start from
// zero. The window and the GPU device are the exception: a session that ends
// for a reload hands them over, and the next one draws to the same window.
// A copy is never unloaded: text it gave away may still be read, and the
// system keeps most libraries loaded anyway. Nothing calls into it again.

import "core:c"
import "core:dynlib"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strconv"
import "core:strings"

// The library's entry, one call per session (moonhug/editor/main.odin).
SESSION_ENTRY :: "moonhug_editor_run"
Session_Run :: #type proc "c" (argc: c.int, argv: [^]cstring, kept: ^Kept) -> c.int

// What a session that ends for a reload leaves to the next one: the window
// and the GPU device, so the window stays on screen. The layout is gfx.Kept's
// (moonhug/libs/gfx/gfx.odin). This program only carries the two pointers.
Kept :: struct {
	window: rawptr,
	device: rawptr,
}

// What a session returns for a reload, and for one that starts a new process.
// moonhug/editor/reload.odin names the same values: the two programs share no
// package.
SESSION_RELOAD :: 1
SESSION_RESTART :: 2

// The environment variable that holds the running session's number.
SESSION_ENV :: "MH_SESSION"

// The environment variable that holds the library the sessions are copied from.
LIBRARY_ENV :: "MH_LIBRARY"

// The environment variable a session sets to have its copy made inaccessible
// once it has ended (poison_darwin.odin). A debug editor sets it.
POISON_ENV :: "MH_POISON"

// Set to have the loader read the first poisoned copy once: the read must
// fault, and the process then exits with POISON_TEST_EXIT (poison_test). For
// the scenario that checks poison still works.
POISON_TEST_ENV :: "MH_POISON_TEST"

LIBRARY_EXT :: ".dylib" when ODIN_OS == .Darwin else (".dll" when ODIN_OS == .Windows else ".so")

// The folder beside the library that holds the copies, and what a copy's name
// starts with. The loader's pid follows, so a later run can tell whose it is.
COPIES_DIR :: "reload"
COPY_PREFIX :: "session_"

main :: proc() {
	// Signal handlers of every session run on this stack (process_posix.odin).
	signal_stack_install()
	self, serr := os.get_executable_path(context.allocator)
	if serr != nil {
		fmt.eprintfln("[loader] cannot find its own path: %v", serr)
		os.exit(1)
	}
	dir := filepath.dir(self)
	name := filepath.stem(filepath.base(self))
	library := fmt.aprintf("%s/lib%s%s", dir, name, LIBRARY_EXT)
	// For the editor's reload report (moonhug/editor/reload_report.odin).
	_ = os.set_env(LIBRARY_ENV, library)
	if !os.is_file(library) {
		fmt.eprintfln("[loader] no editor library at %s", library)
		os.exit(1)
	}
	copies := fmt.aprintf("%s/%s", dir, COPIES_DIR)
	if merr := os.make_directory_all(copies); merr != nil && merr != .Exist {
		fmt.eprintfln("[loader] cannot make %s: %v", copies, merr)
		os.exit(1)
	}
	remove_stale_copies(copies)

	argv := make([dynamic]cstring)
	for arg in os.args do append(&argv, strings.clone_to_cstring(arg))

	made := make([dynamic]string)
	kept: Kept
	code: c.int
	for session := 1; ; session += 1 {
		copy := fmt.aprintf("%s/%s%d_%d%s", copies, COPY_PREFIX, os.get_pid(), session, LIBRARY_EXT)
		if !_file_clone(library, copy) {
			if cerr := os.copy_file(copy, library); cerr != nil {
				fmt.eprintfln("[loader] cannot copy %s: %v", library, cerr)
				code = 1
				break
			}
		}
		append(&made, copy)
		// The debug symbols of a macOS build are a folder beside the library:
		// a stack trace of the copy needs them beside the copy.
		symbols := strings.concatenate({library, ".dSYM"})
		if os.is_directory(symbols) {
			copy_symbols := strings.concatenate({copy, ".dSYM"})
			if os.copy_directory_all(copy_symbols, symbols) == nil do append(&made, copy_symbols)
		}
		loaded, ok := dynlib.load_library(copy)
		if !ok {
			fmt.eprintfln("[loader] cannot load %s: %s", copy, dynlib.last_error())
			code = 1
			break
		}
		entry, found := dynlib.symbol_address(loaded, SESSION_ENTRY)
		if !found {
			fmt.eprintfln("[loader] %s has no %s", library, SESSION_ENTRY)
			code = 1
			break
		}
		// The session's number in this process, for the Reload setting
		// "restart every" (moonhug/editor/reload.odin). A new process starts at 1.
		_ = os.set_env(SESSION_ENV, fmt.tprint(session))
		code = (Session_Run)(entry)(c.int(len(argv)), raw_data(argv), &kept)
		if code != SESSION_RELOAD do break
		if os.get_env(POISON_ENV, context.temp_allocator) != "" {
			poison_copy(entry, session)
			if session == 1 && os.get_env(POISON_TEST_ENV, context.temp_allocator) != "" do poison_test(entry)
		}
	}
	// Before a restart too: the new process has this one's pid, and names its
	// copies the same.
	poison_lift()
	for path in made do _ = os.remove_all(path)
	if code == SESSION_RESTART {
		fmt.eprintln("[loader] the editor starts again in a new process")
		// Returns only when it failed.
		restart_process(self, argv[:])
		fmt.eprintfln("[loader] cannot start %s again", self)
		code = 1
	}
	os.exit(int(code))
}

// A loader that crashed left its copies behind, about 40 MB a session with
// the symbols. Copies of a loader that still runs stay: two editors can run
// from one builds folder.
remove_stale_copies :: proc(copies: string) {
	entries, err := os.read_all_directory_by_path(copies, context.temp_allocator)
	if err != nil do return
	for e in entries {
		if !strings.has_prefix(e.name, COPY_PREFIX) do continue
		rest := e.name[len(COPY_PREFIX):]
		digits := rest[:max(strings.index_byte(rest, '_'), 0)]
		pid, ok := strconv.parse_int(digits, 10)
		if !ok || process_alive(pid) do continue
		_ = os.remove_all(e.fullpath)
	}
}
