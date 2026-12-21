---
title: "dependency_graph"
description: "Editor-only focused dependency viewer for plugins, build reports, report diffs, and asset references"
tags: ["dependency_graph", "editor", "plugin"]
---

The `dependency_graph` plugin is an editor-only plugin that shows one focused **Used by ← Selected → Uses** view for **plugins**, **build reports**, **report diffs**, and **asset references**.

Because all UI and graph code lives under `editor/`, the plugin adds **0 bytes** to game and web builds.

## What it adds

**Windows**

- [Dependency Graph](windows/DependencyGraphWindow.md): `Window/General/Dependency Graph`, with Graph and 3-column Miller list views across four tabs (Plugin, Build Report, Report Diff, Asset).

[TODO](TODO.md): what is not planned.

## What it needs

- No runtime plugin dependencies (editor-only; reads `inspector.plugin_deps`, `builder.report_read`, and the editor's AssetDB).

## Quick start

1. Open **Window → General → Dependency Graph**, or jump directly from:
   - **Show Dependencies** in the Project window context menu (on a plugin folder / `mh_plugin.json`, `.buildprofile`, or any asset).
   - **Show Dependency Graph** in a `mh_plugin.json` inspector.
   - **Inspect Graph** in the **Build Profiles** window.
2. Pick a tab (**Plugin**, **Build Report**, **Report Diff**, or **Asset**).
3. Switch between **Graph** (layered DAG on `node_canvas`) and **Columns** (3-column Miller list view) from the toolbar.
4. Click any neighbor node to re-center the view on it and walk transitive chains.

## Extending

The plugin declares no attributes. Core editor panels jump into it through `inspector.register_dependency_graph_opener`.

## Limits

- Read-only: dependencies are not edited by dragging or cutting wires (`mh_plugin.json` `dependencies` stays synced by prebuild, and asset references are edited in inspectors).
- Always focuses one target (no unfiltered whole-repo graph).

## Reference

- [API reference](/docs/reference/packages/dependency_graph/_index.md) for the `dependency_graph` packages.
