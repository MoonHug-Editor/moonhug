// Input abstraction: the ONLY package that touches the input side of the
// underlying libraries. Call sites (app, editor, packages) import this and
// never read SDL — the platform layer (gfx.poll_events) feeds events in via
// frame_reset/apply_event and everything else reads the per-frame snapshot.
// Polling style is preserved (input.key_down(.W)), the event-driven model is
// contained here.
package input

import "base:runtime"
import "core:strings"
import sdl "vendor:sdl3"
import core "moonhug:libs/core"

// SDL scancodes are physical key positions (WASD stays WASD on AZERTY
// hardware layouts too). The TYPE is re-exported so call sites only import
// this package; the values being SDL's is an implementation detail.
Key :: sdl.Scancode

Mouse_Button :: enum u8 {
	Left,
	Right,
	Middle,
	Back,    // the first side button
	Forward, // the second side button
}

// The gamepad's buttons and axes in SDL's layout names (SOUTH is the bottom
// face button on every pad). Up to MAX_GAMEPADS pads are read, each in a
// slot: a pad takes the lowest free slot when it connects and frees it when
// it disconnects. A pad that connects while every slot is taken waits and
// takes the next slot that frees. The gamepad procs read slot 0 unless they
// are given another `pad`.
//
// When slot 0's pad disconnects and no waiting pad takes the slot, the pad
// of the lowest other slot moves into slot 0, so a one-player game keeps
// reading the pad left. gamepad_slots_pinned turns this off for games where
// each slot belongs to a player.
Gamepad_Button :: sdl.GamepadButton
Gamepad_Axis :: sdl.GamepadAxis

MAX_KEYS :: 512
MAX_TOUCHES :: 10

// One finger on a touch screen: `touches` gives the ones that are down, and
// for one more frame the ones that came up.
Touch :: struct {
	id:       u64,    // the same for as long as the finger stays down
	position: [2]f32, // viewport coordinates, y down, as mouse_position
	delta:    [2]f32, // movement this frame
	began:    bool,   // went down this frame
	ended:    bool,   // came up this frame, or the system took it away
	down:     bool,
}

@(private)
_Touch_State :: struct {
	id:    u64,
	pos:   [2]f32, // window points
	delta: [2]f32,
	began, ended, down: bool,
}
MAX_PAD_BUTTONS :: 32
MAX_PAD_AXES :: 8
MAX_GAMEPADS :: 4

