package recorder_tests

// A recording without the editor: frames and sound handed to the run by
// hand, the way the editor's recorder package hands them over. Two recorders
// take the same frames, the sound has exactly sample_rate / fps samples per
// frame even when that is not a whole number, and the built-in kinds write
// their files.

import "core:encoding/endian"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import "moonhug:libs/time"
import recorder "moonhug:packages/recorder"

@(private = "file")
Counter :: struct {
	frames:      int,
	indices_ok:  bool,
	pictures:    int,
	samples:     int,
	began, ended: bool,
}

@(private = "file")
_counter_kind :: proc() -> recorder.Kind {
	return recorder.kind(Counter, {.Picture, .Sound}, nil,
		proc(r: ^Counter, s: ^recorder.Session) -> bool {
			r^ = {began = true, indices_ok = true}
			return true
		},
		proc(r: ^Counter, s: ^recorder.Session, f: ^recorder.Frame) {
			if f.index != r.frames do r.indices_ok = false
			r.frames += 1
			if len(f.pixels) == f.width * f.height * 4 do r.pictures += 1
			r.samples += len(f.sound)
		},
		proc(r: ^Counter, s: ^recorder.Session) {
			r.ended = true
		},
	)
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

	recorder.kind_add("Test Counter", _counter_kind)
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

	counter := recorder.entry_add(&s, "Test Counter")
	testing.expect(t, counter != nil, "a registered kind can be added")
	wav := recorder.entry_add(&s, "Audio")
	png := recorder.entry_add(&s, "Image Sequence")
	off := recorder.entry_add(&s, "Test Counter")
	off.enabled = false
	_set(&(^recorder.Audio)(wav.data).path, fmt.tprintf("%s/take_<take>.wav", dir))
	_set(&(^recorder.Image_Sequence)(png.data).path, fmt.tprintf("%s/frames/f_<frame>.png", dir))
	for &e in s.recorders do recorder.entry_store(&e)

	testing.expect(t, recorder.begin(&s), "the recording begins")
	testing.expect_value(t, time.capture_dt(), 1 / f32(24))
	testing.expect_value(t, s.take, 2)

	pixels := make([]u8, 8 * 6 * 4, context.temp_allocator)
	for !recorder.done() {
		recorder.sound_mix()
		recorder.frame(pixels)
	}
	recorder.end()
	testing.expect_value(t, time.capture_dt(), f32(0))

	r := (^Counter)(counter.data)
	testing.expect(t, r.began && r.ended)
	testing.expect_value(t, r.frames, 10)
	testing.expect(t, r.indices_ok, "frames come in order from 0")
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
