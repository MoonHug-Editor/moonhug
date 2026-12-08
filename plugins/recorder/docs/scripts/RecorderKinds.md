---
title: "Recorder kinds"
description: "The built-in Movie, Image Sequence and Audio recorders, and adding a kind of recorder with @(recorder)"
weight: 10
tags: ["recorder", "scripts"]
---

A kind of recorder is a settings struct and three procs. The Recorder window lists every kind in its Add menu, draws the settings struct with the inspector and saves it as JSON with the list.

## Built-in kinds

**Movie** writes an H.264 mp4 through ffmpeg.

- Path: the mp4, `Recordings/Movie_<take>.mp4` by default.
- Sound: records the game's sound into the movie as AAC.
- Quality: H.264 constant rate factor, 0 lossless, 18 by default, which looks lossless. Each 6 more halves the size.
- The frames go to ffmpeg through a pipe as they come. The sound goes to a WAV beside the movie, and when the recording ends a second ffmpeg run puts the two together and the WAV goes.

**Image Sequence** writes one PNG per frame.

- Path: must hold `<frame>`, `Recordings/Frames_<take>/frame_<frame>.png` by default.
- Alpha: keeps the picture's alpha channel. Off writes RGB.

**Audio** writes the game's sound as a WAV.

- Path: `Recordings/Audio_<take>.wav` by default.
- Format: 16-bit integers, or the 32-bit floats of the mix.

## Adding a kind

A proc named `recorder_<name>`, tagged `@(recorder={name=...})`, returns the kind. `name` is the kind's name in the Add menu and in the saved list, unique across packages. The recorder plugin's generator registers each one at startup.

```odin
import recorder "moonhug:packages/recorder"

Frame_Log :: struct {
	path:  string,
	lines: [dynamic]string `json:"-" inspect:"-"`,
}

@(recorder={name="Frame Log"})
recorder_frame_log :: proc() -> recorder.Kind {
	return recorder.kind(Frame_Log, {.Picture}, frame_log_defaults, frame_log_begin, frame_log_frame, frame_log_end)
}

frame_log_defaults :: proc(r: ^Frame_Log) {
	r.path = "Recordings/frames_<take>.txt"
}

frame_log_begin :: proc(r: ^Frame_Log, s: ^recorder.Session) -> bool {
	return recorder.make_parent_directory(recorder.output_path(s, r.path))
}

frame_log_frame :: proc(r: ^Frame_Log, s: ^recorder.Session, f: ^recorder.Frame) {
	append(&r.lines, fmt.aprintf("%d %dx%d", f.index, f.width, f.height))
}

frame_log_end :: proc(r: ^Frame_Log, s: ^recorder.Session) {
	// write r.lines to recorder.output_path(s, r.path), then free them
}
```

- `recorder.kind(T, inputs, defaults, begin, frame, end)` builds the kind. The procs take `^T`.
- `inputs` says what the kind takes from each frame: `.Picture`, `.Sound`, both or none. A recording draws the picture only when an enabled recorder wants it, and mixes sound only when one wants it.
- `defaults` fills a new recorder's settings, nil leaves them zero.
- `begin` opens the output and returns false when it cannot. One recorder that cannot begin stops the whole recording before Play starts, and the ones already begun end.
- `frame` gets each frame in order from index 0: `pixels` is RGBA8 rows top-down, `width * height * 4` bytes, and `sound` is the frame's samples, interleaved by channel. Both are valid during the call only.
- `end` closes the output.
- The `Session` holds what every recorder shares: `fps`, `width`, `height`, `sample_rate`, `channels` and `take`. `sample_rate` is 0 when the recording has no sound.
- The settings struct also holds the recorder's state while it records. Fields tagged `json:"-" inspect:"-"` are neither saved nor drawn.
- `recorder.output_path(s, template, frame)` replaces `<take>` and `<frame>` in a path. `recorder.make_parent_directory(path)` makes the folder a file goes in.
