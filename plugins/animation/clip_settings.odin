package animation

// Import settings for a clip (plugins/animation/docs/assets/AnimationClip.md). These live in the
// asset's .meta, never in the .anim itself: a .anim holds the curves alone,
// the same split a clip inside a model has, whose settings are in the
// model's .meta. Duplicate of a model's clip writes both files that way.
//
// The importer bakes these into the artifact, so the runtime reads a clip that
// already has them and never opens a meta.
//
// Settings NOT here, and why — a knob that does nothing is worse than a missing
// one:
// - Mirror needs a left/right bone mapping (an avatar). There is none.
// - Root motion (bake into pose, orientation and Y/XZ offsets, height from
//   feet) needs a root-motion system. There is none.
// - Additive reference pose needs additive layers. Layers here override, they
//   do not add.
// Each becomes worth adding the day the system behind it exists.

import "core:math"
import "core:math/linalg"
import "core:slice"
import "core:strings"
import "moonhug:packages/engine"

@(typ_guid={guid = "6b1f9d3a-7c42-4e85-b0a6-1d28e5f47c93", })
Animation_Clip_Settings :: struct {
	// Once holds the final pose, Loop restarts. Every state defaults to this
	// and may override it per state (Animation_Entry.wrap).
	wrap: Animation_Wrap,

	// Frames per second the editor snaps keys and the playhead to. Authoring
	// only — evaluation is continuous in seconds. 0 means the default.
	frame_rate: f32,

	// Where in the cycle sampling starts, as a fraction of the clip: 0.5 begins
	// halfway through. Two characters sharing one walk stop marching in step
	// when their offsets differ. Only meaningful for a looping clip, since a
	// Once clip started mid-way would simply miss its beginning.
	cycle_offset: f32,

	// Sub-range to keep, in seconds of the SOURCE clip. The importer trims the
	// keys and rebases the times, so the artifact is the trimmed clip and
	// nothing pays for it at runtime. stop <= start means the whole clip.
	trim_start: f32,
	trim_stop:  f32,

	// Named moments of the clip. When playback crosses one, the components
	// of the playing object that take animation events get its name
	// (comp_on_animation_event). Times are in seconds of the SOURCE clip,
	// as the trim's are: the importer shifts them with the trim and drops the
	// ones it cuts.
	events: [dynamic]Animation_Clip_Event,

	// A clip inside a model: keep the rows that hold a bone or an object at
	// its rest pose for the whole clip. Off, the default, the import leaves
	// them out, since the bone rests there anyway. On is for a clip that
	// plays on an upper layer to HOLD bones at rest over what a lower layer
	// does to them.
	keep_rest_rows: bool,

	// Remove a key when the keys beside it give the same value within the
	// errors below. For a clip an exporter sampled on every frame. Only rows
	// of position, rotation, scale and Euler with linear keys are reduced.
	reduce_keys:    bool,
	// How far a reduced row may be off: a position in units, a rotation in
	// degrees (an Euler row per angle), a scale as a factor.
	position_error: f32 `show_if:"reduce_keys=true" decor:min(0)`,
	rotation_error: f32 `show_if:"reduce_keys=true" decor:min(0)`,
	scale_error:    f32 `show_if:"reduce_keys=true" decor:min(0)`,
}

ANIMATION_REDUCE_POSITION_ERROR :: 0.001
ANIMATION_REDUCE_ROTATION_ERROR :: 0.5
ANIMATION_REDUCE_SCALE_ERROR :: 0.001

// A named moment in a clip.
Animation_Clip_Event :: struct {
	time: f32,
	name: string,
}

type_reset_Animation_Clip_Settings :: proc(p: ^Animation_Clip_Settings) {
	p.frame_rate = ANIMATION_FRAME_RATE_DEFAULT
	p.position_error = ANIMATION_REDUCE_POSITION_ERROR
	p.rotation_error = ANIMATION_REDUCE_ROTATION_ERROR
	p.scale_error = ANIMATION_REDUCE_SCALE_ERROR
}

// Frees the events, on the allocator the settings were read with.
type_cleanup_Animation_Clip_Settings :: proc(p: ^Animation_Clip_Settings) {
	for e in p.events do delete(e.name)
	delete(p.events)
	p.events = nil
}

