package animation

// PlayableGraph (plugins/animation/docs/concepts/PlayableGraph.md): the animation evaluation layer.
//
// A graph of nodes — clip leaves sample AnimationClips, mixers blend their
// inputs by weight, a layer mixer stacks layer results over the default pose —
// evaluated by a pull from the root at explicit node times. Evaluation is a
// PURE function with no memory: same graph, same times, same pose, in any call
// order. Nothing here advances time or remembers the previous frame — that
// state lives in drivers (component_Animation.odin), which freely restructure
// and reweight the graph BETWEEN evaluations.
//
// Evaluation produces a POSE — accumulated weighted (position, rotation,
// scale) values per bound transform — and only animation_pose_apply writes
// transforms. Blending resolves against the DEFAULT POSE captured at bind
// time, never the live transform (live values feed back frame to frame and
// drift): a clip at weight 0.3 lands at 0.3 clip + 0.7 default.
//
// Script nodes are collected during evaluation and fired only after the pose
// is applied, so callbacks never observe a half-evaluated frame.

import "base:runtime"
import "moonhug:packages/engine"
import "core:math/linalg"
import "core:strings"
import "moonhug:libs/prof"

PLAYABLE_WEIGHT_EPS :: f32(0.0001)

// 0 is "no node", so zero-initialized structs are safely inert. Index = h-1.
Playable_Handle :: distinct i32

Playable_Input :: struct {
	node:   Playable_Handle,
	weight: f32,
}

// Leaf: samples an AnimationClip at the node's local time.
Playable_Clip :: struct {
	clip: engine.PPtr,
}

// Blends its inputs by weight. Input weights sum to 1 in normal play — a sum
// below 1 blends the remainder from the default pose, above 1 normalizes.
Playable_Mixer :: struct {}

// Stacks layer poses bottom-up: the result starts as the default pose and
// each input blends over the running result by its weight, so a higher layer
// overrides lower ones wherever it animates a channel.
Playable_Layer_Mixer :: struct {}

// Leaf: a callback with a local time. Timeline markers are the zero-duration
// case. on_play/on_pause are for drivers; evaluation only collects `process`.
Playable_Script :: struct {
	user_data: rawptr,
	on_play:   proc(data: rawptr),
	on_pause:  proc(data: rawptr),
	process:   proc(data: rawptr, time: f32, weight: f32),
}

Playable_Kind :: union {
	Playable_Clip,
	Playable_Mixer,
	Playable_Layer_Mixer,
	Playable_Script,
}

Playable_Node :: struct {
	alive:   bool,
	time:    f32, // local time, written by the driver (already wrapped for clips)
	speed:   f32, // scales the local time at evaluation: samples read time * speed
	inputs:  [dynamic]Playable_Input,
	kind:    Playable_Kind,
}

// The node's local time as evaluation reads it. speed 0 is the zero value of
// a node built without playable_add — treat it as 1 so such nodes still play.
playable_node_time :: proc(n: ^Playable_Node) -> f32 {
	return n.speed != 0 ? n.time * n.speed : n.time
}

// One sink: a subtree root and the target it writes to. A graph holds several,
// so a single evaluation can pose more than one object — which is what lets
// weights blend across targets instead of the last write winning.
Graph_Output :: struct {
	root:    Playable_Handle,
	binding: Animation_Binding,
}

Playable_Graph :: struct {
	nodes:      [dynamic]Playable_Node,
	free_slots: [dynamic]Playable_Handle,
	outputs:    [dynamic]Graph_Output,
}

playable_graph_init :: proc(g: ^Playable_Graph) {
	g.nodes = make([dynamic]Playable_Node)
	g.free_slots = make([dynamic]Playable_Handle)
	g.outputs = make([dynamic]Graph_Output)
}

playable_graph_destroy :: proc(g: ^Playable_Graph) {
	for &n in g.nodes do delete(n.inputs)
	delete(g.nodes)
	delete(g.free_slots)
	for &o in g.outputs do animation_binding_destroy(&o.binding)
	delete(g.outputs)
	g^ = {}
}

// Add an output bound to `owner`'s hierarchy and return its index. Outputs are
// added when a driver builds its graph and never removed, so an index stays
// valid — but a `^Graph_Output` does NOT survive another add, the same rule
// pooled pointers follow.
graph_output_add :: proc(g: ^Playable_Graph, owner: engine.Transform_Handle) -> int {
	append(&g.outputs, Graph_Output{})
	idx := len(g.outputs) - 1
	animation_binding_init(&g.outputs[idx].binding, owner)
	return idx
}

graph_output :: proc(g: ^Playable_Graph, idx := 0) -> ^Graph_Output {
	if idx < 0 || idx >= len(g.outputs) do return nil
	return &g.outputs[idx]
}

playable_node :: proc(g: ^Playable_Graph, h: Playable_Handle) -> ^Playable_Node {
	idx := int(h) - 1
	if idx < 0 || idx >= len(g.nodes) do return nil
	n := &g.nodes[idx]
	return n.alive ? n : nil
}

playable_add :: proc(g: ^Playable_Graph, kind: Playable_Kind, speed: f32 = 1) -> Playable_Handle {
	if len(g.free_slots) > 0 {
		h := pop(&g.free_slots)
		n := &g.nodes[int(h) - 1]
		inputs := n.inputs
		clear(&inputs)
		n^ = Playable_Node{alive = true, speed = speed, inputs = inputs, kind = kind}
		return h
	}
	append(&g.nodes, Playable_Node{alive = true, speed = speed, inputs = make([dynamic]Playable_Input), kind = kind})
	return Playable_Handle(len(g.nodes))
}

// Frees the node and disconnects it from every parent. Not recursive — a
// removed mixer orphans its children, which the driver owns anyway.
playable_remove :: proc(g: ^Playable_Graph, h: Playable_Handle) {
	n := playable_node(g, h)
	if n == nil do return
	n.alive = false
	for &p in g.nodes {
		if !p.alive do continue
		for i := len(p.inputs) - 1; i >= 0; i -= 1 {
			if p.inputs[i].node == h do ordered_remove(&p.inputs, i)
		}
	}
	append(&g.free_slots, h)
	// Any output rooted at the removed node goes empty rather than dangling —
	// an empty root evaluates to the default pose.
	for &o in g.outputs do if o.root == h do o.root = {}
}

playable_connect :: proc(g: ^Playable_Graph, parent, child: Playable_Handle, weight: f32 = 1) {
	p := playable_node(g, parent)
	if p == nil do return
	append(&p.inputs, Playable_Input{node = child, weight = weight})
}

