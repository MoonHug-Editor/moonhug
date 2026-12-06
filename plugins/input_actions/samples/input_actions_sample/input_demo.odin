package input_actions_sample

// The input demo (assets/demo_input.scene): a capsule moves and jumps by
// input actions, the text at the top names the controls of the device in
// use, and a controls screen rebinds them (input_demo_controls.odin).
//
// - InputDemoActions installs the sample's own Input Actions asset
//   (assets/InputDemo.asset), so the demo plays whatever the project's Input
//   setting names, and pushes the Player context.
// - InputDemoPlayer reads Move and Jump for its player.
// - A button on another device joins a second player (input_demo_join.odin):
//   the second capsule shows and that device drives it. Player 0 keeps the
//   device it used first.
// - The rebinds are kept by the plugin's engine folder: they are back on the
//   next run.
// - An on-screen stick and button at the bottom (the plugin's mhgui folder)
//   drive the gamepad's left stick and south button, so a touch screen moves
//   and jumps the capsule with no mapping of its own.

import "moonhug:libs/assets"
import "moonhug:packages/engine"
import actions "moonhug:packages/input_actions"

// The demo's actions, resolved when InputDemoActions wakes. The type and the
// context names are generated from assets/InputDemo.asset
// (input_demo_actions_generated.odin).
@(private)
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

@(component={max=2, menu="Input Actions Sample/Player"})
@(typ_guid={guid = "5d211421-3c57-46d5-a6b2-3dd7585a84ce"})
InputDemoPlayer :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The player whose actions move this capsule.
	player:     actions.Player,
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
	move := actions.value2(_act.player.move, p.player)
	t.position.x = clamp(t.position.x + move.x * p.speed * dt, -p.reach, p.reach)
	t.position.z = clamp(t.position.z - move.y * p.speed * dt, -p.reach, p.reach)

	on_floor := t.position.y <= p.floor
	if on_floor && actions.pressed(_act.player.jump, p.player) do p.rise = p.jump_speed
	if !on_floor || p.rise > 0 {
		p.rise -= p.gravity * dt
		t.position.y += p.rise * dt
		if t.position.y <= p.floor {
			t.position.y = p.floor
			p.rise = 0
		}
	}
}
