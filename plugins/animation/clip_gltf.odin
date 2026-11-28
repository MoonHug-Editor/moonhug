package animation

// glTF animation → AnimationClip conversion, used by the mesh importer's
// clip bake and by the editor's "Assets/Extract Assets". Lives beside the
// clip format so it is testable without the editor.

import cgltf "vendor:cgltf"
import "moonhug:packages/engine"
import "core:math/linalg"
import "core:slice"
import "core:strings"

// AnimationClip (temp-allocated) from a glTF animation: every TRS channel
// becomes an Animation_Channel. Per sampler:
//   - LINEAR: Linear keys (no `modes`)
//   - STEP: `step` set
//   - CUBICSPLINE: each [in-tangent, value, out-tangent] triplet becomes a
//     Free key with those tangents. glTF tangents are already in value units
//     per second, so the clip plays the exact curve. Rotation rows keep the
//     tangents but slerp
// Morph-weight channels are skipped (no morph targets in the renderer).
//
// What a row is named, and what happens to its keys, follows the model's
// skeleton (engine.gltf_skeleton), `skel`, worked out here when not given:
//   - a node that is a bone: the row is the bone's name, the name it has in
//     the skeleton, after ANIMATION_BONE_MARK. So a clip plays on any
//     skeleton whose bones have these names, whatever nodes the file had
//     above them, and an object of the same name is another row
//   - a topmost bone: its keys are given under the model's root, the nodes
//     above it folded in, as its rest pose is. When the clip animates one of
//     those nodes, the bone's position and rotation are sampled with that
//     motion in them, 30 times a second and at every key
//   - a bone under another: its position keys take the uniform scale above
//     the bones and the import scale, as its rest position does
//   - any other node: the row is the name path of the object the scene
//     built from the model has for it, and its position keys take the
//     import scale
//
// A row that never changes is not kept as the file has it, a key on every
// frame an exporter sampled:
//   - a row that holds its bone or object at the rest pose for the whole clip
//     is left out, unless `keep_rest_rows`: the bone rests there with no row
//   - any other row that never changes keeps one key
animation_clip_from_gltf :: proc(data: ^cgltf.data, an: ^cgltf.animation, skel: ^engine.Gltf_Skeleton = nil, keep_rest_rows := false) -> (clip: AnimationClip, ok: bool) {
	skel := skel
	own: engine.Gltf_Skeleton
	if skel == nil {
		own, _ = engine.gltf_skeleton(data) or_return
		skel = &own
	}
	clip.wrap = .Once // the imported-clip default (loop is a play-time choice)
	clip.channels = make([dynamic]Animation_Channel, context.temp_allocator)
	// Topmost bones a node above which this clip animates: sampled below.
	resampled := make(map[^cgltf.node]bool, context.temp_allocator)
	for &ch in an.channels {
		if ch.target_node == nil do continue
		ni := cgltf.node_index(data, ch.target_node)
		if !skel.above[ni] do continue
		#partial switch ch.target_path {
		case .translation, .rotation, .scale: _gltf_tops_under(data, skel, ch.target_node, &resampled)
		}
	}

	for &ch in an.channels {
		if ch.target_node == nil || ch.sampler == nil do continue
		if ch.sampler.input == nil || ch.sampler.output == nil do continue
		path: Animation_Path
		comp: uint
		#partial switch ch.target_path {
		case .translation: path = .Position; comp = 3
		case .rotation:    path = .Rotation; comp = 4
		case .scale:       path = .Scale;    comp = 3
		case: continue
		}
		node := ch.target_node
		ni := cgltf.node_index(data, node)
		is_bone := skel.bone_of_node[ni] >= 0
		// A node above the bones that is no object has no row of its own:
		// its motion is in the bones under it.
		if skel.dropped[ni] do continue
		// Sampled below, with what is above the bone in it.
		if is_bone && node in resampled && path != .Scale do continue

		count := ch.sampler.input.count
		if count == 0 || ch.sampler.output.count == 0 do continue
		times := make([dynamic]f32, count, context.temp_allocator)
		if cgltf.accessor_unpack_floats(ch.sampler.input, raw_data(times), count) < count do continue

		// CUBICSPLINE outputs 3 elements per key; the value is the middle one.
		stride, offset := 1, 0
		if ch.sampler.interpolation == .cubic_spline {
			stride, offset = 3, 1
		}
		out_count := ch.sampler.output.count
		if out_count < count * uint(stride) do continue
		raw := make([]f32, out_count * comp, context.temp_allocator)
		if cgltf.accessor_unpack_floats(ch.sampler.output, raw_data(raw), out_count * comp) < out_count * comp do continue

		lanes :: proc(raw: []f32, element, comp: int) -> (v: [4]f32) {
			for c in 0 ..< comp do v[c] = raw[element * comp + c]
			return
		}
		values := make([dynamic][4]f32, count, context.temp_allocator)
		for k in 0 ..< int(count) do values[k] = lanes(raw, k * stride + offset, int(comp))
		// CUBICSPLINE position and scale keys become Free keys with the glTF
		// tangents. A rotation row slerps and never reads tangents, so a
		// CUBICSPLINE rotation keeps only its values and slerps between them.
		modes: [dynamic]Key_Mode
		tangents: [dynamic][2][4]f32
		if ch.sampler.interpolation == .cubic_spline && path != .Rotation {
			modes = make([dynamic]Key_Mode, count, context.temp_allocator)
			tangents = make([dynamic][2][4]f32, count, context.temp_allocator)
			for k in 0 ..< int(count) {
				modes[k] = .Free
				tangents[k] = {lanes(raw, k * 3, int(comp)), lanes(raw, k * 3 + 2, int(comp))}
			}
		}

		// The keys in the space the skeleton and the scene's objects use.
		target: string
		if is_bone {
			target = animation_bone_target(engine.gltf_bone_name(skel, data, node))
			if engine.gltf_bone_is_top(skel, data, node) {
				fold := skel.fold[ni]
				#partial switch path {
				case .Position:
					for &v in values do v.xyz = _gltf_fold_point(fold, v.xyz, skel.scale)
					for &t in tangents do for &side in t do side.xyz = linalg.quaternion128_mul_vector3(fold.rotation, side.xyz * fold.scale) * skel.scale
				case .Rotation:
					for &v in values do v = engine.quat_from_native(fold.rotation * engine.quat_to_native(v))
				}
			} else if path == .Position {
				factor := skel.spread[ni] * skel.scale
				for &v in values do v.xyz *= factor
				for &t in tangents do for &side in t do side.xyz *= factor
			}
		} else {
			target = _gltf_object_path(data, skel, node)
			// An object under a bone carries the uniform scale that is above
			// the bones, as the scene built from the model gives it.
			spread: f32 = 1
			if node.parent != nil && skel.bone_of_node[cgltf.node_index(data, node.parent)] >= 0 {
				spread = skel.spread[cgltf.node_index(data, node.parent)]
			}
			factor := path == .Position ? spread * skel.scale : path == .Scale ? spread : 1
			if factor != 1 {
				for &v in values do v.xyz *= factor
				for &t in tangents do for &side in t do side.xyz *= factor
			}
		}

		for tm in times do clip.length = max(clip.length, tm)
		// A row that never changes: none when it is the rest pose, else one key.
		still := len(tangents) == 0
		// Within what an exporter's rounding leaves: a millionth of a unit, a
		// thousandth of a degree.
		for v in values[1:] do if still && !animation_values_near(path, v, values[0], path == .Rotation ? 0.001 : 1e-6) do still = false
		if still {
			if !keep_rest_rows {
				rest := _gltf_rest_value(data, skel, node, path)
				if animation_values_near(path, values[0], rest, path == .Rotation ? 0.01 : 1e-5) do continue
			}
			resize(&times, 1)
			resize(&values, 1)
			times[0] = 0
			if modes != nil do resize(&modes, 1)
		}
		append(&clip.channels, Animation_Channel{
			target   = target,
			path     = path,
			step     = ch.sampler.interpolation == .step,
			times    = times,
			values   = values,
			modes    = modes,
			tangents = tangents,
		})
	}
	for top in resampled do _gltf_resample_top(data, an, skel, top, &clip)
	// A clip whose every row rests is still a clip: it has its length.
	return clip, len(clip.channels) > 0 || clip.length > 0
}

