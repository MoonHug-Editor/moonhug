package input_actions_sample

// The controls screen of the input demo: the rebinding a player does in a
// game's settings, drawn with UiShapes and Texts only.
//
// - The Controls action opens it: InputDemoScreen pushes the Menu context
//   over Player, which takes every control, so the capsule stands still. It
//   shows the "Controls Screen" object (a dim rect, the panel, the hint line)
//   and hides the on-screen stick and button.
// - Two tabs, Keyboard and Mouse and Gamepad (InputDemoTab), list the Player
//   mappings of their device. The tab of the device in use opens first.
//   TabPrev and TabNext switch them, and so does a click.
// - One row per mapping (InputDemoRow, a pool of 8 under the panel): the
//   action's name and the control's label. Up and Down or the mouse pick a
//   row, Confirm or a click listens for its new control (InputDemoListen),
//   Reset or the row's Reset button gives the asset's control back.
// - A control another mapping reads opens a box (InputDemoConflict) that
//   swaps the two controls or cancels.
// - Reset all (InputDemoButton) is a Hold of ResetAll, with a bar that
//   fills as it is held. A mouse press on it resets at once. Back and the
//   Close action close the screen.
// - Each part draws itself and takes its own pointer events. What they
//   share (the mode, the open tab, the picked row) is `_ui`.
// - Keys are read in update order: the screen's list keys at order 0, the
//   boxes at 10, so a key that closes a box does nothing else in that frame.
//   The parts draw at 20. Pointer events come before all of them.

import "core:fmt"
import "moonhug:packages/engine"
import pointer "moonhug:packages/engine/pointer"
import actions "moonhug:packages/input_actions"
import mhgui "moonhug:packages/mhgui"
import text "moonhug:packages/text"

// --- The colours ---------------------------------------------------------------

@(private = "file") _ROW        :: [4]f32{0.19, 0.20, 0.24, 1}
@(private = "file") _ROW_PICKED :: [4]f32{0.26, 0.28, 0.33, 1}
@(private = "file") _BUTTON     :: [4]f32{0.24, 0.26, 0.31, 1}
@(private = "file") _BUTTON_HOT :: [4]f32{0.32, 0.34, 0.40, 1}
@(private = "file") _TAB_CLOSED :: [4]f32{0.15, 0.16, 0.19, 1}
// The pick, the open tab and a changed control.
@(private = "file") _ACCENT     :: [4]f32{1.0, 0.72, 0.25, 1}
@(private = "file") _TEXT       :: [4]f32{0.92, 0.93, 0.95, 1}
@(private = "file") _TEXT_DIM   :: [4]f32{0.60, 0.63, 0.70, 1}

// --- The shared state ----------------------------------------------------------

@(private = "file")
_Mode :: enum u8 {
	List,     // the rows take Up, Down, Confirm and the mouse
	Listen,   // a listen waits for a control: nothing else reacts
	Conflict, // the heard control is another mapping's: swap or cancel
}

@(private = "file")
_ui: struct {
	mode:  _Mode,
	// The open tab: Keyboard_Mouse or Gamepad.
	tab:   actions.Scheme,
	// The picked row, as its place on the open tab.
	pick:  int,
	// The key that opens the screen also closes it: after either, it is
	// let go once before it counts again.
	let_go: bool,
	// The mapping a listen is for, and in a conflict the control heard and
	// the mapping that reads it.
	slot:  actions.Mapping_Slot,
	other: actions.Mapping_Slot,
	key:   [64]u8,
	key_len: int,
	// In a conflict: 0 picks Swap, 1 picks Cancel.
	choice: int,
	// What InputDemoScreen names, for the parts.
	status, screen, stick, jump_button: engine.Transform_Handle,
}

// One row of a tab: a mapping of a Player action and its name.
@(private = "file")
_Row :: struct {
	name: string,
	slot: actions.Mapping_Slot,
}

// The Player actions' mappings of a device, in the asset's order.
@(private = "file")
_rows :: proc(tab: actions.Scheme) -> []_Row {
	out := make([dynamic]_Row, context.temp_allocator)
	for id in ([]actions.Action_Id{_act.player.move, _act.player.jump, _act.player.controls}) {
		for i in 0 ..< actions.mapping_count(id) {
			if actions.mapping_scheme(id, i) != tab do continue
			append(&out, _Row{_name({id, i}), {id, i}})
		}
	}
	return out[:]
}

