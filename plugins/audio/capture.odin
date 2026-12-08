package audio

// The game's sound at game time, for a recording (plugins/recorder, through
// audio/recorder). While a capture runs, every sound plays on a mixer with
// no device, which mixes only when capture_mix asks, so the sound follows
// game time however slowly the frames come, and the speakers are silent.
//
// The device mixer stays open and plays nothing new. When the capture ends
// it is the game's mixer again. The capture mixer stays for the next capture:
// a clip load still on a worker may hold it as its format hint.

import "core:c"
import sdl "vendor:sdl3"
import mix "vendor:sdl3/mixer"

@(private = "file")
_capture: struct {
	mixer:  ^mix.Mixer, // the capture mixer, made on the first capture
	saved:  ^mix.Mixer, // the game's mixer before, nil when none was open
	active: bool,
}

// Moves the game's sound onto the capture mixer, at the device's rate when a
// device is open. Call before Play starts, so every track of the run is made
// on it.
capture_begin :: proc() -> (rate, channels: int, ok: bool) {
	if _capture.active do return
	_mix_lib_ensure()
	if _capture.mixer == nil {
		spec := sdl.AudioSpec{format = .F32, channels = 2, freq = 48000}
		current: sdl.AudioSpec
		if _audio_state.mixer != nil && mix.GetMixerFormat(_audio_state.mixer, &current) && current.freq > 0 do spec.freq = current.freq
		_capture.mixer = mix.CreateMixer(&spec)
		if _capture.mixer == nil do return
	}
	spec: sdl.AudioSpec
	if !mix.GetMixerFormat(_capture.mixer, &spec) || spec.format != .F32 do return
	_capture.saved = _audio_state.mixer
	_mixer_switch(_capture.mixer)
	_capture.active = true
	return int(spec.freq), int(spec.channels), true
}

// Mixes the next len(out) / channels sample frames of the game's sound into
// `out`, interleaved 32-bit floats.
capture_mix :: proc(out: []f32) {
	if !_capture.active || len(out) == 0 do return
	if mix.Generate(_capture.mixer, raw_data(out), c.int(len(out) * size_of(f32))) < 0 {
		for &v in out do v = 0
	}
}

// Gives the game's sound back to the mixer it had. Call after Play has
// stopped: the run's tracks are gone by then.
capture_end :: proc() {
	if !_capture.active do return
	_capture.active = false
	_mixer_switch(_capture.saved)
	_capture.saved = nil
}

// Lets go of everything made on the current mixer (the clip preview, the
// one-shot pool, the mixer groups), then makes `to` the game's mixer.
@(private = "file")
_mixer_switch :: proc(to: ^mix.Mixer) {
	if from := _audio_state.mixer; from != nil {
		_one_shots_clear()
		for t in _free_one_shot_tracks do mix.DestroyTrack(t)
		clear(&_free_one_shot_tracks)
		if _preview_track != nil {
			mix.DestroyTrack(_preview_track)
			_preview_track = nil
		}
		_groups_drop()
		_ = mix.StopAllTracks(from, 0)
	}
	_audio_state.mixer = to
}

// The capture mixer goes with the library at shutdown (mix.Quit).
@(phase={key=EngineShutdown, order=-4})
engine_shutdown_audio_capture :: proc() {
	_capture = {}
}
