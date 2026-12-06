#+feature dynamic-literals
package input_actions_tests

// The input actions runtime: controls parse, buttons and composites resolve
// from the input library's frame and fixed views, the map stack answers by
// priority, and a map consumes all of the controls below it or only its
// listed actions' ones.

import "core:os"
import "core:strings"
import "core:testing"
import sdl "vendor:sdl3"
import "moonhug:editor/undo"
import "moonhug:libs/input"
import "moonhug:libs/serialization"
import "moonhug:libs/assets"
import "moonhug:libs/core"
import actions ".."

@(private = "file")
_key_event :: proc(k: input.Key, down: bool) {
	e: sdl.Event
	e.type = down ? .KEY_DOWN : .KEY_UP
	e.key.scancode = k
	input.apply_event(&e)
}

// A Player map (Jump, Move) under a Menu map (Confirm on the same key as
// Jump, consuming all), and a Gun map that consumes only Fire's control.
@(private = "file")
_asset :: proc() -> actions.Input_Actions {
	a: actions.Input_Actions
	player: actions.Mapping_Context = {name = "Player", priority = 0, consume = .Listed}
	append(&player.actions, actions.Action{name = "Jump", value_type = .Digital, mappings = {{key = "key:SPACE"}, {key = "pad:SOUTH"}}})
	append(&player.actions, actions.Action{name = "Move", value_type = .Axis2D, mappings = {
		{key = "key:W", modifier = .Up}, {key = "key:S", modifier = .Down},
		{key = "key:A", modifier = .Left}, {key = "key:D", modifier = .Right},
		{key = "pad:LEFT_STICK"},
	}})
	append(&player.actions, actions.Action{name = "Zoom", value_type = .Axis1D, mappings = {{key = "key:E", modifier = .Positive}, {key = "key:Q", modifier = .Negative}}})
	gun: actions.Mapping_Context = {name = "Gun", priority = 5, consume = .Listed}
	append(&gun.actions, actions.Action{name = "Fire", value_type = .Digital, consume_input = true, mappings = {{key = "key:SPACE"}}})
	menu: actions.Mapping_Context = {name = "Menu", priority = 100, consume = .All}
	append(&menu.actions, actions.Action{name = "Confirm", value_type = .Digital, mappings = {{key = "key:SPACE"}}})
	append(&a.contexts, player, gun, menu)
	// The literals above are not heap strings: clone them, so the asset owns
	// its text as a loaded one does and type_cleanup_Input_Actions frees it.
	for &m in a.contexts {
		m.name = strings.clone(m.name)
		for &ac in m.actions {
			ac.name = strings.clone(ac.name)
			for &km in ac.mappings do km.key = actions.Key_Name(strings.clone(string(km.key)))
		}
	}
	return a
}

@(test)
test_asset_round_trip :: proc(t: ^testing.T) {
	a := _asset()
	defer actions.type_cleanup_Input_Actions(&a)
	path := "moonhug/tests/fixtures/_input_actions_round_trip.asset"
	defer os.remove(path)
	testing.expect(t, serialization.write_asset_to_path(path, core.get_guid_by_typeid(actions.Input_Actions), a), "the asset writes")
	data, rerr := os.read_entire_file(path, context.temp_allocator)
	testing.expect(t, rerr == nil, "the file reads")
	back, bok := assets.asset_parse_as(data, actions.Input_Actions)
	testing.expect(t, bok, "and parses back")
	defer actions.type_cleanup_Input_Actions(&back)
	testing.expect_value(t, len(back.contexts), 3)
	testing.expect_value(t, string(back.contexts[0].actions[0].mappings[0].key), "key:SPACE")
	testing.expect_value(t, back.contexts[2].priority, 100)
	testing.expect(t, len(actions.key_names()) > 100, "the picker lists every control")
}

@(test)
test_key_parse :: proc(t: ^testing.T) {
	c, ok := actions.key_parse("key:SPACE")
	testing.expect(t, ok && c.kind == .Key && c.key == .SPACE)
	c, ok = actions.key_parse("mouse:Left")
	testing.expect(t, ok && c.kind == .Mouse_Button && c.button == .Left)
	c, ok = actions.key_parse("pad:LEFT_STICK")
	testing.expect(t, ok && c.kind == .Pad_Stick && c.pad_axis == .LEFTX)
	c, ok = actions.key_parse("pad:LEFT_TRIGGER")
	testing.expect(t, ok && c.kind == .Pad_Axis && c.pad_axis == .LEFT_TRIGGER)
	c, ok = actions.key_parse("pad:NORTH")
	testing.expect(t, ok && c.kind == .Pad_Button && c.pad_button == .NORTH)
	_, ok = actions.key_parse("key:NO_SUCH_KEY")
	testing.expect(t, !ok, "an unknown name fails")
	_, ok = actions.key_parse("SPACE")
	testing.expect(t, !ok, "a name without a device fails")
}

