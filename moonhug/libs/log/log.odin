package mh_log

import "base:builtin"
import "base:runtime"
import "core:c"
import "core:c/libc"
import trace "core:debug/trace"
import "core:fmt"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:time"

import core "moonhug:libs/core"

_ :: c

Level :: enum {
	Info,
	Warning,
	Error,
}

Entry :: struct {
	id:       u64, // monotonically increasing; stable selection key for the console
	level:    Level,
	message:  string,
	loc:      runtime.Source_Code_Location,
	time:     time.Time,
	owns_loc: bool,     // remote (app-process) entries own their loc strings
	stack:    []string, // call stack, debug builds only, named by entry_stack; owned lines
	// The call's return addresses, debug builds only, until entry_stack names
	// them into `stack`. Owned.
	frames:   []uintptr,
	// What the message is about, for the console to ping (owned).
	items:    []Item,
}

// Something a log entry is about: a transform in the world, or an asset.
// The console shows a badge with the count, and picking one pings it, the
// way a reference field's click does. One of the two is set.
Item :: struct {
	label:  string,
	object: core.Transform_Handle,
	asset:  core.Asset_GUID,
}

MAX_ENTRIES :: 100

// Machine-readable stdout format:
//   "@MHLOG|<level>|<time_ns>|<file>|<line>|<proc>|<stack>|<msg>"
// <time_ns> is the sender's unix-nano log time (entries must show when the
// app logged, not when the editor read the pipe). <stack> is call-stack
// frames joined by STACK_SEP (empty in non-debug builds — capture is
// ODIN_DEBUG-gated in the sending process, same rule as the editor). The app
// process sets stdout_tagged so the editor's pipe reader can parse its log
// lines back into console entries; untagged processes just print the message.
STDOUT_TAG :: "@MHLOG|"
STACK_SEP :: "\x1f" // unit separator; never appears in symbol names
stdout_tagged: bool

entries: [dynamic]Entry
_next_id: u64

// Entries arriving from other threads (the editor's play-thread pipe reader)
// land here and are moved into `entries` by drain() on the UI thread — the UI
// iterates `entries` unlocked every frame, so it must never be written directly
// from another thread.
_pending: [dynamic]Entry
_pending_mutex: sync.Mutex
// libc localtime returns a buffer shared by every caller on macOS and Linux.
_localtime_mutex: sync.Mutex

// Each level takes a message, then what it is about: nothing, one item, or
// the items: log.error("...", item). The formatted forms take them by name
// after the format's arguments, which are variadic:
// log.errorf("... %d", n, item = x) or items = xs. Labels are copied, so
// temp strings are fine.
info    :: proc{_info, _info_item, _info_items}
warning :: proc{_warning, _warning_item, _warning_items}
error   :: proc{_error, _error_item, _error_items}