// Detach `child` from `parent` without freeing it — for moving a subtree to a
// different parent, which playable_remove cannot do (it kills the node).
playable_disconnect :: proc(g: ^Playable_Graph, parent, child: Playable_Handle) {
	p := playable_node(g, parent)
	if p == nil do return
	for i := len(p.inputs) - 1; i >= 0; i -= 1 {
		if p.inputs[i].node == child do ordered_remove(&p.inputs, i)
	}
}

playable_set_input_weight :: proc(g: ^Playable_Graph, parent, child: Playable_Handle, weight: f32) {
	p := playable_node(g, parent)
	if p == nil do return
	for &inp in p.inputs {
		if inp.node == child {
			inp.weight = weight
			return
		}
	}
}

// The weight `child` enters `parent` with, 0 when it is not an input of it.
playable_input_weight :: proc(g: ^Playable_Graph, parent, child: Playable_Handle) -> f32 {
	p := playable_node(g, parent)
	if p == nil do return 0
	for inp in p.inputs do if inp.node == child do return inp.weight
	return 0
}

// The clip node's clip length in seconds. false for non-clip nodes and
// unloadable clips.
playable_clip_length :: proc(g: ^Playable_Graph, h: Playable_Handle) -> (f32, bool) {
	n := playable_node(g, h)
	if n == nil do return 0, false
	c, is_clip := n.kind.(Playable_Clip)
	if !is_clip do return 0, false
	clip, ok := animation_clip_load(c.clip)
	if !ok do return 0, false
	return clip.length, true
}

// Whether a Once-wrapped clip node has played past its end (at its scaled
// local time). Drivers and the director poll this — evaluation stays pure,
// so there is no callback.
playable_node_done :: proc(g: ^Playable_Graph, h: Playable_Handle) -> bool {
	n := playable_node(g, h)
	if n == nil do return true
	c, is_clip := n.kind.(Playable_Clip)
	if !is_clip do return false
	clip, ok := animation_clip_load(c.clip)
	if !ok do return true
	if clip.wrap != .Once do return false
	return playable_node_time(n) >= clip.length
}

// --- Pose and binding ---------------------------------------------------------------

Pose_Prop :: enum u8 {
	Position,
	Rotation,
	Scale,
}
Pose_Props :: bit_set[Pose_Prop; u8]

// Accumulated weighted float lanes of one property (a position, a scale, a
// continuous property channel), with a weight per lane besides the row's:
//   - w = sum(w_i) over the contributors that animate the property at all
//   - lw[l] = sum(w_i) over the contributors whose row animates lane l
//   - v[l] = sum(w_i * v_i[l]) over those same contributors
// A row with a lane mask (Animation_Channel.lanes_off) contributes to w but
// not to the lanes it leaves alone. So lane l's value is v[l] / lw[l], the
// blend of only the clips that animate it, and w alone decides how much of
// the default shows through (_lane_acc_finalize). Two clips at 0.5, one
// animating x and the other y, give x the first clip's full value and y the
// second's, not half of each over the default. With no masks lw[l] == w for
// every lane, which is the plain weighted sum.
Lane_Acc :: struct {
	v:  [4]f32,
	w:  f32,
	lw: [4]f32,
}

// Accumulated weighted sums per bound transform. Position and scale are lane
// sums (Lane_Acc, first three lanes). Rotations accumulate nlerp-style with
// neighborhood correction (contributions flipped into the accumulator's
// hemisphere): rot = sum(w_i * q_i), rot_w = sum(w_i). A clip's Euler rows
// become one quaternion at the clip (_eval_node), so the rotation blends as
// a whole above it: a rotation is a quaternion, euler angles are its
// authoring form.
Pose_Value :: struct {
	pos:   Lane_Acc,
	rot:   [4]f32,
	rot_w: f32,
	scl:   Lane_Acc,
}

// One accumulated property channel. Continuous kinds accumulate float lanes
// in `acc`. Discrete kinds carry the dominant contributor instead: val is
// that contributor's raw value (any row kind, a string borrowed from its
// clip), w its effective weight.
Prop_Value :: struct {
	val: Channel_Value,
	w:   f32,
	acc: Lane_Acc,
}

// One evaluation result: the transform pose plus the property channel values,
// parallel to the binding's slots and prop_slots.
Pose :: struct {
	trs:   []Pose_Value,
	props: []Prop_Value,
}

// One bound property channel target (clip_property.odin). The location meta
// (type key, byte offset, kind) caches at resolve — only the component base
// pointer is fetched per apply, since pools relocate. The default is captured
// at bind time like transform slots.
Prop_Slot :: struct {
	key:         string, // owned "target\x1fcomponent\x1ffield" — the by_prop map key aliases it
	target_path: string, // slices into key
	component:   string, // slices into key
	field:       string, // slices into key
	target:      engine.Transform_Handle,
	loc:         Prop_Location,
	resolved:    bool,
	// The lanes any bound row animates, for a vector field: a lane outside it
	// keeps the field's current value at every write. Grows as rows bind, like
	// Binding_Slot.animated.
	lanes:       Lane_Set,
	// The field's value at bind time. A Text default is an owned clone on the
	// default allocator: the live string it was read from is freed by the
	// first write.
	default:     Channel_Value,
}

// One bound channel target. `animated` records which properties any clip ever
// bound — only those are ever written back, and only those default-fill.
// Defaults are CAPTURED AT BIND TIME (plugins/animation/docs/concepts/PlayableGraph.md "The default pose").
Binding_Slot :: struct {
	path:        string, // owned copy of the channel target path
	// The object the path names, or the object whose Skeleton holds the bone
	// it names: `bone` is the bone's place in that skeleton, -1 for the
	// object, looked up at the skeleton's `bones_version`.
	target:      engine.Transform_Handle,
	bone:        i32,
	bones_version: u32,
	resolved:    bool,
	animated:    Pose_Props,
	// The position and scale lanes any bound row animates. A lane outside
	// them keeps the transform's current value at every write. A rotation
	// has no lanes: an Euler row's unanimated angles come from default_rot.
	pos_lanes:   Lane_Set,
	// The euler angles the rows drive, and whether a quaternion row drives
	// the rotation whole: the restore puts only the driven angles back.
	eul_lanes:   Lane_Set,
	rot_whole:   bool,
	scl_lanes:   Lane_Set,
	default_pos: [3]f32,
	default_rot: [4]f32,
	default_scl: [3]f32,
}