@(test)
test_actions_resolve_and_stack :: proc(t: ^testing.T) {
	a := _asset()
	defer actions.type_cleanup_Input_Actions(&a)
	actions.actions_install(a)
	defer actions.actions_reset()
	// The fixed accumulators record edges only while the app is focused.
	input.set_app_focused(true)
	defer input.set_app_focused(false)
	input.frame_reset()
	defer { _key_event(.SPACE, false); _key_event(.W, false); _key_event(.D, false); _key_event(.E, false); input.frame_reset() }

	jump := actions.action_id("Player", "Jump")
	move := actions.action_id("Player", "Move")
	zoom := actions.action_id("Player", "Zoom")
	fire := actions.action_id("Gun", "Fire")
	confirm := actions.action_id("Menu", "Confirm")

	// Nothing pushed: nothing resolves.
	_key_event(.SPACE, true)
	actions.actions_resolve_frame(0)
	testing.expect(t, !actions.down(jump), "an unpushed map reads nothing")
	_key_event(.SPACE, false)
	actions.actions_resolve_frame(0)

	actions.context_push("Player")
	_key_event(.SPACE, true)
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.down(jump) && actions.pressed(jump), "the first frame down is a press")
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.down(jump) && !actions.pressed(jump), "held is not a press")
	_key_event(.SPACE, false)
	actions.actions_resolve_frame(0)
	testing.expect(t, !actions.down(jump) && actions.released(jump), "the release is one edge")

	// Composites: W and D give (1, 1), E gives +1.
	_key_event(.W, true)
	_key_event(.D, true)
	_key_event(.E, true)
	actions.actions_resolve_frame(0)
	testing.expect_value(t, actions.value2(move), [2]f32{1, 1})
	testing.expect_value(t, actions.value(zoom), f32(1))
	testing.expect(t, actions.down(move), "an axis with a value is down")

	// Gun over Player: Fire takes SPACE, Jump no longer sees it. Move stays.
	actions.context_push("Gun")
	_key_event(.SPACE, true)
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.down(fire), "the pushed map answers")
	testing.expect(t, !actions.down(jump), "a listed consume takes only that control")
	testing.expect_value(t, actions.value2(move), [2]f32{1, 1})

	// Menu over everything: it takes every control. SPACE was held at the
	// push, so it presses Confirm only once it is up and down again.
	actions.context_push("Menu")
	actions.actions_resolve_frame(0)
	testing.expect(t, !actions.down(confirm), "a control held at the push does not press the pushed map's action")
	_key_event(.SPACE, false)
	actions.actions_resolve_frame(0)
	_key_event(.SPACE, true)
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.down(confirm) && actions.pressed(confirm), "a new press after the release does")
	testing.expect(t, !actions.down(fire) && !actions.down(jump), "consume all blocks the maps below")
	testing.expect_value(t, actions.value2(move), [2]f32{0, 0})
	pushed := actions.contexts_pushed()
	testing.expect_value(t, len(pushed), 3)
	testing.expect_value(t, pushed[0], "Menu")
	testing.expect_value(t, pushed[1], "Gun")

	// Pop Menu: the maps below see their controls again. SPACE was held at
	// the pop, so Fire waits for a new press.
	actions.context_pop("Menu")
	actions.actions_resolve_frame(0)
	testing.expect(t, !actions.down(confirm), "a popped map reads nothing")
	testing.expect(t, !actions.down(fire), "a control held at the pop does not press the action below")
	_key_event(.SPACE, false)
	actions.actions_resolve_frame(0)
	_key_event(.SPACE, true)
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.down(fire) && actions.pressed(fire), "the control comes back as a new press")
	// Without ignore_held, the held control answers below at once.
	actions.context_pop("Gun", ignore_held = false)
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.down(jump) && actions.pressed(jump), "Jump sees SPACE again")

	// Player pushed again with SPACE, W and D held: the axis reads at once,
	// the button waits for SPACE to be up.
	actions.context_pop("Player")
	actions.context_push("Player")
	actions.actions_resolve_frame(0)
	testing.expect_value(t, actions.value2(move), [2]f32{1, 1})
	testing.expect(t, !actions.down(jump), "a button held at the push waits for its release")

	// The fixed view: a tap between ticks still reads as a press on the tick.
	// The press from above is still pending for the fixed view: one tick
	// consumes it, the next reads the key up. The frame's resolve sees SPACE
	// up, which ends Jump's wait.
	_key_event(.SPACE, false)
	actions.actions_resolve_frame(0)
	input.fixed_latch()
	actions.actions_resolve_fixed(0)
	input.fixed_latch()
	actions.actions_resolve_fixed(0)
	testing.expect(t, !actions.down_fixed(jump))
	_key_event(.SPACE, true)
	_key_event(.SPACE, false)
	input.fixed_latch()
	actions.actions_resolve_fixed(0)
	testing.expect(t, actions.down_fixed(jump) && actions.pressed_fixed(jump), "a tap between ticks is one press")
	input.fixed_latch()
	actions.actions_resolve_fixed(0)
	testing.expect(t, actions.released_fixed(jump))
}

