package animation_tests

// The running game's sampler (animation_channel_sample_at, quat_slerp) gives
// what the plain one gives: the cursor only saves the key search, and the
// rotation blend is the library's arc.

import "core:math/linalg"
import "core:math/rand"
import "core:testing"
import anim "moonhug:packages/animation"
import "moonhug:packages/engine"

@(private = "file")
_near4 :: proc(a, b: [4]f32, eps: f32) -> bool {
	for i in 0 ..< 4 do if abs(a[i] - b[i]) > eps do return false
	return true
}

@(private = "file")
_row :: proc(path: anim.Animation_Path, keys: int) -> anim.Animation_Channel {
	ch := anim.Animation_Channel{path = path}
	vals := make([dynamic][4]f32)
	t := f32(0)
	for _ in 0 ..< keys {
		append(&ch.times, t)
		// Uneven gaps, as a hand-made row has.
		t += 0.02 + rand.float32() * 0.3
		v := [4]f32{rand.float32() - 0.5, rand.float32() - 0.5, rand.float32() - 0.5, rand.float32() - 0.5}
		if path == .Rotation do v = linalg.normalize(v)
		append(&vals, v)
	}
	ch.values = vals
	return ch
}

@(private = "file")
_row_free :: proc(ch: ^anim.Animation_Channel) {
	delete(ch.times)
	delete(ch.modes)
	anim.animation_channel_values_delete(&ch.values)
}

// Whatever the cursor holds, and wherever the time goes next (forward a
// little, as a playing clip, or anywhere, as a seek), the value is the plain
// sampler's.
@(test)
test_sample_at_matches_the_plain_sampler :: proc(t: ^testing.T) {
	rand.reset(7)
	for path in ([]anim.Animation_Path{.Position, .Rotation, .Scale, .Euler}) {
		ch := _row(path, 40)
		defer _row_free(&ch)
		last := ch.times[len(ch.times) - 1]
		cursor := u32(0)

		// Playing forward, past both ends.
		for time := f32(-0.1); time < last + 0.1; time += 0.013 {
			want := anim._animation_channel_sample(&ch, time)
			got := anim.animation_channel_sample_at(&ch, time, &cursor)
			testing.expectf(t, _near4(got, want, 1e-5), "%v forward at %v: got %v, want %v", path, time, got, want)
		}
		// Seeking anywhere, and a cursor from nowhere.
		for _ in 0 ..< 500 {
			time := rand.float32() * (last + 0.2) - 0.1
			if rand.float32() < 0.2 do cursor = u32(rand.int_max(1000))
			want := anim._animation_channel_sample(&ch, time)
			got := anim.animation_channel_sample_at(&ch, time, &cursor)
			testing.expectf(t, _near4(got, want, 1e-5), "%v seek at %v: got %v, want %v", path, time, got, want)
		}
		// Exactly on each key.
		for time, k in ch.times {
			got := anim.animation_channel_sample_at(&ch, time, &cursor)
			want := anim.animation_channel_floats(&ch)[k]
			testing.expectf(t, _near4(got, want, 1e-5), "%v on key %d: got %v, want %v", path, k, got, want)
		}
	}
}

// A row with key modes takes the same curve with a cursor.
@(test)
test_sample_at_follows_key_modes :: proc(t: ^testing.T) {
	rand.reset(11)
	ch := _row(.Position, 24)
	defer _row_free(&ch)
	for k in 0 ..< len(ch.times) do append(&ch.modes, anim.Key_Mode(k % 4))
	last := ch.times[len(ch.times) - 1]
	cursor := u32(0)
	for time := f32(0); time < last; time += 0.007 {
		want := anim._animation_channel_sample(&ch, time)
		got := anim.animation_channel_sample_at(&ch, time, &cursor)
		testing.expectf(t, _near4(got, want, 1e-5), "at %v: got %v, want %v", time, got, want)
	}
}

// quat_slerp is the library's arc between two rotations, far apart or close,
// on either side of the hypersphere.
@(test)
test_quat_slerp_matches_the_library :: proc(t: ^testing.T) {
	rand.reset(3)
	for i in 0 ..< 2000 {
		a := linalg.normalize([4]f32{rand.float32() - 0.5, rand.float32() - 0.5, rand.float32() - 0.5, rand.float32() - 0.5})
		b := linalg.normalize([4]f32{rand.float32() - 0.5, rand.float32() - 0.5, rand.float32() - 0.5, rand.float32() - 0.5})
		// Half of the pairs close together, as neighbouring keys are.
		if i % 2 == 0 do b = linalg.normalize(a + (b - a) * 0.01)
		s := rand.float32()
		want := engine.quat_from_native(linalg.quaternion_slerp(engine.quat_to_native(a), engine.quat_to_native(b), s))
		got := anim.quat_slerp(a, b, s)
		// The library leaves a close pair's blend a little short of unit
		// length. Compared as rotations: unit length, and the same turn.
		want = linalg.normalize(want)
		testing.expectf(t, abs(linalg.length(got) - 1) < 1e-5, "unit length: %v", got)
		testing.expectf(t, abs(linalg.dot(got, want)) > 1 - 1e-6, "pair %d at %v: got %v, want %v", i, s, got, want)
	}
}
