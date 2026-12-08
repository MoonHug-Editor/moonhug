package recorder

// A recording: the settings every recorder shares, the list of recorders,
// and the run that hands each frame to the enabled ones. Whoever drives the
// game (the editor's recorder package) begins it, passes each frame's
// picture, and ends it.

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:log"
import "core:strings"
import core "moonhug:libs/core"
import "moonhug:libs/time"

// When a recording ends by itself.
Length :: enum {
	Until_Stopped, // Stop Recording, or stopping Play
	Frames,        // after `frames` frames
	Seconds,       // after `seconds` of game time
}

// The settings every recorder of a recording shares, and the list.
Settings :: struct {
	fps:       int,
	width:     int,
	height:    int,
	length:    Length,
	frames:    int,
	seconds:   f32,
	take:      int, // the next recording's take number
	recorders: [dynamic]Entry `inspect:"-"`,
}

// One recorder of the list: its kind, whether it records, and its settings
// as the JSON of the kind's settings struct.
Entry :: struct {
	kind:     string,
	enabled:  bool,
	settings: string,
	data:     rawptr `json:"-"`, // the live settings struct, from `settings`
}

// A recorder list with a 1920x1080 Movie at 30 frames per second.
SETTINGS_DEFAULT :: Settings{fps = 30, width = 1920, height = 1080, length = .Until_Stopped, frames = 300, seconds = 10, take = 1}

// --- The list ---------------------------------------------------------------------------

// Everything the list holds, its strings and the live settings structs, is
// on the caller's allocator: the one the list was loaded with (the editor's
// user settings), which the inspector also edits the structs' strings with.

// Adds a recorder of kind `name` with the kind's defaults. nil when no such
// kind is registered.
entry_add :: proc(s: ^Settings, name: string) -> ^Entry {
	k := kind_find(name)
	if k == nil do return nil
	append(&s.recorders, Entry{kind = strings.clone(name), enabled = true, settings = strings.clone(_defaults_json(k))})
	e := &s.recorders[len(s.recorders) - 1]
	entry_load(e)
	return e
}

// Frees the recorder at `index` and takes it out of the list.
entry_remove :: proc(s: ^Settings, index: int) {
	e := &s.recorders[index]
	entry_unload(e)
	delete(e.kind)
	delete(e.settings)
	ordered_remove(&s.recorders, index)
}

// Makes the live settings struct from the saved JSON. A kind that is not
// registered (its package was removed) keeps its JSON and has no live struct.
entry_load :: proc(e: ^Entry) {
	if e.data != nil do return
	k := kind_find(e.kind)
	if k == nil do return
	ti := type_info_of(k.settings)
	data, _ := runtime.mem_alloc(ti.size, ti.align)
	e.data = raw_data(data)
	if err := json.unmarshal_any(transmute([]u8)e.settings, any{&e.data, k.settings_ptr}); err != nil {
		log.warnf("Recorder: the settings of a %s recorder do not read (%v), it starts from its defaults", e.kind, err)
		core.unmarshal_error_free(err)
		core.value_free(e.data, k.settings, proc(_: rawptr) -> bool { return true })
		runtime.mem_zero(e.data, ti.size)
		_ = json.unmarshal_any(transmute([]u8)_defaults_json(k), any{&e.data, k.settings_ptr})
	}
}

// Frees the live settings struct, keeping the JSON.
entry_unload :: proc(e: ^Entry) {
	if e.data == nil do return
	if k := kind_find(e.kind); k != nil do core.value_free(e.data, k.settings, proc(_: rawptr) -> bool { return true })
	free(e.data)
	e.data = nil
}

// The kind's defaults as JSON, temp-allocated. Through JSON, so a live
// struct never holds a string literal the defaults proc wrote.
@(private = "file")
_defaults_json :: proc(k: ^Kind) -> string {
	ti := type_info_of(k.settings)
	tmp, _ := runtime.mem_alloc(ti.size, ti.align, context.temp_allocator)
	if k.defaults != nil do k.defaults(raw_data(tmp))
	text, _ := json.marshal(any{raw_data(tmp), k.settings}, allocator = context.temp_allocator)
	return string(text)
}

