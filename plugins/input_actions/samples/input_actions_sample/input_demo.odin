package input_actions_sample

// The input demo (assets/demo_input.scene): a capsule moves and jumps by
// input actions, the text at the top names the controls of the device in
// use, and a controls screen rebinds them.
//
// - InputDemoActions installs the sample's own Input Actions asset
//   (assets/InputDemo.asset), so the demo plays whatever the project's Input
//   setting names, and pushes the Player context.
// - InputDemoPlayer reads Move and Jump.
// - InputDemoScreen draws the prompts and the controls screen. The Controls
//   action pushes the Menu context over Player, which takes every control,
//   so the capsule stands still while the screen is open.
// - On the screen Up and Down pick a mapping, Confirm listens for its new
//   control, Reset gives it the asset's control back, ResetAll does that for
//   every mapping, and Close pops the Menu context. Escape cancels a listen.
//   ResetAll is a Hold trigger: the status line shows how far the hold is.
// - The rebinds are kept by the plugin's engine folder: they are back on the
//   next run.
// - An on-screen stick and button at the bottom (the plugin's mhgui folder)
//   drive the gamepad's left stick and south button, so a touch screen moves
//   and jumps the capsule with no mapping of its own.

import "core:fmt"
import "core:strings"
import "moonhug:libs/assets"
import "moonhug:packages/engine"
import actions "moonhug:packages/input_actions"
import text "moonhug:packages/text"

// The demo's actions, resolved when InputDemoActions wakes. The type and the
// context names are generated from assets/InputDemo.asset
// (input_demo_actions_generated.odin).
@(private = "file")
_act: Input_Demo_Actions

// --- The actions ---------------------------------------------------------------

@(component={max=1, menu="Input Actions Sample/Actions"})
@(typ_guid={guid = "20002908-e1f0-456d-8918-757b8d172022"})
InputDemoActions :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The Input Actions asset the demo plays with.
	actions: engine.Asset_GUID `ref:"Input_Actions"`,
}

@(comp_awake={component=InputDemoActions})
comp_awake_InputDemoActions :: proc(c: ^InputDemoActions) {
	src, ok := assets.asset_load_as(c.actions, actions.Input_Actions)
	if !ok do panic("input_actions_sample: InputDemoActions names no readable Input Actions asset")
	defer actions.type_cleanup_Input_Actions(&src)
	actions.actions_install(src)
	_act = input_demo_actions()
	actions.context_push(INPUT_DEMO_PLAYER)
}

// --- The capsule ---------------------------------------------------------------

@(component={max=1, menu="Input Actions Sample/Player"})
@(typ_guid={guid = "5d211421-3c57-46d5-a6b2-3dd7585a84ce"})
InputDemoPlayer :: struct {
	using base: engine.CompData `inspect:"-"`,
	// Metres per second on the floor.
	speed:      f32 `decor:min(0)`,
	// Metres per second upward at the start of a jump.
	jump_speed: f32 `decor:min(0)`,
	gravity:    f32 `decor:min(0)`,
	// How far from the centre the capsule walks.
	reach:      f32 `decor:min(0)`,

	rise:  f32 `json:"-" inspect:"-"`, // metres per second, upward
	floor: f32 `json:"-" inspect:"-"`, // the height it stands at
}

type_reset_InputDemoPlayer :: proc(p: ^InputDemoPlayer) {
	engine.comp_zero(p)
	p.speed = 4
	p.jump_speed = 6
	p.gravity = 18
	p.reach = 3.4
}

@(comp_awake={component=InputDemoPlayer})
comp_awake_InputDemoPlayer :: proc(p: ^InputDemoPlayer) {
	t := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(p.owner))
	p.floor = t.position.y
}

