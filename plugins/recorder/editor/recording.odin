package recorder_editor

// Recording in the editor: a recording starts Play, and each frame the game
// ticks, after its tick and before anything else moves it, the recorder
// samples the frame (its sound is mixed, and the recorders that read the
// world read it) and renders the game cameras into its own target at the
// recording's size. The next frame, once that render is submitted,
// it reads the picture back and hands picture and sound to every recorder.
// Then the game ticks again. Stopping Play, Stop Recording, or reaching the
// recording's length ends it.

import "core:log"
import gfx "moonhug:libs/gfx"
import "moonhug:editor/preview"
import sim "moonhug:editor/simulate"
import "moonhug:editor/viewport"
import recorder "moonhug:packages/recorder"

// What the Recorder window keeps per developer.
Recorder_User_Settings :: struct {
	// The next recording's take number. Outside `recording`, so no undo step
	// moves it back onto a take that is already written.
	take:      int,
	// The recorder list and the settings every recorder shares: the value
	// the Recorder window edits, and the one its undo steps record.
	recording: recorder.Recorder_Settings,
}

@(user_settings={name="Recorder"})
recorder_settings := Recorder_User_Settings{take = 1, recording = recorder.SETTINGS_DEFAULT}

@(private = "file")
_drive: struct {
	target:  ^gfx.Render_Target, // the picture, nil when no recorder wants it
	pending: bool,               // a frame ticked and rendered last frame, not yet handed over
	stop:    bool,               // Stop Recording asked
}

@(phase={key=EditorInit, order=2, mode=Editor})
recorder_editor_init :: proc() {
	preview.register_frame({frame = _recording_frame})
}

// Before the user settings are saved: each live settings struct goes back to
// the saved settings, and the recording, if one runs, ends.
@(phase={key=EditorShutdown, order=1, mode=Editor})
recorder_editor_shutdown :: proc() {
	// Play is shut down by now: the recorders end, nothing stops.
	_release()
	recorder.shutdown()
	recorder.settings_unload(&recorder_settings.recording)
}

// Starts a recording of the enabled recorders, and Play with it. False, and
// logged, when Play runs already or a recorder cannot begin.
recording_start :: proc() -> bool {
	if recorder.recording() do return false
	if sim.is_active() || sim.start_pending() {
		log.error("Recorder: stop Play first, a recording starts Play itself")
		return false
	}
	recorder_settings.take = max(recorder_settings.take, 1)
	if !recorder.begin(&recorder_settings.recording, recorder_settings.take) do return false
	recorder_settings.take += 1
	_drive = {}
	if recorder.wants_picture() {
		s := recorder.session()
		_drive.target = gfx.rt_create(i32(s.width), i32(s.height))
		viewport.game_capture_set(_drive.target)
	}
	sim.request_start()
	return true
}

// Ends the recording at the next frame, with every frame ticked so far.
recording_stop :: proc() {
	if recorder.recording() do _drive.stop = true
}

recording :: proc() -> bool {
	return recorder.recording()
}

// Once per editor frame, after the game's tick (preview.frame_all).
@(private = "file")
_recording_frame :: proc() {
	if !recorder.recording() do return
	if _drive.pending {
		_drive.pending = false
		pixels: []u8
		if _drive.target != nil {
			d := gfx.rt_download_begin(_drive.target)
			if d != nil do pixels = gfx.texture_download_take(d, context.temp_allocator)
			if pixels == nil {
				log.errorf("Recorder: frame %d could not be read back, the recording stops", recorder.frame_count())
				_finish()
				return
			}
		}
		recorder.frame(pixels)
	}
	if _drive.stop || recorder.done() || (!sim.is_active() && !sim.start_pending()) {
		_finish()
		return
	}
	// Paused, or Play not started yet: no frame.
	if !sim.is_ticking() do return
	recorder.sample()
	if _drive.target != nil do _ = viewport.render_game(_drive.target, nil)
	_drive.pending = true
}

// Stops Play, then ends the recorders: the sound goes back to the speakers
// only once the run's tracks are gone.
@(private = "file")
_finish :: proc() {
	if sim.is_active() || sim.start_pending() do sim.stop()
	_release()
}

@(private = "file")
_release :: proc() {
	recorder.end()
	viewport.game_capture_set(nil)
	if _drive.target != nil do gfx.rt_destroy(_drive.target)
	_drive = {}
}
