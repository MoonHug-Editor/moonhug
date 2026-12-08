package recorder_tests

// A recording without the editor: frames and sound handed to the run by
// hand, the way the editor's recorder package hands them over. Two recorders
// take the same frames, each frame is sampled before it is handed over, the
// sound has exactly sample_rate / fps samples per frame even when that is not
// a whole number, and the built-in kinds write their files. A saved list
// names its kinds by guid and keeps the settings of a kind nobody installs.
// The list is one plain value for the editor's undo: a snapshot of it holds
// what the live settings structs hold, and writing a snapshot back frees the
// list it replaces.

import "core:encoding/endian"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import "moonhug:editor/undo"
import core "moonhug:libs/core"
import "moonhug:libs/time"
import recorder "moonhug:packages/recorder"

@(private = "file")
Counter :: struct {
	frames:       int,
	sampled:      int,
	order_ok:     bool,
	pictures:     int,
	samples:      int,
	began, ended: bool,
}

// What the run's Counter recorders counted: a run works on its own copies of
// the list's settings, so the test reads the counts here.
@(private = "file")
_counted: Counter

// A kind registered by hand, the way the recorder's generator registers a
// @(recorder) struct: this package is not scanned for attributes.
@(private = "file")
_COUNTER :: recorder.Kind{
	name     = "Test Counter",
	guid     = "e52f6a69-7529-4bd8-8aaa-c38cdf286639",
	settings = Counter,
	inputs   = {.Picture, .Sound},
	begin = proc(p: rawptr, s: ^recorder.Session) -> bool {
		_counted = {began = true, order_ok = true}
		return true
	},
	sample = proc(p: rawptr, s: ^recorder.Session, frame: int) {
		r := &_counted
		if frame != r.sampled do r.order_ok = false
		r.sampled += 1
	},
	frame = proc(p: rawptr, s: ^recorder.Session, f: ^recorder.Frame) {
		r := &_counted
		// Frames come in order from 0, each one after its own sample.
		if f.index != r.frames || r.sampled <= f.index do r.order_ok = false
		r.frames += 1
		if len(f.pixels) == f.width * f.height * 4 do r.pictures += 1
		r.samples += len(f.sound)
	},
	end = proc(p: rawptr, s: ^recorder.Session) {
		_counted.ended = true
	},
}

// A sound source counting the samples it mixed: a ramp, so each frame's
// samples follow the last one's.
@(private = "file")
_mixed: int

@(private = "file")
_fake_source := recorder.Sound_Source{
	begin = proc() -> (rate, channels: int, ok: bool) {
		_mixed = 0
		return 44100, 2, true
	},
	mix = proc(out: []f32) {
		for &v in out {
			v = f32(_mixed % 100) / 100
			_mixed += 1
		}
	},
	end = proc() {},
}

// A settings string is the list's own: the old one goes, the new one is a copy.
@(private = "file")
_set :: proc(field: ^string, value: string) {
	delete(field^)
	field^ = strings.clone(value)
}

