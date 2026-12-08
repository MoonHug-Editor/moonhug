package scenarios

// The recorder plugin in a running editor (plugins/recorder): Start Recording
// starts Play, two recorders take the same 10 frames, one as PNGs at the
// recording's size and one as a WAV with exactly sample_rate / fps samples
// per frame, and the recording stops Play when it has its frames.

import "core:encoding/endian"
import "core:fmt"
import "core:os"
import "core:testing"

// The list as the editor saves it: each recorder names its kind by the guid
// of the kind's settings struct, Image Sequence and Audio here.
@(private = "file")
_RECORDER_SETTINGS :: `{
  "fps": 30, "width": 64, "height": 36, "length": 1, "frames": 10, "seconds": 10, "take": 1,
  "recorders": [
    {"kind": "781829fa-1706-46d5-b6ef-07ffe140a5ff", "enabled": true, "settings": {"path": "Recordings/frame_<frame>.png", "alpha": false}},
    {"kind": "a4015789-bc89-4bca-aa91-222ea8b28075", "enabled": true, "settings": {"path": "Recordings/sound_<take>.wav", "format": 0}}
  ]
}`

@(test)
recorder_records_frames_and_sound :: proc(t: ^testing.T) {
	r := begin(t)
	project_write(r, "assets/Main.scene", `{
  "root": 1, "next_local_id": 2,
  "transforms": [{
    "local_id": 1, "name": "Main", "is_active": true,
    "position": [0,0,0], "rotation": [0,0,0,1], "scale": [1,1,1], "render_layer": 1,
    "parent": {"pptr": {"local_id": 0, "guid": "00000000-0000-0000-0000-000000000000"}},
    "children": [], "components": []
  }],
  "nested_scenes": [], "breadcrumbs": [], "components": []
}`)
	project_write(r, "UserSettings/recorder.json", _RECORDER_SETTINGS)
	editor_start(r)
	call(r, "open_scene", `{"path":"assets/Main.scene"}`)
	frames(r, 3)

	call(r, "invoke_menu", `{"path":"Edit/Recorder/Start Recording"}`)
	last := project_path(r, "Recordings/frame_00009.png")
	for _ in 0 ..< 60 {
		if os.exists(last) do break
		frames(r, 2)
	}
	frames(r, 5)
	testing.expectf(t, as_string(at(call(r, "editor_state"), "simulate")) == "Stopped", "the recording stops Play when it has its frames: %v", at(call(r, "editor_state"), "simulate"))

	for i in 0 ..< 10 {
		data, err := os.read_entire_file(project_path(r, fmt.tprintf("Recordings/frame_%05d.png", i)), context.temp_allocator)
		if !testing.expectf(t, err == nil, "frame %d is a PNG", i) do continue
		w, _ := endian.get_u32(data[16:], .Big)
		h, _ := endian.get_u32(data[20:], .Big)
		testing.expectf(t, w == 64 && h == 36, "frame %d is 64x36, not %dx%d", i, w, h)
	}
	testing.expect(t, !os.exists(project_path(r, "Recordings/frame_00010.png")), "no frame past the length")

	wav, werr := os.read_entire_file(project_path(r, "Recordings/sound_001.wav"), context.temp_allocator)
	if testing.expect(t, werr == nil && len(wav) >= 44, "the sound is a WAV") {
		rate, _ := endian.get_u32(wav[24:], .Little)
		channels, _ := endian.get_u16(wav[22:], .Little)
		size, _ := endian.get_u32(wav[40:], .Little)
		want := u32(10 * int(rate) / 30) * u32(channels) * 2
		testing.expectf(t, rate > 0 && size == want && len(wav) == 44 + int(want), "10 frames of sound at %d Hz, %d channels: %d bytes, the file says %d and holds %d", rate, channels, want, size, len(wav) - 44)
	}
	testing.expectf(t, len(log_errors(r)) == 0, "no errors: %v", log_errors(r))
}