// A zero frame rate (an entry from before the field, or typed) is the default.
type_on_validate_Animation_Clip_Settings :: proc(p: ^Animation_Clip_Settings) {
	if p.frame_rate <= 0 do p.frame_rate = ANIMATION_FRAME_RATE_DEFAULT
	// A zero error is no value (an entry with no such field): the default.
	if p.position_error <= 0 do p.position_error = ANIMATION_REDUCE_POSITION_ERROR
	if p.rotation_error <= 0 do p.rotation_error = ANIMATION_REDUCE_ROTATION_ERROR
	if p.scale_error <= 0 do p.scale_error = ANIMATION_REDUCE_SCALE_ERROR
}

// The sample time for a clip node: the driver's time, shifted by the clip's
// cycle offset and wrapped back into the clip.
//
// Applied HERE, at the one place every path samples a clip — the driver, the
// editor preview and a timeline's animation track all set a node's time and
// arrive at this evaluation — so the offset needs no cooperation from any of
// them.
animation_clip_sample_time :: proc(clip: ^AnimationClip, t: f32) -> f32 {
	if clip == nil || clip.cycle_offset == 0 || clip.length <= 0 do return t
	if clip.wrap != .Loop do return t
	shifted := t + clip.cycle_offset * clip.length
	wrapped, _ := animation_wrap_time(shifted, clip.length, .Loop)
	return wrapped
}

// Apply settings to a clip in place: the fields the runtime reads, then the
// trim. Called by the importer, which then writes the result as the artifact.
animation_clip_apply_settings :: proc(clip: ^AnimationClip, s: Animation_Clip_Settings) {
	clip.wrap = s.wrap
	clip.frame_rate = s.frame_rate
	clip.cycle_offset = s.cycle_offset
	_animation_clip_bake_events(clip, s)
	_animation_clip_trim(clip, s.trim_start, s.trim_stop)
	if s.reduce_keys do animation_clip_reduce_keys(clip, s.position_error, s.rotation_error, s.scale_error)
}

// Whether two values of a row are the same within `error`: a position in
// units, a scale as a factor, an Euler row per angle in degrees, a rotation
// by the angle between the two in degrees.
animation_values_near :: proc(path: Animation_Path, a, b: [4]f32, error: f32) -> bool {
	if path == .Rotation {
		// From the distance between the two, the short way: an angle from
		// their dot product loses everything under a few hundredths of a
		// degree to rounding.
		other := linalg.dot(a, b) < 0 ? -b : b
		return math.to_degrees(4 * math.asin(min(linalg.length(a - other) * 0.5, 1))) <= error
	}
	return abs(a.x - b.x) <= error && abs(a.y - b.y) <= error && abs(a.z - b.z) <= error
}

// Removes the keys of `clip` that the keys beside them stand for: a key goes
// when the line (a rotation: the arc) between the key kept before it and the
// next key passes within the error of it and of every key removed since.
// The first and the last key stay, so the clip's length and its ends do not
// change. Only transform rows whose keys are all linear are touched: a row
// with stepped keys or tangents is as its author made it.
animation_clip_reduce_keys :: proc(clip: ^AnimationClip, position_error, rotation_error, scale_error: f32) {
	for &ch in clip.channels {
		if ch.component != "" || ch.step || len(ch.modes) > 0 || len(ch.tangents) > 0 do continue
		values, is_float := &ch.values.([dynamic][4]f32)
		if !is_float || len(ch.times) < 3 || len(values) != len(ch.times) do continue
		error: f32
		#partial switch ch.path {
		case .Position: error = position_error
		case .Rotation, .Euler: error = rotation_error
		case .Scale: error = scale_error
		case: continue
		}
		n := len(ch.times)
		kept := 1 // keys 0 ..< kept are final, the last of them the anchor
		anchor := 0
		for next := 2; next < n; next += 1 {
			// Can the keys between the anchor and `next` all go?
			fits := true
			for mid in anchor + 1 ..< next {
				span := ch.times[next] - ch.times[anchor]
				u := span > 0 ? (ch.times[mid] - ch.times[anchor]) / span : 0
				at: [4]f32
				if ch.path == .Rotation {
					b := values[next]
					if linalg.dot(values[anchor], b) < 0 do b = -b
					at = engine.quat_from_native(linalg.quaternion_slerp(engine.quat_to_native(values[anchor]), engine.quat_to_native(b), u))
				} else {
					at = values[anchor] + (values[next] - values[anchor]) * u
				}
				if !animation_values_near(ch.path, at, values[mid], error) {
					fits = false
					break
				}
			}
			if fits do continue
			// No: the key before `next` stays and is the anchor from here.
			anchor = next - 1
			ch.times[kept] = ch.times[anchor]
			values[kept] = values[anchor]
			kept += 1
		}
		ch.times[kept] = ch.times[n - 1]
		values[kept] = values[n - 1]
		kept += 1
		resize(&ch.times, kept)
		resize(values, kept)
	}
}

