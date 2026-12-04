package host

// The loader of the reloadable editor (docs/general/InstallBuildAndRun.md,
// "Reload"). The editor is a library here, and this program runs it session
// after session inside one process:
//
//     MoonHug <editor library> [editor arguments]
//
// For each session it copies the library to a new name, loads the copy and
// calls its entry. A session that returns SESSION_RELOAD is followed by the
// next one, from the library that is on disk by then. Any other value is the
// program's exit code.
//
// Each session runs in its own copy of the library, so its globals start from
// zero. The window and the GPU device are the exception: a session that ends
// for a reload hands them over, and the next one draws to the same window. A copy is never unloaded: text it gave away may still be read, and the
// system keeps most libraries loaded anyway. Nothing calls into it again.

import "core:c"
import "core:dynlib"
import "core:fmt"
import "core:os"
import "core:path/filepath"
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

// What a session returns for a reload. moonhug/editor/reload.odin names the
// same value: the two programs share no package.
SESSION_RELOAD :: 1

main :: proc() {
	if len(os.args) < 2 {
		fmt.eprintln("usage: MoonHug <editor library> [editor arguments]")
		os.exit(2)
	}
	library, lerr := os.get_absolute_path(os.args[1], context.allocator)
	if lerr != nil {
		fmt.eprintfln("[host] no editor library at %s: %v", os.args[1], lerr)
		os.exit(1)
	}
	// The copies live beside the library, under reload/. Made before its
	// absolute path is asked for, which needs the folder to exist.
	relative, _ := filepath.join({filepath.dir(library), "reload"})
	if merr := os.make_directory_all(relative); merr != nil && merr != .Exist {
		fmt.eprintfln("[host] cannot make %s: %v", relative, merr)
		os.exit(1)
	}
	copies, _ := os.get_absolute_path(relative, context.allocator)

	// The session's arguments: this program's, without the library.
	argv := make([dynamic]cstring)
	append(&argv, strings.clone_to_cstring(os.args[0]))
	for arg in os.args[2:] do append(&argv, strings.clone_to_cstring(arg))

	made := make([dynamic]string)
	kept: Kept
	code: c.int
	for session := 1; ; session += 1 {
		copy := fmt.aprintf("%s/MoonHug_%d_%d%s", copies, os.get_pid(), session, filepath.ext(library))
		if cerr := os.copy_file(copy, library); cerr != nil {
			fmt.eprintfln("[host] cannot copy %s: %v", library, cerr)
			code = 1
			break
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
			fmt.eprintfln("[host] cannot load %s: %s", copy, dynlib.last_error())
			code = 1
			break
		}
		entry, found := dynlib.symbol_address(loaded, SESSION_ENTRY)
		if !found {
			fmt.eprintfln("[host] %s has no %s: it is not built as a library", library, SESSION_ENTRY)
			code = 1
			break
		}
		code = (Session_Run)(entry)(c.int(len(argv)), raw_data(argv), &kept)
		if code != SESSION_RELOAD do break
	}
	for path in made do _ = os.remove_all(path)
	os.exit(int(code))
}