@(test)
test_dead_zone :: proc(t: ^testing.T) {
	a: actions.Input_Actions
	m: actions.Mapping_Context = {name = strings.clone("M"), consume = .All}
	append(&m.actions, actions.Action{name = strings.clone("Look"), value_type = .Axis2D, dead_zone = 0.5, mappings = {{key = actions.Key_Name(strings.clone("mouse:Delta")), scalar = 0.1}}})
	append(&a.contexts, m)
	defer actions.type_cleanup_Input_Actions(&a)
	actions.actions_install(a)
	defer actions.actions_reset()
	actions.context_push("M")
	e: sdl.Event
	e.type = .MOUSE_MOTION
	e.motion.xrel = 3
	e.motion.yrel = 0
	input.frame_reset()
	input.apply_event(&e)
	actions.actions_resolve_frame(0)
	testing.expect_value(t, actions.value2(actions.action_id("M", "Look")), [2]f32{0, 0})
	// Past the edge the value grows from zero: 0.75 is half way from the
	// 0.5 edge to 1.
	e.motion.xrel = 4.5
	input.apply_event(&e)
	actions.actions_resolve_frame(0)
	half := actions.value2(actions.action_id("M", "Look"))
	testing.expectf(t, abs(half.x - 0.5) < 0.001 && half.y == 0, "0.75 under a 0.5 dead zone reads 0.5: %v", half)
	e.motion.xrel = 2.5
	input.apply_event(&e)
	actions.actions_resolve_frame(0)
	testing.expect_value(t, actions.value2(actions.action_id("M", "Look")), [2]f32{1, 0})
	input.frame_reset()
}

// A key cell written back through undo's JSON path, the path the inspector's
// picker rows take: the key type has a pointer type, and the old text is
// freed before the new one is read in (the tracking allocator reports a leak
// or a bad free otherwise).
@(test)
test_key_name_undo_write :: proc(t: ^testing.T) {
	km := actions.Key_Mapping{key = actions.Key_Name(strings.clone("key:A")), scalar = 1}
	defer delete(string(km.key))
	testing.expect(t, undo.write_json_value(&km.key, typeid_of(actions.Key_Name), transmute([]u8)string(`"key:LSHIFT"`), {}), "the key writes back")
	testing.expect_value(t, string(km.key), "key:LSHIFT")
	testing.expect(t, undo.write_json_value(&km.modifier, typeid_of(actions.Modifier), transmute([]u8)string(`3`), {}), "an enum cell writes back")
	testing.expect_value(t, km.modifier, actions.Modifier.Up)
}

// The mouse's side buttons are buttons like the rest, and a key name each.
@(test)
test_mouse_side_buttons :: proc(t: ^testing.T) {
	input.set_app_focused(true)
	defer input.set_app_focused(false)
	input.frame_reset()
	e: sdl.Event
	e.type = .MOUSE_BUTTON_DOWN
	e.button.button = 4
	e.button.down = true
	input.apply_event(&e)
	testing.expect(t, input.mouse_pressed(.Back) && input.mouse_down(.Back) && !input.mouse_down(.Forward), "button 4 is Back")
	e.type = .MOUSE_BUTTON_UP
	e.button.down = false
	input.apply_event(&e)
	e.type = .MOUSE_BUTTON_DOWN
	e.button.button = 5
	e.button.down = true
	input.apply_event(&e)
	testing.expect(t, input.mouse_down(.Forward) && !input.mouse_down(.Back), "button 5 is Forward")
	e.type = .MOUSE_BUTTON_UP
	e.button.down = false
	input.apply_event(&e)
	input.frame_reset()

	names := actions.key_names(context.temp_allocator)
	back, forward: bool
	for n in names {
		if n == "mouse:Back" do back = true
		if n == "mouse:Forward" do forward = true
	}
	testing.expect(t, back && forward, "both are offered as action keys")
}

// Rebinding: a mapping takes another control, the asset's control stops
// driving the action, and a reset brings it back.
@(test)
test_rebind_set_reset_and_conflicts :: proc(t: ^testing.T) {
	a := _asset()
	defer actions.type_cleanup_Input_Actions(&a)
	actions.actions_install(a)
	defer actions.actions_reset()
	defer actions.rebind_reset_all()
	input.set_app_focused(true)
	defer input.set_app_focused(false)
	input.frame_reset()
	defer { _key_event(.SPACE, false); _key_event(.F, false); input.frame_reset() }

	jump := actions.action_id("Player", "Jump")
	move := actions.action_id("Player", "Move")
	actions.context_push("Player")

	testing.expect_value(t, actions.mapping_count(jump), 2)
	testing.expect_value(t, actions.mapping_key(jump, 0), "key:SPACE")
	testing.expect(t, !actions.mapping_rebound(jump, 0))

	testing.expect_value(t, actions.rebind_set(jump, 0, "key:NOPE"), actions.Rebind_Result.Unknown_Key)
	testing.expect_value(t, actions.rebind_set(jump, 0, "pad:LEFT_STICK"), actions.Rebind_Result.Wrong_Shape)
	testing.expect_value(t, actions.rebind_set(move, 4, "key:F"), actions.Rebind_Result.Wrong_Shape)
	testing.expect_value(t, len(actions.rebinds()), 0)

	// W drives Move's first mapping: Jump on W would share it.
	conflicts := actions.rebind_conflicts(jump, 0, "key:W")
	testing.expect(t, len(conflicts) == 1 && conflicts[0] == actions.Mapping_Slot{move, 0}, "W is Move's Up")
	testing.expect_value(t, len(actions.rebind_conflicts(jump, 0, "key:F")), 0)
	testing.expect_value(t, len(actions.rebind_conflicts(jump, 0, "key:SPACE")), 0)

	version := actions.rebinds_version()
	testing.expect_value(t, actions.rebind_set(jump, 0, "key:F"), actions.Rebind_Result.Ok)
	testing.expect(t, actions.rebinds_version() != version, "a rebind moves the version")
	testing.expect_value(t, actions.mapping_key(jump, 0), "key:F")
	testing.expect(t, actions.mapping_rebound(jump, 0))
	list := actions.rebinds()
	testing.expect(t, len(list) == 1 && list[0].context_name == "Player" && list[0].action == "Jump" && list[0].mapping == 0 && list[0].key == "key:F", "one record names the mapping")

	_key_event(.SPACE, true)
	actions.actions_resolve_frame(0)
	testing.expect(t, !actions.down(jump), "the asset's key no longer jumps")
	_key_event(.SPACE, false)
	_key_event(.F, true)
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.pressed(jump), "the new key jumps")
	_key_event(.F, false)
	actions.actions_resolve_frame(0)

	// The asset installs again (an edit, a reload): the rebind stays.
	actions.actions_install(a)
	testing.expect_value(t, actions.mapping_key(jump, 0), "key:F")

	// The asset's own control takes the record away.
	testing.expect_value(t, actions.rebind_set(jump, 0, "key:SPACE"), actions.Rebind_Result.Ok)
	testing.expect_value(t, len(actions.rebinds()), 0)
	testing.expect(t, !actions.mapping_rebound(jump, 0))

	actions.rebind_set(jump, 0, "key:F")
	actions.rebind_set(jump, 1, "pad:EAST")
	actions.rebind_reset(jump, 0)
	testing.expect_value(t, len(actions.rebinds()), 1)
	testing.expect_value(t, actions.mapping_key(jump, 0), "key:SPACE")
	testing.expect_value(t, actions.mapping_key(jump, 1), "pad:EAST")
	actions.rebind_reset_all()
	testing.expect_value(t, len(actions.rebinds()), 0)
	testing.expect_value(t, actions.mapping_key(jump, 1), "pad:SOUTH")
}

