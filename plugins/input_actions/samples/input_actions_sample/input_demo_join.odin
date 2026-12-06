package input_actions_sample

// The second player of the input demo: a button on a device the first player
// does not hold joins a player with it (player_join_heard). The new player
// gets the Player context and the second capsule, which starts inactive.
// Player 0 keeps the device it used first, so a keyboard player and a
// gamepad player play together. The controls screen stays player 0's.

import "core:fmt"
import "moonhug:packages/engine"
import actions "moonhug:packages/input_actions"
import text "moonhug:packages/text"

@(component={max=1, menu="Input Actions Sample/Join"})
@(typ_guid={guid = "ea72ee9a-22fb-40c5-805b-ec48490115db"})
InputDemoJoin :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The second capsule: an InputDemoPlayer, inactive until a player joins.
	capsule: engine.Ref_Local `ref:"Transform"`,
	// The canvas text that asks for the button, and then names the device.
	hint:    engine.Ref_Local `ref:"Transform"`,
	joined:  bool `json:"-" inspect:"-"`,
}

@(comp_update={component=InputDemoJoin})
comp_update_InputDemoJoin :: proc(dt: f32, j: ^InputDemoJoin) {
	if j.joined do return
	devices, heard := actions.player_join_heard()
	if !heard do return
	j.joined = true
	p := actions.player_join(devices)
	actions.context_push(INPUT_DEMO_PLAYER, p)
	capsule := engine.Transform_Handle(j.capsule.handle)
	_, player := engine.transform_get_comp(capsule, InputDemoPlayer)
	if player == nil do panic("input_actions_sample: InputDemoJoin's capsule names no object with an InputDemoPlayer")
	player.player = p
	engine.transform_set_active(capsule, true)
	_, tx := engine.transform_get_comp(engine.Transform_Handle(j.hint.handle), text.Text)
	if tx == nil do panic("input_actions_sample: InputDemoJoin's hint names no object with a Text")
	device := fmt.tprintf("gamepad %d", devices.gamepad + 1) if devices.gamepad >= 0 else "the keyboard and mouse"
	text.text_set(tx, fmt.tprintf("Player %d plays with %s", int(p) + 1, device))
}