// What a row of `node` holds at rest, in the space its keys are given in: a
// bone's rest pose in the skeleton, an object's transform as the scene built
// from the model has it.
@(private = "file")
_gltf_rest_value :: proc(data: ^cgltf.data, skel: ^engine.Gltf_Skeleton, node: ^cgltf.node, path: Animation_Path) -> (v: [4]f32) {
	ni := cgltf.node_index(data, node)
	pos, scl: [3]f32
	rot: [4]f32
	if b := skel.bone_of_node[ni]; b >= 0 {
		pos, rot, scl = skel.bones[b].position, skel.bones[b].rotation, skel.bones[b].scale
	} else {
		trs := engine.gltf_node_trs(node)
		spread: f32 = 1
		if node.parent != nil && skel.bone_of_node[cgltf.node_index(data, node.parent)] >= 0 {
			spread = skel.spread[cgltf.node_index(data, node.parent)]
		}
		pos, rot, scl = trs.position * spread * skel.scale, trs.rotation, trs.scale * spread
	}
	#partial switch path {
	case .Position: v.xyz = pos
	case .Rotation: v = rot
	case .Scale:    v.xyz = scl
	}
	return
}

// A point under a topmost bone's parent node, under the model's root.
@(private = "file")
_gltf_fold_point :: proc(fold: engine.Gltf_Fold, p: [3]f32, scale: f32) -> [3]f32 {
	return (fold.position + linalg.quaternion128_mul_vector3(fold.rotation, p * fold.scale)) * scale
}