// The rebinds leave as a list and come back from one: a record that fits no
// mapping is kept and changes nothing.
@(test)
test_rebinds_apply :: proc(t: ^testing.T) {
	a := _asset()
	defer actions.type_cleanup_Input_Actions(&a)
	actions.actions_install(a)
	defer actions.actions_reset()
	defer actions.rebind_reset_all()

	jump := actions.action_id("Player", "Jump")
	actions.rebinds_apply({
		{"Player", "Jump", 0, "key:F"},
		{"Player", "Gone", 0, "key:G"},
		{"Player", "Jump", 9, "key:G"},
		{"Player", "Jump", 1, "pad:LEFT_STICK"},
	})
	testing.expect_value(t, len(actions.rebinds()), 4)
	testing.expect_value(t, actions.mapping_key(jump, 0), "key:F")
	testing.expect_value(t, actions.mapping_key(jump, 1), "pad:SOUTH")

	actions.rebinds_apply({})
	testing.expect_value(t, len(actions.rebinds()), 0)
	testing.expect_value(t, actions.mapping_key(jump, 0), "key:SPACE")
}

// A listen hears the next control pressed and keeps every action silent
// until that control is up again.
@(test)
test_rebind_listen :: proc(t: ^testing.T) {
	a := _asset()
	defer actions.type_cleanup_Input_Actions(&a)
	actions.actions_install(a)
	defer actions.actions_reset()
	defer actions.rebind_reset_all()
	defer actions.rebind_listen_cancel()
	input.set_app_focused(true)
	defer input.set_app_focused(false)
	input.frame_reset()
	defer { _key_event(.SPACE, false); _key_event(.F, false); input.frame_reset() }

	jump := actions.action_id("Player", "Jump")
	actions.context_push("Player")

	actions.rebind_listen(jump, 0)
	testing.expect(t, actions.rebind_listening())
	actions.actions_resolve_frame(0)
	_, _, heard := actions.rebind_heard()
	testing.expect(t, !heard, "nothing is pressed yet")

	// The player presses Space, Jump's own key: heard, and no jump.
	_key_event(.SPACE, true)
	actions.actions_resolve_frame(0)
	testing.expect(t, !actions.rebind_listening(), "the listen ends on the first control")
	testing.expect(t, !actions.down(jump), "the press that picks a key is no jump")
	key, slot, ok := actions.rebind_heard()
	testing.expect(t, ok && key == "key:SPACE" && slot == actions.Mapping_Slot{jump, 0}, "the control and its mapping come back")
	_, _, again := actions.rebind_heard()
	testing.expect(t, !again, "the result is given once")

	// Still held on the next frame: still silent.
	input.frame_reset()
	actions.actions_resolve_frame(0)
	testing.expect(t, !actions.down(jump), "silent while the control heard is held")
	_key_event(.SPACE, false)
	input.frame_reset()
	actions.actions_resolve_frame(0)
	_key_event(.SPACE, true)
	input.frame_reset()
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.pressed(jump), "after the release the actions answer again")

	actions.rebind_listen(jump, 0)
	actions.rebind_listen_cancel()
	testing.expect(t, !actions.rebind_listening())
}