// Name-path -> transform binding cache for one graph output. Replaces the
// per-frame name walk the pre-graph runtime did on every apply: paths resolve
// once and re-resolve only when their handle dies (reparent/delete/reload).
Animation_Binding :: struct {
	owner:      engine.Transform_Handle,
	slots:      [dynamic]Binding_Slot,
	by_path:    map[string]i32,
	prop_slots: [dynamic]Prop_Slot,
	by_prop:    map[string]i32,
	// What the slots were last bound for: the clips reachable from the
	// output, as one number, and whether every one of them was loaded and
	// every slot found its target. While both hold in a running game, a frame
	// binds nothing (_graph_bind).
	bound_for:  u64,
	bound_all:  bool,
	// For a running game: each bound clip's channels as slot numbers, a
	// transform row's place in `slots` and a property row's in `prop_slots`,
	// -1 for a row with no slot. Keyed by the clip's channel list. A frame
	// then reads a number where it looked the row's path up by its text.
	clip_slots: map[rawptr][]i32,
	// Beside clip_slots: the key each row of the clip was sampled at last, so
	// the next frame starts its key search there
	// (animation_channel_sample_at).
	clip_cursors: map[rawptr][]u32,
}

animation_binding_init :: proc(b: ^Animation_Binding, owner: engine.Transform_Handle) {
	b.owner = owner
	b.slots = make([dynamic]Binding_Slot)
	b.by_path = make(map[string]i32)
	b.prop_slots = make([dynamic]Prop_Slot)
	b.by_prop = make(map[string]i32)
}

animation_binding_destroy :: proc(b: ^Animation_Binding) {
	for &s in b.slots do delete(s.path)
	delete(b.slots)
	delete(b.by_path)
	for &s in b.prop_slots {
		delete(s.key)
		_prop_default_free(&s)
	}
	delete(b.prop_slots)
	delete(b.by_prop)
	_clip_slots_clear(b)
	delete(b.clip_slots)
	delete(b.clip_cursors)
	b^ = {}
}

@(private = "file")
_clip_slots_clear :: proc(b: ^Animation_Binding) {
	for _, slots in b.clip_slots do delete(slots)
	clear(&b.clip_slots)
	for _, cursors in b.clip_cursors do delete(cursors)
	clear(&b.clip_cursors)
}

// Fills clip_slots for the clips just bound.
@(private = "file")
_clip_slots_fill :: proc(b: ^Animation_Binding, clips: []^AnimationClip) {
	_clip_slots_clear(b)
	for clip in clips {
		key := rawptr(raw_data(clip.channels))
		if key == nil || key in b.clip_slots do continue
		slots := make([]i32, len(clip.channels))
		for &ch, i in clip.channels {
			slots[i] = -1
			if animation_channel_is_property(&ch) {
				if idx, found := b.by_prop[_prop_key(ch.target, ch.component, ch.field)]; found do slots[i] = idx
			} else if idx, found := b.by_path[ch.target]; found {
				slots[i] = idx
			}
		}
		b.clip_slots[key] = slots
		b.clip_cursors[key] = make([]u32, len(clip.channels))
	}
}

@(private = "file")
_binding_slot :: proc(b: ^Animation_Binding, path: string, ch_path: Animation_Path, lanes: Lane_Set) {
	prop: Pose_Prop
	switch ch_path {
	case .Position:        prop = .Position
	case .Rotation, .Euler: prop = .Rotation
	case .Scale:           prop = .Scale
	}
	s: ^Binding_Slot
	if idx, ok := b.by_path[path]; ok {
		s = &b.slots[idx]
		s.animated += {prop}
		if !s.resolved do _binding_resolve(b, s)
	} else {
		append(&b.slots, Binding_Slot{path = strings.clone(path), animated = {prop}})
		s = &b.slots[len(b.slots) - 1]
		_binding_resolve(b, s)
		b.by_path[s.path] = i32(len(b.slots) - 1)
	}
	#partial switch ch_path {
	case .Position: s.pos_lanes += lanes
	case .Scale:    s.scl_lanes += lanes
	case .Euler:    s.eul_lanes += lanes & {0, 1, 2} // the angles only, lane 3 is the mask's fourth bit
	case .Rotation: s.rot_whole = true
	}
}

@(private = "file")
_binding_resolve :: proc(b: ^Animation_Binding, s: ^Binding_Slot) {
	s.resolved = false
	s.bone = -1
	target, ok := animation_target_resolve(b.owner, s.path)
	if !ok do return
	pos, rot, scl, tok := animation_target_trs(target)
	if !tok do return
	s.target = target.object
	s.bone = target.bone
	if target.bone >= 0 do s.bones_version = engine.skeleton_of(target.object).version
	s.resolved = true
	s.default_pos = pos^
	s.default_rot = rot^
	s.default_scl = scl^
}

// Where a resolved slot's values live now: its object's Transform, or its
// bone in the skeleton's pose. False when the target is gone or the
// skeleton's bones changed: the slot is then resolved again.
@(private = "file")
_slot_trs :: proc(s: ^Binding_Slot, write := false) -> (pos: ^[3]f32, rot: ^[4]f32, scl: ^[3]f32, ok: bool) {
	if !s.resolved do return
	if s.bone >= 0 {
		skeleton := engine.skeleton_of(s.target)
		if skeleton == nil || skeleton.version != s.bones_version do return
	}
	return animation_target_trs({s.target, s.bone}, write)
}

// The by_prop map key for a property channel. Unit separator — target paths
// contain '/' and names are user text.
@(private = "file")
_prop_key :: proc(target, component, field: string, allocator := context.temp_allocator) -> string {
	return strings.concatenate({target, "\x1f", component, "\x1f", field}, allocator)
}

// Returns the slot's index.
@(private = "file")
_prop_binding_slot :: proc(b: ^Animation_Binding, target, component, field: string) -> int {
	key := _prop_key(target, component, field)
	if idx, ok := b.by_prop[key]; ok {
		s := &b.prop_slots[idx]
		if !s.resolved do _prop_resolve(b, s)
		return int(idx)
	}
	owned := strings.clone(key)
	s := Prop_Slot{
		key         = owned,
		target_path = owned[:len(target)],
		component   = owned[len(target) + 1:][:len(component)],
		field       = owned[len(target) + len(component) + 2:],
	}
	append(&b.prop_slots, s)
	sp := &b.prop_slots[len(b.prop_slots) - 1]
	_prop_resolve(b, sp)
	b.by_prop[sp.key] = i32(len(b.prop_slots) - 1)
	return len(b.prop_slots) - 1
}

