package input_actions

// Rebinding (docs/concepts/Rebinding.md): the player gives a mapping of an
// action another control, for a game's controls screen. The asset stays as it
// is and holds the defaults. A rebind is a record over it, by the names of
// the context and the action and the mapping's index, so it still fits after
// the asset gains or loses other actions.
//
// The plugin keeps the rebinds in memory and reads and writes no file:
// `rebinds` gives them and `rebinds_apply` takes them back. With the engine
// plugin installed, the folder `engine/` keeps them in a user file.

import "base:runtime"
import "core:fmt"
import "core:strings"
import "moonhug:libs/input"

// One rebound mapping: `key` in place of the asset's control.
Rebind :: struct {
	context_name: string,
	action:       string,
	mapping:      int,
	key:          Key_Name,
}

// One mapping of an action, by its index in the asset's list.
Mapping_Slot :: struct {
	id:      Action_Id,
	mapping: int,
}

Rebind_Result :: enum u8 {
	Ok,
	// The text names no control (key_parse).
	Unknown_Key,
	// The control gives another kind of value than the mapping's own: a
	// button for a stick, a stick for a button.
	Wrong_Shape,
}

@(private = "file")
_Shape :: enum u8 {
	None,
	Button, // a key, a mouse button, a gamepad button
	Axis,   // the wheel, one gamepad axis
	Axis2,  // the mouse delta, a stick
}

@(private = "file")
_shape :: proc(c: Control) -> _Shape {
	switch c.kind {
	case .None:                              return .None
	case .Key, .Mouse_Button, .Pad_Button:   return .Button
	case .Mouse_Wheel, .Pad_Axis:            return .Axis
	case .Mouse_Delta, .Pad_Stick:           return .Axis2
	}
	return .None
}

// Cross-frame state: default allocator, the strings owned.
@(private = "file")
_rebinds: [dynamic]Rebind

// Goes up with every change of the rebinds, so what saves them knows when.
@(private = "file")
_version: u64

@(private = "file")
_listen: struct {
	active: bool,
	slot:   Mapping_Slot,
	// The control heard, until rebind_heard takes it. Owned.
	heard:  string,
	// The control heard is still held: the actions stay silent until it is
	// up, so the press that picked a key is no press of the action it now
	// drives.
	held:   Control,
}

// --- Reading the mappings ------------------------------------------------------

// How many mappings the action has.
mapping_count :: proc(id: Action_Id) -> int {
	return len(_rt.contexts[id.map_index].actions[id.action_index].mappings)
}

// The control a mapping reads now, as its name ("key:SPACE"): the rebound
// one, else the asset's.
mapping_key :: proc(id: Action_Id, mapping: int, allocator := context.temp_allocator) -> string {
	return _key_string(_binding(id, mapping).key, allocator)
}

// What a mapping feeds of its action: the whole value, or one side of an
// axis, so a controls screen can name the row "Move Up".
mapping_modifier :: proc(id: Action_Id, mapping: int) -> Modifier {
	return _binding(id, mapping).modifier
}

// Whether the mapping reads another control than the asset's.
mapping_rebound :: proc(id: Action_Id, mapping: int) -> bool {
	b := _binding(id, mapping)
	return b.key != b.default_key
}

@(private = "file")
_binding :: proc(id: Action_Id, mapping: int) -> ^_Binding {
	a := &_rt.contexts[id.map_index].actions[id.action_index]
	if mapping < 0 || mapping >= len(a.mappings) do fmt.panicf("input_actions: %s/%s has no mapping %d (it has %d)", _rt.contexts[id.map_index].name, a.name, mapping, len(a.mappings))
	return &a.mappings[mapping]
}

// --- Rebinding ---------------------------------------------------------------------

// Gives a mapping another control, by its name. The asset's own control
// takes the rebind away again. Nothing changes unless the result is Ok.
rebind_set :: proc(id: Action_Id, mapping: int, key: string) -> Rebind_Result {
	b := _binding(id, mapping)
	c, ok := key_parse(key)
	if !ok do return .Unknown_Key
	if _shape(c) != _shape(b.default_key) do return .Wrong_Shape
	m := &_rt.contexts[id.map_index]
	_record(m.name, m.actions[id.action_index].name, mapping, c == b.default_key ? "" : key)
	b.key = c
	return .Ok
}

// The other mappings of the action's context that read `key` now: what a
// rebind of this mapping to `key` would share the control with. The game
// decides what to do about them: refuse, swap, or let both stand.
rebind_conflicts :: proc(id: Action_Id, mapping: int, key: string, allocator := context.temp_allocator) -> []Mapping_Slot {
	out := make([dynamic]Mapping_Slot, allocator)
	c, ok := key_parse(key)
	if !ok do return out[:]
	for &a, j in _rt.contexts[id.map_index].actions {
		for b, k in a.mappings {
			if j == id.action_index && k == mapping do continue
			if b.key == c do append(&out, Mapping_Slot{{id.map_index, j}, k})
		}
	}
	return out[:]
}

// Gives a mapping the asset's control back.
rebind_reset :: proc(id: Action_Id, mapping: int) {
	b := _binding(id, mapping)
	m := &_rt.contexts[id.map_index]
	_record(m.name, m.actions[id.action_index].name, mapping, "")
	b.key = b.default_key
}

// Gives every mapping the asset's control back.
rebind_reset_all :: proc() {
	if len(_rebinds) == 0 do return
	_rebinds_free()
	_version += 1
	_rebinds_reapply()
}