// The settings' events onto the clip: in the clip's own time once the trim
// is applied, inside it, and sorted by time. Before the trim, which changes
// the length the range is read from.
@(private = "file")
_animation_clip_bake_events :: proc(clip: ^AnimationClip, s: Animation_Clip_Settings) {
	for e in clip.events do delete(e.name)
	clear(&clip.events)
	lo, hi := f32(0), clip.length
	if s.trim_stop > s.trim_start {
		lo = max(s.trim_start, 0)
		hi = min(s.trim_stop, clip.length)
	}
	for e in s.events {
		if e.name == "" || e.time < lo || e.time > hi do continue
		append(&clip.events, Animation_Clip_Event{time = e.time - lo, name = strings.clone(e.name)})
	}
	slice.cold_sort_by(clip.events[:], proc(a, b: Animation_Clip_Event) -> bool { return a.time < b.time })
}

// Keep only `start..stop` and rebase to 0. A channel keeps an interpolated key
// at each edge, so a trim that cuts between keys still starts and ends on the
// value the clip actually had there rather than on the nearest key.
//
// A float row with `modes` keeps its curve: every kept key that is not Step
// becomes Free with the slopes it had, and the edge keys are Free with the
// curve's slope at the cut, so the trimmed segments are the same cubics.
// Outside the key range the curve holds: an edge before the first key or past
// the last key is a flat key with that key's value, and the first key's in
// tangent and the last key's out tangent are flat, so the segment between
// the edge and that key stays a hold.
@(private = "file")
_animation_clip_trim :: proc(clip: ^AnimationClip, start, stop: f32) {
	if stop <= start do return
	lo := max(start, 0)
	hi := min(stop, clip.length)
	if hi <= lo do return

	for &ch in clip.channels {
		if len(ch.times) == 0 do continue
		edge_lo := _animation_channel_sample_value(&ch, lo)
		edge_hi := _animation_channel_sample_value(&ch, hi)
		curved := len(ch.modes) > 0 && animation_channel_is_float(&ch)

		out := Animation_Channel{path = ch.path, step = ch.step}
		out.times = make([dynamic]f32)
		out.values = animation_channel_values_make(edge_lo)
		if curved {
			out.modes = make([dynamic]Key_Mode)
			out.tangents = make([dynamic][2][4]f32)
		}
		keep :: proc(out: ^Animation_Channel, curved: bool, t: f32, v: Channel_Value, mode: Key_Mode, tan: [2][4]f32) {
			_channel_values_inject(out, len(out.times), v)
			append(&out.times, t)
			if curved {
				append(&out.modes, mode)
				append(&out.tangents, tan)
			}
		}
		// The start edge inside a Step segment holds like the key it cuts
		// from. Any other edge is Free with the slope on its kept side (the
		// end edge is the last key, so only its in slope matters). The slope
		// is 0 outside the key range, so an edge there is flat.
		edge_tan :: proc(ch: ^Animation_Channel, curved: bool, t: f32, from_left: bool) -> (Key_Mode, [2][4]f32) {
			if !curved do return .Linear, {}
			if !from_left && _animation_key_mode(ch, _animation_key_hold(ch.times[:], t)) == .Step do return .Step, {}
			d := _animation_channel_slope(ch, t, from_left)
			return .Free, {d, d}
		}

		m, tan := edge_tan(&ch, curved, lo, false)
		keep(&out, curved, 0, edge_lo, m, tan)
		for t, i in ch.times {
			if t <= lo || t >= hi do continue
			mode := Key_Mode.Linear
			ktan: [2][4]f32
			if curved {
				mode = _animation_key_mode(&ch, i)
				tin, tout := _animation_key_tangents(&ch, animation_channel_floats(&ch)[:], i)
				// The original curve never uses these tangents, and the
				// kept key gets an edge key on that side when it is kept.
				if i == 0 do tin = {}
				if i == len(ch.times) - 1 do tout = {}
				ktan = {tin, tout}
				if mode != .Step do mode = .Free
			}
			keep(&out, curved, t - lo, animation_channel_value(&ch, i), mode, ktan)
		}
		m, tan = edge_tan(&ch, curved, hi, true)
		keep(&out, curved, hi - lo, edge_hi, m, tan)

		delete(ch.times)
		animation_channel_values_delete(&ch.values)
		delete(ch.modes)
		delete(ch.tangents)
		ch.times = out.times
		ch.values = out.values
		ch.modes = out.modes
		ch.tangents = out.tangents
	}
	clip.length = hi - lo
}
