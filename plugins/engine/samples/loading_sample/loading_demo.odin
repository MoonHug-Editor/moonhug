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
import gfx "moonhug:libs/gfx"
import input "moonhug:libs/input"
import "moonhug:libs/log"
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
	// On the boot object of assets/autoplay.scene: the levels switch by
	// themselves and the game quits after a few (see Autoplay below).
	autoplay:      bool,
	loading:       engine.Scene_Load_Handle `json:"-" inspect:"-"`,
	elapsed:       f32 `json:"-" inspect:"-"`,
}

@(comp_update={component=LoadingDemoLevel})
comp_update_LoadingDemoLevel :: proc(dt: f32, lv: ^LoadingDemoLevel) {
	if lv.loading != 0 do return
	if lv.autoplay do _autoplay_begin()
	lv.elapsed += dt
	switch {
	case lv.load_on_start:
	case input.key_pressed(NEXT_LEVEL_KEY):
	case _autoplay.on && lv.elapsed >= AUTOPLAY_LEVEL_SECONDS:
		if _autoplay_level_done() do return
	case:
		return
	}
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
	elapsed:    f32 `json:"-" inspect:"-"`,
}

type_reset_LoadingDemoSpawner :: proc(s: ^LoadingDemoSpawner) {
	s.spacing = 1.2
}

@(comp_update={component=LoadingDemoSpawner})
comp_update_LoadingDemoSpawner :: proc(dt: f32, s: ^LoadingDemoSpawner) {
	w := engine.ctx_world()
	t := engine.pool_get(&w.transforms, engine.Handle(s.owner))
	if t == nil do return
	before := s.elapsed
	s.elapsed += dt
	// Autoplay: an enemy every 0.2 seconds, three in all, then all destroyed.
	auto_spawn := _autoplay.on && len(t.children) < 3 && int(s.elapsed / 0.2) > int(before / 0.2) && s.elapsed < 0.8
	auto_kill := _autoplay.on && before < 1.2 && s.elapsed >= 1.2
	if input.key_pressed(SPAWN_KEY) || auto_spawn {
		n := len(t.children)
		if inst := engine.scene_instantiate_guid(s.prefab, s.owner); inst != {} {
			engine.transform_set_local_position(inst, {f32(n) * s.spacing, 0, 0})
		}
	}
	if input.key_pressed(KILL_KEY) || auto_kill {
		for child in t.children do engine.transform_destroy_later(engine.Transform_Handle(child.handle))
	}
}

// --- Autoplay ------------------------------------------------------------------
//
// assets/autoplay.scene (run_configs/run_autoplay.odin) plays the demo with no
// keys, to check a build: every level spawns three enemies, destroys them,
// and loads the other level. The unload delay drops to half a second, so a
// level stays a few seconds only. Before each switch the game logs what is
// loaded, and it quits after AUTOPLAY_LEVELS levels:
//
//   [Loading sample] level 3, Level A: 18 files, 9136827 bytes
//
// The same level logs the same files and bytes every time it comes back,
// from its second visit on: the first visits load the primitive meshes the
// essentials plugin keeps for good.

AUTOPLAY_LEVEL_SECONDS :: 2.5
AUTOPLAY_LEVELS :: 7
AUTOPLAY_UNLOAD_DELAY :: 0.5

@(private = "file")
_autoplay: struct {
	on:          bool,
	levels:      int,
	saved_delay: f32, // the project's unload delay, back when the run ends
}

@(private = "file")
_autoplay_begin :: proc() {
	if _autoplay.on do return
	_autoplay.on = true
	engine._ensure_asset_settings()
	_autoplay.saved_delay = engine.asset_settings.unload_delay
	engine.asset_settings.unload_delay = AUTOPLAY_UNLOAD_DELAY
}

// The editor's Play ends: the next run starts without autoplay.
@(phase={key=ExitingPlayMode})
loading_demo_exiting_play_mode :: proc() {
	if _autoplay.on do engine.asset_settings.unload_delay = _autoplay.saved_delay
	_autoplay = {}
}

// Logs what the level leaves loaded. True when the run is over and the game
// quits instead of loading the next level.
@(private = "file")
_autoplay_level_done :: proc() -> bool {
	_autoplay.levels += 1
	files, bytes := 0, 0
	for a in engine.assets_loaded() {
		files += 1
		bytes += a.bytes
	}
	name := "?"
	if s := engine.sm_scene_get_active(); s != nil {
		w := engine.ctx_world()
		if root := engine.pool_get(&w.transforms, s.root.handle); root != nil do name = root.name
	}
	log.infof("[Loading sample] level %d, %s: %d files, %d bytes", _autoplay.levels, name, files, bytes)
	if _autoplay.levels < AUTOPLAY_LEVELS do return false
	gfx.request_quit()
	return true
}
