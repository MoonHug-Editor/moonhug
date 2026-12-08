package recorder

// The recorder records the running game at a fixed frame rate
// (plugins/recorder/docs). A recording runs a list of recorders on the same
// frames: each recorder is one kind (Movie, Image Sequence, Audio, or one a
// package adds) with its own settings and output.
//
// - Game time moves by exactly 1 / fps per recorded frame (time.set_capture_dt),
//   and every frame the game ticks goes to every recorder, so no frame is
//   dropped or repeated however slow the machine is.
// - The sound is mixed at game time too: sample_rate / fps samples per frame
//   from the sound source (the audio plugin's recorder package), so it stays
//   in sync with the picture and has no gaps. The speakers are silent while
//   a recording runs.
//
// A package adds a kind with a settings struct tagged @(recorder) and the
// procs named after it (docs/scripts/RecorderKinds.md):
//
//   @(recorder={name="Frame Counter"})
//   @(typ_guid={guid="..."})
//   Frame_Counter :: struct { ... }
//
//   recorder_begin_Frame_Counter :: proc(r: ^Frame_Counter, s: ^recorder.Session) -> bool
//   recorder_frame_Frame_Counter :: proc(r: ^Frame_Counter, s: ^recorder.Session, f: ^recorder.Frame)
//   recorder_end_Frame_Counter   :: proc(r: ^Frame_Counter, s: ^recorder.Session)
//
// The Recorder window lists every kind in its Add menu, draws the settings
// struct with the inspector and saves it with the list.

import "base:runtime"

// What a kind takes from each frame. A recording renders the picture only
// when an enabled recorder wants it, and mixes sound only when one wants it.
Input :: enum {
	Picture,
	Sound,
}

// One recorded frame, valid during the recorder_frame_T call only.
Frame :: struct {
	index:         int,  // 0 for the first frame
	pixels:        []u8, // RGBA8 rows top-down, width * height * 4. nil unless the kind wants the picture
	width, height: int,
	sound:         []f32, // this frame's samples, interleaved by channel. nil unless the kind wants sound
}

// What every recorder of one recording shares.
Session :: struct {
	fps:           int,
	width, height: int,
	sample_rate:   int, // 0 when no sound source is installed or no recorder wants sound
	channels:      int,
	take:          int, // goes up by one per recording, for output names
}

// A kind of recorder, as the recorder's generator registers it: the settings
// struct and the procs named after it, behind untyped pointers.
Kind :: struct {
	name:     string, // in the Recorder window
	guid:     string, // the settings struct's @(typ_guid): what a saved list names the kind by
	settings: typeid, // the settings struct: drawn by the inspector, saved with the list
	inputs:   bit_set[Input],
	begin:    proc(settings: rawptr, s: ^Session) -> bool,
	sample:   proc(settings: rawptr, s: ^Session, frame: int), // nil when the kind has none
	frame:    proc(settings: rawptr, s: ^Session, f: ^Frame),
	end:      proc(settings: rawptr, s: ^Session),
}

// Declares a settings struct as a kind of recorder. `name` is the kind's name
// in the Recorder window's Add menu, unique across packages. `picture=true`
// and `sound=true` say what the kind takes from each frame. The struct also
// has @(typ_guid), which a saved list names the kind by, and these procs in
// its own file, T being the struct's name:
//
// - recorder_begin_T(r: ^T, s: ^Session) -> bool opens the output. False,
//   after logging why, when it cannot: the recording then does not start.
// - recorder_frame_T(r: ^T, s: ^Session, f: ^Frame) takes each frame.
// - recorder_end_T(r: ^T, s: ^Session) closes the output.
// - recorder_sample_T(r: ^T, s: ^Session, frame: int), optional, runs right
//   after the tick of frame `frame`, before anything else moves the game: the
//   place to read the world. recorder_frame_T comes later, when the picture
//   of that frame is read back, and the game may have ticked again by then.
// - type_reset_T and type_cleanup_T, the type's own lifecycle procs, give a
//   new recorder its defaults and free what the settings own.
//
// The struct also holds the recorder's state while it records: fields tagged
// `json:"-" inspect:"-"` are neither saved nor drawn.
//
// The recorder's generator registers each one at startup with the typed
// procs behind untyped pointers.
@(extension_point={attribute="recorder", target="type", fields="name picture sound"})
kind_add :: proc(k: Kind) {
	context.allocator = runtime.default_allocator()
	for &e in _kinds {
		if e.guid == k.guid {
			e = k
			return
		}
	}
	append(&_kinds, k)
}

// Every registered kind, in registration order.
kinds :: proc() -> []Kind {
	return _kinds[:]
}

// The kind a saved list names by `guid`. nil when no installed package has it.
kind_find :: proc(guid: string) -> ^Kind {
	for &k in _kinds do if k.guid == guid do return &k
	return nil
}

// The kind whose settings struct is T. nil when T is not a kind.
kind_of :: proc(T: typeid) -> ^Kind {
	for &k in _kinds do if k.settings == T do return &k
	return nil
}

@(private)
_kinds: [dynamic]Kind

// Where a recording's sound comes from: the audio plugin's recorder package
// sets it at startup. `begin` moves the game's sound onto a mixer nobody
// hears and returns its rate and channel count, `mix` fills `out` with the
// next samples, interleaved, `end` gives the sound back to the speakers.
Sound_Source :: struct {
	begin: proc() -> (sample_rate, channels: int, ok: bool),
	mix:   proc(out: []f32),
	end:   proc(),
}

sound_source: Sound_Source