// Writes the live settings struct back to the JSON, when it changed.
entry_store :: proc(e: ^Entry) {
	if e.data == nil do return
	k := kind_find(e.kind)
	if k == nil do return
	text, err := json.marshal(any{e.data, k.settings}, allocator = context.temp_allocator)
	if err != nil || string(text) == e.settings do return
	delete(e.settings)
	e.settings = strings.clone(string(text))
}

// Writes every live settings struct to its JSON and frees it, keeping the
// list, for the save at exit.
settings_unload :: proc(s: ^Settings) {
	for &e in s.recorders {
		entry_store(&e)
		entry_unload(&e)
	}
}

// Frees the whole list: every recorder and the array.
settings_free :: proc(s: ^Settings) {
	for i := len(s.recorders) - 1; i >= 0; i -= 1 do entry_remove(s, i)
	delete(s.recorders)
	s.recorders = nil
}

// --- The run ----------------------------------------------------------------------------

@(private)
_Run :: struct {
	kind: ^Kind,
	data: rawptr,
}

@(private)
_run: struct {
	active:     bool,
	session:    Session,
	runs:       [dynamic]_Run,
	inputs:     bit_set[Input],
	frame:      int,
	limit:      int, // frames, 0 until stopped
	sound:      [dynamic]f32,
	has_source: bool,
}

// Starts a recording of every enabled recorder in `s`: sets the capture step
// to 1 / fps, moves the sound onto the source's silent mixer when a recorder
// wants sound, and begins each recorder. False when nothing is enabled or a
// recorder cannot begin (each logs why), and then nothing runs.
begin :: proc(s: ^Settings) -> bool {
	if _run.active do return false
	if s.fps <= 0 || s.width < 2 || s.height < 2 {
		log.errorf("Recorder: %d fps at %dx%d is not a size and rate to record at", s.fps, s.width, s.height)
		return false
	}
	// The run's arrays outlive the call: the default allocator. The kinds
	// begin, take frames and end on the caller's.
	if _run.runs == nil do _run.runs = make([dynamic]_Run, runtime.default_allocator())
	_run.session = Session{fps = s.fps, width = s.width - s.width % 2, height = s.height - s.height % 2, take = s.take}
	clear(&_run.runs)
	_run.inputs = {}
	for &e in s.recorders {
		if !e.enabled do continue
		entry_load(&e)
		k := kind_find(e.kind)
		if k == nil || e.data == nil {
			log.warnf("Recorder: no kind named %q is registered, that recorder is skipped", e.kind)
			continue
		}
		append(&_run.runs, _Run{kind = k, data = e.data})
		_run.inputs += k.inputs
	}
	if len(_run.runs) == 0 {
		log.error("Recorder: no recorder is enabled")
		return false
	}

	_run.has_source = false
	if .Sound in _run.inputs && sound_source.begin != nil {
		rate, channels, ok := sound_source.begin()
		if ok && rate > 0 && channels > 0 {
			_run.session.sample_rate = rate
			_run.session.channels = channels
			_run.has_source = true
		}
	}

	for r, i in _run.runs {
		if r.kind.begin(r.data, &_run.session) do continue
		log.errorf("Recorder: the %s recorder could not begin, the recording stops", r.kind.name)
		for j := i - 1; j >= 0; j -= 1 do _run.runs[j].kind.end(_run.runs[j].data, &_run.session)
		if _run.has_source do sound_source.end()
		_run.has_source = false
		clear(&_run.runs)
		return false
	}

	_run.limit = 0
	switch s.length {
	case .Until_Stopped:
	case .Frames:  _run.limit = max(s.frames, 1)
	case .Seconds: _run.limit = max(int(f64(s.seconds) * f64(s.fps) + 0.5), 1)
	}
	_run.frame = 0
	_run.active = true
	s.take += 1
	time.set_capture_dt(1 / f32(s.fps))
	return true
}