@(test)
test_recording_hands_every_frame_to_every_recorder :: proc(t: ^testing.T) {
	dir := fmt.tprintf("%s/recorder_test_%d", os.get_env("TMPDIR", context.temp_allocator), os.get_pid())
	defer os.remove_all(dir)

	recorder.kind_add(_COUNTER)
	// The generator registers this for a @(recorder) struct.
	core.register_pointer_type(Counter)
	counter_kind := recorder.kind_find(_COUNTER.guid)
	saved_source := recorder.sound_source
	recorder.sound_source = _fake_source
	defer recorder.sound_source = saved_source
	defer recorder.shutdown()

	s := recorder.SETTINGS_DEFAULT
	s.fps = 24 // 44100 / 24 is 1837.5 samples a frame
	s.width, s.height = 8, 6
	s.length = .Frames
	s.frames = 10
	defer recorder.type_cleanup_Recorder_Settings(&s)

	testing.expect(t, counter_kind != nil, "a registered kind is found by its guid")
	_ = recorder.entry_add(&s, counter_kind)
	_ = recorder.entry_add(&s, recorder.kind_of(recorder.Recorder_Audio))
	_ = recorder.entry_add(&s, recorder.kind_of(recorder.Recorder_ImageSequence))
	_ = recorder.entry_add(&s, recorder.kind_of(recorder.Recorder_Audio))
	// The list is done growing: its entries stay where they are.
	wav, png, off := &s.recorders[1], &s.recorders[2], &s.recorders[3]
	off.enabled = false
	_set(&(^recorder.Recorder_Audio)(off.data).path, fmt.tprintf("%s/off.wav", dir))
	testing.expect_value(t, (^recorder.Recorder_Audio)(wav.data).path, "Recordings/Audio_<take>.wav")
	_set(&(^recorder.Recorder_Audio)(wav.data).path, fmt.tprintf("%s/take_<take>.wav", dir))
	_set(&(^recorder.Recorder_ImageSequence)(png.data).path, fmt.tprintf("%s/frames/f_<frame>.png", dir))

	testing.expect(t, recorder.begin(&s, 1), "the recording begins")
	testing.expect_value(t, time.capture_dt(), 1 / f32(24))
	// The run has its own copies: the list can change while it records.
	_set(&(^recorder.Recorder_Audio)(wav.data).path, "nowhere/changed_<take>.wav")

	pixels := make([]u8, 8 * 6 * 4, context.temp_allocator)
	for !recorder.done() {
		recorder.sample()
		recorder.frame(pixels)
	}
	recorder.end()
	testing.expect_value(t, time.capture_dt(), f32(0))

	r := &_counted
	testing.expect(t, r.began && r.ended)
	testing.expect_value(t, r.frames, 10)
	testing.expect_value(t, r.sampled, 10)
	testing.expect(t, r.order_ok, "frames come in order from 0, each after its sample")
	testing.expect_value(t, r.pictures, 10)
	// 10 frames at 24 fps hold 10 * 44100 / 24 = 18375 sample frames, stereo.
	testing.expect_value(t, r.samples, 18375 * 2)
	testing.expect_value(t, _mixed, 18375 * 2)

	data, err := os.read_entire_file(fmt.tprintf("%s/take_001.wav", dir), context.temp_allocator)
	testing.expect(t, err == nil, "the WAV is written")
	if err == nil {
		testing.expect_value(t, len(data), 44 + 18375 * 2 * 2)
		rate, _ := endian.get_u32(data[24:], .Little)
		size, _ := endian.get_u32(data[40:], .Little)
		testing.expect_value(t, rate, u32(44100))
		testing.expect_value(t, size, u32(18375 * 2 * 2))
	}
	testing.expect(t, !os.exists(fmt.tprintf("%s/off.wav", dir)), "a recorder that is off records nothing")
	testing.expect(t, os.exists(fmt.tprintf("%s/frames/f_00000.png", dir)), "the first frame is a PNG")
	testing.expect(t, os.exists(fmt.tprintf("%s/frames/f_00009.png", dir)), "the last frame is a PNG")
	testing.expect(t, !os.exists(fmt.tprintf("%s/frames/f_00010.png", dir)), "no frame past the length")
}

// The list as it is saved: a recorder names its kind by guid and holds its
// settings as an object, a field the file lacks keeps the kind's default,
// and a recorder whose kind no package installs keeps its settings as they
// are.
@(test)
test_recorder_list_survives_a_save :: proc(t: ^testing.T) {
	UNKNOWN :: "0c5f2b1e-4f1d-4a5e-9d57-3f0a3f6d7a10"
	text: []u8
	{
		s := recorder.SETTINGS_DEFAULT
		defer recorder.type_cleanup_Recorder_Settings(&s)
		wav := recorder.entry_add(&s, recorder.kind_of(recorder.Recorder_Audio))
		(^recorder.Recorder_Audio)(wav.data).format = .Float_32
		_set(&(^recorder.Recorder_Audio)(wav.data).path, "Recordings/mine.wav")
		recorder.settings_unload(&s)
		testing.expect(t, wav.data == nil, "the live struct is gone after the unload")
		append(&s.recorders, recorder.Entry{kind = strings.clone(UNKNOWN), enabled = true})
		s.recorders[1].settings, _ = json.parse_string(`{"speed": 3}`, .JSON, true)
		append(&s.recorders, recorder.Entry{kind = strings.clone(recorder.kind_of(recorder.Recorder_Movie).guid), enabled = true})
		s.recorders[2].settings, _ = json.parse_string(`{"quality": 30}`, .JSON, true)
		merr: json.Marshal_Error
		text, merr = json.marshal(s, {spec = .JSON}, context.temp_allocator)
		testing.expect(t, merr == nil, "the list marshals")
	}

	s: recorder.Recorder_Settings
	defer recorder.type_cleanup_Recorder_Settings(&s)
	err := json.unmarshal(text, &s)
	testing.expect(t, err == nil, "the saved list reads")
	testing.expect_value(t, len(s.recorders), 3)
	if len(s.recorders) != 3 do return
	for &e in s.recorders do recorder.entry_load(&e)

	wav := &s.recorders[0]
	testing.expect_value(t, wav.kind, recorder.kind_of(recorder.Recorder_Audio).guid)
	_, is_object := wav.settings.(json.Object)
	testing.expect(t, is_object, "the settings are an object in the list, not text")
	testing.expect(t, wav.data != nil, "a known kind gets its live struct")
	if wav.data != nil {
		testing.expect_value(t, (^recorder.Recorder_Audio)(wav.data).path, "Recordings/mine.wav")
		testing.expect_value(t, (^recorder.Recorder_Audio)(wav.data).format, recorder.Sample_Format.Float_32)
	}

	unknown := &s.recorders[1]
	testing.expect(t, unknown.data == nil, "an unknown kind has no live struct")
	recorder.settings_unload(&s)
	speed, has_speed := unknown.settings.(json.Object)["speed"]
	testing.expect(t, has_speed && speed.(json.Integer) == 3, "and keeps its settings through a save")

	movie := &s.recorders[2]
	recorder.entry_load(movie)
	if movie.data != nil {
		testing.expect_value(t, (^recorder.Recorder_Movie)(movie.data).quality, 30)
		testing.expect_value(t, (^recorder.Recorder_Movie)(movie.data).path, "Recordings/Movie_<take>.mp4")
		testing.expect(t, (^recorder.Recorder_Movie)(movie.data).sound, "a field the file lacks keeps the default")
	}
}

