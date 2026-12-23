---
title: "NavAgent"
description: "Path-following agent with swappable NavMover union and ORCA local avoidance"
tags: ["navigation", "component", "NavAgent", "NavMover"]
---

`NavAgent` queries a `NavSurface`, tracks waypoints and off-mesh links, computes `desired_velocity` (with optional ORCA local avoidance), and drives movement through its `mover` union.

## Movement (`NavMover` union)

- **`NavMover_Steer`** *(default)*: smooth acceleration, destination auto-braking, corner slowdown (`corner_slowdown`), lateral turn grip (`turn_grip`), waypoint look-ahead (`pick_next_distance`, `0` = automatic), and optional Transform rotation (`update_rotation`, `angular_speed_deg`).
- **`NavMover_Exact`**: follows path segments at exact `speed` with zero acceleration drift or corner overshoot (ideal for grid, RTS, or tower-defense units).
- **`NavMover_Manual`**: computes `path`, `next_waypoint`, and avoidance-adjusted `desired_velocity` without moving the Transform, letting your own physics or character controller drive motion.

## Local avoidance & pathfinding

- `radius`, `avoidance`, `avoidance_horizon`: enables ORCA reciprocal collision avoidance against nearby `NavAgent`s and non-carved `NavObstacle`s.
- `simplify_path`, `smooth_path`: per-agent path modifier toggles.
- `repath_interval`: seconds between automatic periodic repaths (`0` disables).
- `show_gizmos`: `Always`, `Selected` *(default)*, or `None` for the Scene path and radius visualization.

## Runtime API

- `nav_agent_set_destination(a, target) -> bool`
- `nav_agent_repath(a) -> Path_Status`
- `nav_agent_stop(a)`
- `nav_agent_has_path(a) -> bool`
- `nav_agent_remaining_distance(a) -> f32`
- `nav_agent_set_tag_walkable(a, tag, walkable)`
- `nav_agent_set_tag_penalty(a, tag, penalty)`