// Writes the record of one mapping: `key` replaces what is there, "" takes
// the record away.
@(private = "file")
_record :: proc(context_name, action: string, mapping: int, key: string) {
	context.allocator = runtime.default_allocator()
	for &r, i in _rebinds {
		if r.context_name != context_name || r.action != action || r.mapping != mapping do continue
		if key == string(r.key) do return
		delete(string(r.key))
		if key == "" {
			delete(r.context_name)
			delete(r.action)
			ordered_remove(&_rebinds, i)
		} else {
			r.key = Key_Name(strings.clone(key))
		}
		_version += 1
		return
	}
	if key == "" do return
	append(&_rebinds, Rebind{strings.clone(context_name), strings.clone(action), mapping, Key_Name(strings.clone(key))})
	_version += 1
}

// --- Listening ---------------------------------------------------------------------

// Starts listening for the control the player presses next, for this
// mapping: a key, a mouse button or a gamepad button. While it listens, and
// until the control heard is up again, no action answers, so the press is
// not also a Jump. The game reads the result with rebind_heard and decides
// what to do with it: the plugin changes no mapping by itself.
rebind_listen :: proc(id: Action_Id, mapping: int) {
	_ = _binding(id, mapping)
	_listen_drop_heard()
	_listen.active = true
	_listen.slot = {id, mapping}
}

// Whether a listen waits for a control.
rebind_listening :: proc() -> bool {
	return _listen.active
}

// Stops listening with nothing heard.
rebind_listen_cancel :: proc() {
	_listen.active = false
	_listen_drop_heard()
}

// The control a listen heard, once: its name and the mapping the listen was
// for. A game's controls screen calls it every frame while it listens:
//
//   if key, slot, ok := rebind_heard(); ok {
//       if key == "key:ESCAPE" do return // the game's own cancel
//       if len(rebind_conflicts(slot.id, slot.mapping, key)) == 0 do rebind_set(slot.id, slot.mapping, key)
//   }
rebind_heard :: proc(allocator := context.temp_allocator) -> (key: string, slot: Mapping_Slot, ok: bool) {
	if _listen.heard == "" do return
	key = strings.clone(_listen.heard, allocator)
	slot = _listen.slot
	_listen_drop_heard()
	return key, slot, true
}

@(private = "file")
_listen_drop_heard :: proc() {
	delete(_listen.heard, runtime.default_allocator())
	_listen.heard = ""
}

// Once per resolve: hears the control of a listen, on the frame's resolve.
// Gives whether the actions stay silent.
@(private)
_rebind_listen_tick :: proc(fixed: bool) -> bool {
	if !fixed {
		if _listen.active {
			if key := key_pressed_now(); key != "" {
				_listen_drop_heard()
				_listen.heard = strings.clone(key, runtime.default_allocator())
				_listen.held, _ = key_parse(key)
				_listen.active = false
			}
		} else if _listen.held.kind != .None {
			if !_down_anywhere(_listen.held) do _listen.held = {}
		}
	}
	return _listen.active || _listen.held.kind != .None
}

// Whether a control is down on any device: the keyboard and mouse with the
// virtual controls, or any gamepad slot.
@(private = "file")
_down_anywhere :: proc(c: Control) -> bool {
	if _, down := _control_read(c, false, {keyboard_mouse = true, gamepad = -1}, true); down do return true
	for pad in 0 ..< input.MAX_GAMEPADS {
		if _, down := _control_read(c, false, {gamepad = pad}, false); down do return true
	}
	return false
}

// --- Keeping the rebinds -------------------------------------------------------------

// The rebinds now, for what saves them. The plugin's own memory: read it,
// do not keep it.
rebinds :: proc() -> []Rebind {
	return _rebinds[:]
}

// Goes up with every change of the rebinds: a saver writes when it differs
// from the value it saved at.
rebinds_version :: proc() -> u64 {
	return _version
}

// Replaces the rebinds with `list`, as read from a file. The list is
// copied. A record that fits no mapping of the asset (the action is gone,
// the index is past the end, the control is unknown or of another shape) is
// kept and changes nothing: a later asset may have its action again.
rebinds_apply :: proc(list: []Rebind) {
	context.allocator = runtime.default_allocator()
	_rebinds_free()
	for r in list {
		append(&_rebinds, Rebind{strings.clone(r.context_name), strings.clone(r.action), r.mapping, Key_Name(strings.clone(string(r.key)))})
	}
	_version += 1
	_rebinds_reapply()
}

@(private = "file")
_rebinds_free :: proc() {
	for &r in _rebinds {
		delete(r.context_name, runtime.default_allocator())
		delete(r.action, runtime.default_allocator())
		delete(string(r.key), runtime.default_allocator())
	}
	clear(&_rebinds)
}

// Puts the rebinds over a built runtime: every mapping reads the asset's
// control, then each record that fits sets its own.
@(private)
_rebinds_reapply :: proc() {
	if !_rt.built do return
	for &m in _rt.contexts {
		for &a in m.actions {
			for &b in a.mappings do b.key = b.default_key
		}
	}
	for r in _rebinds {
		for &m in _rt.contexts {
			if m.name != r.context_name do continue
			for &a in m.actions {
				if a.name != r.action || r.mapping < 0 || r.mapping >= len(a.mappings) do continue
				b := &a.mappings[r.mapping]
				c, ok := key_parse(string(r.key))
				if ok && _shape(c) == _shape(b.default_key) do b.key = c
			}
		}
	}
}

// The game stops: no rebind and no listen stays into the next run.
@(private)
_rebinds_forget :: proc() {
	_rebinds_free()
	delete(_rebinds)
	_rebinds = nil
	_version += 1
	_listen.active = false
	_listen.held = {}
	_listen_drop_heard()
}