_input: struct {
	key_down:       [MAX_KEYS]bool,
	key_pressed:    [MAX_KEYS]bool,
	key_released:   [MAX_KEYS]bool,
	key_repeated:   [MAX_KEYS]bool, // pressed this frame, or repeated by the system while held
	mouse_down:     [Mouse_Button]bool,
	mouse_pressed:  [Mouse_Button]bool,
	mouse_released: [Mouse_Button]bool,
	mouse_pos:      [2]f32,
	mouse_delta:    [2]f32,
	wheel_y:        f32,
	wheel_x:        f32, // positive to the right
	text_runes:     [dynamic]rune, // text typed this frame
	touches:        [MAX_TOUCHES]_Touch_State, // the fingers on a touch screen
	touch_count:    int,
	mouse_touch:    bool, // the last mouse event was made by the system from a finger
	// The gamepads by slot, nil for a free slot.
	pads:           [MAX_GAMEPADS]^sdl.Gamepad,
	// No pad moves into a freed slot 0 (gamepad_slots_pinned).
	pads_pinned:    bool,
	pad_down:       [MAX_GAMEPADS][MAX_PAD_BUTTONS]bool,
	pad_pressed:    [MAX_GAMEPADS][MAX_PAD_BUTTONS]bool,
	pad_released:   [MAX_GAMEPADS][MAX_PAD_BUTTONS]bool,
	pad_axis:       [MAX_GAMEPADS][MAX_PAD_AXES]f32, // sticks -1..1, triggers 0..1
	fixed_pad_down:          [MAX_GAMEPADS][MAX_PAD_BUTTONS]bool,
	fixed_pad_pressed:       [MAX_GAMEPADS][MAX_PAD_BUTTONS]bool,
	fixed_pad_released:      [MAX_GAMEPADS][MAX_PAD_BUTTONS]bool,
	fixed_pad_pressed_accum: [MAX_GAMEPADS][MAX_PAD_BUTTONS]bool,
	fixed_pad_released_accum: [MAX_GAMEPADS][MAX_PAD_BUTTONS]bool,
	is_focused:     bool,
	focus_edge:     bool, // gained focus this frame — drives the editor asset refresh

	// The game's screen: mouse_position is relative to it and viewport_size
	// is what games measure the screen with. The whole window by default
	// (platform sets it every frame); the editor sets it to the Game window's
	// image instead, in which case the platform leaves it alone.
	viewport_pos:    [2]f32,
	viewport_size:   [2]f32,
	viewport_custom: bool,
	// Application focus (core.application_is_focused, docs/core/Simulate.md):
	// the window's focus standalone, the Game window's in the editor, which
	// sets it itself (focus_custom). Game reads report nothing while the
	// application is unfocused and inside the game scope; the editor's own
	// reads sit outside the scope. The raw state keeps tracking, so a key
	// held across the gap reads as down once focus returns.
	focus_custom:    bool,
	game_scope:      bool,
	unfocused_mouse: [2]f32, // the mouse where focus left; mouse_position holds it
	relative:        bool,   // relative mouse mode: the global cursor is meaningless

	// Fixed-tick input latching (plugins/engine/docs/FixedTick.md): edges ACCUMULATE across
	// frames and are consumed once per fixed tick (fixed_latch), so a press
	// shorter than a tick still registers on the next tick. The non-accum
	// fields are the latched view fixed-update code reads.
	fixed_key_pressed_accum:    [MAX_KEYS]bool,
	fixed_key_released_accum:   [MAX_KEYS]bool,
	fixed_mouse_pressed_accum:  [Mouse_Button]bool,
	fixed_mouse_released_accum: [Mouse_Button]bool,
	fixed_key_pressed:          [MAX_KEYS]bool,
	fixed_key_released:         [MAX_KEYS]bool,
	fixed_key_down:             [MAX_KEYS]bool,
	fixed_mouse_pressed:        [Mouse_Button]bool,
	fixed_mouse_released:       [Mouse_Button]bool,
	fixed_mouse_down:           [Mouse_Button]bool,

	// Lifetime diagnostics (never reset): raw SDL event counts, for the
	// editor's Input Debug window — discriminates "SDL stopped delivering
	// key events" from "imgui state stuck" when keyboard input dies.
	dbg_key_down:     u64,
	dbg_key_up:       u64,
	dbg_focus_gained: u64,
	dbg_focus_lost:   u64,
}

// The window relative mouse mode acts on; set once by the platform layer.
_window: ^sdl.Window

// --- Platform feed (gfx only) -------------------------------------------------

// attach_window registers the window relative mouse mode acts on. Called by
// gfx.init right after window creation.
//
// With `adopted` the window and SDL were running before this session (a
// reloaded editor, gfx.Kept), so no event reports what is already true: the
// focus is read from SDL and the connected gamepads are opened here.
attach_window :: proc(window: ^sdl.Window, adopted := false) {
	_window = window
	if !adopted do return
	_input.is_focused = sdl.GetKeyboardFocus() != nil
	for slot in 0 ..< MAX_GAMEPADS do _pad_fill(slot, 0)
}

// detach_window ends the session's use of the window, before gfx destroys it
// or keeps it for the next session: the gamepads are closed and the mouse is
// free again.
detach_window :: proc() {
	for &pad in _input.pads {
		if pad == nil do continue
		sdl.CloseGamepad(pad)
		pad = nil
	}
	if _window != nil && _input.relative do _ = sdl.SetWindowRelativeMouseMode(_window, false)
	_window = nil
}

// default_viewport is the platform's per-frame default (the window), taken
// only while no host has set its own.
default_viewport :: proc(size: [2]f32) {
	if _input.viewport_custom do return
	_input.viewport_pos = {}
	_input.viewport_size = size
}

