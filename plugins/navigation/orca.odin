package navigation

// Pure-Odin 2D ORCA (Optimal Reciprocal Collision Avoidance, van den Berg et al.)
// local avoidance solver. Computes a collision-free 2D velocity closest to an
// agent's `pref_velocity` subject to `|v| <= max_speed` and reciprocal half-plane
// constraints from nearby agents.

import "core:math"
import "core:math/linalg"

ORCA_EPS :: f32(1e-5)

ORCA_Line :: struct {
	point:     [2]f32,
	direction: [2]f32, // unit vector; feasible region lies to the LEFT of `direction`
}

ORCA_Agent :: struct {
	position:      [2]f32,
	velocity:      [2]f32,
	pref_velocity: [2]f32,
	radius:        f32,
	max_speed:     f32,
	time_horizon:  f32,
}

@(private = "file")
_det2 :: proc(a, b: [2]f32) -> f32 {
	return a.x * b.y - a.y * b.x
}

@(private = "file")
_linear_program_1 :: proc(
	lines: []ORCA_Line,
	line_no: int,
	radius: f32,
	opt_vel: [2]f32,
	direction_opt: bool,
	result: ^[2]f32,
) -> bool {
	line := lines[line_no]
	dot_prod := linalg.dot(line.point, line.direction)
	discriminant := dot_prod * dot_prod + radius * radius - linalg.dot(line.point, line.point)
	if discriminant < 0 do return false

	sqrt_disc := math.sqrt(discriminant)
	t_left := -dot_prod - sqrt_disc
	t_right := -dot_prod + sqrt_disc

	for i in 0 ..< line_no {
		denom := _det2(line.direction, lines[i].direction)
		numer := _det2(lines[i].direction, line.point - lines[i].point)
		if abs(denom) <= ORCA_EPS {
			if numer < 0 do return false
			continue
		}
		t := numer / denom
		if denom >= 0 {
			t_right = min(t_right, t)
		} else {
			t_left = max(t_left, t)
		}
		if t_left > t_right do return false
	}

	if direction_opt {
		if linalg.dot(opt_vel, line.direction) > 0 {
			result^ = line.point + t_right * line.direction
		} else {
			result^ = line.point + t_left * line.direction
		}
	} else {
		t := linalg.dot(line.direction, opt_vel - line.point)
		if t < t_left {
			result^ = line.point + t_left * line.direction
		} else if t > t_right {
			result^ = line.point + t_right * line.direction
		} else {
			result^ = line.point + t * line.direction
		}
	}
	return true
}

@(private = "file")
_linear_program_2 :: proc(
	lines: []ORCA_Line,
	radius: f32,
	opt_vel: [2]f32,
	direction_opt: bool,
	result: ^[2]f32,
) -> int {
	if direction_opt {
		result^ = opt_vel * radius
	} else if linalg.dot(opt_vel, opt_vel) > radius * radius {
		result^ = linalg.normalize(opt_vel) * radius
	} else {
		result^ = opt_vel
	}

	for i in 0 ..< len(lines) {
		if _det2(lines[i].direction, lines[i].point - result^) > 0 {
			temp_result := result^
			if !_linear_program_1(lines, i, radius, opt_vel, direction_opt, result) {
				result^ = temp_result
				return i
			}
		}
	}
	return len(lines)
}

@(private = "file")
_linear_program_3 :: proc(
	lines: []ORCA_Line,
	begin_line: int,
	radius: f32,
	result: ^[2]f32,
) {
	distance := f32(0)
	proj_lines := make([dynamic]ORCA_Line, 0, len(lines), context.temp_allocator)

	for i := begin_line; i < len(lines); i += 1 {
		if _det2(lines[i].direction, lines[i].point - result^) > distance {
			clear(&proj_lines)
			for j in 0 ..< i {
				line: ORCA_Line
				det := _det2(lines[i].direction, lines[j].direction)
				if abs(det) <= ORCA_EPS {
					if linalg.dot(lines[i].direction, lines[j].direction) > 0 {
						continue
					}
					line.point = 0.5 * (lines[i].point + lines[j].point)
				} else {
					line.point = lines[i].point + (_det2(lines[j].direction, lines[i].point - lines[j].point) / det) * lines[i].direction
				}
				diff := lines[j].direction - lines[i].direction
				dlen := linalg.length(diff)
				if dlen <= ORCA_EPS do continue
				line.direction = diff / dlen
				append(&proj_lines, line)
			}

			temp_result := result^
			if _linear_program_2(proj_lines[:], radius, {-lines[i].direction.y, lines[i].direction.x}, true, result) < len(proj_lines) {
				result^ = temp_result
			}
			distance = _det2(lines[i].direction, lines[i].point - result^)
		}
	}
}

