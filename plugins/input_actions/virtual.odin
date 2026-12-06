package input_actions

// Virtual controls (docs/concepts/VirtualControls.md): code drives a control
// as if its device did, for on-screen buttons and sticks on a touch screen.
// `virtual_set("pad:SOUTH", {1, 0})` holds the gamepad's south button down
// until it is set again, so every action mapped to it answers, in the frame
// and the fixed view, with no mapping of its own.
//
// - A control reads the device's value and the virtual one together: the
//   larger magnitude wins, and it is down when either is.
// - A button is down while the virtual value's x is over 0.5, an axis past
//   half its travel, as the device's own.
// - A virtual control that goes from rest to down makes Touch the active
//   scheme (scheme.odin).
// - A rebind's listen hears only the devices, never a virtual control.

import "base:runtime"
import "core:fmt"
import "core:math"

@(private = "file")
_Virtual :: struct {
	control: Control,
	value:   [2]f32,
}

// Cross-frame state: default allocator.
@(private = "file")
_virtual: struct {
	list: [dynamic]_Virtual,
	// A virtual control went from rest to down since the last scheme tick.
	used: bool,
}

// Drives the control named `key` (any name key_parse reads, "pad:SOUTH",
// "pad:LEFT_STICK") with `value` until it is set again or cleared. Panics on
// a name of no control.
virtual_set :: proc(key: string, value: [2]f32) {
	context.allocator = runtime.default_allocator()
	c, ok := key_parse(key)
	if !ok do fmt.panicf("input_actions: virtual_set of %q, which names no control", key)
	for &v in _virtual.list {
		if v.control != c do continue
		if !_virtual_down(c, v.value) && _virtual_down(c, value) do _virtual.used = true
		v.value = value
		return
	}
	if _virtual_down(c, value) do _virtual.used = true
	append(&_virtual.list, _Virtual{c, value})
}

// The control named `key` rests again: only its device drives it. Panics on
// a name of no control.
virtual_clear :: proc(key: string) {
	c, ok := key_parse(key)
	if !ok do fmt.panicf("input_actions: virtual_clear of %q, which names no control", key)
	for v, i in _virtual.list {
		if v.control == c {
			unordered_remove(&_virtual.list, i)
			return
		}
	}
}

// Every virtual control rests again.
virtual_clear_all :: proc() {
	clear(&_virtual.list)
	_virtual.used = false
}

// The virtual value of a control now, {} when none drives it.
virtual_value :: proc(key: string) -> [2]f32 {
	c, ok := key_parse(key)
	if !ok do fmt.panicf("input_actions: virtual_value of %q, which names no control", key)
	return _virtual_read(c)
}

@(private)
_virtual_read :: proc(c: Control) -> [2]f32 {
	for v in _virtual.list do if v.control == c do return v.value
	return {}
}

// Whether a value of control `c` counts as down: a button over 0.5, an axis
// or a stick past half its travel, the mouse delta and wheel when not zero.
@(private)
_virtual_down :: proc(c: Control, v: [2]f32) -> bool {
	switch c.kind {
	case .None:                             return false
	case .Key, .Mouse_Button, .Pad_Button:  return v.x > 0.5
	case .Pad_Axis:                         return math.abs(v.x) > 0.5
	case .Pad_Stick:                        return math.abs(v.x) > 0.5 || math.abs(v.y) > 0.5
	case .Mouse_Delta:                      return v != {}
	case .Mouse_Wheel:                      return v.x != 0
	}
	return false
}

// Once per frame's scheme tick: whether a virtual control went down since the
// last one. Takes the flag.
@(private)
_virtual_used_take :: proc() -> bool {
	used := _virtual.used
	_virtual.used = false
	return used
}

// The game stops: no virtual control stays into the next run.
@(private)
_virtual_forget :: proc() {
	delete(_virtual.list)
	_virtual = {}
}