// The topmost bones under `node`, a node above the bones.
@(private = "file")
_gltf_tops_under :: proc(data: ^cgltf.data, skel: ^engine.Gltf_Skeleton, node: ^cgltf.node, out: ^map[^cgltf.node]bool) {
	for child in node.children {
		ci := cgltf.node_index(data, child)
		if skel.bone_of_node[ci] >= 0 {
			out[child] = true
		} else if skel.above[ci] {
			_gltf_tops_under(data, skel, child, out)
		}
	}
}

// The name path of the object the scene built from the model has for a node
// that is no bone: its own name after those of the objects above it. A node
// above it that is no object is left out, and a path starts over under a
// bone, since an object under a bone hangs under the model's root.
@(private = "file")
_gltf_object_path :: proc(data: ^cgltf.data, skel: ^engine.Gltf_Skeleton, node: ^cgltf.node) -> string {
	parts := make([dynamic]string, context.temp_allocator)
	for n := node; n != nil; n = n.parent {
		ni := cgltf.node_index(data, n)
		if skel.bone_of_node[ni] >= 0 do break
		if skel.dropped[ni] do continue
		inject_at(&parts, 0, engine.gltf_node_name(data, n))
	}
	return strings.join(parts[:], "/", context.temp_allocator)
}

// A node's own position, rotation and scale at `time` in animation `an`:
// its rest values, each replaced by its channel's value when it has one.
@(private = "file")
_gltf_node_trs_at :: proc(an: ^cgltf.animation, node: ^cgltf.node, time: f32) -> engine.Transform_World {
	trs := engine.gltf_node_trs(node)
	for &ch in an.channels {
		if ch.target_node != node || ch.sampler == nil || ch.sampler.input == nil || ch.sampler.output == nil do continue
		#partial switch ch.target_path {
		case .translation: trs.position = _gltf_sample(ch.sampler, time, 3, false).xyz
		case .rotation:    trs.rotation = _gltf_sample(ch.sampler, time, 4, true)
		case .scale:       trs.scale = _gltf_sample(ch.sampler, time, 3, false).xyz
		}
	}
	return trs
}

// A sampler's value at `time`, as the glTF rules give it: held outside the
// keys, stepped, lerped or on the cubic spline between them. A rotation is
// normalized and takes the short way.
@(private = "file")
_gltf_sample :: proc(sampler: ^cgltf.animation_sampler, time: f32, comp: uint, rotation: bool) -> (v: [4]f32) {
	count := sampler.input.count
	cubic := sampler.interpolation == .cubic_spline
	read :: proc(sampler: ^cgltf.animation_sampler, element: uint, comp: uint) -> (v: [4]f32) {
		_ = cgltf.accessor_read_float(sampler.output, element, &v[0], comp)
		return
	}
	value :: proc(sampler: ^cgltf.animation_sampler, key: uint, comp: uint, cubic: bool) -> [4]f32 {
		return read(sampler, cubic ? key * 3 + 1 : key, comp)
	}
	key_time :: proc(sampler: ^cgltf.animation_sampler, key: uint) -> (t: f32) {
		_ = cgltf.accessor_read_float(sampler.input, key, &t, 1)
		return
	}
	if count == 0 do return
	last := count - 1
	if time <= key_time(sampler, 0) || count == 1 {
		v = value(sampler, 0, comp, cubic)
	} else if time >= key_time(sampler, last) {
		v = value(sampler, last, comp, cubic)
	} else {
		k: uint = 0
		for k + 1 < last && key_time(sampler, k + 1) <= time do k += 1
		t0, t1 := key_time(sampler, k), key_time(sampler, k + 1)
		a, b := value(sampler, k, comp, cubic), value(sampler, k + 1, comp, cubic)
		dt := t1 - t0
		u := dt > 0 ? (time - t0) / dt : 0
		if rotation && linalg.dot(a, b) < 0 do b = -b
		#partial switch sampler.interpolation {
		case .step:
			v = a
		case .cubic_spline:
			out_tangent := read(sampler, k * 3 + 2, comp)
			in_tangent := read(sampler, (k + 1) * 3, comp)
			u2, u3 := u * u, u * u * u
			v = (2 * u3 - 3 * u2 + 1) * a + (u3 - 2 * u2 + u) * dt * out_tangent + (-2 * u3 + 3 * u2) * b + (u3 - u2) * dt * in_tangent
		case:
			if rotation {
				// glTF turns a rotation along the arc between two keys.
				v = engine.quat_from_native(linalg.quaternion_slerp(engine.quat_to_native(a), engine.quat_to_native(b), u))
			} else {
				v = a + (b - a) * u
			}
		}
	}
	if rotation {
		if l := linalg.length(v); l > 1e-6 do v /= l
	}
	return
}

