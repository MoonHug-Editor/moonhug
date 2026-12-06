package input_actions_mhgui_tests

// The on-screen controls (input_actions/mhgui), driven by fingers through the
// pointer pass: a stick and a button pressed by two fingers at once set their
// controls, the actions read them, and a release or a disable lets them go.

import "core:strings"
import "core:testing"
import sdl "vendor:sdl3"
import "moonhug:packages/engine"
import pointer "moonhug:packages/engine/pointer"
import "moonhug:libs/input"
import mhgui "moonhug:packages/mhgui"
import actions "moonhug:packages/input_actions"
import common "moonhug:tests/common"
import osc "moonhug:packages/input_actions/mhgui"

@(private = "file")
_padd :: proc(tH: engine.Transform_Handle, key: engine.TypeKey) -> rawptr {
	_, ptr := engine.transform_add_comp(tH, key)
	if ptr != nil do (cast(^engine.CompData)ptr).enabled = true
	return ptr
}

// A node with a rect of `size` at `pos` from its parent's centre. With
// `drawn` it has an Image the pointer hits.
@(private = "file")
_node :: proc(name: string, parent: engine.Transform_Handle, pos: [2]f32, size: [2]f32, drawn := true) -> engine.Transform_Handle {
	node := engine.transform_new(name, parent)
	rt := cast(^engine.RectTransform)_padd(node, .RectTransform)
	engine.type_reset_RectTransform(rt)
	rt.anchored_position = {pos.x, pos.y, 0}
	rt.size_delta = size
	if drawn {
		_padd(node, .CanvasRenderer)
		img := cast(^mhgui.Image)_padd(node, .Image)
		mhgui.type_reset_Image(img)
	}
	return node
}

@(private = "file")
_Finger :: struct {
	id:   u64,
	x, y: f32, // canvas units from the centre, y up
	kind: sdl.EventType,
}

// One frame of a touch screen on the 800 x 600 viewport.
@(private = "file")
_touch_frame :: proc(fingers: .._Finger) {
	input.frame_reset()
	for f in fingers {
		e: sdl.Event
		e.type = f.kind
		e.tfinger.fingerID = sdl.FingerID(f.id)
		e.tfinger.x, e.tfinger.y = (400 + f.x) / 800, (300 - f.y) / 600
		input.apply_event(&e)
	}
	mhgui.ui_frame_begin(0)
	pointer.pointer_update(0)
	mhgui.ui_tick(0)
}

// Whether two values agree to a thousandth: finger positions come as
// fractions of the window.
@(private = "file")
_near :: proc(a, b: [2]f32) -> bool {
	return abs(a.x - b.x) < 1e-3 && abs(a.y - b.y) < 1e-3
}

// Jump on the south button, Move on the left stick.
@(private = "file")
_asset :: proc() -> actions.Input_Actions {
	a: actions.Input_Actions
	player: actions.Mapping_Context = {name = strings.clone("Player")}
	jump := actions.Action{name = strings.clone("Jump"), value_type = .Digital}
	append(&jump.mappings, actions.Key_Mapping{key = actions.Key_Name(strings.clone("pad:SOUTH"))})
	move := actions.Action{name = strings.clone("Move"), value_type = .Axis2D}
	append(&move.mappings, actions.Key_Mapping{key = actions.Key_Name(strings.clone("pad:LEFT_STICK"))})
	append(&player.actions, jump, move)
	append(&a.contexts, player)
	return a
}

