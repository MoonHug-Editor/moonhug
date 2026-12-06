package input_actions_mhgui

// On-screen controls (docs/extends/mhgui/components): canvas nodes a finger
// or the mouse works, which drive a device's control through the plugin's
// virtual controls (input_actions virtual.odin). An OnScreenButton holds
// "pad:SOUTH" down while it is pressed, an OnScreenStick moves
// "pad:LEFT_STICK" by a drag, so the game's actions answer with no mapping
// of their own. The folder compiles only with the mhgui plugin installed
// (docs/core/Plugins.md).
//
// They take the engine's pointer events like any UI control: the node needs
// a graphic the pointer hits (Image, UiShape) or a HitArea, inside a canvas
// with a GraphicRaycaster. Each control follows the one pointer that pressed
// it, and every finger of a touch screen is a pointer of its own, so a thumb
// on the stick and another on a button work at once.

import "core:math/linalg"
import "core:strings"
import "moonhug:packages/engine"
import pointer "moonhug:packages/engine/pointer"
import actions "moonhug:packages/input_actions"

// The pointer a control follows.
@(private = "file")
_Press :: struct {
	down:    bool,
	pointer: int, // 0 is the mouse, 1 and up a finger
}

// Whether the event comes from the pointer that pressed the control.
@(private = "file")
_from_press :: proc(p: _Press, ev: ^pointer.Pointer_Event) -> bool {
	return p.down && ev.pointer == p.pointer
}

// --- OnScreenButton --------------------------------------------------------------

// Holds a control down while a pointer is down on the node: `key` is 1 then,
// else 0. A press dragged off the node lets the control go, and coming back
// over it holds it again.
@(component={menu="Input Actions/On-Screen Button", icon="RADIO_BUTTON_CHECKED"})
@(typ_guid={guid = "6298c2cd-0e01-4d90-ab70-185d37e8d1c2"})
OnScreenButton :: struct {
	using base: engine.CompData `inspect:"-"`,
	key:        actions.Key_Name `decor:tooltip(desc="The control the button drives, as a device's own: pad:SOUTH, key:SPACE.")`,
	press:      _Press `json:"-" inspect:"-"`,
}

type_reset_OnScreenButton :: proc(b: ^OnScreenButton) {
	type_cleanup_OnScreenButton(b)
	engine.comp_zero(b)
	b.key = actions.Key_Name(strings.clone("pad:SOUTH"))
}

type_cleanup_OnScreenButton :: proc(b: ^OnScreenButton) {
	if b.key != "" do delete(string(b.key))
	b.key = ""
}

// Down from the left button or a finger takes the press: Hold follows it
// every frame and says whether the pointer is still over the node, Up and
// Cancel end it.
@(comp_on_pointer={component=OnScreenButton})
comp_on_pointer_OnScreenButton :: proc(b: ^OnScreenButton, ev: ^pointer.Pointer_Event) {
	#partial switch ev.kind {
	case .Down:
		if b.press.down || ev.button != .Left do return
		b.press = {down = true, pointer = ev.pointer}
		ev.used = true
		actions.virtual_set(string(b.key), {1, 0})
	case .Hold:
		if !_from_press(b.press, ev) do return
		actions.virtual_set(string(b.key), {ev.inside ? 1 : 0, 0})
	case .Up, .Cancel:
		if !_from_press(b.press, ev) do return
		_button_release(b)
	}
}

// Disabled or gone, the button lets its control go.
@(comp_on_disable={component=OnScreenButton})
comp_on_disable_OnScreenButton :: proc(b: ^OnScreenButton) {
	_button_release(b)
}

@(comp_on_destroy={component=OnScreenButton})
comp_on_destroy_OnScreenButton :: proc(b: ^OnScreenButton) {
	_button_release(b)
}

@(private = "file")
_button_release :: proc(b: ^OnScreenButton) {
	b.press = {}
	if b.key != "" do actions.virtual_clear(string(b.key))
}

// --- OnScreenStick ---------------------------------------------------------------

