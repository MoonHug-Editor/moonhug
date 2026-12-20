package save_sample

// The save demo (assets/demo_save.scene): a capsule walks a grid of cells,
// and a cell changes colour each time the capsule steps onto it. F5 saves,
// F9 loads, F8 deletes the save. The save is kept across runs.
//
// - Every actor carries the script that saves and loads its own state, and
//   only its data differs: the capsule its cell, each cell whether it is lit.
//   No manager lists the actors.
// - Each actor reads the keys itself, in the update: on F5 it sets its value
//   in the slot, on F9 it reads it back. The slot is written in the late
//   update, after every actor has set its value (SaveDemoSlot).
// - A cell changes only when the capsule steps onto it, never when a load
//   moves the capsule: it watches the capsule's step count.
// - The slot's name comes from the one SaveDemoSlot in the scene.
// - A canvas shows the keys, and a line under them says what the last key
//   did, which SaveDemoSlot writes.

import "core:fmt"
import "core:math"
import "core:strings"
import input "moonhug:libs/input"
import "moonhug:libs/log"
import "moonhug:packages/engine"
import save "moonhug:packages/save"
import text "moonhug:packages/text"

SAVE_KEY :: input.Key.F5
LOAD_KEY :: input.Key.F9
DELETE_KEY :: input.Key.F8
// Puts the capsule and the cells back as the scene starts. The save stays.
RESET_KEY :: input.Key.R

// --- The capsule: one cell per key press, inside the grid. -------------------

@(component={max=1, menu="Save Sample/Player"})
@(typ_guid={guid = "d3bde1f5-ee62-499c-8996-c40bdf5802da"})
SaveDemoPlayer :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The grid: how many cells across and deep, how far apart, and where
	// cell 0, 0 sits.
	grid:      [2]i32 `decor:min(1)`,
	cell_size: f32 `decor:min(0.1)`,
	origin:    [3]f32,
	// The cell the capsule stands on.
	cell:      [2]i32,
	// How fast the capsule slides to its cell, in cells per second.
	speed:     f32 `decor:min(0.1)`,
	// Counts the cells walked into: a cell changes when this does, a load
	// or a reset leaves it alone.
	steps:     int `json:"-" inspect:"-"`,
	// The cell the scene starts on, for a reset.
	start:     [2]i32 `json:"-" inspect:"-"`,
}

type_reset_SaveDemoPlayer :: proc(p: ^SaveDemoPlayer) {
	p.grid = {5, 5}
	p.cell_size = 1.1
	p.cell = {2, 2}
	p.speed = 8
}

// Where a cell's centre is.
save_demo_cell_position :: proc(p: ^SaveDemoPlayer, cell: [2]i32) -> [3]f32 {
	return p.origin + {f32(cell.x) * p.cell_size, 0, f32(cell.y) * p.cell_size}
}

@(comp_awake={component=SaveDemoPlayer})
comp_awake_SaveDemoPlayer :: proc(p: ^SaveDemoPlayer) {
	p.start = p.cell
	_player_place(p, snap = true)
	log.infof("[SaveDemo] arrows or WASD move, %v saves, %v loads, %v deletes the save, %v resets", SAVE_KEY, LOAD_KEY, DELETE_KEY, RESET_KEY)
}

@(comp_update={component=SaveDemoPlayer})
comp_update_SaveDemoPlayer :: proc(dt: f32, p: ^SaveDemoPlayer) {
	step: [2]i32
	if input.key_pressed(.LEFT) || input.key_pressed(.A) do step.x -= 1
	if input.key_pressed(.RIGHT) || input.key_pressed(.D) do step.x += 1
	if input.key_pressed(.UP) || input.key_pressed(.W) do step.y -= 1
	if input.key_pressed(.DOWN) || input.key_pressed(.S) do step.y += 1
	if input.key_pressed(RESET_KEY) {
		p.cell = p.start
		_player_place(p, snap = true)
		return
	}
	next := [2]i32{clamp(p.cell.x + step.x, 0, p.grid.x - 1), clamp(p.cell.y + step.y, 0, p.grid.y - 1)}
	if next != p.cell {
		p.cell = next
		p.steps += 1
	}

	if slot := save_demo_slot_name(); slot != "" {
		if input.key_pressed(SAVE_KEY) do save.set(slot, "player", p.cell)
		if input.key_pressed(LOAD_KEY) {
			if cell, found := save.get(slot, "player", p.cell); found {
				p.cell = cell
				_player_place(p, snap = true)
				return
			}
		}
	}
	_player_place(p, snap = false, dt = dt)
}