// A mapping's name for the player: "Jump", "Move Up".
@(private = "file")
_name :: proc(slot: actions.Mapping_Slot) -> string {
	name := "Controls"
	switch slot.id {
	case _act.player.move: name = "Move"
	case _act.player.jump: name = "Jump"
	}
	if side := actions.mapping_modifier(slot.id, slot.mapping); side != .Whole do return fmt.tprintf("%s %v", name, side)
	return name
}

// The text of the control a mapping reads now.
@(private = "file")
_label :: proc(slot: actions.Mapping_Slot) -> string {
	return actions.key_label(actions.mapping_key(slot.id, slot.mapping))
}

@(private = "file")
_conflict_key :: proc() -> string {
	return string(_ui.key[:_ui.key_len])
}

@(private = "file")
_say :: proc(message: string) {
	_, tx := engine.transform_get_comp(_ui.status, text.Text)
	if tx == nil do panic("input_actions_sample: InputDemoScreen's status names no object with a Text")
	text.text_set(tx, message)
}

// A component on the object a reference names. Panics when it has none: the
// scene is generated with every reference filled.
@(private = "file")
_get :: proc(r: engine.Ref_Local, $T: typeid) -> ^T {
	_, c := engine.transform_get_comp(engine.Transform_Handle(r.handle), T)
	if c == nil do fmt.panicf("input_actions_sample: object %d has no %v", r.local_id, typeid_of(T))
	return c
}

// Shows or hides the children of an object: a part whose look is its
// children keeps running while hidden, so it can show itself again.
@(private = "file")
_show_children :: proc(owner: engine.Transform_Handle, on: bool) {
	t := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(owner))
	for c in t.children do engine.transform_set_active(engine.Transform_Handle(c.handle), on)
}

// --- What the parts do ---------------------------------------------------------

@(private = "file")
_open :: proc() {
	actions.context_push(INPUT_DEMO_MENU)
	_ui.let_go = false
	_ui.mode = .List
	_ui.tab = .Gamepad if actions.scheme_active() == .Gamepad else .Keyboard_Mouse
	_ui.pick = 0
	engine.transform_set_active(_ui.screen, true)
	engine.transform_set_active(_ui.stick, false)
	engine.transform_set_active(_ui.jump_button, false)
	_say("")
}

@(private = "file")
_close :: proc() {
	actions.context_pop(INPUT_DEMO_MENU)
	_ui.let_go = false
	_ui.mode = .List
	engine.transform_set_active(_ui.screen, false)
	engine.transform_set_active(_ui.stick, true)
	engine.transform_set_active(_ui.jump_button, true)
	_say("")
}

@(private = "file")
_tab_set :: proc(tab: actions.Scheme) {
	if _ui.tab == tab do return
	_ui.tab = tab
	_ui.pick = 0
	_say("")
}

@(private = "file")
_listen :: proc(slot: actions.Mapping_Slot) {
	actions.rebind_listen(slot.id, slot.mapping)
	_ui.slot = slot
	_ui.mode = .Listen
	_say("")
}

@(private = "file")
_reset :: proc(slot: actions.Mapping_Slot) {
	actions.rebind_reset(slot.id, slot.mapping)
	_say(fmt.tprintf("%s is %s again", _name(slot), _label(slot)))
}

@(private = "file")
_reset_all :: proc() {
	actions.rebind_reset_all()
	_say("Every control is the default again")
}

@(private = "file")
_is_button :: proc(key: string) -> bool {
	c, _ := actions.key_parse(key)
	return c.kind == .Key || c.kind == .Mouse_Button || c.kind == .Pad_Button
}

