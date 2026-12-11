---
title: "Hull files"
description: "Models whose every mesh is one convex hull, computed by CoACD in the editor or made by hand, so a Rigidbody can carry a concave mesh"
weight: 30
tags: ["physics3d", "assets"]
---

A hull file is an ordinary model, a `.glb` whose every mesh is one convex hull. Together the hulls follow a concave mesh, so a [Rigidbody](../components/Rigidbody.md) can carry it through a convex [MeshCollider](../components/MeshCollider.md) that picks the file in Hulls.

## Making one

- **Compute.** A convex MeshCollider's Hulls list offers Compute. It asks for the settings below and runs CoACD on the collider's mesh. The file is written beside the model as `<model>_hulls.glb`, with the part's name for a part and a number when the name is taken, and the collider picks it once it is made.
- **By hand.** Any model works: one mesh per hull, in the space of the collider's mesh. Drop it on the Hulls row, or pick it with Pick a mesh in the Hulls list. Each mesh's node transform is not applied, so apply the transforms before export.
- **One part.** A single part of any model, picked or dropped the same way, is one hull, such as a low-poly collision mesh beside the visible one.

| Setting | Default | What it does |
|---|---|---|
| Max Hulls | 8 | The most hulls to split the mesh into, 2 to 256. |
| Concavity | 0.05 | How far a hull may stray from the surface before it is cut, as a fraction of the mesh's size. |
| Remesh Resolution | 50 | The grid a mesh that is not closed is first rebuilt on, in cells along its longest side, 20 to 100. |

Each hull is written as box3d builds it, 44 points at most, every face a flat polygon, so the file shows exactly what collides. A hull with every point on one plane builds no hull and is left out.

## What the file records

The hull file's `.meta` keeps what it was computed from under the key `convex_hulls`: the mesh, the settings and a hash of the mesh as its model's file stores it, its import scale and the settings.

- The file's inspector shows the source mesh (click it to find it in the Project window), the number of hulls and the settings, with Recompute.
- The file is stale when its mesh or the mesh's import changed since. The inspectors say so, with Recompute.
- Recompute writes the same file, so it keeps its guid and every collider that picks it takes the new hulls. Changed settings apply on Recompute.
- The source model's inspector lists its hull files. The editor reads every model's `.meta` once, at the first lookup, and after that only the `.meta` of a model that changes, arrives or goes.

## Computing

- CoACD runs in a separate process, as many at once as the Physics 3D settings' `decompositions_at_once`.
- The status bar shows each running job, its stage and the elapsed time, with a Cancel button. The collider's row and the file's inspector show a queued, running, failed or cancelled job, with Cancel or Dismiss.
- A closed mesh takes under a second. A mesh that is not closed, as most game meshes are, is first rebuilt as a closed surface on the Remesh Resolution grid, and that sets most of the time. The DamagedHelmet, 8 hulls: 105 s at 50, 90 s at 40, 62 s at 30, 33 s at 20, every resolution covering 99.4% or more of its vertices, the coarser grids giving hulls up to 16% larger by volume. 44 hulls at 20: 37 s.

## CoACD

CoACD (MIT) is the command line tool the editor runs to compute hull files. Only computing needs it: the editor builds and runs without it, a clone reads the committed hull files without it, and a game never needs it.

- `make setup COACD=1` (`mh setup --coacd`) builds it with cmake into `plugins/physics3d/external/bin`. Plain `make setup` skips it.
- The source is the git submodule `plugins/physics3d/external/CoACD`. A clone without it fetches it with `git submodule update --init plugins/physics3d/external/CoACD`.
- The build downloads its dependencies (OpenVDB, TBB, Boost, zlib, spdlog), about 1 GB, and takes a few minutes. It happens once per machine: the tool is kept in the machine's engine store, every engine folder links it, and the build tree is removed once the tool is built ([Projects](/docs/core/Projects.md), External dependencies). On Windows it also needs the MSVC C++ build tools.
- Without it, Compute and Recompute open a dialog that says how to build it, with Copy Command, which copies `make setup COACD=1`.
- The environment variable `MH_COACD` names another tool for the editor's jobs. Scenarios set it to a missing path to see the editor without CoACD.
- Tests that need it skip without it.

## In the game

A hull file is a model like any other: an export ships it when a scene names it, and a game reads it with no CoACD.

A collider names a whole hull file with local id -1 in `hulls` (`physics3d.HULL_FILE`), and one part of a model with the part's id. The Hulls row writes it. The export ships every mesh of a file named with -1, since the collider reads them all. A generator or a test that fills `hulls` itself writes `HULL_FILE` too: a guid with local id 0 loads no hulls.