// Moves the capsule towards its cell, or onto it at once.
@(private = "file")
_player_place :: proc(p: ^SaveDemoPlayer, snap: bool, dt: f32 = 0) {
	t := engine.pool_get(&engine.ctx_world().transforms, engine.Handle(p.owner))
	if t == nil do return
	target := save_demo_cell_position(p, p.cell)
	target.y = t.position.y
	if snap {
		t.position = target
		return
	}
	move := target - t.position
	reach := p.speed * p.cell_size * dt
	length := move.x * move.x + move.z * move.z
	if length <= reach * reach {
		t.position = target
	} else {
		t.position += move * (reach / math.sqrt(length))
	}
}

// --- A cell: lit or not, flipped each time the capsule steps onto it. ---------

@(component={menu="Save Sample/Cell"})
@(typ_guid={guid = "a67d6dcd-bcfa-4207-9a07-88f3c30a8305"})
SaveDemoCell :: struct {
	using base: engine.CompData `inspect:"-"`,
	// Which cell of the player's grid this is.
	cell:         [2]i32,
	lit:          bool,
	off_material: engine.PPtr `ext:"mat"`,
	on_material:  engine.PPtr `ext:"mat"`,
	// The player's step count when this cell last looked.
	seen_steps:   int `json:"-" inspect:"-"`,
	// Whether the cell is lit when the scene starts, for a reset.
	start_lit:    bool `json:"-" inspect:"-"`,
}

@(comp_awake={component=SaveDemoCell})
comp_awake_SaveDemoCell :: proc(c: ^SaveDemoCell) {
	c.start_lit = c.lit
	if p := _player(); p != nil do c.seen_steps = p.steps
	_cell_show(c)
}

@(comp_update={component=SaveDemoCell})
comp_update_SaveDemoCell :: proc(dt: f32, c: ^SaveDemoCell) {
	if input.key_pressed(RESET_KEY) {
		c.lit = c.start_lit
		_cell_show(c)
	}
	if p := _player(); p != nil && p.steps != c.seen_steps {
		c.seen_steps = p.steps
		if p.cell == c.cell {
			c.lit = !c.lit
			_cell_show(c)
		}
	}

	slot := save_demo_slot_name()
	if slot == "" do return
	key := fmt.tprintf("cell_%d_%d", c.cell.x, c.cell.y)
	if input.key_pressed(SAVE_KEY) do save.set(slot, key, c.lit)
	if input.key_pressed(LOAD_KEY) {
		if lit, found := save.get(slot, key, c.lit); found {
			c.lit = lit
			_cell_show(c)
		}
	}
}

// The cell's material, lit or not.
@(private = "file")
_cell_show :: proc(c: ^SaveDemoCell) {
	_, mr := engine.transform_get_comp(c.owner, engine.MeshRenderer)
	if mr == nil || len(mr.materials) == 0 do return
	mr.materials[0] = c.on_material if c.lit else c.off_material
}

@(private = "file")
_player :: proc() -> ^SaveDemoPlayer {
	it := engine.pool_iterator(pool_get_SaveDemoPlayer(engine.ctx_world()))
	for p, _ in engine.pool_next(&it) do if p.enabled do return p
	return nil
}

// --- The slot: written after every actor set its value, and a lamp that
// shows what happened. -----------------------------------------------------------

