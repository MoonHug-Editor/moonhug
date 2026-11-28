package animation_editor

// Where each target of a clip sits in the hierarchy under the animated
// object: its level (how far its rows indent) and its sort key (where its
// rows go). sheet_rows orders and indents the rows by them, so the row list
// reads as an outline of the hierarchy.
//
// - An object target's key is the child index at each step from the animated
//   object down: "" is [], its second child [1], that child's first child
//   [1, 0]. Its level is the number of steps.
// - A bone target's key is its object's key followed by
//   `bone_index - len(bones)`. That step is negative, so the bones of a
//   skeleton sort right after its object, before the object's children, in
//   the skeleton's list order (a parent bone before its children, depth
//   first). Its level is its object's level + 1 + the number of bones above
//   it.
// - Keys compare lexicographically, a key that is a prefix of another sorts
//   first.
// - A target that does not resolve under the animated object has no place.

import "core:hash"
import "core:slice"
import engine "moonhug:packages/engine"
import anim "moonhug:packages/animation"

Sheet_Place :: struct {
	level: int,
	key:   []int,
}

// The places of the targets of `clip` that resolve under `owner`, keyed by
// target string (borrowed from the clip). A target that does not resolve is
// absent. Keys are allocated with `allocator`.
sheet_places :: proc(clip: ^anim.AnimationClip, owner: engine.Transform_Handle, allocator := context.allocator) -> map[string]Sheet_Place {
	places := make(map[string]Sheet_Place, allocator)
	w := engine.ctx_world()
	path := make([dynamic]int, context.temp_allocator)
	for &c in clip.channels {
		if c.target in places do continue
		target, ok := anim.animation_target_resolve(owner, c.target)
		if !ok do continue
		// Child indices from the target's object up to the animated object.
		clear(&path)
		cur := target.object
		for cur != owner {
			t := engine.pool_get(&w.transforms, engine.Handle(cur))
			assert(t != nil, "sheet_places: a resolved object lies under the animated object")
			parent := engine.pool_get(&w.transforms, t.parent.handle)
			assert(parent != nil, "sheet_places: a resolved object lies under the animated object")
			idx := -1
			for ch, i in parent.children {
				if engine.Transform_Handle(ch.handle) == cur {
					idx = i
					break
				}
			}
			assert(idx >= 0, "sheet_places: an object is among its parent's children")
			append(&path, idx)
			cur = engine.Transform_Handle(t.parent.handle)
		}
		slice.reverse(path[:])
		level := len(path)
		if target.bone >= 0 {
			bones := engine.skeleton_bones(engine.skeleton_of(target.object))
			level += 1
			for p := bones[target.bone].parent; p >= 0; p = bones[p].parent do level += 1
			append(&path, int(target.bone) - len(bones))
		}
		key := make([]int, len(path), allocator)
		copy(key, path[:])
		places[c.target] = Sheet_Place{level = level, key = key}
	}
	return places
}

// Whether place `a` sorts before place `b`: lexicographic on the keys, a
// prefix first.
sheet_place_less :: proc(a, b: Sheet_Place) -> bool {
	for i in 0 ..< min(len(a.key), len(b.key)) {
		if a.key[i] != b.key[i] do return a.key[i] < b.key[i]
	}
	return len(a.key) < len(b.key)
}

// A hash of what `places` gives the rows of `clip`: each target's place, in
// the clip's order of targets. Two equal hashes give the same rows.
sheet_places_hash :: proc(clip: ^anim.AnimationClip, places: map[string]Sheet_Place) -> u64 {
	words := make([dynamic]int, context.temp_allocator)
	// Asked several times a frame: each target once, by a set, not by a scan
	// of the channels before it.
	seen := make(map[string]bool, len(places) + 1, context.temp_allocator)
	for &c in clip.channels {
		if c.target in seen do continue
		seen[c.target] = true
		p, ok := places[c.target]
		if !ok {
			append(&words, -1)
			continue
		}
		append(&words, p.level, len(p.key))
		append(&words, ..p.key)
	}
	return hash.fnv64a(slice.to_bytes(words[:]))
}
