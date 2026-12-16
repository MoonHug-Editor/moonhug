package scenarios

// The recorder plugin in a running editor (plugins/recorder): Start Recording
// starts Play, two recorders take the same 10 frames, one as PNGs at the
// recording's size and one as a WAV with exactly sample_rate / fps samples
// per frame, and the recording stops Play when it has its frames.

import "core:encoding/endian"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:testing"

// The list as the editor saves it: each recorder names its kind by the guid
// of the kind's settings struct, Image Sequence and Audio here.
@(private = "file")
_RECORDER_SETTINGS :: `{
  "take": 1,
  "recording": {
    "fps": 30, "width": 64, "height": 36, "length": 1, "frames": 10, "seconds": 10,
    "recorders": [
      {"kind": "781829fa-1706-46d5-b6ef-07ffe140a5ff", "enabled": true, "settings": {"path": "Recordings/frame_<frame>.png", "alpha": false}},
      {"kind": "a4015789-bc89-4bca-aa91-222ea8b28075", "enabled": true, "settings": {"path": "Recordings/sound_<take>.wav", "format": 0}}
    ]
  }
}`

@(test)
recorder_records_frames_and_sound :: proc(t: ^testing.T) {
	r := begin(t)
	project_write(r, "packages/game/assets/Main.scene", `{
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
	call(r, "open_scene", `{"path":"packages/game/assets/Main.scene"}`)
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

// The Recorder window's changes are undo steps like any other edit: a
// recorder added from the Add menu goes with Undo and comes back with Redo,
// and a setting of a recorder changed in the window goes back with Undo. The
// list saved at exit holds what the window showed.
@(test)
recorder_window_changes_undo :: proc(t: ^testing.T) {
	r := begin(t)
	project_write(r, "UserSettings/recorder.json", _RECORDER_SETTINGS)
	editor_start(r)
	window_open(r, "recorder")
	undo_top :: proc(r: ^Run) -> i64 { return as_int(at(call(r, "undo_history"), "top")) }
	shows :: proc(r: ^Run, text: string) -> bool {
		_, ok := item_rect(r, "Recorder", text)
		return ok
	}
	testing.expect(t, shows(r, "Image Sequence") && shows(r, "Audio"), "the saved list is shown")
	testing.expect(t, !shows(r, "Movie"), "with no Movie recorder in it")
	top := undo_top(r)

	// A row's last button ends where the window's content ends, not past it.
	// The icon's rectangle is the button's text: the button is 4 points of
	// frame padding wider on each side, and the content ends 8 points of
	// window padding before the window does.
	REMOVE_ICON :: "\ue92e"
	remove, has_remove := item_rect(r, "Recorder", REMOVE_ICON)
	window, has_window := window_rect(r, "recorder")
	if testing.expect(t, has_remove && has_window, "a row's Remove button, and the window") {
		button_end := remove.x + remove[2] + 4
		content_end := window.x + window[2] - 8
		testing.expectf(t, button_end <= content_end + 0.5 && button_end >= content_end - 2, "the Remove button ends at %v, the window's content at %v", button_end, content_end)
	}

	// Add Recorder, Movie: one undo step.
	add, has_add := item_rect(r, "Recorder", "Add Recorder")
	if !testing.expect(t, has_add, "the Add Recorder button") do return
	click(r, add.x + add[2] / 2, add.y + add[3] / 2)
	movie, has_movie := item_rect(r, "popup", "Movie")
	if !testing.expect(t, has_movie, "the Add menu lists Movie") do return
	click(r, movie.x + movie[2] / 2, movie.y + movie[3] / 2)
	frames(r, 2)
	testing.expect(t, shows(r, "Movie"), "the Movie recorder is added")
	testing.expectf(t, undo_top(r) == top + 1, "in one undo step: %d, was %d", undo_top(r), top)

	call(r, "invoke_menu", `{"path":"Edit/Undo"}`)
	frames(r, 2)
	testing.expect(t, !shows(r, "Movie"), "Undo takes the added recorder away")
	testing.expect(t, shows(r, "Image Sequence") && shows(r, "Audio"), "and leaves the others")
	call(r, "invoke_menu", `{"path":"Edit/Redo"}`)
	frames(r, 2)
	testing.expect(t, shows(r, "Movie"), "Redo brings it back")

	// A setting of the Image Sequence recorder: on with a click, one more
	// step, and off again with Undo.
	row, has_row := item_rect(r, "Recorder", "Image Sequence")
	if !testing.expect(t, has_row, "the Image Sequence row") do return
	click(r, row.x + 10, row.y + row[3] / 2)
	alpha, has_alpha := item_rect(r, "Recorder", "alpha")
	if !testing.expect(t, has_alpha, "the selected recorder's Alpha row") do return
	top = undo_top(r)
	click(r, alpha.x + alpha[3] / 2, alpha.y + alpha[3] / 2)
	frames(r, 2)
	testing.expectf(t, undo_top(r) == top + 1, "the Alpha click is one undo step: %d, was %d", undo_top(r), top)
	call(r, "invoke_menu", `{"path":"Edit/Undo"}`)
	frames(r, 2)

	for message in log_errors(r) do testing.expectf(t, false, "the editor reported: %s", message)
	editor_quit(r)

	saved, _ := at(project_json(r, "UserSettings/recorder.json"), "recording", "recorders").(json.Array)
	if !testing.expectf(t, len(saved) == 3, "the saved list has the three recorders: %v", len(saved)) do return
	testing.expectf(t, as_string(at(saved[0], "settings", "path")) == "Recordings/frame_<frame>.png", "the Image Sequence keeps its path: %v", at(saved[0], "settings"))
	alpha_saved, _ := at(saved[0], "settings", "alpha").(json.Boolean)
	testing.expect(t, !alpha_saved, "Undo turned its Alpha off again")
	testing.expectf(t, as_string(at(saved[2], "kind")) == "692d4199-c176-4f3a-bede-56ea30685180", "the third is the Movie: %v", at(saved[2], "kind"))
	testing.expectf(t, as_string(at(saved[2], "settings", "path")) == "Recordings/Movie_<take>.mp4", "saved with its settings: %v", at(saved[2], "settings"))
}