_info    :: proc(msg: string, loc := #caller_location) { _log(.Info, msg, loc) }
_warning :: proc(msg: string, loc := #caller_location) { _log(.Warning, msg, loc) }
_error   :: proc(msg: string, loc := #caller_location) { _log(.Error, msg, loc) }

_info_item    :: proc(msg: string, item: Item, loc := #caller_location) { one := [1]Item{item}; _log(.Info, msg, loc, one[:]) }
_warning_item :: proc(msg: string, item: Item, loc := #caller_location) { one := [1]Item{item}; _log(.Warning, msg, loc, one[:]) }
_error_item   :: proc(msg: string, item: Item, loc := #caller_location) { one := [1]Item{item}; _log(.Error, msg, loc, one[:]) }

_info_items    :: proc(msg: string, items: []Item, loc := #caller_location) { _log(.Info, msg, loc, items) }
_warning_items :: proc(msg: string, items: []Item, loc := #caller_location) { _log(.Warning, msg, loc, items) }
_error_items   :: proc(msg: string, items: []Item, loc := #caller_location) { _log(.Error, msg, loc, items) }

infof :: proc(fmt_str: string, args: ..any, item := Item{}, items: []Item = nil, loc := #caller_location) {
	_log(.Info, fmt.tprintf(fmt_str, ..args), loc, _one_or_more(item, items))
}

warningf :: proc(fmt_str: string, args: ..any, item := Item{}, items: []Item = nil, loc := #caller_location) {
	_log(.Warning, fmt.tprintf(fmt_str, ..args), loc, _one_or_more(item, items))
}

errorf :: proc(fmt_str: string, args: ..any, item := Item{}, items: []Item = nil, loc := #caller_location) {
	_log(.Error, fmt.tprintf(fmt_str, ..args), loc, _one_or_more(item, items))
}

// `items` when given, else the one `item` when it names anything, else none.
// Temp-allocated for the call.
@(private = "file")
_one_or_more :: proc(item: Item, items: []Item) -> []Item {
	if items != nil do return items
	if item == {} do return nil
	one := make([]Item, 1, context.temp_allocator)
	one[0] = item
	return one
}

// One capture serves both sinks: stdout and the entry, which takes ownership
// of the addresses. A tagged line carries the stack as text for the editor
// reading it off the app's stdout, so for it the stack is named at once.
_log :: proc(level: Level, msg: string, loc: runtime.Source_Code_Location, items: []Item = nil) {
	frames := _capture_frames(_log_alloc())
	_emit_stdout(level, msg, loc, _frames_name(frames, context.temp_allocator) if stdout_tagged else nil)
	append_entry(level, msg, loc, items = items, frames = frames)
}

// Converts an absolute timestamp into the machine's local wall-clock time.
// Uses the C library's localtime, not core:time/timezone: on Windows that
// package links icu.lib, which Windows SDKs before 10.0.18362 lack.
local_clock_from_time :: proc(t: time.Time) -> (hour, min, sec: int) {
	secs := libc.time_t(time.to_unix_seconds(t))

	sync.mutex_lock(&_localtime_mutex)
	defer sync.mutex_unlock(&_localtime_mutex)

	if lt := libc.localtime(&secs); lt != nil {
		return int(lt.tm_hour), int(lt.tm_min), int(lt.tm_sec)
	}
	// Fall back to UTC if the C library cannot convert the time.
	return time.clock_from_time(t)
}

_emit_stdout :: proc(level: Level, msg: string, loc: runtime.Source_Code_Location, stack: []string) {
	if stdout_tagged {
		joined := strings.join(stack, STACK_SEP, context.temp_allocator)
		fmt.printfln("%s%d|%d|%s|%d|%s|%s|%s", STDOUT_TAG, int(level), time.now()._nsec, loc.file_path, loc.line, loc.procedure, joined, msg)
	} else {
		// Same "[hh:mm:ss]" prefix the editor console shows, so a terminal
		// line and a console line for the same event read alike. The tagged
		// form carries time_ns instead and the reader formats it there.
		h, m, s := local_clock_from_time(time.now())
		fmt.printfln("[%02d:%02d:%02d] %s", h, m, s, msg)
	}
}

clear :: proc() {
	for entry in entries {
		_entry_destroy(entry)
	}
	builtin.clear(&entries)
}

shutdown :: proc() {
	sync.mutex_lock(&_pending_mutex)
	for e in _pending {
		_entry_destroy(e)
	}
	builtin.clear(&_pending)
	sync.mutex_unlock(&_pending_mutex)

	clear()
	delete(entries)
	delete(_pending)
}

// All long-lived log data (entries, their strings, the arrays themselves) is
// allocated with the DEFAULT allocator explicitly: log calls happen under
// arbitrary caller contexts (the editor wraps its context in a tracking
// allocator in debug), while clear/drain/shutdown run under others — freeing
// through a different allocator than the one that allocated panics.
_log_alloc :: proc() -> runtime.Allocator {
	return runtime.default_allocator()
}

_inited: bool
_ensure_init :: proc() {
	if _inited do return
	_inited = true
	entries = make([dynamic]Entry, 0, 16, _log_alloc())
	_pending = make([dynamic]Entry, 0, 8, _log_alloc())
}

// `stack` and `frames` (if given) must be allocated with _log_alloc(); the
// entry owns them. Neither = capture here. `items` are copied, labels
// included.
append_entry :: proc(level: Level, msg: string, loc := #caller_location, stack: []string = nil, items: []Item = nil, frames: []uintptr = nil) {
	_ensure_init()
	_make_room()
	_next_id += 1
	a := _log_alloc()
	f := frames
	if stack == nil && f == nil do f = _capture_frames(a)
	owned_items: []Item
	if len(items) > 0 {
		owned_items = make([]Item, len(items), a)
		for it, i in items do owned_items[i] = {label = strings.clone(it.label, a), object = it.object, asset = it.asset}
	}
	append(&entries, Entry{
		id      = _next_id,
		level   = level,
		message = strings.clone(msg, a),
		loc     = loc,
		time    = time.now(),
		stack   = stack,
		frames  = f,
		items   = owned_items,
	})
}

// The entry's call stack, named from its addresses the first time it is
// asked for (the console's detail pane) and kept. Empty in a release build.
entry_stack :: proc(e: ^Entry) -> []string {
	if len(e.stack) == 0 && len(e.frames) > 0 {
		a := _log_alloc()
		e.stack = _frames_name(e.frames, a)
		delete(e.frames, a)
		e.frames = nil
	}
	return e.stack
}

// Thread-safe entry point for log lines parsed off the running app's stdout.
// Clones with the default allocator (never the caller thread's temp) and only
// touches the pending queue; drain() publishes on the UI thread.
intake_remote :: proc(level: Level, t: time.Time, file_path: string, line: int, procedure: string, msg: string, stack: []string = nil) {
	a := _log_alloc()
	e := Entry{
		level   = level,
		message = strings.clone(msg, a),
		loc     = {
			file_path = strings.clone(file_path, a),
			procedure = strings.clone(procedure, a),
			line      = i32(line),
		},
		time     = t if t._nsec != 0 else time.now(),
		owns_loc = true,
	}
	if len(stack) > 0 {
		frames := make([]string, len(stack), a)
		for s, i in stack {
			frames[i] = strings.clone(s, a)
		}
		e.stack = frames
	}
	sync.mutex_lock(&_pending_mutex)
	_ensure_init()
	append(&_pending, e)
	sync.mutex_unlock(&_pending_mutex)
}

// Move remote entries into `entries`. Call once per frame from the UI thread.
drain :: proc() {
	sync.mutex_lock(&_pending_mutex)
	defer sync.mutex_unlock(&_pending_mutex)
	for e in _pending {
		_make_room()
		_next_id += 1
		published := e
		published.id = _next_id
		append(&entries, published)
	}
	builtin.clear(&_pending)
}

_make_room :: proc() {
	for len(entries) >= MAX_ENTRIES {
		_entry_destroy(entries[0])
		ordered_remove(&entries, 0)
	}
}

_entry_destroy :: proc(e: Entry) {
	a := _log_alloc()
	delete(e.message, a)
	if e.owns_loc {
		delete(e.loc.file_path, a)
		delete(e.loc.procedure, a)
	}
	for s in e.stack {
		delete(s, a)
	}
	delete(e.stack, a)
	delete(e.frames, a)
	for it in e.items do delete(it.label, a)
	delete(e.items, a)
}

// Call stacks through core:debug/trace, the same calls on every platform:
// RtlCaptureStackBackTrace and DbgHelp on Windows, libunwind and
// CoreSymbolication on macOS. Debug builds only: a release build has no
// symbols worth showing, and the console's detail pane says so.
//
// Capturing the addresses takes microseconds, so every entry does it.
// Naming them takes milliseconds (DbgHelp loads the symbol tables on each
// call), so it waits for entry_stack, when the console shows the entry.
@(private = "file") _STACK_MAX :: 24

// The caller's return addresses, on `a`. nil in a release build.
_capture_frames :: proc(a: runtime.Allocator) -> []uintptr {
	if !ODIN_DEBUG do return nil
	bt := trace.capture_n(_STACK_MAX, 0, a)
	return transmute([]uintptr)bt
}

// The frames as "procedure  file:line" lines, on `a`. Starts at the call
// site, the log package's own frames left out, and ends at the program's
// entry or the system's thread start: what lies below is startup. A frame
// with no name is left out: code built without debug info, such as the
// editor's loader, which only calls the library.
_frames_name :: proc(frames: []uintptr, a: runtime.Allocator) -> []string {
	if len(frames) == 0 do return nil
	locations, err := trace.resolve_n(transmute(trace.Capture)frames, context.temp_allocator, context.temp_allocator)
	if err != nil do return nil
	out := make([dynamic]string, 0, len(locations), a)
	for l in locations {
		name := l.procedure
		if name == "" || name == "??" || strings.contains(name, "mh_log") || strings.contains(name, "debug_trace") do continue
		switch name {
		case "main", "start", "wmain", "mainCRTStartup", "__scrt_common_main_seh", // program entry
		     "BaseThreadInitThunk", "RtlUserThreadStart", "thread_start", "_pthread_start": // thread start
			return out[:]
		}
		if l.file_path == "" || l.file_path == "??" {
			append(&out, strings.clone(name, a))
		} else {
			append(&out, fmt.aprintf("%s  %s:%d", name, l.file_path, l.line, allocator = a))
		}
	}
	return out[:]
}
// The procedure, file and line of a call-stack line as _frames_name writes
// it, "procedure  file:line". False for a frame with no file.
stack_line_location :: proc(line: string) -> (procedure, file: string, at: int, ok: bool) {
	gap := strings.last_index(line, "  ")
	if gap < 0 do return
	place := line[gap + 2:]
	colon := strings.last_index_byte(place, ':')
	if colon <= 0 do return
	n, parsed := strconv.parse_int(place[colon + 1:], 10)
	if !parsed || n <= 0 do return
	return line[:gap], place[:colon], n, true
}

ordered_remove :: proc(s: ^[dynamic]Entry, index: int) {
	if index < 0 || index >= len(s) do return
	for i in index ..< len(s) - 1 {
		s[i] = s[i + 1]
	}
	pop(s)
}