// set_viewport declares the game's screen in window coordinates: an editor
// hosting the game in a panel calls it every frame with the panel's image.
set_viewport :: proc(pos, size: [2]f32) {
	_input.viewport_pos = pos
	_input.viewport_size = size
	_input.viewport_custom = true
}

// The game's screen size, the pair to mouse_position for unprojecting.
viewport_size :: proc() -> [2]f32 {
	return _input.viewport_size
}

mouse_in_viewport :: proc() -> bool {
	p := _mouse_pos() - _input.viewport_pos
	return p.x >= 0 && p.y >= 0 && p.x < _input.viewport_size.x && p.y < _input.viewport_size.y
}

// set_app_focused is the host's statement of application focus (the editor:
// the Game window during a run). Set every frame or on change, only a change
// does anything: losing focus freezes the mouse where it was and drops the
// fixed-tick edges nothing consumed; gaining it seeds them from this frame's
// edges, so the click that gives focus reaches the game like in Unity while
// clicks from before it do not (apply_event skips the accumulators while
// unfocused).
set_app_focused :: proc(on: bool) {
	_input.focus_custom = true
	_apply_app_focus(on)
}

// The window's focus, applied unless a host owns the application focus.
@(private = "file")
_platform_app_focus :: proc(on: bool) {
	if _input.focus_custom do return
	_apply_app_focus(on)
}

@(private = "file")
_apply_app_focus :: proc(on: bool) {
	if on == core.application_is_focused() do return
	core.application_set_focused(on)
	if !on {
		_input.unfocused_mouse = _input.mouse_pos
		_input.fixed_key_pressed_accum = {}
		_input.fixed_key_released_accum = {}
		_input.fixed_mouse_pressed_accum = {}
		_input.fixed_mouse_released_accum = {}
		return
	}
	for i in 0 ..< MAX_KEYS {
		if _input.key_pressed[i] do _input.fixed_key_pressed_accum[i] = true
		if _input.key_released[i] do _input.fixed_key_released_accum[i] = true
	}
	for b in Mouse_Button {
		if _input.mouse_pressed[b] do _input.fixed_mouse_pressed_accum[b] = true
		if _input.mouse_released[b] do _input.fixed_mouse_released_accum[b] = true
	}
}

// set_game_scope marks the stretch of the frame where the focus gate applies
// to reads. A standalone app sets it once; the editor opens it around the
// simulation tick and closes it after, so its own windows read freely.
set_game_scope :: proc(on: bool) {
	_input.game_scope = on
}

@(private = "file")
_hidden :: proc() -> bool {
	return !core.application_is_focused() && _input.game_scope
}

// Drops every pending press and release, per-frame and fixed-tick
// accumulated. A host calls it when a run starts, so clicks from before the
// run (the Play button itself) never reach the first tick.
reset_edges :: proc() {
	_input.key_pressed = {}
	_input.key_released = {}
	_input.key_repeated = {}
	_input.mouse_pressed = {}
	_input.mouse_released = {}
	_input.wheel_y = 0
	_input.wheel_x = 0
	clear(&_input.text_runes)
	_input.fixed_key_pressed_accum = {}
	_input.fixed_key_released_accum = {}
	_input.fixed_mouse_pressed_accum = {}
	_input.fixed_mouse_released_accum = {}
}

@(private = "file")
_mouse_pos :: proc() -> [2]f32 {
	return _input.unfocused_mouse if _hidden() else _input.mouse_pos
}

// A mouse position SDL reports in the coordinates of window `window_id`, in
// the attached window's coordinates. The two differ for the editor's floating
// windows: a Game window floating beside the main window gets its mouse in
// the same coordinates as when docked.
@(private)
_in_main_window :: proc(window_id: sdl.WindowID, x, y: f32) -> [2]f32 {
	if _window == nil || window_id == 0 || window_id == sdl.GetWindowID(_window) do return {x, y}
	other := sdl.GetWindowFromID(window_id)
	if other == nil do return {x, y}
	ox, oy, mx, my: i32
	if !sdl.GetWindowPosition(other, &ox, &oy) || !sdl.GetWindowPosition(_window, &mx, &my) do return {x, y}
	return {x + f32(ox - mx), y + f32(oy - my)}
}