// Takes the control a listen heard for a mapping, or says why not, or opens
// the conflict box.
@(private = "file")
_take :: proc(slot: actions.Mapping_Slot, key: string) {
	_ui.mode = .List
	name, label := _name(slot), actions.key_label(key)
	if key == "key:ESCAPE" || (_ui.tab == .Gamepad && key == "pad:START") {
		_say("Nothing changed")
		return
	}
	// A tab lists the mappings of its device: a control of another device
	// would move the row to the other tab.
	if scheme, _ := actions.key_scheme(key); scheme != _ui.tab {
		_say(fmt.tprintf("%s is not on the %s", label, "gamepad" if _ui.tab == .Gamepad else "keyboard or mouse"))
		return
	}
	// The listen hears buttons only: a stick's mapping takes none.
	if !_is_button(actions.mapping_key(slot.id, slot.mapping)) {
		_say(fmt.tprintf("%s takes a stick, and %s is a button", name, label))
		return
	}
	if taken := actions.rebind_conflicts(slot.id, slot.mapping, key); len(taken) > 0 {
		if len(key) > len(_ui.key) do fmt.panicf("input_actions_sample: the control name %q is longer than %d bytes", key, len(_ui.key))
		_ui.key_len = copy(_ui.key[:], key)
		_ui.slot, _ui.other = slot, taken[0]
		_ui.choice = 0
		_ui.mode = .Conflict
		return
	}
	switch actions.rebind_set(slot.id, slot.mapping, key) {
	case .Ok:          _say(fmt.tprintf("%s is now %s", name, label))
	case .Wrong_Shape: _say(fmt.tprintf("%s takes a stick, and %s is a button", name, label))
	case .Unknown_Key: _say(fmt.tprintf("%s is no control", key))
	}
}

// The conflict's Swap: the mapping takes the heard control, the other one
// takes the mapping's old control.
@(private = "file")
_swap :: proc() {
	old := actions.mapping_key(_ui.slot.id, _ui.slot.mapping)
	key := _conflict_key()
	if r := actions.rebind_set(_ui.slot.id, _ui.slot.mapping, key); r != .Ok do fmt.panicf("input_actions_sample: %s refused %s after the checks: %v", _name(_ui.slot), key, r)
	if r := actions.rebind_set(_ui.other.id, _ui.other.mapping, old); r != .Ok do fmt.panicf("input_actions_sample: %s refused %s in a swap: %v", _name(_ui.other), old, r)
	_ui.mode = .List
	_say(fmt.tprintf("%s is now %s, %s is now %s", _name(_ui.slot), _label(_ui.slot), _name(_ui.other), _label(_ui.other)))
}

@(private = "file")
_conflict_cancel :: proc() {
	_ui.mode = .List
	_say("Nothing changed")
}

// --- The screen ----------------------------------------------------------------

@(component={max=1, menu="Input Actions Sample/Screen"})
@(typ_guid={guid = "b147d584-03a6-4bb7-8937-a77e87565cd0"})
InputDemoScreen :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The canvas text at the top left that names the controls in use.
	prompts:     engine.Ref_Local `ref:"Transform"`,
	// The panel's line that says what the last key did.
	status:      engine.Ref_Local `ref:"Transform"`,
	// The object the screen is: the dim rect, the panel and the hint line.
	screen:      engine.Ref_Local `ref:"Transform"`,
	// The on-screen controls, hidden while the screen is open.
	stick:       engine.Ref_Local `ref:"Transform"`,
	jump_button: engine.Ref_Local `ref:"Transform"`,
}

@(comp_awake={component=InputDemoScreen})
comp_awake_InputDemoScreen :: proc(s: ^InputDemoScreen) {
	_ui = {}
	_ui.status = engine.Transform_Handle(s.status.handle)
	_ui.screen = engine.Transform_Handle(s.screen.handle)
	_ui.stick = engine.Transform_Handle(s.stick.handle)
	_ui.jump_button = engine.Transform_Handle(s.jump_button.handle)
}

// The open and close keys and the list's keys.
@(comp_update={component=InputDemoScreen, order=0})
comp_update_InputDemoScreen :: proc(dt: f32, s: ^InputDemoScreen) {
	open := actions.context_pushed(INPUT_DEMO_MENU)
	toggle := _act.menu.close if open else _act.player.controls
	if !actions.down(toggle) do _ui.let_go = true

	switch {
	case !open:
		if _ui.let_go && actions.pressed(_act.player.controls) do _open()
	case _ui.mode == .List:
		rows := _rows(_ui.tab)
		n := len(rows)
		_ui.pick = clamp(_ui.pick, 0, max(n - 1, 0))
		switch {
		case n > 0 && actions.pressed(_act.menu.up):      _ui.pick = (_ui.pick + n - 1) % n
		case n > 0 && actions.pressed(_act.menu.down):    _ui.pick = (_ui.pick + 1) % n
		case actions.pressed(_act.menu.tab_prev):         _tab_set(.Keyboard_Mouse)
		case actions.pressed(_act.menu.tab_next):         _tab_set(.Gamepad)
		case n > 0 && actions.pressed(_act.menu.confirm): _listen(rows[_ui.pick].slot)
		case n > 0 && actions.pressed(_act.menu.reset):   _reset(rows[_ui.pick].slot)
		case actions.pressed(_act.menu.reset_all):        _reset_all()
		case _ui.let_go && actions.pressed(_act.menu.close): _close()
		}
	}
	_draw_prompts(s)
}