@(component={max=1, menu="Save Sample/Slot"})
@(typ_guid={guid = "b026b1cf-a04c-4a50-a138-3507589fef32"})
SaveDemoSlot :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The save slot the demo writes, `saves/<slot>.json` in the user data folder.
	slot:             string,
	// The lamp's materials: at rest, and for a moment after a save, a load or
	// a delete.
	idle_material:    engine.PPtr `ext:"mat"`,
	saved_material:   engine.PPtr `ext:"mat"`,
	loaded_material:  engine.PPtr `ext:"mat"`,
	deleted_material: engine.PPtr `ext:"mat"`,
	flash_seconds:    f32 `decor:min(0)`,
	// The canvas text that says what the last key did.
	status:           engine.Ref_Local `ref:"Transform"`,
	flash_left:       f32 `json:"-" inspect:"-"`,
}

type_reset_SaveDemoSlot :: proc(s: ^SaveDemoSlot) {
	type_cleanup_SaveDemoSlot(s)
	// The component's own string: type_cleanup frees it.
	s.slot = strings.clone("demo")
	s.flash_seconds = 0.6
}

type_cleanup_SaveDemoSlot :: proc(s: ^SaveDemoSlot) {
	delete(s.slot)
	engine.comp_zero(s)
}

// The slot of the scene's SaveDemoSlot, "" when there is none.
save_demo_slot_name :: proc() -> string {
	it := engine.pool_iterator(pool_get_SaveDemoSlot(engine.ctx_world()))
	for s, _ in engine.pool_next(&it) do if s.enabled do return s.slot
	return ""
}

@(comp_awake={component=SaveDemoSlot})
comp_awake_SaveDemoSlot :: proc(s: ^SaveDemoSlot) {
	if save.exists(s.slot) {
		_status(s, "Save found")
	} else {
		_status(s, "No save")
	}
}

@(comp_late_update={component=SaveDemoSlot})
comp_late_update_SaveDemoSlot :: proc(dt: f32, s: ^SaveDemoSlot) {
	switch {
	case input.key_pressed(SAVE_KEY):
		if save.write(s.slot) {
			log.infof("[SaveDemo] saved slot %q in %s/%s", s.slot, engine.user_data_dir(), save.SAVES_DIR)
			_lamp(s, s.saved_material)
			_status(s, "Saved")
		} else {
			_status(s, "Save failed")
		}
	case input.key_pressed(LOAD_KEY):
		if save.exists(s.slot) {
			log.infof("[SaveDemo] loaded slot %q", s.slot)
			_lamp(s, s.loaded_material)
			_status(s, "Loaded")
		} else {
			log.infof("[SaveDemo] no save in slot %q yet, %v saves", s.slot, SAVE_KEY)
			_status(s, "No save")
		}
	case input.key_pressed(RESET_KEY):
		_lamp_material(s, s.idle_material)
		s.flash_left = 0
		_status(s, "Reset")
	case input.key_pressed(DELETE_KEY):
		save.delete_slot(s.slot)
		log.infof("[SaveDemo] deleted slot %q", s.slot)
		_lamp(s, s.deleted_material)
		_status(s, "Deleted")
	}
	if s.flash_left > 0 {
		s.flash_left -= dt
		if s.flash_left <= 0 do _lamp_material(s, s.idle_material)
	}
}

@(private = "file")
_lamp :: proc(s: ^SaveDemoSlot, material: engine.PPtr) {
	s.flash_left = s.flash_seconds
	_lamp_material(s, material)
}

@(private = "file")
_lamp_material :: proc(s: ^SaveDemoSlot, material: engine.PPtr) {
	_, mr := engine.transform_get_comp(s.owner, engine.MeshRenderer)
	if mr != nil && len(mr.materials) > 0 do mr.materials[0] = material
}

// Shows `message` in the status text.
@(private = "file")
_status :: proc(s: ^SaveDemoSlot, message: string) {
	_, tx := engine.transform_get_comp(engine.Transform_Handle(s.status.handle), text.Text)
	text.text_set(tx, message)
}