// True from begin to end.
recording :: proc() -> bool {
	return _run.active
}

// This recording's shared settings.
session :: proc() -> ^Session {
	return &_run.session
}

// Whether a recorder of this recording wants the picture.
wants_picture :: proc() -> bool {
	return _run.active && .Picture in _run.inputs
}

// The frames recorded so far.
frame_count :: proc() -> int {
	return _run.frame
}

// True when the recording has all the frames its length asks for.
done :: proc() -> bool {
	return _run.active && _run.limit > 0 && _run.frame >= _run.limit
}

// Mixes the sound of the frame the game just ticked: sample_rate / fps
// samples, the remainders carried so that n frames hold exactly
// n * sample_rate / fps samples. Call once per recorded frame, right after
// its tick, so a sound starting on a frame is heard with that frame. The
// samples wait in the run until `frame` takes them.
sound_mix :: proc() {
	if !_run.active || !_run.has_source do return
	s := &_run.session
	n := _run.frame + 1 + _pending_frames()
	count := (n * s.sample_rate) / s.fps - ((n - 1) * s.sample_rate) / s.fps
	context.allocator = runtime.default_allocator()
	at := len(_run.sound)
	resize(&_run.sound, at + count * s.channels)
	sound_source.mix(_run.sound[at:])
	append(&_sound_frames, count * s.channels)
}

// Frames whose sound is mixed and whose picture has not been taken yet.
@(private)
_pending_frames :: proc() -> int {
	return len(_sound_frames)
}

// Sample counts of the mixed frames not taken yet, oldest first.
@(private)
_sound_frames: [dynamic]int

// Hands one frame to every recorder: `pixels` is the picture (RGBA8 rows
// top-down at the session's size, nil when no recorder wants it), and the
// oldest frame of sound sound_mix left waiting goes with it.
frame :: proc(pixels: []u8) {
	if !_run.active do return
	s := &_run.session
	sound: []f32
	taken := 0
	if len(_sound_frames) > 0 {
		taken = _sound_frames[0]
		sound = _run.sound[:taken]
	}
	f := Frame{index = _run.frame, width = s.width, height = s.height}
	for r in _run.runs {
		f.pixels = pixels if .Picture in r.kind.inputs else nil
		f.sound = sound if .Sound in r.kind.inputs && _run.has_source else nil
		r.kind.frame(r.data, s, &f)
	}
	if taken > 0 {
		remove_range(&_run.sound, 0, taken)
		ordered_remove(&_sound_frames, 0)
	}
	_run.frame += 1
}

// Ends every recorder and gives the sound back. Call after the game it
// recorded has stopped: the sound source's mixer goes, and the game's
// tracks on it must be gone first.
end :: proc() {
	if !_run.active do return
	_run.active = false
	time.set_capture_dt(0)
	for r in _run.runs do r.kind.end(r.data, &_run.session)
	if _run.has_source do sound_source.end()
	_run.has_source = false
	context.allocator = runtime.default_allocator()
	clear(&_run.runs)
	clear(&_run.sound)
	clear(&_sound_frames)
	log.infof("Recorder: %d frames recorded at %d fps", _run.frame, _run.session.fps)
}

// Frees what the run keeps between recordings.
shutdown :: proc() {
	end()
	context.allocator = runtime.default_allocator()
	delete(_run.runs)
	delete(_run.sound)
	delete(_sound_frames)
	_run = {}
	_sound_frames = nil
}

// --- For kinds ---------------------------------------------------------------------------

// The output path for `template` with its words replaced: <take> by the take
// number (three digits), <frame> by `frame` (five digits) when given.
// Temp-allocated.
output_path :: proc(s: ^Session, template: string, frame := -1) -> string {
	out, _ := strings.replace_all(template, "<take>", fmt.tprintf("%03d", s.take), context.temp_allocator)
	if frame >= 0 do out, _ = strings.replace_all(out, "<frame>", fmt.tprintf("%05d", frame), context.temp_allocator)
	return out
}
