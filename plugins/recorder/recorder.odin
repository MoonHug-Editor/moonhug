package recorder

// The recorder records the running game at a fixed frame rate
// (plugins/recorder/docs). A recording runs a list of recorders on the same
// frames: each recorder is one kind (Movie, Image Sequence, Audio, or one a
// package adds) with its own settings and output.
//
// - Game time moves by exactly 1 / fps per recorded frame (time.set_capture_dt),
//   and every recorder takes a frame before time moves on, so no frame is
//   dropped or repeated however slow the machine is.
// - The sound is mixed at game time too: sample_rate / fps samples per frame
//   from the sound source (the audio plugin's recorder package), so it stays
//   in sync with the picture and has no gaps. The speakers are silent while
//   a recording runs.
//
// A package adds a kind with a proc tagged @(recorder):
//
//   @(recorder={name="Frame Counter"})
//   recorder_frame_counter :: proc() -> recorder.Kind {
//       return recorder.kind(Frame_Counter, {}, nil, counter_begin, counter_frame, counter_end)
//   }
//
// The Recorder window lists every kind in its Add menu, draws the settings
// struct with the inspector and saves it with the list.

import "base:runtime"
import "core:strings"

// What a kind takes from each frame. A recording renders the picture only
// when an enabled recorder wants it, and mixes sound only when one wants it.
Input :: enum {
	Picture,
	Sound,
}

// One recorded frame, valid during the frame call only.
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

// A kind of recorder. Build one with `kind`, which keeps the procs typed.
Kind :: struct {
	name:     string,
	settings:     typeid, // the settings struct: drawn by the inspector, saved as JSON
	settings_ptr: typeid, // a pointer to it
	inputs:       bit_set[Input],
	defaults:     proc(settings: rawptr),
	begin:    proc(settings: rawptr, s: ^Session) -> bool,
	frame:    proc(settings: rawptr, s: ^Session, f: ^Frame),
	end:      proc(settings: rawptr, s: ^Session),
}

// A kind whose settings struct is T. `defaults` fills a new recorder's
// settings (nil leaves them zero), `begin` opens the output and returns false
// when it cannot, `frame` takes each frame, `end` closes the output.
// The settings struct also holds the recorder's state while it records:
// fields tagged `json:"-" inspect:"-"` are neither saved nor drawn.
kind :: proc(
	$T: typeid,
	inputs: bit_set[Input],
	defaults: proc(r: ^T),
	begin: proc(r: ^T, s: ^Session) -> bool,
	frame: proc(r: ^T, s: ^Session, f: ^Frame),
	end: proc(r: ^T, s: ^Session),
) -> Kind {
	return Kind{
		settings     = T,
		settings_ptr = ^T,
		inputs       = inputs,
		defaults     = transmute(proc(settings: rawptr))defaults,
		begin    = transmute(proc(settings: rawptr, s: ^Session) -> bool)begin,
		frame    = transmute(proc(settings: rawptr, s: ^Session, f: ^Frame))frame,
		end      = transmute(proc(settings: rawptr, s: ^Session))end,
	}
}

// Declares `recorder_<name>`, a proc returning a Kind, as a kind of recorder.
// `name` is the kind's name in the Recorder window's Add menu and in the
// saved list, unique across packages. The recorder's generator registers each
// one at startup.
@(extension_point={attribute="recorder", target="proc", fields="name"})
kind_add :: proc(name: string, make_kind: proc() -> Kind) {
	context.allocator = runtime.default_allocator()
	k := make_kind()
	k.name = strings.clone(name)
	for &e in _kinds {
		if e.name == name {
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

kind_find :: proc(name: string) -> ^Kind {
	for &k in _kinds do if k.name == name do return &k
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