// Control schemes: a control's scheme is its device, the active scheme
// follows the device used last, and a prompt names the active scheme's
// mapping.
@(test)
test_control_schemes :: proc(t: ^testing.T) {
	a := _asset()
	defer actions.type_cleanup_Input_Actions(&a)
	actions.actions_install(a)
	defer actions.actions_reset()
	defer actions.scheme_set(.Keyboard_Mouse)
	input.set_app_focused(true)
	defer input.set_app_focused(false)
	input.frame_reset()
	defer { _key_event(.W, false); input.frame_reset() }

	jump := actions.action_id("Player", "Jump")
	move := actions.action_id("Player", "Move")
	zoom := actions.action_id("Player", "Zoom")
	actions.context_push("Player")

	s, ok := actions.key_scheme("key:W")
	testing.expect(t, ok && s == .Keyboard_Mouse)
	s, ok = actions.key_scheme("mouse:Wheel")
	testing.expect(t, ok && s == .Keyboard_Mouse)
	s, ok = actions.key_scheme("pad:LEFT_STICK")
	testing.expect(t, ok && s == .Gamepad)
	_, ok = actions.key_scheme("pad:NOPE")
	testing.expect(t, !ok)

	testing.expect_value(t, actions.mapping_scheme(jump, 0), actions.Scheme.Keyboard_Mouse)
	testing.expect_value(t, actions.mapping_scheme(jump, 1), actions.Scheme.Gamepad)
	mapping, has := actions.mapping_of_scheme(move, .Gamepad)
	testing.expect(t, has && mapping == 4, "Move's stick is its fifth mapping")
	_, has = actions.mapping_of_scheme(zoom, .Gamepad)
	testing.expect(t, !has, "Zoom has no gamepad mapping")

	testing.expect_value(t, actions.key_label("key:SPACE"), "Space")
	testing.expect_value(t, actions.key_label("key:LEFT_SHIFT"), "Left Shift")
	testing.expect_value(t, actions.key_label("mouse:Left"), "Mouse Left")
	testing.expect_value(t, actions.key_label("pad:SOUTH"), "Pad South")
	testing.expect_value(t, actions.key_label("pad:LEFT_STICK"), "Pad Left Stick")

	actions.scheme_set(.Keyboard_Mouse)
	testing.expect_value(t, actions.prompt(jump), "Space")
	actions.scheme_set(.Gamepad)
	testing.expect_value(t, actions.scheme_active(), actions.Scheme.Gamepad)
	testing.expect_value(t, actions.prompt(jump), "Pad South")
	testing.expect_value(t, actions.prompt(zoom), "E")

	// A key press makes the keyboard the active scheme again, for one frame
	// of `changed`.
	_key_event(.W, true)
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.scheme_active() == .Keyboard_Mouse && actions.scheme_changed(), "the key switches the scheme")
	input.frame_reset()
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.scheme_active() == .Keyboard_Mouse && !actions.scheme_changed(), "and the change lasts one frame")

	// A rebound mapping is prompted by its new control.
	actions.rebind_set(jump, 0, "key:F")
	defer actions.rebind_reset_all()
	testing.expect_value(t, actions.prompt(jump), "F")
}

// A context T with a Hold action on H (half a second) and a Tap action on J
// (a quarter second), and a context Over that consumes every control. The
// steps are 1/8 s, so the times add up exactly.
@(private = "file")
_trigger_asset :: proc() -> actions.Input_Actions {
	a: actions.Input_Actions
	t: actions.Mapping_Context = {name = "T", consume = .Listed}
	append(&t.actions, actions.Action{name = "Hold", value_type = .Digital, trigger = .Hold, trigger_time = 0.5, mappings = {{key = "key:H"}}})
	append(&t.actions, actions.Action{name = "Tap", value_type = .Digital, trigger = .Tap, trigger_time = 0.25, mappings = {{key = "key:J"}}})
	over: actions.Mapping_Context = {name = "Over", priority = 10, consume = .All}
	append(&a.contexts, t, over)
	for &m in a.contexts {
		m.name = strings.clone(m.name)
		for &ac in m.actions {
			ac.name = strings.clone(ac.name)
			for &km in ac.mappings do km.key = actions.Key_Name(strings.clone(string(km.key)))
		}
	}
	return a
}

@(private = "file")
STEP :: f32(0.125)

// Hold: down once the key is held for the time, pressed on that one frame,
// zero before, and an early release gives nothing. The progress goes 0..1.
@(test)
test_trigger_hold :: proc(t: ^testing.T) {
	a := _trigger_asset()
	defer actions.type_cleanup_Input_Actions(&a)
	actions.actions_install(a)
	defer actions.actions_reset()
	input.set_app_focused(true)
	defer input.set_app_focused(false)
	input.frame_reset()
	defer { _key_event(.H, false); input.frame_reset() }

	hold := actions.action_id("T", "Hold")
	actions.context_push("T")

	_key_event(.H, true)
	for i in 0 ..< 4 {
		actions.actions_resolve_frame(STEP)
		testing.expectf(t, !actions.down(hold) && !actions.pressed(hold), "no hold after %v s", f32(i) * STEP)
		testing.expect_value(t, actions.value(hold), f32(0))
		testing.expect_value(t, actions.progress(hold), f32(i) * STEP / 0.5)
	}
	actions.actions_resolve_frame(STEP)
	testing.expect(t, actions.down(hold) && actions.pressed(hold), "the hold fires at half a second")
	testing.expect_value(t, actions.value(hold), f32(1))
	testing.expect_value(t, actions.progress(hold), f32(1))
	actions.actions_resolve_frame(STEP)
	testing.expect(t, actions.down(hold) && !actions.pressed(hold), "it fires once")
	_key_event(.H, false)
	actions.actions_resolve_frame(STEP)
	testing.expect(t, !actions.down(hold) && actions.released(hold), "the release is one edge")
	testing.expect_value(t, actions.progress(hold), f32(0))

	// An early release: no press, no release.
	_key_event(.H, true)
	actions.actions_resolve_frame(STEP)
	actions.actions_resolve_frame(STEP)
	_key_event(.H, false)
	for _ in 0 ..< 3 {
		actions.actions_resolve_frame(STEP)
		testing.expect(t, !actions.down(hold) && !actions.pressed(hold) && !actions.released(hold), "an early release fires nothing")
	}

	// A context pushed over a hold in progress, then popped: the time
	// starts again. The pop keeps the held key live (ignore_held), so the
	// hold restarts at once.
	_key_event(.H, true)
	for _ in 0 ..< 3 do actions.actions_resolve_frame(STEP)
	testing.expect_value(t, actions.progress(hold), f32(0.5))
	actions.context_push("Over")
	actions.actions_resolve_frame(STEP)
	testing.expect_value(t, actions.progress(hold), f32(0))
	actions.context_pop("Over", ignore_held = false)
	actions.actions_resolve_frame(STEP)
	testing.expect_value(t, actions.progress(hold), f32(0))
	actions.actions_resolve_frame(STEP)
	testing.expect_value(t, actions.progress(hold), f32(0.25))
	// Popping T itself resets it too.
	actions.context_pop("T")
	actions.context_push("T")
	actions.actions_resolve_frame(STEP)
	testing.expect_value(t, actions.progress(hold), f32(0))
}