// sync_global_mouse keeps mouse_pos following the cursor outside the window
// while the window has focus (SDL stops sending motion at the edge), as a
// windowed game expects when aiming. Called by the platform after the
// frame's events. Skipped in relative mode, where the cursor is pinned, and
// in a browser.
sync_global_mouse :: proc() {
	// A browser has no screen position of the pointer or of the page: the
	// mouse events alone are right there.
	when ODIN_ARCH == .wasm32 do return
	if _window == nil || !_input.is_focused || _input.relative do return
	gx, gy: f32
	_ = sdl.GetGlobalMouseState(&gx, &gy)
	wx, wy: i32
	if !sdl.GetWindowPosition(_window, &wx, &wy) do return
	_input.mouse_pos = {gx - f32(wx), gy - f32(wy)}
}

// frame_reset clears the per-frame edges. Called by gfx.poll_events at the
// start of every frame, before events apply.
frame_reset :: proc() {
	_input.key_pressed = {}
	_input.key_released = {}
	_input.key_repeated = {}
	_input.mouse_pressed = {}
	_input.mouse_released = {}
	_input.pad_pressed = {}
	_input.pad_released = {}
	_input.mouse_delta = {}
	_input.wheel_y = 0
	_input.wheel_x = 0
	_input.focus_edge = false
	clear(&_input.text_runes)
	// Fingers that came up last frame are gone. The rest start a new frame.
	kept := 0
	for t in _input.touches[:_input.touch_count] {
		if t.ended do continue
		_input.touches[kept] = t
		_input.touches[kept].began = false
		_input.touches[kept].delta = {}
		kept += 1
	}
	_input.touch_count = kept
}