@(private = "file")
_prop_resolve :: proc(b: ^Animation_Binding, s: ^Prop_Slot) {
	s.resolved = false
	tH, ok := _animation_resolve_target(b.owner, s.target_path)
	if !ok do return
	loc, mok := _prop_meta(s.component, s.field)
	if !mok do return
	_, base := engine.transform_get_comp_key(tH, loc.type_key)
	if base == nil do return
	s.target = tH
	s.loc = loc
	s.resolved = true
	_prop_default_capture(s, rawptr(uintptr(base) + loc.offset))
}

// Reads the slot's default from the live field at `ptr`, cloning a string.
@(private = "file")
_prop_default_capture :: proc(s: ^Prop_Slot, ptr: rawptr) {
	_prop_default_free(s)
	s.default = _prop_read_value(ptr, s.loc.kind, s.loc.leaf)
	if str, is_str := s.default.(string); is_str {
		s.default = strings.clone(str, runtime.default_allocator())
	}
}

@(private = "file")
_prop_default_free :: proc(s: ^Prop_Slot) {
	if str, is_str := s.default.(string); is_str do delete(str, runtime.default_allocator())
	s.default = [4]f32{}
}

// The prop slot's live field pointer, or nil when the component is gone.
// Valid only for the current frame.
@(private = "file")
_prop_slot_ptr :: proc(s: ^Prop_Slot) -> rawptr {
	_, base := engine.transform_get_comp_key(s.target, s.loc.type_key)
	if base == nil do return nil
	return rawptr(uintptr(base) + s.loc.offset)
}

// Re-capture the defaults from the live transforms (dead slots re-resolve).
// The editor's scrub preview calls this right before evaluating: at that point
// the transforms hold their authored values (the preview restores them after
// rendering), so partial-weight blends resolve against the CURRENT authored
// pose and edits made between scrubs are picked up.
animation_binding_refresh_defaults :: proc(b: ^Animation_Binding) {
	w := engine.ctx_world()
	for &s in b.slots {
		pos, rot, scl, ok := _slot_trs(&s)
		if !ok {
			_binding_resolve(b, &s)
			continue
		}
		s.default_pos = pos^
		s.default_rot = rot^
		s.default_scl = scl^
	}
	for &s in b.prop_slots {
		if !s.resolved || !engine.pool_valid(&w.transforms, engine.Handle(s.target)) {
			_prop_resolve(b, &s)
			continue
		}
		ptr := _prop_slot_ptr(&s)
		if ptr == nil {
			s.resolved = false
			b.bound_all = false // bound again once it has a target
			continue
		}
		_prop_default_capture(&s, ptr)
	}
}

// Write the defaults back to the bound transforms, animated properties and
// lanes only — the scrub preview's restore: the world returns to its authored
// pose.
animation_binding_write_defaults :: proc(b: ^Animation_Binding) {
	w := engine.ctx_world()
	for &s in b.slots {
		t_pos, t_rot, t_scl, ok := _slot_trs(&s, write = true)
		if !ok do continue
		t := struct{position: ^[3]f32, rotation: ^[4]f32, scale: ^[3]f32}{t_pos, t_rot, t_scl}
		if .Position in s.animated do for l in s.pos_lanes do if l < 3 do t.position[l] = s.default_pos[l]
		if .Rotation in s.animated {
			if s.rot_whole || s.eul_lanes == {} {
				t.rotation^ = s.default_rot
			} else {
				// Euler rows: the default's driven angles over the angles the
				// object holds now, by the one combining rule, so an angle
				// the rows leave to the object keeps a write made meanwhile.
				d := engine.quat_to_euler_xyz(s.default_rot)
				trs := Clip_TRS{eul = {d.x, d.y, d.z, 0}, eul_lanes = s.eul_lanes}
				t.rotation^ = animation_trs_rotation(trs, t.rotation^)
			}
		}
		if .Scale in s.animated do for l in s.scl_lanes do if l < 3 do t.scale[l] = s.default_scl[l]
	}
	for &s in b.prop_slots {
		if !s.resolved || !engine.pool_valid(&w.transforms, engine.Handle(s.target)) do continue
		ptr := _prop_slot_ptr(&s)
		if ptr == nil do continue
		keep: Lane_Set
		if !prop_kind_discrete(s.loc.kind) do keep = ~_prop_slot_lanes(&s)
		_prop_write_value(ptr, s.loc.kind, s.loc.leaf, s.default, keep)
	}
}

// The lanes of a property slot that any bound row animates: the bound rows'
// lanes for a vector field, every lane for any other kind.
@(private = "file")
_prop_slot_lanes :: proc(s: ^Prop_Slot) -> Lane_Set {
	if prop_kind_lanes(s.loc.kind) < 2 do return ~Lane_Set{}
	return s.lanes
}

// --- Evaluation ---------------------------------------------------------------------

Script_Invocation :: struct {
	script: Playable_Script,
	time:   f32,
	weight: f32,
}

// Ensure every clip node REACHABLE FROM `root` has binding slots for its
// channels, so the pose buffer size is fixed before evaluation. Cache-hit
// cheap after the first call.
//
// Reachability, not the whole node list: with several outputs each binding
// covers only its own subtree. Binding a sibling output's clips would size the
// pose for channels this target never writes, and resolve their name paths
// against the wrong root.
//
// In a running game the pass over the channels is skipped while the same
// clips are reachable and the last bind was complete: it looks every channel
// up by its path, which for a character is hundreds of lookups a frame for
// an answer that does not change. In the editor it runs every frame, since a
// clip there can be edited in place under a preview.
@(private = "file")
_graph_bind :: proc(g: ^Playable_Graph, root: Playable_Handle, b: ^Animation_Binding) {
	if len(g.nodes) == 0 do return
	seen := make([]bool, len(g.nodes), context.temp_allocator)
	stack := make([dynamic]Playable_Handle, 0, 8, context.temp_allocator)
	clips := make([dynamic]^AnimationClip, 0, 8, context.temp_allocator)
	// One number for the reachable clips: which nodes, which clips, and each
	// clip's channel list as it is in memory, which a reload replaces.
	bound_for := u64(0xcbf29ce484222325)
	mix :: proc(h: ^u64, v: u64) { h^ = (h^ ~ v) * 0x100000001b3 }
	// A clip unloaded since the last bind may come back at the address the
	// slots are keyed by: any unload binds again.
	mix(&bound_for, animation_clip_unloads)
	all := true
	append(&stack, root)
	for len(stack) > 0 {
		h := pop(&stack)
		n := playable_node(g, h)
		if n == nil do continue
		if seen[int(h) - 1] do continue
		seen[int(h) - 1] = true
		for input in n.inputs do append(&stack, input.node)

		c, is_clip := n.kind.(Playable_Clip)
		if !is_clip do continue
		clip, ok := animation_clip_load(c.clip)
		mix(&bound_for, u64(h))
		if !ok {
			// Not loaded yet: bound again once it is.
			all = false
			continue
		}
		mix(&bound_for, u64(uintptr(raw_data(clip.channels))))
		mix(&bound_for, u64(len(clip.channels)))
		append(&clips, clip)
	}
	if b.bound_all && b.bound_for == bound_for && engine.game_running() do return

	for clip in clips {
		for &ch in clip.channels {
			if animation_channel_is_property(&ch) {
				// The slot index first: the call may grow prop_slots.
				si := _prop_binding_slot(b, ch.target, ch.component, ch.field)
				s := &b.prop_slots[si]
				// The mask needs the field's kind, known once the slot resolves.
				// An unresolved slot writes nothing, and picks the lanes up on
				// the bind after it resolves.
				if s.resolved do s.lanes += ~animation_channel_lanes_off(&ch, s.loc.kind)
				continue
			}
			_binding_slot(b, ch.target, ch.path, ~animation_channel_lanes_off(&ch, .Vec3))
		}
	}
	// A slot with no target yet is looked for again on the next bind.
	for s in b.slots do if !s.resolved do all = false
	for s in b.prop_slots do if !s.resolved do all = false
	b.bound_for = bound_for
	b.bound_all = all
	// The editor keeps none: a clip's rows can change under it.
	if engine.game_running() {
		_clip_slots_fill(b, clips[:])
	} else if len(b.clip_slots) > 0 {
		_clip_slots_clear(b)
	}
}

