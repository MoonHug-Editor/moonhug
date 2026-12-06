package input_actions

// Players (docs/concepts/Players.md): several players on one machine, each
// with their own devices. A player has its own context stack, its own action
// states and trigger timers, and its own active scheme, and a control read
// for a player comes only from that player's devices.
//
// - Player 0 always exists. Until a second player joins or its devices are
//   set, it reads the keyboard, the mouse and gamepad slot 0.
// - player_join gives a new player its devices. The first join takes them
//   from player 0, which keeps the rest of the keyboard and mouse and
//   gamepad slot 0.
// - player_join_heard tells a "press a button to join" screen that a button
//   went down on a device no player holds.
// - Shared by all players: the installed asset, the rebinds and the rebind
//   listen, and the virtual controls, which feed player 0 only.

import "core:fmt"
import "moonhug:libs/input"

Player :: distinct u8

MAX_PLAYERS :: 4

// The devices a player reads: the keyboard and mouse, and one gamepad slot
// of moonhug:libs/input, -1 for none.
Player_Devices :: struct {
	keyboard_mouse: bool,
	gamepad:        int,
}

@(private = "file")
_First :: enum u8 {
	None,
	Keyboard_Mouse,
	Gamepad,
}

// Fixed size, no allocation.
@(private = "file")
_players: struct {
	joined:  [MAX_PLAYERS]bool, // player 0's is not used: it is always joined
	devices: [MAX_PLAYERS]Player_Devices,
	// Player 0 holds only its devices in `devices`: a second player joined,
	// or player_devices_set(0, ...) was called.
	assigned: bool,
	// Until then, the device player 0 used first. It counts as held by
	// player 0 for player_join_heard, the other one does not.
	first: _First,
	// This frame's player_join_heard.
	heard:    Player_Devices,
	heard_ok: bool,
}

// Joins a new player with `devices`: the lowest player not joined. Panics
// when MAX_PLAYERS have joined. The first join takes the devices from player
// 0, which keeps the others of its default ones.
player_join :: proc(devices: Player_Devices) -> Player {
	_devices_check(devices)
	for p in 1 ..< MAX_PLAYERS {
		if _players.joined[p] do continue
		if !_players.assigned {
			_players.assigned = true
			_players.devices[0] = {keyboard_mouse = !devices.keyboard_mouse, gamepad = devices.gamepad == 0 ? -1 : 0}
			_scheme_fit(0)
		}
		_players.joined[p] = true
		_players.devices[p] = devices
		_scheme_drop(Player(p))
		_scheme_fit(Player(p))
		// Each slot belongs to a player now: no pad moves into a freed slot 0.
		input.gamepad_slots_pinned(true)
		return Player(p)
	}
	fmt.panicf("input_actions: player_join with all %d players joined", MAX_PLAYERS)
}

// A player leaves: its contexts are popped, its actions read as released and
// zero, and its devices are free to join again. Panics for player 0 and for a
// player that has not joined.
player_leave :: proc(p: Player) {
	if p == 0 do panic("input_actions: player 0 never leaves")
	_player_check(p)
	for len(_rt.stack[p]) > 0 do _map_pop(_rt.stack[p][0], p)
	_players.joined[p] = false
	_players.devices[p] = {}
	_scheme_drop(p)
	input.gamepad_slots_pinned(player_count() > 1)
}

// Whether a player has joined. Player 0 always has.
player_joined :: proc(p: Player) -> bool {
	return p == 0 || _players.joined[p]
}

// How many players have joined, player 0 counted.
player_count :: proc() -> int {
	n := 1
	for j, p in _players.joined do if p > 0 && j do n += 1
	return n
}

// The devices a player reads. Panics for a player that has not joined.
player_devices :: proc(p: Player) -> Player_Devices {
	_player_check(p)
	if p == 0 && !_players.assigned do return {keyboard_mouse = true, gamepad = 0}
	return _players.devices[p]
}

// Gives a player other devices. For player 0 it ends the defaults: from now
// on it holds only these. Panics for a player that has not joined.
player_devices_set :: proc(p: Player, devices: Player_Devices) {
	_player_check(p)
	_devices_check(devices)
	if p == 0 do _players.assigned = true
	_players.devices[p] = devices
	_scheme_fit(p)
}

// A device that no joined player holds had a button go down in this frame:
// a key or a mouse button for the keyboard and mouse, a button for a gamepad
// slot. For a "press a button to join" screen, which joins a player with the
// devices given. Before any join, player 0 holds the one of its devices it
// used first, so the other one can join.
player_join_heard :: proc() -> (devices: Player_Devices, ok: bool) {
	return _players.heard, _players.heard_ok
}

@(private)
_player_check :: proc(p: Player) {
	if p >= MAX_PLAYERS do fmt.panicf("input_actions: player %d is past MAX_PLAYERS (%d)", p, MAX_PLAYERS)
	if !player_joined(p) do fmt.panicf("input_actions: player %d has not joined", p)
}

@(private = "file")
_devices_check :: proc(d: Player_Devices) {
	if d.gamepad < -1 || d.gamepad >= input.MAX_GAMEPADS do fmt.panicf("input_actions: gamepad slot %d is not -1 or 0 ..< %d", d.gamepad, input.MAX_GAMEPADS)
}

// Once per frame, before the schemes: what player_join_heard reports.
@(private)
_players_tick :: proc() {
	_players.heard_ok = false
	km := _keyboard_mouse_pressed()
	pads: [input.MAX_GAMEPADS]bool
	for &down, pad in pads {
		for i in 0 ..< input.MAX_PAD_BUTTONS do if input.gamepad_pressed(input.Gamepad_Button(i), pad) { down = true; break }
	}
	held_km: bool
	held_pads: [input.MAX_GAMEPADS]bool
	if _players.assigned {
		for p in 0 ..< MAX_PLAYERS {
			if !player_joined(Player(p)) do continue
			d := _players.devices[p]
			held_km ||= d.keyboard_mouse
			if d.gamepad >= 0 do held_pads[d.gamepad] = true
		}
	} else {
		if _players.first == .None {
			if km do _players.first = .Keyboard_Mouse
			else if pads[0] do _players.first = .Gamepad
		}
		switch _players.first {
		case .None:
		case .Keyboard_Mouse: held_km = true
		case .Gamepad:        held_pads[0] = true
		}
	}
	if km && !held_km {
		_players.heard, _players.heard_ok = {keyboard_mouse = true, gamepad = -1}, true
		return
	}
	for down, pad in pads {
		if !down || held_pads[pad] do continue
		_players.heard, _players.heard_ok = {gamepad = pad}, true
		return
	}
}

// A key or a mouse button went down in this frame. A mouse press the system
// makes from a finger does not count.
@(private = "file")
_keyboard_mouse_pressed :: proc() -> bool {
	for i in 0 ..< input.MAX_KEYS do if input.key_pressed(input.Key(i)) do return true
	if input.mouse_is_touch() do return false
	for b in input.Mouse_Button do if input.mouse_pressed(b) do return true
	return false
}

// The game stops: only player 0 stays, on its default devices.
@(private)
_players_forget :: proc() {
	_players = {}
	input.gamepad_slots_pinned(false)
}
