---
title: "recorder"
description: "Records the running game's picture and sound at a fixed frame rate with a list of recorders: Movie, Image Sequence, Audio, and kinds any package adds"
tags: ["recorder", "plugin"]
---

The recorder plugin records the game as it runs in the editor, for trailers, Shorts, the docs site and scenarios that compare frames. A recording runs a list of recorders on the same frames. Each recorder has a kind, its own settings and its own output, and is turned on or off in the list. Code adds new kinds.

Game time moves by exactly one frame per recorded frame, however long the machine takes to draw and write it, so a recording has no dropped, repeated or uneven frames. The sound is mixed at game time too, so it stays in sync with the picture and has no gaps.

## What it adds

**Windows**

- [Recorder](windows/RecorderWindow.md): Start and Stop, the frame rate, size and length every recorder shares, the list of recorders and the selected one's settings.

**Concepts**

- [Recording](concepts/Recording.md): how a recording runs, its length, where the files go, and what the speakers do meanwhile.

**Scripts**

- [Recorder kinds](scripts/RecorderKinds.md): the built-in Movie, Image Sequence and Audio, and adding a kind with `@(recorder)`.

## What it needs

- Nothing from other plugins. A recording without the audio plugin has no sound: the Audio recorder refuses to begin, and Movie writes the picture alone.
- The audio plugin's `recorder` subpackage gives a recording its sound when both plugins are enabled.
- The Movie recorder runs ffmpeg, from PATH, Homebrew's folders or the `MH_FFMPEG` environment variable.

## Quick start

1. Open Window, General, Recorder.
2. Add Recorder, Movie.
3. Start Recording (F10). Play starts and the Game window shows what is recorded.
4. Stop Recording, or stop Play. The movie is in `Recordings/Movie_001.mp4` in the project folder.
