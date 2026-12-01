package loading_sample

// The loading demo (assets/boot.scene): two levels and an enemy prefab, each
// with a material and a texture of its own, to watch assets load and leave
// memory (plugins/engine/docs/LoadingAssets.md).
//
// - The boot scene loads level A at once. Space loads the other level in place
//   of the loaded scenes: the level left behind gives back its count of its
//   scene file, and at the end of the frame its own material and texture are
//   freed.
// - E spawns an enemy, K destroys the spawned ones. The last one destroyed
//   brings the enemy prefab to a count of 0, and its material and texture go.
// - Window/General/Loaded Assets shows the table while the game plays.
//
// Every level carries its own LoadingDemoLevel and LoadingDemoSpawner. No
// manager outlives a level.

import "core:encoding/uuid"
import input "moonhug:libs/input"
import "moonhug:packages/engine"

NEXT_LEVEL_KEY :: input.Key.SPACE
SPAWN_KEY :: input.Key.E
KILL_KEY :: input.Key.K

// Loads the next level on Space, or at once with `load_on_start`.
@(component={menu="Loading Sample/Level"})
@(typ_guid={guid = "755ec013-0abe-4228-8657-77bdd8cf51a7"})
LoadingDemoLevel :: struct {
	using base:    engine.CompData `inspect:"-"`,
	// The scene to load. A scene a field names does not load with this one.
	next:          engine.Asset_GUID,
	load_on_start: bool,
	loading:       engine.Scene_Load_Handle `json:"-" inspect:"-"`,
}

@(comp_update={component=LoadingDemoLevel})
comp_update_LoadingDemoLevel :: proc(dt: f32, lv: ^LoadingDemoLevel) {
	if lv.loading != 0 do return
	if !lv.load_on_start && !input.key_pressed(NEXT_LEVEL_KEY) do return
	path, ok := engine.asset_db_get_path(uuid.Identifier(lv.next))
	if !ok do return
	lv.loading = engine.scene_load_async(path)
}

// Spawns the enemy prefab under its object on E, destroys what it spawned
// on K.
@(component={menu="Loading Sample/Spawner"})
@(typ_guid={guid = "f18232ac-cfb9-41de-b32c-d49f3a20582a"})
LoadingDemoSpawner :: struct {
	using base: engine.CompData `inspect:"-"`,
	prefab:     engine.Asset_GUID,
	spacing:    f32,
}

type_reset_LoadingDemoSpawner :: proc(s: ^LoadingDemoSpawner) {
	s.spacing = 1.2
}

@(comp_update={component=LoadingDemoSpawner})
comp_update_LoadingDemoSpawner :: proc(dt: f32, s: ^LoadingDemoSpawner) {
	w := engine.ctx_world()
	t := engine.pool_get(&w.transforms, engine.Handle(s.owner))
	if t == nil do return
	if input.key_pressed(SPAWN_KEY) {
		n := len(t.children)
		if inst := engine.scene_instantiate_guid(s.prefab, s.owner); inst != {} {
			engine.transform_set_local_position(inst, {f32(n) * s.spacing, 0, 0})
		}
	}
	if input.key_pressed(KILL_KEY) {
		for child in t.children do engine.transform_destroy_later(engine.Transform_Handle(child.handle))
	}
}
