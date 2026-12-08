package recorder_tests

// A recording without the editor: frames and sound handed to the run by
// hand, the way the editor's recorder package hands them over. Two recorders
// take the same frames, each frame is sampled before it is handed over, the
// sound has exactly sample_rate / fps samples per frame even when that is not
// a whole number, and the built-in kinds write their files. A saved list
// names its kinds by guid and keeps the settings of a kind nobody installs.

import "core:encoding/endian"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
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

// A kind registered by hand, the way the recorder's generator registers a
// @(recorder) struct: this package is not scanned for attributes.
@(private = "file")
_COUNTER :: recorder.Kind{
	name     = "Test Counter",
	guid     = "e52f6a69-7529-4bd8-8aaa-c38cdf286639",
	settings = Counter,
	inputs   = {.Picture, .Sound},
	begin = proc(p: rawptr, s: ^recorder.Session) -> bool {
		(^Counter)(p)^ = {began = true, order_ok = true}
		return true
	},
	sample = proc(p: rawptr, s: ^recorder.Session, frame: int) {
		r := (^Counter)(p)
		if frame != r.sampled do r.order_ok = false
		r.sampled += 1
	},
	frame = proc(p: rawptr, s: ^recorder.Session, f: ^recorder.Frame) {
		r := (^Counter)(p)
		// Frames come in order from 0, each one after its own sample.
		if f.index != r.frames || r.sampled <= f.index do r.order_ok = false
		r.frames += 1
		if len(f.pixels) == f.width * f.height * 4 do r.pictures += 1
		r.samples += len(f.sound)
	},
	end = proc(p: rawptr, s: ^recorder.Session) {
		(^Counter)(p).ended = true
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
	defer recorder.settings_free(&s)

	testing.expect(t, counter_kind != nil, "a registered kind is found by its guid")
	_ = recorder.entry_add(&s, counter_kind)
	_ = recorder.entry_add(&s, recorder.kind_of(recorder.Recorder_Audio))
	_ = recorder.entry_add(&s, recorder.kind_of(recorder.Recorder_ImageSequence))
	_ = recorder.entry_add(&s, counter_kind)
	// The list is done growing: its entries stay where they are.
	counter, wav, png, off := &s.recorders[0], &s.recorders[1], &s.recorders[2], &s.recorders[3]
	off.enabled = false
	testing.expect_value(t, (^recorder.Recorder_Audio)(wav.data).path, "Recordings/Audio_<take>.wav")
	_set(&(^recorder.Recorder_Audio)(wav.data).path, fmt.tprintf("%s/take_<take>.wav", dir))
	_set(&(^recorder.Recorder_ImageSequence)(png.data).path, fmt.tprintf("%s/frames/f_<frame>.png", dir))

	testing.expect(t, recorder.begin(&s), "the recording begins")
	testing.expect_value(t, time.capture_dt(), 1 / f32(24))
	testing.expect_value(t, s.take, 2)

	pixels := make([]u8, 8 * 6 * 4, context.temp_allocator)
	for !recorder.done() {
		recorder.sample()
		recorder.frame(pixels)
	}
	recorder.end()
	testing.expect_value(t, time.capture_dt(), f32(0))

	r := (^Counter)(counter.data)
	testing.expect(t, r.began && r.ended)
	testing.expect_value(t, r.frames, 10)
	testing.expect_value(t, r.sampled, 10)
	testing.expect(t, r.order_ok, "frames come in order from 0, each after its sample")
	testing.expect_value(t, r.pictures, 10)
	// 10 frames at 24 fps hold 10 * 44100 / 24 = 18375 sample frames, stereo.
	testing.expect_value(t, r.samples, 18375 * 2)
	testing.expect_value(t, _mixed, 18375 * 2)
	testing.expect_value(t, (^Counter)(off.data).frames, 0)

	data, err := os.read_entire_file(fmt.tprintf("%s/take_001.wav", dir), context.temp_allocator)
	testing.expect(t, err == nil, "the WAV is written")
	if err == nil {
		testing.expect_value(t, len(data), 44 + 18375 * 2 * 2)
		rate, _ := endian.get_u32(data[24:], .Little)
		size, _ := endian.get_u32(data[40:], .Little)
		testing.expect_value(t, rate, u32(44100))
		testing.expect_value(t, size, u32(18375 * 2 * 2))
	}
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
		defer recorder.settings_free(&s)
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

	s: recorder.Settings
	defer recorder.settings_free(&s)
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