// What an undo step of the Recorder window does: the window draws under one
// undo owner, the whole Recorder_Settings, so a step is a snapshot of it
// before and after. The snapshot holds the live settings structs' values,
// and writing one back replaces the list and frees the old one.
@(test)
test_recorder_list_snapshot_goes_back_and_forth :: proc(t: ^testing.T) {
	tid := typeid_of(recorder.Recorder_Settings)
	s := recorder.SETTINGS_DEFAULT
	defer recorder.type_cleanup_Recorder_Settings(&s)

	empty := undo.capture_snapshot(&s, tid)
	defer delete(empty)

	wav := recorder.entry_add(&s, recorder.kind_of(recorder.Recorder_Audio))
	s.fps = 60
	added := undo.capture_snapshot(&s, tid)
	defer delete(added)

	// An edit of the live settings struct, the way an inspector row makes it.
	_set(&(^recorder.Recorder_Audio)(wav.data).path, "Recordings/edited.wav")
	(^recorder.Recorder_Audio)(wav.data).format = .Float_32
	edited := undo.capture_snapshot(&s, tid)
	defer delete(edited)
	testing.expect(t, strings.contains(string(edited), "Recordings/edited.wav"), "a snapshot holds the live struct's values")

	// Undo the edit: the recorder is there with its defaults.
	testing.expect(t, undo.write_json_value(&s, tid, added, {}))
	testing.expect_value(t, len(s.recorders), 1)
	if len(s.recorders) == 1 {
		recorder.entry_load(&s.recorders[0])
		testing.expect_value(t, (^recorder.Recorder_Audio)(s.recorders[0].data).path, "Recordings/Audio_<take>.wav")
		testing.expect_value(t, (^recorder.Recorder_Audio)(s.recorders[0].data).format, recorder.Sample_Format.PCM_16)
	}
	testing.expect_value(t, s.fps, 60)

	// Undo the add: the list is empty and the frame rate is back.
	testing.expect(t, undo.write_json_value(&s, tid, empty, {}))
	testing.expect_value(t, len(s.recorders), 0)
	testing.expect_value(t, s.fps, 30)

	// Redo both.
	testing.expect(t, undo.write_json_value(&s, tid, edited, {}))
	testing.expect_value(t, len(s.recorders), 1)
	if len(s.recorders) == 1 {
		recorder.entry_load(&s.recorders[0])
		testing.expect_value(t, (^recorder.Recorder_Audio)(s.recorders[0].data).path, "Recordings/edited.wav")
		testing.expect_value(t, (^recorder.Recorder_Audio)(s.recorders[0].data).format, recorder.Sample_Format.Float_32)
	}
}

// Movie quality runs 0 to 100, higher is better. ffmpeg's rate factor runs
// the other way, 0 lossless to 51.
@(test)
test_movie_quality_is_higher_is_better :: proc(t: ^testing.T) {
	testing.expect_value(t, recorder.movie_crf(100), 0)
	testing.expect_value(t, recorder.movie_crf(90), 18)
	testing.expect_value(t, recorder.movie_crf(95), 9)
	testing.expect_value(t, recorder.movie_crf(0), 51)
	testing.expect_value(t, recorder.movie_crf(250), 0)
	testing.expect_value(t, recorder.movie_crf(-5), 51)
	for q in 1 ..= 100 do testing.expectf(t, recorder.movie_crf(q) <= recorder.movie_crf(q - 1), "quality %d is no worse than %d", q, q - 1)
}
