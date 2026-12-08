package recorder

// A recording: the settings every recorder shares, the list of recorders,
// and the run that hands each frame to the enabled ones. Whoever drives the
// game (the editor's recorder package) begins it, passes each frame's
// picture, and ends it.

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:log"
import "core:mem"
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

// One recorder of the list: its kind, whether it records, and its settings.
Entry :: struct {
	kind:     string,     // the guid of the kind's settings struct
	enabled:  bool,
	settings: json.Value, // the fields of the kind's settings struct, as the list saves them
	data:     rawptr `json:"-"`, // the live settings struct, from `settings`
}

// A recorder list at 1920x1080 and 30 frames per second, with no recorder yet.
SETTINGS_DEFAULT :: Settings{fps = 30, width = 1920, height = 1080, length = .Until_Stopped, frames = 300, seconds = 10, take = 1}

// --- The list ---------------------------------------------------------------------------

// Everything the list holds, its strings, the saved settings and the live
// settings structs, is on the caller's allocator: the one the list was loaded
// with (the editor's user settings), which the inspector also edits the
// structs' strings with.

// Adds a recorder of kind `k` with the kind's defaults (type_reset_T).
entry_add :: proc(s: ^Settings, k: ^Kind) -> ^Entry {
	append(&s.recorders, Entry{kind = strings.clone(k.guid), enabled = true, data = _settings_new(k)})
	return &s.recorders[len(s.recorders) - 1]
}

// Frees the recorder at `index` and takes it out of the list.
entry_remove :: proc(s: ^Settings, index: int) {
	e := &s.recorders[index]
	entry_unload(e)
	delete(e.kind)
	json.destroy_value(e.settings)
	ordered_remove(&s.recorders, index)
}

// Makes the live settings struct from the saved settings: a field the saved
// settings lack keeps the kind's default. A kind no installed package has
// keeps its saved settings and has no live struct.
entry_load :: proc(e: ^Entry) {
	if e.data != nil do return
	k := kind_find(e.kind)
	if k == nil do return
	if _, saved := e.settings.(json.Object); !saved {
		e.data = _settings_new(k)
		return
	}
	ti := type_info_of(k.settings)
	data, aerr := mem.alloc(ti.size, ti.align)
	fmt.assertf(aerr == nil, "out of memory for a %v", k.settings)
	if err := core.unmarshal_value_over_reset(e.settings, data, k.settings); err != nil {
		log.warnf("Recorder: the saved settings of a %s recorder do not read (%v), it starts from its defaults", k.name, err)
		core.unmarshal_error_free(err)
		core.type_cleanup_by_typeid(k.settings, data)
		free(data)
		data = _settings_new(k)
	}
	e.data = data
}

// Frees the live settings struct, keeping the saved settings.
entry_unload :: proc(e: ^Entry) {
	if e.data == nil do return
	if k := kind_find(e.kind); k != nil do core.type_cleanup_by_typeid(k.settings, e.data)
	free(e.data)
	e.data = nil
}

// A new settings struct of kind `k` with its defaults.
@(private = "file")
_settings_new :: proc(k: ^Kind) -> rawptr {
	ti := type_info_of(k.settings)
	data, err := mem.alloc(ti.size, ti.align)
	fmt.assertf(err == nil, "out of memory for a %v", k.settings)
	if key, keyed := core.get_type_key_by_typeid(k.settings); keyed do core.type_reset(key, data)
	return data
}

// Writes the live settings struct to the saved settings.
entry_store :: proc(e: ^Entry) {
	if e.data == nil do return
	k := kind_find(e.kind)
	if k == nil do return
	text, merr := json.marshal(any{e.data, k.settings}, {spec = .JSON}, context.temp_allocator)
	fmt.assertf(merr == nil, "a %v does not marshal: %v", k.settings, merr)
	saved, perr := json.parse(text, .JSON, true)
	fmt.assertf(perr == nil, "the JSON of a %v does not parse: %v", k.settings, perr)
	json.destroy_value(e.settings)
	e.settings = saved
}

// Writes every live settings struct to the saved settings and frees it,
// keeping the list, for the save at exit.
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
	frame:      int, // frames handed to the recorders
	sampled:    int, // frames ticked and sampled, `frame` plus those whose picture is still to come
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
			log.warnf("Recorder: no installed package has the recorder kind %s, that recorder is skipped", e.kind)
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
	_run.sampled = 0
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

// Samples the frame the game just ticked. Call once per recorded frame,
// right after its tick and before anything else moves the game.
//
// - The frame's sound is mixed: sample_rate / fps samples, the remainders
//   carried so that n frames hold exactly n * sample_rate / fps samples. A
//   sound starting on a frame is heard with that frame. The samples wait in
//   the run until `frame` takes them.
// - Every recorder with a recorder_sample_T gets its call, to read the world
//   as this frame left it.
sample :: proc() {
	if !_run.active do return
	s := &_run.session
	index := _run.sampled
	_run.sampled += 1
	if _run.has_source {
		n := index + 1
		count := (n * s.sample_rate) / s.fps - ((n - 1) * s.sample_rate) / s.fps
		context.allocator = runtime.default_allocator()
		at := len(_run.sound)
		resize(&_run.sound, at + count * s.channels)
		sound_source.mix(_run.sound[at:])
		append(&_sound_frames, count * s.channels)
	}
	for r in _run.runs {
		if r.kind.sample != nil do r.kind.sample(r.data, s, index)
	}
}

// Sample counts of the mixed frames not taken yet, oldest first.
@(private)
_sound_frames: [dynamic]int

// Hands one frame to every recorder: `pixels` is the picture (RGBA8 rows
// top-down at the session's size, nil when no recorder wants it), and the
// oldest frame of sound `sample` left waiting goes with it.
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