// Pull the pose for the subtree at `root` at the nodes' current local times.
// Pure: mutates nothing but the returned buffer (and the optional script
// collection).
playable_graph_evaluate :: proc(
	g: ^Playable_Graph,
	root: Playable_Handle,
	b: ^Animation_Binding,
	scripts: ^[dynamic]Script_Invocation = nil,
	allocator := context.temp_allocator,
) -> Pose {
	prof.zone()
	_graph_bind(g, root, b)
	out := _pose_make(b, allocator)
	if playable_node(g, root) != nil {
		_eval_node(g, root, b, out, 1, scripts, allocator)
	}
	return out
}

// One full frame for every output: evaluate and apply each, then fire the
// scripts collected across all of them. Scripts fire after the LAST apply, so
// a callback never observes a frame where some targets are posed and others
// are not.
playable_graph_tick :: proc(g: ^Playable_Graph) {
	scripts := make([dynamic]Script_Invocation, context.temp_allocator)
	for i in 0 ..< len(g.outputs) {
		o := &g.outputs[i]
		pose := playable_graph_evaluate(g, o.root, &o.binding, &scripts)
		animation_pose_apply(&o.binding, pose)
	}
	playable_scripts_fire(scripts[:])
}

@(private = "file")
_pose_make :: proc(b: ^Animation_Binding, allocator: runtime.Allocator) -> Pose {
	return {
		trs   = make([]Pose_Value, len(b.slots), allocator),
		props = make([]Prop_Value, len(b.prop_slots), allocator),
	}
}

@(private = "file")
_eval_node :: proc(
	g: ^Playable_Graph,
	h: Playable_Handle,
	b: ^Animation_Binding,
	out: Pose,
	path_weight: f32,
	scripts: ^[dynamic]Script_Invocation,
	allocator: runtime.Allocator,
) {
	n := playable_node(g, h)
	if n == nil do return
	switch v in n.kind {
	case Playable_Clip:
		clip, ok := animation_clip_load(v.clip)
		if !ok do return
		t := animation_clip_sample_time(clip, playable_node_time(n))
		// Transform rows gather per slot first (Clip_TRS, the one combining
		// rule), allocated on the first transform row, so a clip of property
		// rows alone allocates nothing.
		trs: []Clip_TRS
		// A running game has each row's slot as a number (clip_slots).
		known: []i32
		cursors: []u32
		if len(b.clip_slots) > 0 {
			key := rawptr(raw_data(clip.channels))
			if slots, kept := b.clip_slots[key]; kept && len(slots) == len(clip.channels) {
				known = slots
				cursors = b.clip_cursors[key]
			}
		}
		for &ch, ci in clip.channels {
			// No keys, nothing to contribute: sampling would write zeros over
			// the pose (see animation_clip_apply).
			if len(ch.times) == 0 do continue
			if known != nil && known[ci] < 0 do continue
			if animation_channel_is_property(&ch) {
				idx, found := i32(0), true
				if known != nil {
					idx = known[ci]
				} else {
					idx, found = b.by_prop[_prop_key(ch.target, ch.component, ch.field)]
				}
				if !found do continue
				pval := _animation_channel_sample_value(&ch, t)
				kind := b.prop_slots[idx].loc.kind
				if prop_kind_discrete(kind) {
					out.props[idx] = {val = pval, w = 1}
					continue
				}
				// A continuous slot accumulates floats: an int row converts,
				// a row of another kind does not fit the field and adds nothing.
				f, fok := _channel_value_floats(pval)
				if !fok do continue
				_lane_acc_leaf(&out.props[idx].acc, f, animation_channel_lanes_off(&ch, kind))
				continue
			}
			idx, found := i32(0), true
			if known != nil {
				idx = known[ci]
			} else {
				idx, found = b.by_path[ch.target]
			}
			if !found do continue
			if trs == nil do trs = make([]Clip_TRS, len(out.trs), allocator)
			if cursors != nil {
				animation_trs_add_value(&trs[idx], &ch, animation_channel_sample_at(&ch, t, &cursors[ci]))
			} else {
				animation_trs_add(&trs[idx], &ch, t)
			}
		}
		for &entry, idx in trs {
			pv := &out.trs[idx]
			if entry.pos_lanes != {} do _lane_acc_leaf(&pv.pos, entry.pos, ~entry.pos_lanes)
			if entry.scl_lanes != {} do _lane_acc_leaf(&pv.scl, entry.scl, ~entry.scl_lanes)
			// Euler lanes over the rotation at bind time: the leaf has no
			// current rotation, blending happens before anything is written.
			if animation_trs_has_rotation(entry) {
				pv.rot = animation_trs_rotation(entry, b.slots[idx].default_rot)
				pv.rot_w = 1
			}
		}
	case Playable_Mixer:
		// One input at full weight, a state playing alone: its pose is the
		// mixer's, made straight into `out` with no pose of its own and no
		// pass to add it. What reads a pose reads its values normalized and
		// its weights clamped to 1, so the unscaled pose reads the same.
		only, active := -1, 0
		for inp, i in n.inputs do if inp.weight > PLAYABLE_WEIGHT_EPS {
			active += 1
			only = i
		}
		if active == 1 && n.inputs[only].weight >= 1 {
			_eval_node(g, n.inputs[only].node, b, out, path_weight * n.inputs[only].weight, scripts, allocator)
			return
		}
		for inp in n.inputs {
			if inp.weight <= PLAYABLE_WEIGHT_EPS do continue
			child := _pose_make(b, allocator)
			_eval_node(g, inp.node, b, child, path_weight * inp.weight, scripts, allocator)
			_pose_accumulate(out, child, inp.weight, b)
		}
	case Playable_Layer_Mixer:
		_pose_set_default(out, b)
		for inp in n.inputs {
			if inp.weight <= PLAYABLE_WEIGHT_EPS do continue
			child := _pose_make(b, allocator)
			_eval_node(g, inp.node, b, child, path_weight * inp.weight, scripts, allocator)
			_pose_blend_over(out, child, inp.weight, b)
		}
	case Playable_Script:
		if scripts != nil {
			append(scripts, Script_Invocation{script = v, time = playable_node_time(n), weight = path_weight})
		}
	}
}

