---
title: "Roadmap"
description: "What the physics3d plugin does not do yet"
weight: 900
tags: ["physics3d", "roadmap"]
---

What the physics3d plugin does not do yet. How it works is in [Bodies](concepts/Bodies.md).

## Next

- **An event when a joint breaks.** Game code sees a break only as the component's `enabled` turning off.
- **Faster hull computing.** A mesh that is not closed is slow: the DamagedHelmet takes about 2 minutes for 8 hulls at the default remesh resolution. Settings worth trying for speed, and a decimation setting for the source mesh.

## Open

- CoACD reports stages, not a fraction, so the status bar shows the stage and the elapsed time instead of a progress bar.