// Tap: one frame of down and press when the key goes up within the time,
// the release on the next frame, and nothing for a longer press or for a
// press a context above covers.
@(test)
test_trigger_tap :: proc(t: ^testing.T) {
	a := _trigger_asset()
	defer actions.type_cleanup_Input_Actions(&a)
	actions.actions_install(a)
	defer actions.actions_reset()
	input.set_app_focused(true)
	defer input.set_app_focused(false)
	input.frame_reset()
	defer { _key_event(.J, false); input.frame_reset() }

	tap := actions.action_id("T", "Tap")
	actions.context_push("T")

	_key_event(.J, true)
	actions.actions_resolve_frame(STEP)
	testing.expect(t, !actions.down(tap) && !actions.pressed(tap), "nothing while the key is down")
	actions.actions_resolve_frame(STEP)
	_key_event(.J, false)
	actions.actions_resolve_frame(STEP)
	testing.expect(t, actions.down(tap) && actions.pressed(tap), "a short press taps")
	testing.expect_value(t, actions.value(tap), f32(1))
	actions.actions_resolve_frame(STEP)
	testing.expect(t, !actions.down(tap) && actions.released(tap), "released on the next frame")
	testing.expect_value(t, actions.progress(tap), f32(0))

	// A longer press: nothing.
	_key_event(.J, true)
	for _ in 0 ..< 3 do actions.actions_resolve_frame(STEP)
	_key_event(.J, false)
	for _ in 0 ..< 2 {
		actions.actions_resolve_frame(STEP)
		testing.expect(t, !actions.down(tap) && !actions.pressed(tap) && !actions.released(tap), "a long press gives nothing")
	}

	// A context pushed over a short press is no tap.
	_key_event(.J, true)
	actions.actions_resolve_frame(STEP)
	actions.context_push("Over")
	actions.actions_resolve_frame(STEP)
	testing.expect(t, !actions.pressed(tap), "a covered press is no tap")
	actions.context_pop("Over")
	_key_event(.J, false)
	actions.actions_resolve_frame(STEP)
	testing.expect(t, !actions.pressed(tap), "and its release after the pop is none either")
}

// The fixed view keeps its own trigger time: ticks advance it, frames do
// not.
@(test)
test_trigger_fixed :: proc(t: ^testing.T) {
	a := _trigger_asset()
	defer actions.type_cleanup_Input_Actions(&a)
	actions.actions_install(a)
	defer actions.actions_reset()
	input.set_app_focused(true)
	defer input.set_app_focused(false)
	input.frame_reset()
	defer { _key_event(.H, false); _key_event(.J, false); input.fixed_latch(); input.frame_reset() }

	hold := actions.action_id("T", "Hold")
	tap := actions.action_id("T", "Tap")
	actions.context_push("T")

	_key_event(.H, true)
	for i in 0 ..< 4 {
		input.fixed_latch()
		actions.actions_resolve_fixed(STEP)
		testing.expectf(t, !actions.down_fixed(hold), "no hold on tick %d", i)
		testing.expect_value(t, actions.progress_fixed(hold), f32(i) * STEP / 0.5)
	}
	actions.actions_resolve_frame(STEP)
	testing.expect_value(t, actions.progress(hold), f32(0))
	input.fixed_latch()
	actions.actions_resolve_fixed(STEP)
	testing.expect(t, actions.down_fixed(hold) && actions.pressed_fixed(hold), "the hold fires on the fifth tick")
	testing.expect(t, !actions.down(hold), "the frame view keeps its own timer")
	_key_event(.H, false)
	input.fixed_latch()
	actions.actions_resolve_fixed(STEP)
	testing.expect(t, actions.released_fixed(hold))

	// A tap between two ticks is down on one tick and up on the next: a tap.
	_key_event(.J, true)
	_key_event(.J, false)
	input.fixed_latch()
	actions.actions_resolve_fixed(STEP)
	testing.expect(t, !actions.pressed_fixed(tap))
	input.fixed_latch()
	actions.actions_resolve_fixed(STEP)
	testing.expect(t, actions.pressed_fixed(tap), "a tap between ticks taps on the tick after")
}

