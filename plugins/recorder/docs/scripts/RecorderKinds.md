---
title: "Recorder kinds"
description: "The built-in Movie, Image Sequence and Audio recorders, and adding a kind of recorder with @(recorder)"
weight: 10
tags: ["recorder", "scripts"]
---

A kind of recorder is a settings struct and the procs named after it. The Recorder window lists every kind in its Add menu, draws the settings struct with the inspector and saves it with the list.

## Built-in kinds

**Movie** writes an H.264 mp4 through ffmpeg.

- Path: the mp4, `Recordings/Movie_<take>.mp4` by default.
- Sound: records the game's sound into the movie as AAC.
- Quality: 0 to 100, higher is better and larger. 100 is lossless, 90 is the default and looks lossless, and each 16 less about halves the file.
- The frames go to ffmpeg through a pipe as they come. The sound goes to a WAV beside the movie, and when the recording ends a second ffmpeg run puts the two together and the WAV goes.

**Image Sequence** writes one PNG per frame.

- Path: must hold `<frame>`, `Recordings/Frames_<take>/frame_<frame>.png` by default.
- Alpha: keeps the picture's alpha channel. Off writes RGB.

**Audio** writes the game's sound as a WAV.

- Path: `Recordings/Audio_<take>.wav` by default.
- Format: 16-bit integers, or the 32-bit floats of the mix.

## Adding a kind

A settings struct tagged `@(recorder)` is a kind. The procs named after the struct, in the same file, do the recording. The recorder plugin's generator registers each kind at startup.

```odin
import "core:fmt"
import "core:strings"
import recorder "moonhug:packages/recorder"

@(recorder={name="Frame Log", picture=true})
@(typ_guid={guid="3d0b3f0e-8a55-4c67-b0a4-6a1b6a0f7c11"})
Frame_Log :: struct {
	path:  string,
	lines: [dynamic]string `json:"-" inspect:"-"`,
}

type_reset_Frame_Log :: proc(r: ^Frame_Log) {
	type_cleanup_Frame_Log(r)
	r.path = strings.clone("Recordings/frames_<take>.txt")
}

type_cleanup_Frame_Log :: proc(r: ^Frame_Log) {
	delete(r.path)
	r.path = ""
}

recorder_begin_Frame_Log :: proc(r: ^Frame_Log, s: ^recorder.Session) -> bool {
	return recorder.make_parent_directory(recorder.output_path(s, r.path))
}

recorder_frame_Frame_Log :: proc(r: ^Frame_Log, s: ^recorder.Session, f: ^recorder.Frame) {
	append(&r.lines, fmt.aprintf("%d %dx%d", f.index, f.width, f.height))
}

recorder_end_Frame_Log :: proc(r: ^Frame_Log, s: ^recorder.Session) {
	// write r.lines to recorder.output_path(s, r.path), then free them
}
```

The attribute:

- `name` is the kind's name in the Add menu, unique across packages.
- `picture=true` and `sound=true` say what the kind takes from each frame. A recording draws the picture only when an enabled recorder takes it, and mixes sound only when one takes it. A kind that takes neither still gets every frame.
- `@(typ_guid)` on the same struct is the kind's identity: a saved list names the kind by this guid, so the struct and its `name` can be renamed.

The procs, `T` being the struct's name:

- `recorder_begin_T(r: ^T, s: ^recorder.Session) -> bool` opens the output and returns false, after logging why, when it cannot. One recorder that cannot begin stops the whole recording before Play starts, and the ones already begun end.
- `recorder_frame_T(r: ^T, s: ^recorder.Session, f: ^recorder.Frame)` gets each frame in order from index 0: `pixels` is RGBA8 rows top-down, `width * height * 4` bytes, and `sound` is the frame's samples, interleaved by channel. Both are valid during the call only.
- `recorder_end_T(r: ^T, s: ^recorder.Session)` closes the output.
- `recorder_sample_T(r: ^T, s: ^recorder.Session, frame: int)` is optional. It runs right after the tick of frame `frame`, before anything else moves the game. A kind that reads the world (positions, a score, an animation pose) reads it here. `recorder_frame_T` for the same frame comes one editor frame later, when the picture is read back from the GPU, and the game has ticked again by then.
- `type_reset_T` gives a new recorder its defaults and `type_cleanup_T` frees what the settings own, as for every `@(typ_guid)` type. A string default is a copy (`strings.clone`): the inspector frees it when the user edits the field.
- A missing begin, frame or end proc stops the build with the name it expects.

Shared pieces:

- The `Session` holds what every recorder shares: `fps`, `width`, `height`, `sample_rate`, `channels` and `take`. `sample_rate` is 0 when the recording has no sound.
- The settings struct also holds the recorder's state while it records. Fields tagged `json:"-" inspect:"-"` are neither saved nor drawn.
- `recorder.output_path(s, template, frame)` replaces `<take>` and `<frame>` in a path. `recorder.make_parent_directory(path)` makes the folder a file goes in.

## The saved list

`UserSettings/recorder.json` holds the take number and the recording: the shared settings and the list. Each recorder is its kind's guid, whether it is on, and its settings as an object:

```json
{
  "take": 1,
  "recording": {
    "fps": 30, "width": 1920, "height": 1080, "length": 0, "frames": 300, "seconds": 10,
    "recorders": [
      {"kind": "692d4199-c176-4f3a-bede-56ea30685180", "enabled": true, "settings": {"path": "Recordings/Movie_<take>.mp4", "sound": true, "quality": 90}}
    ]
  }
}
```

- A field the file lacks keeps the kind's default from `type_reset_T`.
- A recorder whose kind no installed package has keeps its settings as they are.
- The recording is one value, `recorder.Recorder_Settings`: its JSON holds every recorder's settings, which is what lets the editor's undo record a change to it. A kind needs nothing for that beyond a settings struct that marshals to JSON and a `type_cleanup_T` that frees what it owns.
- While a recording runs, the kind's procs get the recording's own copy of the settings struct, not the one the window edits.