// apply_event folds one SDL event into the snapshot. Called by
// gfx.poll_events for every polled event.
apply_event :: proc(e: ^sdl.Event) {
	#partial switch e.type {
	case .KEY_DOWN:
		_input.dbg_key_down += 1
		sc := int(e.key.scancode)
		if sc >= 0 && sc < MAX_KEYS {
			if !e.key.repeat {
				_input.key_pressed[sc] = true
				if core.application_is_focused() do _input.fixed_key_pressed_accum[sc] = true
			}
			_input.key_repeated[sc] = true
			_input.key_down[sc] = true
		}
	case .KEY_UP:
		_input.dbg_key_up += 1
		sc := int(e.key.scancode)
		if sc >= 0 && sc < MAX_KEYS {
			_input.key_released[sc] = true
			if core.application_is_focused() do _input.fixed_key_released_accum[sc] = true
			_input.key_down[sc] = false
		}
	case .FINGER_DOWN, .FINGER_MOTION, .FINGER_UP, .FINGER_CANCELED:
		// A trackpad reports its fingers too: they move the cursor and are
		// no touches on the screen.
		// Asked only with a window: events fed in without one are tests'.
		if _window != nil {
			#partial switch sdl.GetTouchDeviceType(e.tfinger.touchID) {
			case .INDIRECT_ABSOLUTE, .INDIRECT_RELATIVE: return
			}
		}
		id := u64(e.tfinger.fingerID)
		size := _window_size()
		slot := -1
		for t, i in _input.touches[:_input.touch_count] do if t.id == id && !t.ended do slot = i
		if e.type == .FINGER_DOWN {
			if slot < 0 {
				if _input.touch_count >= MAX_TOUCHES do return
				slot = _input.touch_count
				_input.touch_count += 1
			}
			_input.touches[slot] = {id = id, pos = {e.tfinger.x, e.tfinger.y} * size, began = true, down = true}
			return
		}
		if slot < 0 do return
		t := &_input.touches[slot]
		pos := [2]f32{e.tfinger.x, e.tfinger.y} * size
		t.delta += pos - t.pos
		t.pos = pos
		if e.type != .FINGER_MOTION do t.ended, t.down = true, false
	case .MOUSE_MOTION:
		_input.mouse_touch = e.motion.which == sdl.TOUCH_MOUSEID
		_input.mouse_pos = _in_main_window(e.motion.windowID, e.motion.x, e.motion.y)
		_input.mouse_delta += {e.motion.xrel, e.motion.yrel}
	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		_input.mouse_touch = e.button.which == sdl.TOUCH_MOUSEID
		btn: Mouse_Button
		switch e.button.button {
		case 1: btn = .Left
		case 2: btn = .Middle
		case 3: btn = .Right
		case 4: btn = .Back
		case 5: btn = .Forward
		case:   return
		}
		_input.mouse_pos = _in_main_window(e.button.windowID, e.button.x, e.button.y)
		if e.button.down {
			_input.mouse_down[btn] = true
			_input.mouse_pressed[btn] = true
			if core.application_is_focused() do _input.fixed_mouse_pressed_accum[btn] = true
		} else {
			_input.mouse_down[btn] = false
			_input.mouse_released[btn] = true
			if core.application_is_focused() do _input.fixed_mouse_released_accum[btn] = true
		}
	case .MOUSE_WHEEL:
		_input.wheel_y += e.wheel.y
		_input.wheel_x += e.wheel.x
	case .GAMEPAD_ADDED:
		if _pad_slot(e.gdevice.which) >= 0 do return
		for pad, slot in _input.pads {
			if pad != nil do continue
			_input.pads[slot] = sdl.OpenGamepad(e.gdevice.which)
			break
		}
	case .GAMEPAD_REMOVED:
		slot := _pad_slot(e.gdevice.which)
		if slot < 0 do return
		sdl.CloseGamepad(_input.pads[slot])
		_input.pads[slot] = nil
		_input.pad_down[slot] = {}
		_input.pad_axis[slot] = {}
		// A pad still connected and in no slot takes the slot.
		_pad_fill(slot, e.gdevice.which)
		if slot == 0 && _input.pads[0] == nil && !_input.pads_pinned do _pad_move_to_first()
	case .GAMEPAD_BUTTON_DOWN, .GAMEPAD_BUTTON_UP:
		slot := _pad_slot(e.gbutton.which)
		if slot < 0 do return
		_pad_button(slot, int(e.gbutton.button), e.gbutton.down)
	case .GAMEPAD_AXIS_MOTION:
		slot := _pad_slot(e.gaxis.which)
		if slot < 0 do return
		_pad_axis(slot, int(e.gaxis.axis), f32(e.gaxis.value) / 32767)
	case .TEXT_INPUT:
		// Kept for the process, whatever context the event comes in with.
		if _input.text_runes.allocator.procedure == nil do _input.text_runes = make([dynamic]rune, runtime.default_allocator())
		for r in string(e.text.text) {
			append(&_input.text_runes, r)
		}
	case .WINDOW_FOCUS_GAINED:
		_input.dbg_focus_gained += 1
		_input.focus_edge = !_input.is_focused
		_input.is_focused = true
		_platform_app_focus(true)
	case .WINDOW_FOCUS_LOST:
		_input.dbg_focus_lost += 1
		// Focus moving to another window of this app (a floating editor
		// window) keeps the app focused: SDL already names the new window.
		if sdl.GetKeyboardFocus() != nil do return
		_input.is_focused = false
		_platform_app_focus(false)
	}
}

// The slot of the open gamepad with SDL id `id`, -1 when none holds it.
@(private = "file")
_pad_slot :: proc(id: sdl.JoystickID) -> int {
	for pad, slot in _input.pads do if pad != nil && sdl.GetGamepadID(pad) == id do return slot
	return -1
}

// Opens into the free `slot` the first connected gamepad that is in no slot,
// other than `gone` (a pad being removed, 0 for none). The slot stays free
// when there is none.
@(private = "file")
_pad_fill :: proc(slot: int, gone: sdl.JoystickID) {
	if _input.pads[slot] != nil do return
	count: i32
	ids := sdl.GetGamepads(&count)
	if ids == nil do return
	defer sdl.free(ids)
	for id in ids[:count] {
		if id == gone || _pad_slot(id) >= 0 do continue
		_input.pads[slot] = sdl.OpenGamepad(id)
		return
	}
}