@(comp_update={component=InputDemoPlayer})
comp_update_InputDemoPlayer :: proc(dt: f32, p: ^InputDemoPlayer) {
	t := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(p.owner))
	// Up on the stick is away from the camera.
	move := actions.value2(_act.player.move)
	t.position.x = clamp(t.position.x + move.x * p.speed * dt, -p.reach, p.reach)
	t.position.z = clamp(t.position.z - move.y * p.speed * dt, -p.reach, p.reach)

	on_floor := t.position.y <= p.floor
	if on_floor && actions.pressed(_act.player.jump) do p.rise = p.jump_speed
	if !on_floor || p.rise > 0 {
		p.rise -= p.gravity * dt
		t.position.y += p.rise * dt
		if t.position.y <= p.floor {
			t.position.y = p.floor
			p.rise = 0
		}
	}
}

// --- The prompts and the controls screen ---------------------------------------

@(component={max=1, menu="Input Actions Sample/Screen"})
@(typ_guid={guid = "b147d584-03a6-4bb7-8937-a77e87565cd0"})
InputDemoScreen :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The canvas texts: the prompts at the top, the list of mappings under
	// them, and the line that says what the last key did.
	prompts: engine.Ref_Local `ref:"Transform"`,
	rows:    engine.Ref_Local `ref:"Transform"`,
	status:  engine.Ref_Local `ref:"Transform"`,

	// The mapping picked on the screen, as its place in the list.
	cursor: int `json:"-" inspect:"-"`,
	// The key that opens the screen also closes it: after either, it is
	// let go once before it counts again.
	let_go: bool `json:"-" inspect:"-"`,
	// ResetAll's hold is in progress and the status line shows it.
	holding: bool `json:"-" inspect:"-"`,
}

// One line of the controls screen: a mapping of a Player action.
@(private = "file")
_Row :: struct {
	name: string,
	slot: actions.Mapping_Slot,
}

// The Player actions' mappings, in the asset's order.
@(private = "file")
_rows :: proc() -> []_Row {
	out := make([dynamic]_Row, context.temp_allocator)
	named := [?]struct { name: string, id: actions.Action_Id }{{"Move", _act.player.move}, {"Jump", _act.player.jump}, {"Controls", _act.player.controls}}
	for n in named {
		for i in 0 ..< actions.mapping_count(n.id) {
			name := n.name
			if side := actions.mapping_modifier(n.id, i); side != .Whole do name = fmt.tprintf("%s %v", n.name, side)
			append(&out, _Row{name, {n.id, i}})
		}
	}
	return out[:]
}

@(comp_update={component=InputDemoScreen})
comp_update_InputDemoScreen :: proc(dt: f32, s: ^InputDemoScreen) {
	rows := _rows()
	open := actions.context_pushed(INPUT_DEMO_MENU)
	toggle := _act.menu.close if open else _act.player.controls
	if !actions.down(toggle) do s.let_go = true

	switch {
	case !open:
		if s.let_go && actions.pressed(_act.player.controls) {
			actions.context_push(INPUT_DEMO_MENU)
			s.let_go = false
			s.cursor = clamp(s.cursor, 0, len(rows) - 1)
			_say(s, "Up and Down pick, Confirm rebinds, Reset gives the default back")
		}
	case actions.rebind_listening():
		// The plugin hears the next control: nothing to read meanwhile.
	case:
		if key, slot, heard := actions.rebind_heard(); heard {
			_rebind(s, rows, slot, key)
			break
		}
		if actions.pressed(_act.menu.up) do s.cursor = (s.cursor + len(rows) - 1) % len(rows)
		if actions.pressed(_act.menu.down) do s.cursor = (s.cursor + 1) % len(rows)
		row := rows[s.cursor]
		if p := actions.progress(_act.menu.reset_all); p > 0 && p < 1 {
			_say(s, fmt.tprintf("Hold to reset all: %d%%", int(p * 100)))
			s.holding = true
		} else if s.holding && p == 0 {
			_say(s, "")
			s.holding = false
		}
		switch {
		case actions.pressed(_act.menu.confirm):
			actions.rebind_listen(row.slot.id, row.slot.mapping)
			_say(s, fmt.tprintf("Press the new control for %s, Escape cancels", row.name))
		case actions.pressed(_act.menu.reset):
			actions.rebind_reset(row.slot.id, row.slot.mapping)
			_say(s, fmt.tprintf("%s is %s again", row.name, _label(row.slot)))
		case actions.pressed(_act.menu.reset_all):
			actions.rebind_reset_all()
			s.holding = false
			_say(s, "Every control is the default again")
		case s.let_go && actions.pressed(_act.menu.close):
			actions.context_pop(INPUT_DEMO_MENU)
			s.let_go = false
			_say(s, "")
		}
	}
	_draw(s, rows)
}

