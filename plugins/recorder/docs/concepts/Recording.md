---
title: "Recording"
description: "How a recording steps game time by one frame per recorded frame, mixes the sound at game time, ends, and names its files"
weight: 10
tags: ["recorder", "concepts"]
---

A recording plays the open scene and hands every frame of it to each enabled recorder.

## Frames

- Start Recording begins every enabled recorder, then starts Play. A recording always starts with Play, from the scene as it is open.
- While it runs, every frame of game time is exactly 1 / fps seconds long ([Time](/docs/core/Time.md), the capture step). Fixed ticks, animations, tweens and particles all follow it.
- After each frame's tick, the game is drawn into the recording's own target at the recording's size, through every enabled camera. A slow recorder slows the editor down, and the recording stays exact.
- Right after that tick, before anything else moves the game, the frame is sampled: its sound is mixed, and a recorder that reads the world reads it (`recorder_sample_T`, [Recorder kinds](../scripts/RecorderKinds.md)).
- The picture is read back from the GPU one editor frame later, and the recorders then get the frame's picture and sound together. The game has ticked once more by then, so a recorder reads the world in its sample proc, not when the picture arrives.
- The Game window shows the recorded picture, fitted into the window, instead of drawing the game at its own size. UI canvases lay out for the recording's size.
- Pausing Play pauses the recording: a paused frame is not recorded.

## Sound

- With the audio plugin enabled, the game's sound moves to a mixer with no device for the length of the recording. The speakers are silent.
- After each frame's tick, that mixer mixes exactly sample_rate / fps samples, and the frame's sound goes to the recorders with its picture. When the rate does not divide evenly the remainders carry over, so n frames hold exactly n x sample_rate / fps samples and the sound never drifts from the picture.
- The sound is at the rate of the playback device, or 48000 Hz when none is open.
- When the recording ends, the sound goes back to the speakers.

## Ending

- Stop Recording, stopping Play, or reaching the length (a number of frames, or seconds of game time) ends the recording.
- The last frame ticked before the end is recorded. Play stops, then each recorder closes its files.

## File names

- Paths are relative to the project folder. A folder that does not exist is made.
- `<take>` is the take number in three digits, `<frame>` the frame number in five digits, from 00000.
- The take number goes up with each recording, so a new recording does not overwrite the last.