// Moves the pad of the lowest occupied slot above 0 into the free slot 0,
// with its held buttons and axes. A button held across the move reads as
// still held, with no new press.
@(private = "file")
_pad_move_to_first :: proc() {
	for from in 1 ..< MAX_GAMEPADS {
		if _input.pads[from] == nil do continue
		_input.pads[0] = _input.pads[from]
		_input.pad_down[0] = _input.pad_down[from]
		_input.pad_axis[0] = _input.pad_axis[from]
		_input.pads[from] = nil
		_input.pad_down[from] = {}
		_input.pad_axis[from] = {}
		return
	}
}

// With `pinned`, a pad stays in its slot when slot 0's pad disconnects, for
// a game where each slot belongs to a player. Off by default: the pad left
// moves into slot 0.
gamepad_slots_pinned :: proc(pinned: bool) {
	_input.pads_pinned = pinned
}

@(private = "file")
_pad_button :: proc(slot, b: int, down: bool) {
	if b < 0 || b >= MAX_PAD_BUTTONS do return
	if down {
		_input.pad_down[slot][b] = true
		_input.pad_pressed[slot][b] = true
		if core.application_is_focused() do _input.fixed_pad_pressed_accum[slot][b] = true
	} else {
		_input.pad_down[slot][b] = false
		_input.pad_released[slot][b] = true
		if core.application_is_focused() do _input.fixed_pad_released_accum[slot][b] = true
	}
}

@(private = "file")
_pad_axis :: proc(slot, a: int, value: f32) {
	if a < 0 || a >= MAX_PAD_AXES do return
	_input.pad_axis[slot][a] = value
}

// For tests: a button of gamepad slot `pad` goes down or up, as the pad's
// event would make it. No pad needs to be connected.
test_gamepad_button :: proc(pad: int, b: Gamepad_Button, down: bool) {
	_pad_button(pad, int(b), down)
}

// For tests: an axis of gamepad slot `pad` moves to `value` (-1..1 for a
// stick, 0..1 for a trigger), as the pad's event would make it.
test_gamepad_axis :: proc(pad: int, a: Gamepad_Axis, value: f32) {
	_pad_axis(pad, int(a), value)
}

// --- Per-frame reads -----------------------------------------------------------

// Whether gamepad slot 0 holds a pad.
gamepad_connected :: proc() -> bool {
	return _input.pads[0] != nil
}

// Whether gamepad slot `pad` (0 ..< MAX_GAMEPADS) holds a pad.
gamepad_slot_connected :: proc(pad: int) -> bool {
	return _input.pads[pad] != nil
}

gamepad_down :: proc(b: Gamepad_Button, pad := 0) -> bool {
	return !_hidden() && int(b) >= 0 && _input.pad_down[pad][int(b)]
}

gamepad_pressed :: proc(b: Gamepad_Button, pad := 0) -> bool {
	return !_hidden() && int(b) >= 0 && _input.pad_pressed[pad][int(b)]
}

gamepad_released :: proc(b: Gamepad_Button, pad := 0) -> bool {
	return !_hidden() && int(b) >= 0 && _input.pad_released[pad][int(b)]
}

// A stick axis in -1..1 (SDL's Y is down-positive), a trigger in 0..1. Raw:
// no dead zone.
gamepad_axis :: proc(a: Gamepad_Axis, pad := 0) -> f32 {
	if _hidden() || int(a) < 0 do return 0
	return _input.pad_axis[pad][int(a)]
}

key_down :: proc(k: Key) -> bool {
	return !_hidden() && _input.key_down[int(k)]
}

key_pressed :: proc(k: Key) -> bool {
	return !_hidden() && _input.key_pressed[int(k)]
}

key_released :: proc(k: Key) -> bool {
	return !_hidden() && _input.key_released[int(k)]
}

// True on the frame the key went down and on every repeat the system sends
// while it is held: what a text field moves its caret and deletes by.
key_repeated :: proc(k: Key) -> bool {
	return !_hidden() && _input.key_repeated[int(k)]
}

// The key that makes a shortcut on this system: Command on macOS, Control
// elsewhere.
shortcut_down :: proc() -> bool {
	when ODIN_OS == .Darwin {
		return key_down(.LGUI) || key_down(.RGUI)
	} else {
		return key_down(.LCTRL) || key_down(.RCTRL)
	}
}