// Virtual controls: code drives a device's control as an on-screen button or
// stick does. Actions read it in both views, a clear lets it rest, a virtual
// control going down makes Touch the active scheme, and a listen does not
// hear it.
@(test)
test_virtual_controls :: proc(t: ^testing.T) {
	a := _asset()
	defer actions.type_cleanup_Input_Actions(&a)
	actions.actions_install(a)
	defer actions.actions_reset()
	defer actions.virtual_clear_all()
	defer actions.scheme_set(.Keyboard_Mouse)
	input.set_app_focused(true)
	defer input.set_app_focused(false)
	input.frame_reset()
	defer input.frame_reset()

	jump := actions.action_id("Player", "Jump")
	move := actions.action_id("Player", "Move")
	actions.context_push("Player")
	actions.scheme_set(.Keyboard_Mouse)
	actions.actions_resolve_frame(0)
	testing.expect(t, !actions.down(jump) && actions.value2(move) == {}, "nothing drives the actions yet")

	// The south button, held by code: Jump is down in the frame and the tick.
	actions.virtual_set("pad:SOUTH", {1, 0})
	actions.actions_resolve_frame(0)
	actions.actions_resolve_fixed(0)
	testing.expect(t, actions.down(jump) && actions.pressed(jump), "a virtual button presses the action")
	testing.expect(t, actions.down_fixed(jump) && actions.pressed_fixed(jump), "and the tick sees it")
	testing.expect(t, actions.scheme_active() == .Touch && actions.scheme_changed(), "a virtual control going down makes Touch the scheme")
	testing.expect_value(t, actions.prompt(jump), "Space")
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.down(jump) && !actions.pressed(jump), "the value stays until it is set again")
	testing.expect(t, !actions.scheme_changed(), "the change lasts one frame")
	actions.virtual_set("pad:SOUTH", {0.3, 0})
	actions.actions_resolve_frame(0)
	testing.expect(t, !actions.down(jump) && actions.released(jump), "a button is up at 0.5 or less")

	// The left stick: Move reads its value, y up, in both views.
	actions.virtual_set("pad:LEFT_STICK", {0.6, 0.8})
	actions.actions_resolve_frame(0)
	actions.actions_resolve_fixed(0)
	testing.expect_value(t, actions.value2(move), [2]f32{0.6, 0.8})
	testing.expect_value(t, actions.value2_fixed(move), [2]f32{0.6, 0.8})
	testing.expect_value(t, actions.virtual_value("pad:LEFT_STICK"), [2]f32{0.6, 0.8})

	// A clear lets one control rest, a clear of all every one.
	actions.virtual_set("pad:SOUTH", {1, 0})
	actions.actions_resolve_frame(0)
	actions.virtual_clear("pad:SOUTH")
	actions.actions_resolve_frame(0)
	testing.expect(t, !actions.down(jump) && actions.released(jump), "a cleared button is up")
	testing.expect_value(t, actions.value2(move), [2]f32{0.6, 0.8})
	actions.virtual_clear_all()
	actions.actions_resolve_frame(0)
	actions.actions_resolve_fixed(0)
	testing.expect_value(t, actions.value2(move), [2]f32{})
	testing.expect_value(t, actions.value2_fixed(move), [2]f32{})

	// A listen hears devices only: a virtual press is no control picked.
	actions.rebind_listen(jump, 0)
	defer actions.rebind_listen_cancel()
	actions.virtual_set("pad:SOUTH", {1, 0})
	actions.actions_resolve_frame(0)
	_, _, heard := actions.rebind_heard()
	testing.expect(t, !heard && actions.rebind_listening(), "a listen does not hear a virtual control")
	testing.expect(t, !actions.down(jump), "and the actions stay silent while it listens")
	actions.rebind_listen_cancel()
	actions.virtual_clear_all()
}

// Releases what the player tests hold, and ends the run: player 0 alone again.
@(private = "file")
_players_end :: proc() {
	_key_event(.SPACE, false)
	for pad in 0 ..< input.MAX_GAMEPADS {
		input.test_gamepad_button(pad, .SOUTH, false)
		input.test_gamepad_axis(pad, .LEFTX, 0)
	}
	input.fixed_latch()
	input.frame_reset()
	actions._stop()
}