// Writes the prompts of the device in use.
@(private = "file")
_draw_prompts :: proc(s: ^InputDemoScreen) {
	scheme := actions.scheme_active()
	out: string
	switch scheme {
	case .Touch:
		// No mapping is of the Touch scheme: the on-screen stick and button
		// are the prompts.
		out = "Device: touch\nMove: the stick\nJump: the button"
	case .Keyboard_Mouse, .Gamepad:
		move := ""
		for i in 0 ..< actions.mapping_count(_act.player.move) {
			if actions.mapping_scheme(_act.player.move, i) == scheme do move = fmt.tprintf("%s %s", move, _label({_act.player.move, i}))
		}
		device := "gamepad" if scheme == .Gamepad else "keyboard and mouse"
		out = fmt.tprintf("Device: %s\nMove:%s\nJump: %s\nControls: %s", device, move, actions.prompt(_act.player.jump), actions.prompt(_act.player.controls))
	}
	text.text_set(_get(s.prompts, text.Text), out)
}

// --- A tab -----------------------------------------------------------------------

@(component={menu="Input Actions Sample/Tab"})
@(typ_guid={guid = "3a7da7b8-c8d7-4999-af83-74d47846c49a"})
InputDemoTab :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The device whose mappings the tab lists: Keyboard_Mouse or Gamepad.
	tab:   actions.Scheme,
	label: engine.Ref_Local `ref:"Transform"`,
	hover: bool `json:"-" inspect:"-"`,
}

@(comp_on_pointer={component=InputDemoTab})
comp_on_pointer_InputDemoTab :: proc(t: ^InputDemoTab, ev: ^pointer.Pointer_Event) {
	#partial switch ev.kind {
	case .Enter: t.hover = true
	case .Exit:  t.hover = false
	case .Click:
		if ev.button == .Left && _ui.mode == .List do _tab_set(t.tab)
	}
}

@(comp_on_disable={component=InputDemoTab})
comp_on_disable_InputDemoTab :: proc(t: ^InputDemoTab) {
	t.hover = false
}

@(comp_update={component=InputDemoTab, order=20})
comp_update_InputDemoTab :: proc(dt: f32, t: ^InputDemoTab) {
	open := _ui.tab == t.tab
	_, shape := engine.transform_get_comp(t.owner, mhgui.UiShape)
	if shape == nil do panic("input_actions_sample: an InputDemoTab needs a UiShape on its object")
	shape.color = _ROW_PICKED if open else _ROW if t.hover && _ui.mode == .List else _TAB_CLOSED
	shape.border_width = 2 if open else 0
	shape.border_color = _ACCENT
	_get(t.label, text.Text).color = _TEXT if open else _TEXT_DIM
}

// --- A row ------------------------------------------------------------------------

@(component={menu="Input Actions Sample/Row"})
@(typ_guid={guid = "328161b1-a0f8-4607-a2af-32066d10ce5a"})
InputDemoRow :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The row's place on the open tab. A row past the tab's mappings hides
	// its children.
	index:   int `decor:min(0)`,
	back:    engine.Ref_Local `ref:"Transform"`, // the row's rect
	action:  engine.Ref_Local `ref:"Transform"`, // the action's name
	key_box: engine.Ref_Local `ref:"Transform"`,
	control: engine.Ref_Local `ref:"Transform"`, // the control's label in the box
	reset:   engine.Ref_Local `ref:"Transform"`, // shown while the mapping is rebound
}