// A clip row's contribution into `a`: weight 1 for the row and for each lane
// it animates, nothing in the lanes in `off`. Several rows of one clip on the
// same property (split lanes) each set their own lanes, a lane two rows both
// animate takes the later row's value.
@(private = "file")
_lane_acc_leaf :: proc(a: ^Lane_Acc, v: [4]f32, off: Lane_Set) {
	a.w = 1
	for l in 0 ..< 4 {
		if l in off do continue
		a.v[l] = v[l]
		a.lw[l] = 1
	}
}

// Whether every lane holds a value, which the lane procs then handle as one
// vector. A row of three lanes sets the fourth too (its mask leaves it on).
@(private = "file")
_lanes_all :: #force_inline proc(a: ^Lane_Acc) -> bool {
	return a.lw.x > PLAYABLE_WEIGHT_EPS && a.lw.y > PLAYABLE_WEIGHT_EPS && a.lw.z > PLAYABLE_WEIGHT_EPS && a.lw.w > PLAYABLE_WEIGHT_EPS
}

// Adds a child's lanes at weight `w`. The child counts at its row weight
// clamped to 1, and each lane it animates adds its own normalized value
// (v / lw) at that same weight, so a nested mixer cannot amplify values and a
// lane only some of the child's clips animate counts as fully animated by the
// child.
@(private = "file")
_lane_acc_add :: proc(o: ^Lane_Acc, c: ^Lane_Acc, w: f32) {
	if c.w <= PLAYABLE_WEIGHT_EPS do return
	cw := w * min(c.w, 1)
	// Every lane animated, the usual row: all at once.
	if _lanes_all(c) {
		o.v += cw * (c.v / c.lw)
		o.lw += cw
		o.w += cw
		return
	}
	#no_bounds_check for l in 0 ..< 4 {
		if c.lw[l] <= PLAYABLE_WEIGHT_EPS do continue
		o.v[l] += cw * (c.v[l] / c.lw[l])
		o.lw[l] += cw
	}
	o.w += cw
}

// Blends a layer's lanes over the running result (which holds normalized
// values at weight 1): each lane the layer animates lerps toward the layer's
// value by the layer's effective weight, the other lanes stay.
@(private = "file")
_lane_acc_over :: proc(o: ^Lane_Acc, c: ^Lane_Acc, layer_w: f32) {
	if c.w <= PLAYABLE_WEIGHT_EPS do return
	eff := layer_w * min(c.w, 1)
	// Every lane animated on both sides: all at once.
	if _lanes_all(c) && _lanes_all(o) {
		top := c.v / c.lw
		base := o.v / o.lw
		o.v = base + (top - base) * eff
		o.lw = 1
		o.w = 1
		return
	}
	#no_bounds_check for l in 0 ..< 4 {
		if c.lw[l] <= PLAYABLE_WEIGHT_EPS do continue
		top := c.v[l] / c.lw[l]
		// A lane the base does not hold has nothing to lerp from: the layer
		// takes it.
		base := o.lw[l] > PLAYABLE_WEIGHT_EPS ? o.v[l] / o.lw[l] : top
		o.v[l] = base + (top - base) * eff
		o.lw[l] = 1
	}
	o.w = 1
}

// The written value of an accumulated property, lane by lane:
//   - a lane outside `animated` (no bound row animates it) keeps `cur`, the
//     field's value right now, so an edit of that lane holds
//   - a lane nothing covered this evaluation, or a row at zero weight, rests
//     at the default
//   - otherwise the lane's own blend (v / lw), and below full row weight the
//     rest of the weight from the default
@(private = "file")
_lane_acc_finalize :: proc(a: ^Lane_Acc, animated: Lane_Set, def, cur: [4]f32) -> [4]f32 {
	r := cur
	for l in animated {
		if a.w <= PLAYABLE_WEIGHT_EPS || a.lw[l] <= PLAYABLE_WEIGHT_EPS {
			r[l] = def[l]
			continue
		}
		v := a.v[l] / a.lw[l]
		r[l] = a.w >= 1 ? v : a.w * v + (1 - a.w) * def[l]
	}
	return r
}

// Mixer accumulation: children are normalized (their own weight sums clamped
// to 1) before adding, so nested over-weighted mixers cannot amplify values.
// Continuous property channels, positions and scales accumulate per lane
// (Lane_Acc) — discrete ones (bool/int/enum) cannot lerp, so the DOMINANT
// contributor wins, carrying its raw value and effective weight.
@(private = "file")
_pose_accumulate :: proc(out, child: Pose, w: f32, b: ^Animation_Binding) {
	for i in 0 ..< len(out.props) {
		c := &child.props[i]
		o := &out.props[i]
		if prop_kind_discrete(b.prop_slots[i].loc.kind) {
			if c.w <= PLAYABLE_WEIGHT_EPS do continue
			if eff := w * min(c.w, 1); eff > o.w {
				o.val = c.val
				o.w = eff
			}
			continue
		}
		_lane_acc_add(&o.acc, &c.acc, w)
	}
	// The two lists are as long as the binding's slots: one length to check.
	n := min(len(out.trs), len(child.trs))
	#no_bounds_check for i in 0 ..< n {
		c := &child.trs[i]
		o := &out.trs[i]
		if c.pos.w > PLAYABLE_WEIGHT_EPS do _lane_acc_add(&o.pos, &c.pos, w)
		if c.scl.w > PLAYABLE_WEIGHT_EPS do _lane_acc_add(&o.scl, &c.scl, w)
		if c.rot_w > PLAYABLE_WEIGHT_EPS {
			cw := min(c.rot_w, 1)
			q := (1.0 / c.rot_w) * c.rot
			if o.rot_w > PLAYABLE_WEIGHT_EPS && linalg.dot(o.rot, q) < 0 do q = -q
			o.rot += (w * cw) * q
			o.rot_w += w * cw
		}
	}
}

