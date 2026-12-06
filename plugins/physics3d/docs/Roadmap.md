---
title: "Roadmap"
description: "What the physics3d plugin does not do yet"
weight: 900
tags: ["physics3d", "roadmap"]
---

What the physics3d plugin does not do yet. How it works is in [Bodies](concepts/Bodies.md).

## Next

- **Slider, ball and wheel joints**, and an event when a joint breaks.
- **Buoyancy**: an area that floats bodies.
- **Faster hull computing.** A mesh that is not closed is slow: the DamagedHelmet takes about 2 minutes for 8 hulls at the default remesh resolution. Settings worth trying for speed, and a decimation setting for the source mesh.

## Open

- CoACD reports stages, not a fraction, so the status bar shows the stage and the elapsed time instead of a progress bar.
- After a body is built, moving or scaling a child collider does not rebuild its shape.
- At runtime, edits of collider fields other than `layers` and the overrides do not reach the live shape. `body_of` gives the box3d body to change directly.
