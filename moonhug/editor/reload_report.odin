package editor

// The reload report: once the first frame is on screen, one log entry about
// the session and the reload that started it. The Console's row shows its
// first line, the detail pane all of it.
//
//   [reload] session 3 of process 33834, restart every 40: a new process after 37 more
//   library built 4.1 s before the session started
//   previous session: 2 m 15 s, ended by Reload Editor (build 6.9 s)
//   down time 1.8 s: quit 22 ms, load 440 ms, start to first frame 1.3 s
//   kept: the window and the GPU device of the session before, and its last frame stays on screen for 30 frames
//   process memory 412.0 MB, +5.1 MB since the first frame of session 2
//
// What one session tells the next goes through environment variables of the
// process: they outlive a reload and pass to the new process of a restart.
// A session started from a terminal finds none, and reports no previous
// session.

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import "moonhug:libs/gfx"
import "moonhug:libs/log"
import "moonhug:editor/reload_settings"

// Set by the loader: the library on disk the session's copy was made from.
LIBRARY_ENV :: "MH_LIBRARY"

// Set by a session that ends for a reload, read by the next one.
@(private = "file")
REASON_ENV :: "MH_RELOAD_REASON" // what asked for the reload
@(private = "file")
STARTED_ENV :: "MH_RELOAD_STARTED" // when the session began, ns since 1970
@(private = "file")
QUIT_ENV :: "MH_RELOAD_QUIT" // when its quit began
@(private = "file")
ENDED_ENV :: "MH_RELOAD_ENDED" // when it returned to the loader
@(private = "file")
FOOTPRINT_ENV :: "MH_RELOAD_FOOTPRINT" // the process footprint at its first frame, bytes

@(private = "file")
_report: struct {
	started: time.Time, // this session's entry
	quit:    time.Time, // when the quit of a reload began
	reason:  string, // what asked for the reload: a literal or temp text copied by reload_report_reason
	reason_buf: [128]u8,
	// What the session before left, read at the entry.
	prev:    struct {
		reason:    string,
		started:   i64,
		quit:      i64,
		ended:     i64,
		footprint: i64,
	},
}

// At the session's entry, before anything else: reads what the session
// before left and clears it.
reload_report_begin :: proc() {
	_report.started = time.now()
	_report.prev.reason = os.get_env(REASON_ENV, context.allocator)
	_report.prev.started = _env_i64(STARTED_ENV)
	_report.prev.quit = _env_i64(QUIT_ENV)
	_report.prev.ended = _env_i64(ENDED_ENV)
	_report.prev.footprint = _env_i64(FOOTPRINT_ENV)
	for key in ([]string{REASON_ENV, STARTED_ENV, QUIT_ENV, ENDED_ENV}) do os.unset_env(key)
}

// What asked for the reload under way, for the next session's report.
reload_report_reason :: proc(reason: string) {
	n := copy(_report.reason_buf[:], reason)
	_report.reason = string(_report.reason_buf[:n])
}

// The quit of a reload begins.
reload_report_quit :: proc() {
	_report.quit = time.now()
}

// At the session's end, after the quit: what the next session reports.
reload_report_end :: proc() {
	defer delete(_report.prev.reason)
	if reload_exit_code() == 0 do return
	_ = os.set_env(REASON_ENV, _report.reason)
	_ = os.set_env(STARTED_ENV, fmt.tprint(time.to_unix_nanoseconds(_report.started)))
	_ = os.set_env(QUIT_ENV, fmt.tprint(time.to_unix_nanoseconds(_report.quit)))
	_ = os.set_env(ENDED_ENV, fmt.tprint(time.to_unix_nanoseconds(time.now())))
}