// Two players with different devices read different values for the same
// action, in the frame and the tick, and a context pushed for one does not
// change the other.
@(test)
test_players_read_their_own_devices :: proc(t: ^testing.T) {
	actions._stop()
	a := _asset()
	defer actions.type_cleanup_Input_Actions(&a)
	actions.actions_install(a)
	defer _players_end()
	input.set_app_focused(true)
	defer input.set_app_focused(false)
	input.frame_reset()

	jump := actions.action_id("Player", "Jump")
	move := actions.action_id("Player", "Move")
	two := actions.player_join({gamepad = 1})
	testing.expect_value(t, two, actions.Player(1))
	testing.expect_value(t, actions.player_count(), 2)
	testing.expect_value(t, actions.player_devices(0), actions.Player_Devices{keyboard_mouse = true, gamepad = 0})
	testing.expect_value(t, actions.scheme_active(two), actions.Scheme.Gamepad)
	actions.context_push("Player")
	actions.context_push("Player", two)

	_key_event(.SPACE, true)
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.pressed(jump) && !actions.down(jump, two), "Space is player 0's only")
	_key_event(.SPACE, false)
	input.test_gamepad_button(1, .SOUTH, true)
	input.test_gamepad_axis(1, .LEFTX, 1)
	input.frame_reset()
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.pressed(jump, two) && !actions.down(jump), "slot 1's south button is player 1's only")
	testing.expect_value(t, actions.value2(move, two), [2]f32{1, 0})
	testing.expect_value(t, actions.value2(move), [2]f32{0, 0})
	input.fixed_latch()
	actions.actions_resolve_fixed(0)
	testing.expect(t, actions.pressed_fixed(jump, two), "and in the tick")
	testing.expect_value(t, actions.value2_fixed(move, two), [2]f32{1, 0})
	testing.expect_value(t, actions.value2_fixed(move), [2]f32{0, 0})

	// Menu for player 1 takes all of its controls, and none of player 0's.
	actions.context_push("Menu", two)
	_key_event(.SPACE, true)
	input.frame_reset()
	actions.actions_resolve_frame(0)
	testing.expect(t, actions.context_pushed("Menu", two) && !actions.context_pushed("Menu"), "the push is player 1's")
	testing.expect_value(t, len(actions.contexts_pushed(player = two)), 2)
	testing.expect_value(t, len(actions.contexts_pushed()), 1)
	testing.expect(t, !actions.down(jump, two) && actions.value2(move, two) == {}, "Menu covers player 1's Player context")
	testing.expect(t, actions.pressed(jump), "player 0 still jumps")
	testing.expect_value(t, len(actions.debug_rows(player = two)), 4)
}

// player_join_heard reports a button of a device no player holds, once.
// Before a join, player 0 holds the device it used first. A player that
// leaves frees its devices and its place, and the end of the run leaves player 0
// alone.
@(test)
test_players_join_heard_and_leave :: proc(t: ^testing.T) {
	actions._stop()
	a := _asset()
	defer actions.type_cleanup_Input_Actions(&a)
	actions.actions_install(a)
	defer _players_end()
	input.set_app_focused(true)
	defer input.set_app_focused(false)
	input.frame_reset()

	// The keyboard is used first: it stays player 0's.
	_key_event(.SPACE, true)
	actions.actions_resolve_frame(0)
	_, heard := actions.player_join_heard()
	testing.expect(t, !heard, "the device used first is player 0's")
	_key_event(.SPACE, false)

	input.frame_reset()
	input.test_gamepad_button(0, .SOUTH, true)
	actions.actions_resolve_frame(0)
	devices, ok := actions.player_join_heard()
	testing.expect(t, ok && devices == actions.Player_Devices{gamepad = 0}, "slot 0 asks to join")
	input.frame_reset()
	actions.actions_resolve_frame(0)
	_, heard = actions.player_join_heard()
	testing.expect(t, !heard, "a held button asks once")

	two := actions.player_join(devices)
	testing.expect_value(t, actions.player_devices(0), actions.Player_Devices{keyboard_mouse = true, gamepad = -1})
	testing.expect_value(t, actions.scheme_active(), actions.Scheme.Keyboard_Mouse)
	input.test_gamepad_button(0, .SOUTH, false)
	input.frame_reset()
	input.test_gamepad_button(0, .SOUTH, true)
	actions.actions_resolve_frame(0)
	_, heard = actions.player_join_heard()
	testing.expect(t, !heard, "slot 0 is player 1's now")
	_key_event(.SPACE, true)
	input.frame_reset()
	_key_event(.SPACE, false)
	_key_event(.SPACE, true)
	actions.actions_resolve_frame(0)
	_, heard = actions.player_join_heard()
	testing.expect(t, !heard, "the keyboard is player 0's")
	input.test_gamepad_button(2, .SOUTH, true)
	input.frame_reset()
	input.test_gamepad_button(2, .SOUTH, false)
	input.test_gamepad_button(2, .SOUTH, true)
	actions.actions_resolve_frame(0)
	devices, ok = actions.player_join_heard()
	testing.expect(t, ok && devices == actions.Player_Devices{gamepad = 2}, "slot 2 asks to join")
	input.test_gamepad_button(2, .SOUTH, false)

	// Player 1 leaves: its contexts go, slot 0 is free, and the next join
	// takes its place.
	actions.context_push("Player", two)
	actions.player_leave(two)
	testing.expect(t, !actions.player_joined(two) && actions.player_count() == 1, "player 1 is gone")
	testing.expect(t, !actions.context_pushed("Player", two), "with its contexts")
	input.test_gamepad_button(0, .SOUTH, false)
	input.frame_reset()
	input.test_gamepad_button(0, .SOUTH, true)
	actions.actions_resolve_frame(0)
	devices, ok = actions.player_join_heard()
	testing.expect(t, ok && devices == actions.Player_Devices{gamepad = 0}, "slot 0 is free again")
	testing.expect_value(t, actions.player_join(devices), actions.Player(1))
	actions.player_join({gamepad = 3})
	testing.expect_value(t, actions.player_count(), 3)

	// The run ends: player 0 alone, on its default devices.
	actions._stop()
	testing.expect_value(t, actions.player_count(), 1)
	testing.expect(t, !actions.player_joined(1) && !actions.player_joined(2), "every other player left")
	testing.expect_value(t, actions.player_devices(0), actions.Player_Devices{keyboard_mouse = true, gamepad = 0})
}