@(comp_on_pointer={component=InputDemoRow})
comp_on_pointer_InputDemoRow :: proc(r: ^InputDemoRow, ev: ^pointer.Pointer_Event) {
	if _ui.mode != .List do return
	rows := _rows(_ui.tab)
	if r.index >= len(rows) do return
	#partial switch ev.kind {
	case .Enter: _ui.pick = r.index
	case .Click:
		if ev.button != .Left do return
		_ui.pick = r.index
		_listen(rows[r.index].slot)
	}
}

@(comp_update={component=InputDemoRow, order=20})
comp_update_InputDemoRow :: proc(dt: f32, r: ^InputDemoRow) {
	rows := _rows(_ui.tab)
	shown := r.index < len(rows)
	rebound := shown && actions.mapping_rebound(rows[r.index].slot.id, rows[r.index].slot.mapping)
	t := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(r.owner))
	for c in t.children {
		on := shown && (c.handle != r.reset.handle || rebound)
		engine.transform_set_active(engine.Transform_Handle(c.handle), on)
	}
	if !shown do return
	row := rows[r.index]
	picked := _ui.pick == r.index
	back := _get(r.back, mhgui.UiShape)
	back.color = _ROW_PICKED if picked else _ROW
	back.border_width = 2 if picked else 0
	back.border_color = _ACCENT
	text.text_set(_get(r.action, text.Text), row.name)
	control := _get(r.control, text.Text)
	text.text_set(control, _label(row.slot))
	control.color = _ACCENT if rebound else _TEXT
	_get(r.key_box, mhgui.UiShape).border_color = _ACCENT if rebound else [4]f32{0.34, 0.36, 0.42, 1}
}

// --- A button ------------------------------------------------------------------------

Demo_Button :: enum u8 {
	Reset_All, // a Hold of ResetAll, a mouse press resets at once
	Back,      // closes the screen
	Swap,      // the conflict box's
	Cancel,    // the conflict box's
	Reset_Row, // on a row: gives its mapping the asset's control back
}

@(component={menu="Input Actions Sample/Button"})
@(typ_guid={guid = "85d8c113-40bb-4f7f-a189-a032ad99e4d9"})
InputDemoButton :: struct {
	using base: engine.CompData `inspect:"-"`,
	action: Demo_Button,
	label:  engine.Ref_Local `ref:"Transform"`,
	// Reset_All: the rect that fills as the hold goes on.
	bar:    engine.Ref_Local `ref:"Transform"`,
	hover:  bool `json:"-" inspect:"-"`,
}

@(comp_on_pointer={component=InputDemoButton})
comp_on_pointer_InputDemoButton :: proc(b: ^InputDemoButton, ev: ^pointer.Pointer_Event) {
	in_box := b.action == .Swap || b.action == .Cancel
	if _ui.mode != (.Conflict if in_box else .List) do return
	#partial switch ev.kind {
	case .Enter:
		b.hover = true
		if b.action == .Swap do _ui.choice = 0
		if b.action == .Cancel do _ui.choice = 1
	case .Exit:
		b.hover = false
	case .Down:
		if ev.button != .Left do return
		// The press is the button's, so its click does not reach the row
		// under a row's Reset.
		ev.used = true
		if b.action == .Reset_All do _reset_all()
	case .Click:
		if ev.button != .Left do return
		ev.used = true
		switch b.action {
		case .Reset_All:
		case .Back:      _close()
		case .Swap:      _swap()
		case .Cancel:    _conflict_cancel()
		case .Reset_Row:
			parent := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(b.owner)).parent
			_, row := engine.transform_get_comp(engine.Transform_Handle(parent.handle), InputDemoRow)
			if row == nil do panic("input_actions_sample: a Reset_Row button must be a child of an InputDemoRow")
			rows := _rows(_ui.tab)
			if row.index < len(rows) do _reset(rows[row.index].slot)
		}
	}
}

@(comp_on_disable={component=InputDemoButton})
comp_on_disable_InputDemoButton :: proc(b: ^InputDemoButton) {
	b.hover = false
}

