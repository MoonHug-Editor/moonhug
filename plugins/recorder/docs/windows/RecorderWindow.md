---
title: "Recorder"
description: "Starts and stops a recording, sets the frame rate, size and length every recorder shares, and edits the list of recorders and their settings"
weight: 10
tags: ["recorder", "editor", "windows"]
---

Starts and stops a recording and edits the list of recorders. Open it from Window, General, Recorder.

## Layout

- Start Recording starts Play and records it. While a recording runs the button is Stop Recording, with the frame count and the game time recorded so far beside it. The rest of the window is read-only until it ends.
- Beside Start Recording, the take number the next recording writes.
- The settings every recorder shares:
  - Fps: frames per second of game time.
  - Width and Height: the size the game is drawn at. An odd number is rounded down to an even one, which video needs.
  - Length: Until Stopped, Frames (the Frames field) or Seconds of game time (the Seconds field).
  - Take: the take number, written into output names as `<take>`. It goes up by one with each recording.
- Recorders: one row per recorder, with a check box that turns it on or off, its kind, buttons to move it up and down, and one to remove it. A click on a row selects it.
- Add Recorder lists every kind an installed package declares.
- Under the list, the selected recorder's settings, drawn by the inspector.

## Saving

- The list and the shared settings are saved per project in `UserSettings/recorder.json`, which is not committed: each developer keeps their own.
- A recorder whose kind no installed package has (its package was removed) shows as not installed, keeps its settings and records nothing.

## Menu items

- Edit, Recorder, Start Recording (F10), enabled while no recording runs.
- Edit, Recorder, Stop Recording, enabled while one runs.