// The layer stack's base: the default pose, fully weighted, for every property
// any clip animates. Layers then blend over this.
@(private = "file")
_pose_set_default :: proc(out: Pose, b: ^Animation_Binding) {
	for i in 0 ..< len(out.props) {
		s := &b.prop_slots[i]
		if !s.resolved do continue
		if prop_kind_discrete(s.loc.kind) {
			out.props[i] = {val = s.default, w = 1}
			continue
		}
		d, _ := _channel_value_floats(s.default)
		out.props[i] = {acc = _lane_acc_full(d, _prop_slot_lanes(s))}
	}
	for i in 0 ..< len(out.trs) {
		s := &b.slots[i]
		o := &out.trs[i]
		if .Position in s.animated do o.pos = _lane_acc_full({s.default_pos.x, s.default_pos.y, s.default_pos.z, 0}, s.pos_lanes)
		if .Rotation in s.animated {
			o.rot = s.default_rot
			o.rot_w = 1
		}
		if .Scale in s.animated do o.scl = _lane_acc_full({s.default_scl.x, s.default_scl.y, s.default_scl.z, 0}, s.scl_lanes)
	}
}

// `v` at full weight in the lanes of `lanes`.
@(private = "file")
_lane_acc_full :: proc(v: [4]f32, lanes: Lane_Set) -> Lane_Acc {
	a := Lane_Acc{w = 1}
	if lanes == {0, 1, 2, 3} {
		a.v = v
		a.lw = 1
		return a
	}
	for l in lanes {
		a.v[l] = v[l]
		a.lw[l] = 1
	}
	return a
}

// Blend a layer's pose over the running result. A layer covering a channel at
// full weight replaces it, a partially-weighted layer (mid cross-fade, or a
// deliberate layer weight below 1) lerps toward the layer's value. Discrete
// property channels replace when the layer is the dominant contributor.
@(private = "file")
_pose_blend_over :: proc(out, child: Pose, layer_w: f32, b: ^Animation_Binding) {
	for i in 0 ..< len(out.props) {
		c := &child.props[i]
		o := &out.props[i]
		if prop_kind_discrete(b.prop_slots[i].loc.kind) {
			if c.w <= PLAYABLE_WEIGHT_EPS do continue
			if layer_w * min(c.w, 1) >= 0.5 do o.val = c.val
			o.w = 1
			continue
		}
		_lane_acc_over(&o.acc, &c.acc, layer_w)
	}
	n := min(len(out.trs), len(child.trs))
	#no_bounds_check for i in 0 ..< n {
		c := &child.trs[i]
		o := &out.trs[i]
		if c.pos.w > PLAYABLE_WEIGHT_EPS do _lane_acc_over(&o.pos, &c.pos, layer_w)
		if c.scl.w > PLAYABLE_WEIGHT_EPS do _lane_acc_over(&o.scl, &c.scl, layer_w)
		if c.rot_w > PLAYABLE_WEIGHT_EPS {
			eff := layer_w * min(c.rot_w, 1)
			q := (1.0 / c.rot_w) * c.rot
			if linalg.dot(o.rot, q) < 0 do q = -q
			r := linalg.lerp(o.rot, q, eff)
			if l := linalg.length(r); l > PLAYABLE_WEIGHT_EPS do o.rot = r / l
			o.rot_w = 1
		}
	}
}

// --- A graph with exactly one output --------------------------------------------------
//
// What a driver posing a SINGLE target needs, so it does not repeat the
// init/destroy/tick plumbing. A driver with several targets holds a
// Playable_Graph directly and adds an output per target.

Playable_Output :: struct {
	graph: Playable_Graph,
}

playable_output_init :: proc(o: ^Playable_Output, owner: engine.Transform_Handle) {
	playable_graph_init(&o.graph)
	graph_output_add(&o.graph, owner)
}

playable_output_destroy :: proc(o: ^Playable_Output) {
	playable_graph_destroy(&o.graph)
}

// The single output's root, assignable — where the owner hangs its tree.
playable_output_root :: proc(o: ^Playable_Output) -> ^Playable_Handle {
	return &o.graph.outputs[0].root
}

playable_output_binding :: proc(o: ^Playable_Output) -> ^Animation_Binding {
	return &o.graph.outputs[0].binding
}

playable_output_tick :: proc(o: ^Playable_Output) {
	playable_graph_tick(&o.graph)
}

// --- Output -------------------------------------------------------------------------