// Takes the control a listen heard for a mapping, or says why not.
@(private = "file")
_rebind :: proc(s: ^InputDemoScreen, rows: []_Row, slot: actions.Mapping_Slot, key: string) {
	name := "the mapping"
	for r in rows do if r.slot == slot do name = r.name
	if key == "key:ESCAPE" {
		_say(s, "Cancelled")
		return
	}
	if taken := actions.rebind_conflicts(slot.id, slot.mapping, key); len(taken) > 0 {
		other := "another action"
		for r in rows do if r.slot == taken[0] do other = r.name
		_say(s, fmt.tprintf("%s is taken by %s", actions.key_label(key), other))
		return
	}
	switch actions.rebind_set(slot.id, slot.mapping, key) {
	case .Ok:          _say(s, fmt.tprintf("%s is now %s", name, actions.key_label(key)))
	case .Wrong_Shape: _say(s, fmt.tprintf("%s takes a stick, and %s is a button", name, actions.key_label(key)))
	case .Unknown_Key: _say(s, fmt.tprintf("%s is no control", key))
	}
}

// The text of the control a mapping reads now.
@(private = "file")
_label :: proc(slot: actions.Mapping_Slot) -> string {
	return actions.key_label(actions.mapping_key(slot.id, slot.mapping))
}

@(private = "file")
_say :: proc(s: ^InputDemoScreen, message: string) {
	_, tx := engine.transform_get_comp(engine.Transform_Handle(s.status.handle), text.Text)
	text.text_set(tx, message)
}

// Writes the prompts of the device in use, and the list while the screen is
// open.
@(private = "file")
_draw :: proc(s: ^InputDemoScreen, rows: []_Row) {
	scheme := actions.scheme_active()
	b := strings.builder_make(context.temp_allocator)
	device: string
	switch scheme {
	case .Keyboard_Mouse: device = "keyboard and mouse"
	case .Gamepad:        device = "gamepad"
	case .Touch:          device = "touch"
	}
	fmt.sbprintf(&b, "Device: %s\n", device)
	if scheme == .Touch {
		// No mapping is of the Touch scheme: the on-screen stick and button
		// are the prompts.
		strings.write_string(&b, "Move: the stick\nJump: the button")
	} else {
		strings.write_string(&b, "Move:")
		for i in 0 ..< actions.mapping_count(_act.player.move) {
			if actions.mapping_scheme(_act.player.move, i) == scheme do fmt.sbprintf(&b, " %s", _label({_act.player.move, i}))
		}
		fmt.sbprintf(&b, "\nJump: %s\nControls: %s", actions.prompt(_act.player.jump), actions.prompt(_act.player.controls))
	}
	_, prompts := engine.transform_get_comp(engine.Transform_Handle(s.prompts.handle), text.Text)
	text.text_set(prompts, strings.to_string(b))

	list := strings.builder_make(context.temp_allocator)
	if actions.context_pushed(INPUT_DEMO_MENU) {
		fmt.sbprintf(&list, "%s and %s pick, %s rebinds\n%s resets one, %s resets all, %s closes\n", actions.prompt(_act.menu.up), actions.prompt(_act.menu.down), actions.prompt(_act.menu.confirm), actions.prompt(_act.menu.reset), actions.prompt(_act.menu.reset_all), actions.prompt(_act.menu.close))
		for r, i in rows {
			mark := ">" if i == s.cursor else "  "
			changed := "  (changed)" if actions.mapping_rebound(r.slot.id, r.slot.mapping) else ""
			fmt.sbprintf(&list, "\n%s %s: %s%s", mark, r.name, _label(r.slot), changed)
		}
	}
	_, tx := engine.transform_get_comp(engine.Transform_Handle(s.rows.handle), text.Text)
	text.text_set(tx, strings.to_string(list))
}