@(comp_update={component=InputDemoButton, order=20})
comp_update_InputDemoButton :: proc(dt: f32, b: ^InputDemoButton) {
	_, shape := engine.transform_get_comp(b.owner, mhgui.UiShape)
	if shape == nil do panic("input_actions_sample: an InputDemoButton needs a UiShape on its object")
	hot := b.hover
	picked := false
	switch b.action {
	case .Swap:   picked = _ui.choice == 0
	case .Cancel: picked = _ui.choice == 1
	case .Reset_All:
		text.text_set(_get(b.label, text.Text), fmt.tprintf("Reset all  (hold %s)", actions.prompt(_act.menu.reset_all)))
		// The bar spans the button's width at the end of the hold.
		p := actions.progress(_act.menu.reset_all) if _ui.mode == .List else 0
		_, own := engine.transform_get_comp(b.owner, engine.RectTransform)
		_get(b.bar, engine.RectTransform).size_delta.x = own.size_delta.x * p
	case .Back, .Reset_Row:
	}
	shape.color = _BUTTON_HOT if hot || picked else _BUTTON
	shape.border_width = 2 if picked else 0
	shape.border_color = _ACCENT
}

// --- The listen box -------------------------------------------------------------------

@(component={max=1, menu="Input Actions Sample/Listen Box"})
@(typ_guid={guid = "9930faff-0508-4cf2-85ef-a2c50b763385"})
InputDemoListen :: struct {
	using base: engine.CompData `inspect:"-"`,
	message: engine.Ref_Local `ref:"Transform"`, // "Press a control for Jump"
	hint:    engine.Ref_Local `ref:"Transform"`, // how to cancel
}

// Shown while a listen waits. Takes what it hears.
@(comp_update={component=InputDemoListen, order=10})
comp_update_InputDemoListen :: proc(dt: f32, l: ^InputDemoListen) {
	shown := _ui.mode == .Listen
	_show_children(l.owner, shown)
	if !shown do return
	text.text_set(_get(l.message, text.Text), fmt.tprintf("Press a control for %s", _name(_ui.slot)))
	text.text_set(_get(l.hint, text.Text), "Escape or Pad Start cancels" if _ui.tab == .Gamepad else "Escape cancels")
	if key, slot, heard := actions.rebind_heard(); heard do _take(slot, key)
}

// --- The conflict box -----------------------------------------------------------------

@(component={max=1, menu="Input Actions Sample/Conflict Box"})
@(typ_guid={guid = "b8c0d9b6-bb7c-4761-ad8b-c1f85d575ceb"})
InputDemoConflict :: struct {
	using base: engine.CompData `inspect:"-"`,
	message: engine.Ref_Local `ref:"Transform"`, // "W is used by Move Up"
}

// Shown while a heard control is another mapping's. Left and Right pick
// Swap or Cancel, Confirm presses the picked one, Close cancels.
@(comp_update={component=InputDemoConflict, order=10})
comp_update_InputDemoConflict :: proc(dt: f32, c: ^InputDemoConflict) {
	shown := _ui.mode == .Conflict
	_show_children(c.owner, shown)
	if !shown do return
	text.text_set(_get(c.message, text.Text), fmt.tprintf("%s is used by %s", actions.key_label(_conflict_key()), _name(_ui.other)))
	switch {
	case actions.pressed(_act.menu.left):  _ui.choice = 0
	case actions.pressed(_act.menu.right): _ui.choice = 1
	case actions.pressed(_act.menu.confirm):
		if _ui.choice == 0 do _swap()
		else do _conflict_cancel()
	case actions.pressed(_act.menu.close): _conflict_cancel()
	}
}

// --- The hint line ----------------------------------------------------------------------

@(component={max=1, menu="Input Actions Sample/Hint"})
@(typ_guid={guid = "03b60b3f-9a8a-4731-8025-12c2387bce72"})
InputDemoHint :: struct {
	using base: engine.CompData `inspect:"-"`,
}

// Writes the screen's keys, as the device in use names them, into the Text
// on its object.
@(comp_update={component=InputDemoHint, order=20})
comp_update_InputDemoHint :: proc(dt: f32, h: ^InputDemoHint) {
	_, tx := engine.transform_get_comp(h.owner, text.Text)
	if tx == nil do panic("input_actions_sample: an InputDemoHint needs a Text on its object")
	m := _act.menu
	text.text_set(tx, fmt.tprintf("%s %s  pick      %s  rebind      %s  reset      %s %s  tabs      %s  back",
		actions.prompt(m.up), actions.prompt(m.down), actions.prompt(m.confirm), actions.prompt(m.reset),
		actions.prompt(m.tab_prev), actions.prompt(m.tab_next), actions.prompt(m.close)))
}