@(test)
test_on_screen_stick_and_button_with_two_fingers :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	input.set_app_focused(true)
	defer input.set_app_focused(false)
	input.set_viewport({0, 0}, {800, 600})
	pointer.reset()
	defer pointer.reset()
	input.frame_reset()
	defer input.frame_reset()
	defer actions.virtual_clear_all()
	defer actions.scheme_set(.Keyboard_Mouse)
	// A press selects the UI node it lands on: no selection stays for other tests.
	defer mhgui.ui_set_selected({})

	a := _asset()
	defer actions.type_cleanup_Input_Actions(&a)
	actions.actions_install(a)
	defer actions.actions_reset()
	actions.context_push("Player")
	jump := actions.action_id("Player", "Jump")
	move := actions.action_id("Player", "Move")

	canvas := engine.transform_new("Canvas")
	_padd(canvas, .Canvas)
	_padd(canvas, .GraphicRaycaster)
	root := _node("Root", canvas, {0, 0}, {800, 600}, drawn = false)
	stick_node := _node("Stick", root, {-200, -100}, {160, 160})
	knob := _node("Knob", stick_node, {0, 0}, {60, 60})
	button_node := _node("Button", root, {200, -100}, {100, 100})
	stick := cast(^osc.OnScreenStick)_padd(stick_node, .OnScreenStick)
	osc.type_reset_OnScreenStick(stick)
	stick.knob = engine.Ref_Local{handle = engine.Handle(knob)}
	button := cast(^osc.OnScreenButton)_padd(button_node, .OnScreenButton)
	osc.type_reset_OnScreenButton(button)
	testing.expect_value(t, string(stick.key), "pad:LEFT_STICK")
	testing.expect_value(t, stick.range, f32(60))
	testing.expect_value(t, string(button.key), "pad:SOUTH")
	_, knob_rt := engine.transform_get_comp(knob, engine.RectTransform)

	// The first finger presses the stick on its knob, and drags right.
	_touch_frame({1, -200, -100, .FINGER_DOWN})
	testing.expect(t, stick.press.down && stick.press.pointer == 1, "the stick follows the first finger")
	testing.expectf(t, _near(actions.virtual_value("pad:LEFT_STICK"), {0, 0}), "the stick's control reads %v", actions.virtual_value("pad:LEFT_STICK"))
	_touch_frame({1, -170, -100, .FINGER_MOTION})
	testing.expectf(t, _near(actions.virtual_value("pad:LEFT_STICK"), {0.5, 0}), "the stick's control reads %v", actions.virtual_value("pad:LEFT_STICK"))
	testing.expectf(t, _near(knob_rt.anchored_position.xy, {30, 0}), "the knob is at %v", knob_rt.anchored_position.xy)

	// The second finger presses the button while the first holds the stick.
	_touch_frame({2, 200, -100, .FINGER_DOWN})
	testing.expect(t, button.press.down && button.press.pointer == 2, "the button follows the second finger")
	testing.expectf(t, _near(actions.virtual_value("pad:SOUTH"), {1, 0}), "the button's control reads %v", actions.virtual_value("pad:SOUTH"))
	testing.expectf(t, _near(actions.virtual_value("pad:LEFT_STICK"), {0.5, 0}), "the stick's control reads %v", actions.virtual_value("pad:LEFT_STICK"))
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.down(jump), "Jump reads the button")
	testing.expectf(t, _near(actions.value2(move), {0.5, 0}), "Move reads %v", actions.value2(move))
	testing.expect_value(t, actions.scheme_active(), actions.Scheme.Touch)

	// Dragged far up: the value is cut to length 1, y up.
	_touch_frame({1, -200, 50, .FINGER_MOTION})
	testing.expectf(t, _near(actions.virtual_value("pad:LEFT_STICK"), {0, 1}), "the stick's control reads %v", actions.virtual_value("pad:LEFT_STICK"))
	testing.expectf(t, _near(knob_rt.anchored_position.xy, {0, 60}), "the knob is at %v", knob_rt.anchored_position.xy)

	// The button's finger slides off it: the control lets go, and back on, holds again.
	_touch_frame({2, 380, 250, .FINGER_MOTION})
	testing.expectf(t, _near(actions.virtual_value("pad:SOUTH"), {0, 0}), "the button's control reads %v", actions.virtual_value("pad:SOUTH"))
	_touch_frame({2, 210, -100, .FINGER_MOTION})
	testing.expectf(t, _near(actions.virtual_value("pad:SOUTH"), {1, 0}), "the button's control reads %v", actions.virtual_value("pad:SOUTH"))

	// The button's finger comes up: the stick still holds.
	_touch_frame({2, 210, -100, .FINGER_UP})
	testing.expect(t, !button.press.down, "the button is let go")
	testing.expectf(t, _near(actions.virtual_value("pad:SOUTH"), {0, 0}), "the button's control reads %v", actions.virtual_value("pad:SOUTH"))
	testing.expectf(t, _near(actions.virtual_value("pad:LEFT_STICK"), {0, 1}), "the stick's control reads %v", actions.virtual_value("pad:LEFT_STICK"))

	// The stick's finger comes up: 0, and the knob is back.
	_touch_frame({1, -200, 50, .FINGER_UP})
	testing.expectf(t, _near(actions.virtual_value("pad:LEFT_STICK"), {0, 0}), "the stick's control reads %v", actions.virtual_value("pad:LEFT_STICK"))
	testing.expectf(t, _near(knob_rt.anchored_position.xy, {0, 0}), "the knob is at %v", knob_rt.anchored_position.xy)
	actions.actions_resolve_frame(0)
	testing.expect(t, !actions.down(jump) && actions.value2(move) == {}, "the actions rest")

	// Disabled during a drag, the stick lets go of its control and its knob.
	_touch_frame({3, -200, -100, .FINGER_DOWN})
	_touch_frame({3, -230, -100, .FINGER_MOTION})
	testing.expectf(t, _near(actions.virtual_value("pad:LEFT_STICK"), {-0.5, 0}), "the stick's control reads %v", actions.virtual_value("pad:LEFT_STICK"))
	osc.comp_on_disable_OnScreenStick(stick)
	testing.expectf(t, _near(actions.virtual_value("pad:LEFT_STICK"), {0, 0}), "the stick's control reads %v", actions.virtual_value("pad:LEFT_STICK"))
	testing.expectf(t, _near(knob_rt.anchored_position.xy, {0, 0}), "the knob is at %v", knob_rt.anchored_position.xy)
	_touch_frame({3, -230, -100, .FINGER_UP})
	_touch_frame()

	// The mouse is a pointer too: a click holds the button for its press.
	_touch_frame()
	button_press_by_mouse(t, button)
}

