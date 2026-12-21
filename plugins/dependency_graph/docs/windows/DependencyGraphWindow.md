---
title: "Dependency Graph"
description: "Focused Used-by / Selected / Uses graph and 3-column list view for plugins, build reports, report diffs, and asset references"
weight: 10
tags: ["dependency_graph", "editor", "windows"]
---

Opens from **Window → General → Dependency Graph** (or via **Show Dependencies** in the Project window, **Show Dependency Graph** in `mh_plugin.json`, or **Inspect Graph** in **Build Profiles**).

## Tabs

- **Plugin** — Reads `inspector.plugin_deps` (including project-local packages such as `app`) for one selected plugin. Distinguishes `compile` (solid), `content` via GUIDs (dashed), and `tests` (muted, toggleable) edges. Supports depth cap, hiding `engine`, transitive reduction (**Minimal**), and text filtering without reshuffling node positions.
- **Build Report** — Discovers and loads `builds/*_report.json` via `builder.report_read`. Shows the rooted included-plugin graph with packed asset size badges and inclusion reasons; clicking a plugin filters the bottom detail pane to that plugin's exported files sorted by size.
- **Report Diff** — Compares two `*_report.json` files side by side, listing added/removed plugins and byte deltas for totals, `.wasm`, `.data`, and individual packed files.
- **Asset** — Scans forward (*Uses*) and reverse (*Used by*) asset GUID references asynchronously in the background across `.scene`, prefabs, `.mat`, `.shadergraph`, textures, audio, and `.buildprofile` files. Highlights missing/broken GUID references in red, handles cycles cleanly (showing mutual references in both columns and true BFS hop distance `L<n>` badges), and pings assets in the Project window on double-click.

## Views & navigation

- **Graph view** — Three-zone auto-laid-out DAG on `node_canvas`: *Used by* on the left, *Selected* in the center, *Uses* on the right. Hovering a node highlights its connected neighborhood; clicking a neighbor re-centers on it.
- **Columns view** — 3-column Miller list view (*Used by* | *Selected* | *Uses*) for quickly scanning larger fan-in/fan-out sets.
- **Detail pane** — Resizable bottom pane showing edge/inclusion reasons, packed asset tables, or diff rows.