shift_down :: proc() -> bool {
	return key_down(.LSHIFT) || key_down(.RSHIFT)
}

// The key that moves by a word in text: Option on macOS, Control elsewhere.
word_down :: proc() -> bool {
	when ODIN_OS == .Darwin {
		return key_down(.LALT) || key_down(.RALT)
	} else {
		return key_down(.LCTRL) || key_down(.RCTRL)
	}
}

// Typed text (`text`) arrives only while text input is on: the system then
// composes keys into characters, with the layout, dead keys and an input
// method. A text field turns it on while it is edited and off after.
// text_input_start is safe to call every frame.
text_input_start :: proc() {
	if _window != nil && !sdl.TextInputActive(_window) do _ = sdl.StartTextInput(_window)
}

text_input_stop :: proc() {
	if _window != nil && sdl.TextInputActive(_window) do _ = sdl.StopTextInput(_window)
}

// The system clipboard's text, "" when it holds none. Allocated.
clipboard_text :: proc(allocator := context.allocator) -> string {
	if !sdl.HasClipboardText() do return ""
	raw := sdl.GetClipboardText()
	if raw == nil do return ""
	defer sdl.free(raw)
	return strings.clone(string(cstring(raw)), allocator)
}

clipboard_set_text :: proc(text: string) {
	_ = sdl.SetClipboardText(strings.clone_to_cstring(text, context.temp_allocator))
}

mouse_down :: proc(b: Mouse_Button) -> bool {
	return !_hidden() && _input.mouse_down[b]
}

mouse_pressed :: proc(b: Mouse_Button) -> bool {
	return !_hidden() && _input.mouse_pressed[b]
}

mouse_released :: proc(b: Mouse_Button) -> bool {
	return !_hidden() && _input.mouse_released[b]
}

// The mouse in viewport coordinates (see set_viewport), y down. Frozen while
// blocked, so nothing in the game follows the cursor.
mouse_position :: proc() -> [2]f32 {
	return _mouse_pos() - _input.viewport_pos
}

// This frame's accumulated raw mouse motion (SDL xrel/yrel). Unlike imgui's
// MouseDelta (derived from cursor position), it keeps flowing in relative
// mouse mode, where the cursor is pinned.
mouse_delta :: proc() -> [2]f32 {
	if _hidden() do return {}
	return _input.mouse_delta
}

wheel :: proc() -> f32 {
	if _hidden() do return 0
	return _input.wheel_y
}

// This frame's horizontal wheel, positive to the right: a trackpad's sideways
// swipe, a tilt wheel, or on macOS a vertical wheel turned while Shift is held,
// which the system sends as horizontal (up is left).
wheel_horizontal :: proc() -> f32 {
	if _hidden() do return 0
	return _input.wheel_x
}

// The fingers on a touch screen: the ones that are down, and for one frame
// the ones that came up. Temp-allocated. A trackpad's fingers are not among
// them. On a touch screen the system also moves the mouse with the first
// finger (mouse_is_touch says when), so code that reads the mouse works there
// with one finger and code that reads touches gets them all.
touches :: proc(allocator := context.temp_allocator) -> []Touch {
	if _hidden() || _input.touch_count == 0 do return nil
	out := make([]Touch, _input.touch_count, allocator)
	for t, i in _input.touches[:_input.touch_count] {
		out[i] = {id = t.id, position = t.pos - _input.viewport_pos, delta = t.delta, began = t.began, ended = t.ended, down = t.down}
	}
	return out
}

// Whether the mouse's last movement or press was made by the system from a
// finger on a touch screen.
mouse_is_touch :: proc() -> bool {
	return _input.mouse_touch
}

// The window's size in points: the viewport's with no window (tests).
@(private = "file")
_window_size :: proc() -> [2]f32 {
	if _window != nil {
		w, h: i32
		if sdl.GetWindowSize(_window, &w, &h) do return {f32(w), f32(h)}
	}
	return _input.viewport_pos + _input.viewport_size
}

text :: proc() -> []rune {
	if _hidden() do return nil
	return _input.text_runes[:]
}

