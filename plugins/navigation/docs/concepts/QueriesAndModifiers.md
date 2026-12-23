---
title: "Queries and modifiers"
description: "32-tag area filters, stateless graph queries, placement checks, and path modifiers"
tags: ["navigation", "queries", "modifiers", "tags"]
---

## Area tags and penalties

Every walkable node/polygon carries a `tag` in `0..31` (default `0`). `Path_Filter` controls per-agent or per-query traversal:

- `tag_mask: u32`: bitmask of allowed tags (`0` defaults to all tags allowed).
- `tag_penalties: [32]f32`: extra cost multiplier per tag (`0` = normal cost, `4.0` = `5x` traversal cost).

Use `nav_agent_set_tag_walkable(agent, tag, walkable)` and `nav_agent_set_tag_penalty(agent, tag, penalty)` to configure an agent at runtime.

## Stateless queries

All queries work identically on baked `Grid`, `Recast`, and `Point` surfaces:

- `nav_surface_sample_point(s, pos, max_dist, filter) -> (snapped, ok)`: snaps a world point to the nearest walkable position.
- `nav_surface_is_path_possible(s, start, end, filter) -> bool`: fast reachability check between two points.
- `nav_surface_find_multi_target(s, start, targets, out, filter) -> (best_idx, status)`: shortest path to the closest of `N` candidate targets.
- `nav_surface_find_reachable(s, start, max_cost, out_points, filter) -> int`: bounded Dijkstra flood returning all reachable positions within `max_cost` (useful for tactical movement ranges).
- `nav_surface_find_flee_path(s, start, threat, aim_distance, out, filter) -> Path_Status`: path moving away from `threat`.
- `nav_surface_find_random_path(s, start, target_distance, out, seed, filter) -> Path_Status`: deterministic random patrol point around `target_distance`.
- `nav_surface_would_block_path(s, box_bmin, box_bmax, pairs, filter) -> bool`: non-destructively tests whether placing a blocker box would disconnect any `(start, end)` pair (tower-defense / building placement validation).

## Path modifiers

Built-in modifiers run after A* on `Grid` (and smoothing on `Point`):

- **Raycast Simplify**: collapses collinear and unobstructed grid segments into straight lines.
- **Smooth**: Chaikin corner subdivision for curved paths.

Custom modifiers can be added anywhere with `@(nav_path_modifier={order=N})` on a `proc(res: ^Path_Result)`.
