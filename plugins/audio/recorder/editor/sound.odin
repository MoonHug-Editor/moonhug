package audio_recorder_editor

// The audio plugin as the recorder's sound source: a recording takes the
// game's sound from the capture mixer (audio/capture.odin), mixed at game
// time, frame by frame.

import "base:runtime"
import audio "moonhug:packages/audio"
import recorder "moonhug:packages/recorder"

@(init, private = "file")
_install_sound_source :: proc "contextless" () {
	context = runtime.default_context()
	recorder.sound_source = recorder.Sound_Source{
		begin = audio.capture_begin,
		mix   = audio.capture_mix,
		end   = audio.capture_end,
	}
}