// Write the pose to the bound transforms. Per property: full weight writes the
// value, partial weight blends toward the bind-time default, zero weight (a
// property some clip animates but nothing covered this evaluation) rests AT
// the default. Per lane of a vector, a lane no bound row animates keeps the
// field's current value (_lane_acc_finalize). Slots whose handle died
// re-resolve here — that covers reparent/delete/reload of the target.
animation_pose_apply :: proc(b: ^Animation_Binding, pose: Pose) {
	prof.zone()
	w := engine.ctx_world()
	n := min(len(pose.trs), len(b.slots))
	// The skeleton the bone slots write to, kept from slot to slot: a
	// character's bones are one skeleton's, so it is looked up once.
	skeleton: ^engine.Skeleton
	skeleton_of: engine.Transform_Handle
	bones: []engine.Bone_Pose
	#no_bounds_check for i in 0 ..< n {
		s := &b.slots[i]
		p := &pose.trs[i]
		if s.resolved && s.bone >= 0 {
			if s.target != skeleton_of {
				skeleton_of = s.target
				skeleton = engine.skeleton_of(s.target)
				bones = nil
				if skeleton != nil {
					bones = engine.skeleton_pose(skeleton)
					engine.skeleton_pose_changed(skeleton)
				}
			}
			if skeleton != nil && skeleton.version == s.bones_version && int(s.bone) < len(bones) {
				bone := &bones[s.bone]
				if .Position in s.animated do bone.position = _finalize_vec(&p.pos, s.pos_lanes, s.default_pos, bone.position)
				if .Rotation in s.animated do bone.rotation = _finalize_quat(p.rot, p.rot_w, s.default_rot)
				if .Scale in s.animated do bone.scale = _finalize_vec(&p.scl, s.scl_lanes, s.default_scl, bone.scale)
				continue
			}
			// The skeleton went away or its bones changed: found again below.
			s.resolved = false
		}
		// One lookup: a target that died answers nil and is found again.
		t := engine.pool_get(&w.transforms, engine.Handle(s.target)) if s.resolved && s.bone < 0 else nil
		if t == nil {
			_binding_resolve(b, s)
			if !s.resolved do continue
			if s.bone >= 0 {
				// A bone again: written from the next frame, with its skeleton.
				skeleton_of = {}
				continue
			}
			t = engine.pool_get(&w.transforms, engine.Handle(s.target))
			if t == nil do continue
		}
		if .Position in s.animated do t.position = _finalize_vec(&p.pos, s.pos_lanes, s.default_pos, t.position)
		if .Rotation in s.animated do t.rotation = _finalize_quat(p.rot, p.rot_w, s.default_rot)
		if .Scale in s.animated do t.scale = _finalize_vec(&p.scl, s.scl_lanes, s.default_scl, t.scale)
	}
	for i in 0 ..< len(pose.props) {
		s := &b.prop_slots[i]
		if !s.resolved || !engine.pool_valid(&w.transforms, engine.Handle(s.target)) {
			_prop_resolve(b, s)
			if !s.resolved do continue
		}
		ptr := _prop_slot_ptr(s)
		if ptr == nil {
			s.resolved = false
			b.bound_all = false // bound again once it has a target
			continue
		}
		p := &pose.props[i]
		if prop_kind_discrete(s.loc.kind) {
			// The winner's raw value rides in val unscaled: it is written only
			// when it is the dominant contributor against the default.
			_prop_write_value(ptr, s.loc.kind, s.loc.leaf, p.w >= 0.5 ? p.val : s.default)
			continue
		}
		def, _ := _channel_value_floats(s.default)
		cur := _prop_read(ptr, s.loc.kind, s.loc.leaf)
		_prop_write_value(ptr, s.loc.kind, s.loc.leaf, _lane_acc_finalize(&p.acc, _prop_slot_lanes(s), def, cur))
	}
}

// Run every collected script callback. Called AFTER animation_pose_apply so
// callbacks never observe a half-evaluated frame.
playable_scripts_fire :: proc(scripts: []Script_Invocation) {
	for s in scripts {
		if s.script.process != nil do s.script.process(s.script.user_data, s.time, s.weight)
	}
}

// A position or scale: _lane_acc_finalize over the first three lanes.
@(private = "file")
_finalize_vec :: proc(a: ^Lane_Acc, animated: Lane_Set, def, cur: [3]f32) -> [3]f32 {
	// Every lane animated and covered at full weight, the usual row: the
	// lanes' own blend, with no lane to keep and no default to mix in.
	if animated >= {0, 1, 2} && a.w >= 1 && a.lw.x > PLAYABLE_WEIGHT_EPS && a.lw.y > PLAYABLE_WEIGHT_EPS && a.lw.z > PLAYABLE_WEIGHT_EPS {
		return a.v.xyz / a.lw.xyz
	}
	r := _lane_acc_finalize(a, animated, {def.x, def.y, def.z, 0}, {cur.x, cur.y, cur.z, 0})
	return r.xyz
}

// A key value as float lanes: floats as they are, an int in the first lane.
// False for a PPtr or a string.
@(private = "file")
_channel_value_floats :: proc(v: Channel_Value) -> ([4]f32, bool) {
	#partial switch x in v {
	case [4]f32: return x, true
	case i64:    return {f32(x), 0, 0, 0}, true
	}
	return {}, false
}

@(private = "file")
_finalize_quat :: proc(acc: [4]f32, w: f32, def: [4]f32) -> [4]f32 {
	if w <= PLAYABLE_WEIGHT_EPS do return def
	q := acc
	if w < 1 {
		d := def
		if linalg.dot(q, d) < 0 do d = -d
		q += (1 - w) * d
	}
	if l := linalg.length(q); l > PLAYABLE_WEIGHT_EPS do return (1.0 / l) * q
	return def
}

// --- Who owns a graph -----------------------------------------------------------------
//
// Several things own a Playable_Graph: an Animation component, a
// TimelineAnimator, the arena shared by one director's animation tracks, and
// the editor's scrub preview. A viewer should not name any of them — it asks
// which graph belongs to a selected object and shows what it gets.
//
// Providers register instead, the same shape the track registry and the
// director drive checks use. Lower `order` wins, so the most live source is
// found first.

Graph_Source :: struct {
	graph: ^Playable_Graph,
	label: string, // shown as the source, e.g. "runtime graph (live)"
	live:  bool,   // real weights and times, not a shape rebuilt from authored data
	order: int,    // the winning provider's order, so a caller can compare objects
}

Graph_Provider :: struct {
	order: int,
	fn:    proc(owner: engine.Transform_Handle) -> (Graph_Source, bool),
}

@(private = "file")
_graph_providers: [dynamic]Graph_Provider

// Process-global, so never the caller's allocator.
playable_graph_register_provider :: proc(order: int, fn: proc(owner: engine.Transform_Handle) -> (Graph_Source, bool)) {
	context.allocator = runtime.default_allocator()
	if _graph_providers == nil do _graph_providers = make([dynamic]Graph_Provider)
	append(&_graph_providers, Graph_Provider{order = order, fn = fn})
}

// The graph to show for `owner`: the lowest-order provider that claims it.
playable_graph_for_object :: proc(owner: engine.Transform_Handle) -> (Graph_Source, bool) {
	best: Graph_Source
	best_order := max(int)
	found := false
	for p in _graph_providers {
		if p.order >= best_order do continue
		src, ok := p.fn(owner)
		if !ok do continue
		src.order = p.order
		best, best_order, found = src, p.order, true
	}
	return best, found
}

// The runtime graph this package owns. The sequencer integration
// (animation/sequencer) registers the TimelineAnimator's (order 10) and the
// director arena's (order 30), the editor its own for the scrub preview and
// the authored shape.
@(phase={key=ImportersInit, order=5})
playable_graph_providers_init :: proc() {
	@(static) done := false
	if done do return
	done = true

	playable_graph_register_provider(20, proc(owner: engine.Transform_Handle) -> (Graph_Source, bool) {
		_, a := engine.transform_get_comp(owner, Animation)
		if a == nil || !a.graph_ready do return {}, false
		return {graph = &a.graph, label = "Animation runtime graph (live)", live = true}, true
	})
}