// The mouse presses the button and lets go.
@(private = "file")
button_press_by_mouse :: proc(t: ^testing.T, button: ^osc.OnScreenButton) {
	mouse :: proc(kind: sdl.EventType, x, y: f32) {
		input.frame_reset()
		e: sdl.Event
		e.type = .MOUSE_MOTION
		e.motion.x, e.motion.y = 400 + x, 300 - y
		input.apply_event(&e)
		if kind != .MOUSE_MOTION {
			b: sdl.Event
			b.type = kind
			b.button.button = 1
			b.button.down = kind == .MOUSE_BUTTON_DOWN
			b.button.x, b.button.y = 400 + x, 300 - y
			input.apply_event(&b)
		}
		mhgui.ui_frame_begin(0)
		pointer.pointer_update(0)
		mhgui.ui_tick(0)
	}
	mouse(.MOUSE_MOTION, 200, -100)
	mouse(.MOUSE_BUTTON_DOWN, 200, -100)
	testing.expect(t, button.press.down && button.press.pointer == 0, "the mouse is pointer 0")
	testing.expectf(t, _near(actions.virtual_value("pad:SOUTH"), {1, 0}), "the button's control reads %v", actions.virtual_value("pad:SOUTH"))
	mouse(.MOUSE_BUTTON_UP, 200, -100)
	testing.expectf(t, _near(actions.virtual_value("pad:SOUTH"), {0, 0}), "the button's control reads %v", actions.virtual_value("pad:SOUTH"))
}