focused :: proc() -> bool {
	return _input.is_focused
}

focus_gained :: proc() -> bool {
	return _input.focus_edge
}

// Relative mouse mode (camera capture): hides the cursor and pins it in place
// while SDL streams raw deltas — the cursor can never hit a screen edge or
// leave the window mid-drag, so the delta stream never stalls.
set_mouse_relative :: proc(on: bool) {
	_input.relative = on
	if _window != nil do _ = sdl.SetWindowRelativeMouseMode(_window, on)
}

// Raw SDL event counters for the editor's Input Debug window.
debug_counters :: proc() -> (key_down_events, key_up_events, focus_gained_events, focus_lost_events: u64) {
	return _input.dbg_key_down, _input.dbg_key_up, _input.dbg_focus_gained, _input.dbg_focus_lost
}

// --- Fixed-tick input (plugins/engine/docs/FixedTick.md) -----------------------------------
// Call once at the START of every fixed tick: moves the accumulated edges
// into the latched view and clears the accumulators. With several ticks in
// one frame the first tick consumes the edges (a press fires once); with
// zero ticks the edges carry over to the next frame's first tick.

fixed_latch :: proc() {
	_input.fixed_key_pressed = _input.fixed_key_pressed_accum
	_input.fixed_key_released = _input.fixed_key_released_accum
	_input.fixed_mouse_pressed = _input.fixed_mouse_pressed_accum
	_input.fixed_mouse_released = _input.fixed_mouse_released_accum
	// Down = held now OR pressed since the last tick — a tap that started and
	// ended between ticks still reads as down for one tick.
	for i in 0 ..< MAX_KEYS {
		_input.fixed_key_down[i] = _input.key_down[i] || _input.fixed_key_pressed_accum[i]
	}
	for b in Mouse_Button {
		_input.fixed_mouse_down[b] = _input.mouse_down[b] || _input.fixed_mouse_pressed_accum[b]
	}
	_input.fixed_pad_pressed = _input.fixed_pad_pressed_accum
	_input.fixed_pad_released = _input.fixed_pad_released_accum
	for slot in 0 ..< MAX_GAMEPADS {
		for i in 0 ..< MAX_PAD_BUTTONS {
			_input.fixed_pad_down[slot][i] = _input.pad_down[slot][i] || _input.fixed_pad_pressed_accum[slot][i]
		}
	}
	_input.fixed_key_pressed_accum = {}
	_input.fixed_key_released_accum = {}
	_input.fixed_mouse_pressed_accum = {}
	_input.fixed_mouse_released_accum = {}
	_input.fixed_pad_pressed_accum = {}
	_input.fixed_pad_released_accum = {}
}

gamepad_down_fixed :: proc(b: Gamepad_Button, pad := 0) -> bool {
	return !_hidden() && int(b) >= 0 && _input.fixed_pad_down[pad][int(b)]
}

gamepad_pressed_fixed :: proc(b: Gamepad_Button, pad := 0) -> bool {
	return !_hidden() && int(b) >= 0 && _input.fixed_pad_pressed[pad][int(b)]
}

gamepad_released_fixed :: proc(b: Gamepad_Button, pad := 0) -> bool {
	return !_hidden() && int(b) >= 0 && _input.fixed_pad_released[pad][int(b)]
}

key_down_fixed :: proc(k: Key) -> bool {
	return !_hidden() && _input.fixed_key_down[int(k)]
}

key_pressed_fixed :: proc(k: Key) -> bool {
	return !_hidden() && _input.fixed_key_pressed[int(k)]
}

key_released_fixed :: proc(k: Key) -> bool {
	return !_hidden() && _input.fixed_key_released[int(k)]
}

mouse_down_fixed :: proc(b: Mouse_Button) -> bool {
	return !_hidden() && _input.fixed_mouse_down[b]
}

mouse_pressed_fixed :: proc(b: Mouse_Button) -> bool {
	return !_hidden() && _input.fixed_mouse_pressed[b]
}

mouse_released_fixed :: proc(b: Mouse_Button) -> bool {
	return !_hidden() && _input.fixed_mouse_released[b]
}