// A stick the pointer drags: a press on the node and a drag from there set
// `key` to the drag over `range`, at most 1 long, y up, and move `knob` with
// it. On release the control is 0 and the knob is back where it rests.
@(component={menu="Input Actions/On-Screen Stick", icon="SPORTS_ESPORTS"})
@(typ_guid={guid = "9e87b17a-34a7-4234-9fb8-33ad21b17639"})
OnScreenStick :: struct {
	using base: engine.CompData `inspect:"-"`,
	key:        actions.Key_Name `decor:tooltip(desc="The control the stick drives, as a device's own: pad:LEFT_STICK, pad:RIGHT_STICK.")`,
	range:      f32 `decor:min(1) decor:tooltip(desc="How far the knob travels from the press, in canvas units: a drag this long is a full push.")`,
	knob:       engine.Ref_Local `ref:"Transform" decor:tooltip(desc="The child that moves with the drag. Its RectTransform's position is where it rests.")`,
	// Runtime state, never saved.
	press:      _Press `json:"-" inspect:"-"`,
	from:       [2]f32 `json:"-" inspect:"-"`, // the press, in canvas units
	rest:       [2]f32 `json:"-" inspect:"-"`, // the knob's anchored position before the press
	value:      [2]f32 `json:"-" inspect:"-"`, // what the control reads now
}

type_reset_OnScreenStick :: proc(s: ^OnScreenStick) {
	type_cleanup_OnScreenStick(s)
	engine.comp_zero(s)
	s.key = actions.Key_Name(strings.clone("pad:LEFT_STICK"))
	s.range = 60
}

type_cleanup_OnScreenStick :: proc(s: ^OnScreenStick) {
	if s.key != "" do delete(string(s.key))
	s.key = ""
}

// Down keeps the drag (no list around it scrolls), Drag moves the knob and
// the control, Up and Cancel let both go.
@(comp_on_pointer={component=OnScreenStick})
comp_on_pointer_OnScreenStick :: proc(s: ^OnScreenStick, ev: ^pointer.Pointer_Event) {
	#partial switch ev.kind {
	case .Down:
		if s.press.down || ev.button != .Left do return
		at, ok := pointer.canvas_position(ev)
		if !ok do return
		s.press = {down = true, pointer = ev.pointer}
		s.from = at
		ev.used = true
		ev.own_drag = true
		if rt := _knob(s); rt != nil do s.rest = rt.anchored_position.xy
		_stick_set(s, {})
	case .Drag:
		if !_from_press(s.press, ev) do return
		at, ok := pointer.canvas_position(ev)
		if !ok do return
		_stick_set(s, (at - s.from) / max(s.range, 1))
	case .Up, .Cancel:
		if !_from_press(s.press, ev) do return
		_stick_release(s)
	}
}

// Disabled or gone, the stick lets its control go.
@(comp_on_disable={component=OnScreenStick})
comp_on_disable_OnScreenStick :: proc(s: ^OnScreenStick) {
	_stick_release(s)
}

@(comp_on_destroy={component=OnScreenStick})
comp_on_destroy_OnScreenStick :: proc(s: ^OnScreenStick) {
	_stick_release(s)
}

// Sets the control to `v`, cut to length 1, and puts the knob there.
@(private = "file")
_stick_set :: proc(s: ^OnScreenStick, v: [2]f32) {
	v := v
	if n := linalg.length(v); n > 1 do v /= n
	s.value = v
	actions.virtual_set(string(s.key), v)
	if rt := _knob(s); rt != nil do rt.anchored_position.xy = s.rest + v * s.range
}

@(private = "file")
_stick_release :: proc(s: ^OnScreenStick) {
	if s.press.down {
		if rt := _knob(s); rt != nil do rt.anchored_position.xy = s.rest
	}
	s.press = {}
	s.value = {}
	if s.key != "" do actions.virtual_clear(string(s.key))
}

@(private = "file")
_knob :: proc(s: ^OnScreenStick) -> ^engine.RectTransform {
	knob := engine.Transform_Handle(s.knob.handle)
	if knob == {} do return nil
	_, rt := engine.transform_get_comp(knob, engine.RectTransform)
	return rt
}