// Computes a collision-free 2D velocity for `agent` given nearby `neighbors`.
orca_compute_velocity :: proc(agent: ORCA_Agent, neighbors: []ORCA_Agent, dt: f32) -> [2]f32 {
	if agent.max_speed <= 0 do return {}
	if len(neighbors) == 0 {
		if linalg.dot(agent.pref_velocity, agent.pref_velocity) > agent.max_speed * agent.max_speed {
			return linalg.normalize(agent.pref_velocity) * agent.max_speed
		}
		return agent.pref_velocity
	}

	inv_tau := 1.0 / max(agent.time_horizon, f32(0.1))
	inv_dt := 1.0 / max(dt, f32(1e-3))

	lines := make([dynamic]ORCA_Line, 0, len(neighbors), context.temp_allocator)

	for nb in neighbors {
		rel_pos := nb.position - agent.position
		rel_vel := agent.velocity - nb.velocity
		dist_sq := linalg.dot(rel_pos, rel_pos)
		comb_r := max(agent.radius + nb.radius, f32(0.05))
		comb_r_sq := comb_r * comb_r

		line: ORCA_Line
		u: [2]f32

		if dist_sq > comb_r_sq {
			w := rel_vel - inv_tau * rel_pos
			w_len_sq := linalg.dot(w, w)
			dot_prod := linalg.dot(w, rel_pos)

			if dot_prod < 0 && dot_prod * dot_prod > comb_r_sq * w_len_sq {
				// Project on cut-off circle.
				w_len := math.sqrt(w_len_sq)
				if w_len <= ORCA_EPS do continue
				unit_w := w / w_len
				line.direction = {unit_w.y, -unit_w.x}
				u = (comb_r * inv_tau - w_len) * unit_w
			} else {
				// Project on legs.
				leg := math.sqrt(max(dist_sq - comb_r_sq, f32(0)))
				if _det2(rel_pos, w) > 0 {
					line.direction = [2]f32{
						rel_pos.x * leg - rel_pos.y * comb_r,
						rel_pos.x * comb_r + rel_pos.y * leg,
					} / dist_sq
				} else {
					line.direction = -[2]f32{
						rel_pos.x * leg + rel_pos.y * comb_r,
						-rel_pos.x * comb_r + rel_pos.y * leg,
					} / dist_sq
				}
				dot_prod2 := linalg.dot(rel_vel, line.direction)
				u = dot_prod2 * line.direction - rel_vel
			}
		} else {
			// Already overlapping: resolve collision within one step `dt`.
			w := rel_vel - inv_dt * rel_pos
			w_len := linalg.length(w)
			if w_len > ORCA_EPS {
				unit_w := w / w_len
				line.direction = {unit_w.y, -unit_w.x}
				u = (comb_r * inv_dt - w_len) * unit_w
			} else {
				// Coincident positions: deterministic separation direction.
				dir := [2]f32{1, 0}
				if dist_sq > 1e-10 {
					dir = -linalg.normalize(rel_pos)
				}
				line.direction = {dir.y, -dir.x}
				u = (comb_r * inv_dt) * dir
			}
		}

		line.point = agent.velocity + 0.5 * u
		append(&lines, line)
	}

	// Tiny right-hand tie-breaker prevents exact head-on / rotational-symmetry deadlocks.
	pref_vel := agent.pref_velocity
	if linalg.dot(pref_vel, pref_vel) > ORCA_EPS {
		pref_vel += [2]f32{pref_vel.y, -pref_vel.x} * 0.02
	}

	result: [2]f32
	line_fail := _linear_program_2(lines[:], agent.max_speed, pref_vel, false, &result)
	if line_fail < len(lines) {
		_linear_program_3(lines[:], line_fail, agent.max_speed, &result)
	}
	return result
}
