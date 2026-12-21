---
title: "TODO"
description: "Remaining items and non-goals for the vcam plugin"
weight: 900
tags: ["vcam", "camera", "todo"]
---

What is left to do for the `vcam` plugin, and what is not planned.

## Open

- **Shake asset.** Reusable shake profile asset (trauma, decay, frequency, 2D/3D amplitudes) authored in the Inspector and referenced from gameplay or Sequencer.
- **Live feed stack inspector.** An editor view showing the active `CameraLayer` candidate stack and tie warnings per `render_feed`.
- **"Align with View" hotkey in the Scene window.** Moves the selected object (such as a `Camera`) to match the focused Scene window's camera pose, since 0–N Scene windows can be open.
- **Split-screen sub-rect layout on `RenderFeed`.** Normalized `rect: [4]f32` viewport rect on `RenderFeed` for side-by-side multi-feed rendering without custom render pipelines.

## Not planned

- Full node-graph camera rig editor.
- Per-camera `blend_in` / `blend_out` or pair blend matrices — transitions are specified on the switch (`vcam_set` / `ClipCamera`) or via the feed default.
- Dolly / spline track component until a spline plugin exists (use Sequencer tracks in the meantime).