// The position and rotation rows of a topmost bone whose nodes above are
// animated in this clip: the bone under the model's root at every sampled
// time, with what is above it at that time folded in.
@(private = "file")
_gltf_resample_top :: proc(data: ^cgltf.data, an: ^cgltf.animation, skel: ^engine.Gltf_Skeleton, top: ^cgltf.node, clip: ^AnimationClip) {
	RATE :: 30
	// The times: every key of the bone and of the nodes above it, and a
	// steady rate between the first and the last, since a turn above the bone
	// makes its path a curve between two keys.
	times := make([dynamic]f32, context.temp_allocator)
	last: f32
	for &ch in an.channels {
		if ch.target_node == nil || ch.sampler == nil || ch.sampler.input == nil do continue
		concerns := ch.target_node == top
		for at := top.parent; at != nil && !concerns; at = at.parent do concerns = ch.target_node == at
		if !concerns do continue
		for k in 0 ..< ch.sampler.input.count {
			t: f32
			_ = cgltf.accessor_read_float(ch.sampler.input, k, &t, 1)
			append(&times, t)
			last = max(last, t)
		}
	}
	for i := 0; f32(i) / RATE < last; i += 1 do append(&times, f32(i) / RATE)
	append(&times, last)
	slice.sort(times[:])
	unique := make([dynamic]f32, 0, len(times), context.temp_allocator)
	for t in times do if len(unique) == 0 || t - unique[len(unique) - 1] > 1e-5 do append(&unique, t)

	positions := make([dynamic][4]f32, len(unique), context.temp_allocator)
	rotations := make([dynamic][4]f32, len(unique), context.temp_allocator)
	for time, i in unique {
		above := linalg.MATRIX4F32_IDENTITY
		chain := make([dynamic]^cgltf.node, context.temp_allocator)
		for at := top.parent; at != nil; at = at.parent do inject_at(&chain, 0, at)
		for at in chain {
			trs := _gltf_node_trs_at(an, at, time)
			above = above * engine.trs_matrix(trs.position, trs.rotation, trs.scale)
		}
		held, _ := engine.trs_from_matrix(above)
		fold := engine.Gltf_Fold{held.position, engine.quat_to_native(held.rotation), (abs(held.scale.x) + abs(held.scale.y) + abs(held.scale.z)) / 3}
		own := _gltf_node_trs_at(an, top, time)
		positions[i].xyz = _gltf_fold_point(fold, own.position, skel.scale)
		rot := engine.quat_from_native(linalg.quaternion_normalize(fold.rotation * engine.quat_to_native(own.rotation)))
		// The short way from the key before.
		if i > 0 && linalg.dot(rotations[i - 1], rot) < 0 do rot = -rot
		rotations[i] = rot
	}
	name := animation_bone_target(engine.gltf_bone_name(skel, data, top))
	position_times := make([dynamic]f32, len(unique), context.temp_allocator)
	copy(position_times[:], unique[:])
	append(&clip.channels, Animation_Channel{target = name, path = .Position, times = position_times, values = positions})
	append(&clip.channels, Animation_Channel{target = name, path = .Rotation, times = unique, values = rotations})
	clip.length = max(clip.length, last)
}