// Once the session's first frame is on screen: a session may end for the
// next reload before its live editor replaces the old frame.
reload_report_first_frame :: proc() {
	now := time.now()
	session := reload_session_number()
	b := strings.builder_make(context.temp_allocator)

	every := reload_settings.settings.restart_every
	switch {
	case reload_settings.settings.restart_process:
		fmt.sbprintf(&b, "[reload] session %d of process %d, every reload restarts the process (Reload setting)", session, os.get_pid())
	case every > 0:
		fmt.sbprintf(&b, "[reload] session %d of process %d, restart every %d: a new process after %d more", session, os.get_pid(), every, max(every - session, 0))
	case:
		fmt.sbprintf(&b, "[reload] session %d of process %d, restart every: never", session, os.get_pid())
	}

	if library, ok := os.lookup_env(LIBRARY_ENV, context.temp_allocator); ok {
		if fi, err := os.stat(library, context.temp_allocator); err == nil {
			fmt.sbprintf(&b, "\nlibrary built %s before the session started", _duration_text(time.diff(fi.modification_time, _report.started)))
		}
	}

	prev := _report.prev
	if prev.reason != "" && prev.ended > 0 {
		started := time.from_nanoseconds(prev.started)
		quit := time.from_nanoseconds(prev.quit)
		ended := time.from_nanoseconds(prev.ended)
		fmt.sbprintf(&b, "\nprevious session: %s, ended by %s", _duration_text(time.diff(started, quit)), prev.reason)
		fmt.sbprintf(&b, "\ndown time %s: quit %s, load %s, start to first frame %s", _duration_text(time.diff(quit, now)), _duration_text(time.diff(quit, ended)), _duration_text(time.diff(ended, _report.started)), _duration_text(time.diff(_report.started, now)))
	} else {
		fmt.sbprintf(&b, "\nstart to first frame %s", _duration_text(time.diff(_report.started, now)))
	}

	if gfx.window_adopted() {
		fmt.sbprintf(&b, "\nkept: the window and the GPU device of the session before")
		if gfx.reload_frame_showing() do fmt.sbprintf(&b, ", and its last frame stays on screen for %d frames", gfx.RELOAD_FRAME_FRAMES)
	}

	when ODIN_OS == .Darwin {
		footprint := _process_footprint()
		_ = os.set_env(FOOTPRINT_ENV, fmt.tprint(footprint))
		MB :: 1024.0 * 1024.0
		fmt.sbprintf(&b, "\nprocess memory %.1f MB", f64(footprint) / MB)
		if session > 1 && prev.footprint > 0 {
			fmt.sbprintf(&b, ", %+.1f MB since the first frame of session %d", f64(footprint - prev.footprint) / MB, session - 1)
		}
	}
	log.info(strings.to_string(b))
}

@(private = "file")
_env_i64 :: proc(key: string) -> i64 {
	n, _ := strconv.parse_i64(os.get_env(key, context.temp_allocator))
	return n
}

// "850 ms", "4.1 s", "2 m 15 s".
@(private = "file")
_duration_text :: proc(d: time.Duration) -> string {
	s := time.duration_seconds(d)
	if s < 1 do return fmt.tprintf("%.0f ms", s * 1000)
	if s < 60 do return fmt.tprintf("%.1f s", s)
	return fmt.tprintf("%d m %d s", int(s) / 60, int(s) % 60)
}

when ODIN_OS == .Darwin {
	foreign import libproc "system:System"

	// rusage_info_v0 (sys/resource.h): the fields before ri_phys_footprint
	// are left as padding.
	@(private = "file")
	Rusage_Info_V0 :: struct {
		uuid:          [16]u8,
		_:             [7]u64, // user and system time, wakeups, pageins, wired and resident size
		phys_footprint: u64,
		_:             [2]u64, // process start and exit times
	}

	@(default_calling_convention = "c")
	@(private = "file")
	foreign libproc {
		proc_pid_rusage :: proc(pid: i32, flavor: i32, buffer: rawptr) -> i32 ---
	}

	// The process's footprint, the memory the system counts against it (what
	// Activity Monitor shows).
	@(private = "file")
	_process_footprint :: proc() -> i64 {
		info: Rusage_Info_V0
		rc := proc_pid_rusage(i32(os.get_pid()), 0, &info)
		assert(rc == 0, "proc_pid_rusage failed")
		return i64(info.phys_footprint)
	}
}
