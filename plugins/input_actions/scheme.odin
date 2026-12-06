package input_actions

// Control schemes (docs/concepts/ControlSchemes.md): which kind of device the
// player uses now, so a game shows the prompt of that device, "Space" for a
// keyboard and "Pad South" for a gamepad, and a controls screen lists an
// action's mappings by device.
//
// There are three schemes. A control's scheme is its device: a key, a mouse
// button and the wheel are Keyboard_Mouse, a gamepad button, axis and stick
// are Gamepad. Touch is the on-screen controls (virtual.odin): no mapping
// belongs to it, since an on-screen control drives a device's control. The
// asset names no schemes.
//
// The active scheme follows the device used last: a key, a mouse button or
// the wheel, a gamepad button, a gamepad axis past half its travel, or a
// virtual control going down. Mouse movement does not count, so a nudge of
// the desk changes no prompt, and neither does the mouse press the system
// makes from a finger.
//
// Each player has its own active scheme, from the devices it holds
// (player.odin). The virtual controls count for player 0 only.

import "core:math"
import "core:strings"
import "moonhug:libs/input"

Scheme :: enum u8 {
	Keyboard_Mouse,
	Gamepad,
	Touch, // on-screen controls: no mapping is of this scheme
}

// By player.
@(private = "file")
_scheme: [MAX_PLAYERS]struct {
	active:  Scheme,
	changed: bool,
}

// The scheme of the device the player used last. Keyboard_Mouse until a
// gamepad is used.
scheme_active :: proc(player := Player(0)) -> Scheme {
	return _scheme[player].active
}

// Whether the player's active scheme changed in this frame: the moment to
// redraw the prompts.
scheme_changed :: proc(player := Player(0)) -> bool {
	return _scheme[player].changed
}

// Makes a scheme the player's active one, for a game that picks it in its
// own settings. The next device used changes it again.
scheme_set :: proc(s: Scheme, player := Player(0)) {
	if s == _scheme[player].active do return
	_scheme[player].active = s
	_scheme[player].changed = true
}

// The scheme a control belongs to, by its name ("key:SPACE"). false for a
// name of no control.
key_scheme :: proc(key: string) -> (s: Scheme, ok: bool) {
	c := key_parse(key) or_return
	return _control_scheme(c), true
}

// The scheme of the control a mapping reads now.
mapping_scheme :: proc(id: Action_Id, mapping: int) -> Scheme {
	a := &_rt.contexts[id.map_index].actions[id.action_index]
	return _control_scheme(a.mappings[mapping].key)
}

// The action's first mapping of a scheme, for its prompt. false when the
// action has none for that device.
mapping_of_scheme :: proc(id: Action_Id, s: Scheme) -> (mapping: int, ok: bool) {
	a := &_rt.contexts[id.map_index].actions[id.action_index]
	for b, i in a.mappings {
		if b.key.kind != .None && _control_scheme(b.key) == s do return i, true
	}
	return 0, false
}

// A control's name as text for the player: "key:SPACE" is "Space",
// "key:LEFT_SHIFT" is "Left Shift", "mouse:Left" is "Mouse Left",
// "pad:SOUTH" is "Pad South". A game with button pictures maps the control
// names to its own art instead.
key_label :: proc(key: string, allocator := context.temp_allocator) -> string {
	colon := strings.index_byte(key, ':')
	if colon < 0 do return strings.clone(key, allocator)
	b := strings.builder_make(allocator)
	switch key[:colon] {
	case "mouse": strings.write_string(&b, "Mouse ")
	case "pad":   strings.write_string(&b, "Pad ")
	}
	word_start := true
	for r in key[colon + 1:] {
		switch {
		case r == '_':
			strings.write_byte(&b, ' ')
			word_start = true
		case word_start:
			strings.write_rune(&b, r)
			word_start = false
		case r >= 'A' && r <= 'Z':
			strings.write_rune(&b, r + ('a' - 'A'))
		case:
			strings.write_rune(&b, r)
		}
	}
	return strings.to_string(b)
}

// The text of an action's prompt now: the label of its first mapping of the
// player's active scheme, else of its first mapping of any. "" for an action
// with no mapping. On Touch it is the first mapping's: a game hides its
// prompts there.
prompt :: proc(id: Action_Id, allocator := context.temp_allocator, player := Player(0)) -> string {
	a := &_rt.contexts[id.map_index].actions[id.action_index]
	if len(a.mappings) == 0 do return ""
	mapping, _ := mapping_of_scheme(id, _scheme[player].active)
	return key_label(_key_string(a.mappings[mapping].key, context.temp_allocator), allocator)
}

@(private = "file")
_control_scheme :: proc(c: Control) -> Scheme {
	switch c.kind {
	case .None, .Key, .Mouse_Button, .Mouse_Delta, .Mouse_Wheel: return .Keyboard_Mouse
	case .Pad_Button, .Pad_Axis, .Pad_Stick:                     return .Gamepad
	}
	return .Keyboard_Mouse
}

// Once per frame's resolve: the device a player used in this frame, of the
// ones it holds, becomes its active scheme.
@(private)
_scheme_tick :: proc() {
	virtual := _virtual_used_take()
	for p in 0 ..< MAX_PLAYERS {
		_scheme[p].changed = false
		if !player_joined(Player(p)) do continue
		d := player_devices(Player(p))
		used := _scheme[p].active
		switch {
		case p == 0 && virtual:                             used = .Touch
		case d.gamepad >= 0 && _pad_used(d.gamepad):        used = .Gamepad
		case d.keyboard_mouse && _keyboard_mouse_used():    used = .Keyboard_Mouse
		}
		scheme_set(used, Player(p))
	}
}

// A player's devices changed: an active scheme of a device it no longer
// holds becomes the scheme of one it holds. Touch stays.
@(private)
_scheme_fit :: proc(player: Player) {
	d := player_devices(player)
	#partial switch _scheme[player].active {
	case .Keyboard_Mouse: if !d.keyboard_mouse && d.gamepad >= 0 do scheme_set(.Gamepad, player)
	case .Gamepad:        if d.gamepad < 0 && d.keyboard_mouse do scheme_set(.Keyboard_Mouse, player)
	}
}

// A player leaves: the next one in its place starts on Keyboard_Mouse.
@(private)
_scheme_drop :: proc(player: Player) {
	_scheme[player] = {}
}

@(private)
_keyboard_mouse_used :: proc() -> bool {
	for i in 0 ..< input.MAX_KEYS do if input.key_pressed(input.Key(i)) do return true
	// A mouse press the system makes from a finger is no mouse use.
	if !input.mouse_is_touch() {
		for b in input.Mouse_Button do if input.mouse_pressed(b) do return true
	}
	return input.wheel() != 0
}

@(private = "file")
_pad_used :: proc(pad: int) -> bool {
	for i in 0 ..< input.MAX_PAD_BUTTONS do if input.gamepad_pressed(input.Gamepad_Button(i), pad) do return true
	for i in 0 ..< input.MAX_PAD_AXES do if math.abs(input.gamepad_axis(input.Gamepad_Axis(i), pad)) > 0.5 do return true
	return false
}

// The game stops: the next run starts on Keyboard_Mouse.
@(private)
_scheme_forget :: proc() {
	_scheme = {}
}
