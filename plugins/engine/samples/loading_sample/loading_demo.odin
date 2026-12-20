package loading_sample

// The loading demo (assets/demo_loading.scene): two levels and an enemy prefab, each
// with a material and a texture of its own, and a wardrobe of skins loaded on
// demand, to watch assets load and leave memory
// (plugins/engine/docs/LoadingAssets.md).
//
// - The demo scene loads level A at once. Space loads the other level in place
//   of the loaded scenes: the level left behind gives back its count of its
//   scene file, and its own material and texture are freed once they waited
//   the unload delay.
// - A level starts with one enemy. E spawns another, K destroys the spawned
//   ones. The last one destroyed brings the enemy prefab to a count of 0, and
//   its material and texture go.
// - 1 to 3 put a skin on the enemies. The skins are Lazy fields: only the
//   one worn is loaded, and the status line says what each skin's asset is
//   doing.
// - Window/General/Loaded Assets shows the whole table while the game plays.
//
// Every level carries its own LoadingDemoLevel, LoadingDemoSpawner and
// LoadingDemoWardrobe. No manager outlives a level.

import "core:encoding/uuid"
import "core:fmt"
import "core:math"
import "core:strings"
import gfx "moonhug:libs/gfx"
import input "moonhug:libs/input"
import "moonhug:libs/log"
import "moonhug:packages/engine"
import text "moonhug:packages/text"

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
	// On the loader of assets/demo_loading_autoplay.scene: the levels switch by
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
	case _autoplay.on && lv.elapsed >= AUTOPLAY_KILL_SECONDS + engine.asset_unload_delay() + AUTOPLAY_MARGIN_SECONDS:
		if _autoplay_level_done() do return
	case:
		return
	}
	path, ok := engine.asset_db_get_path(uuid.Identifier(lv.next))
	if !ok do return
	lv.loading = engine.scene_load_async(path)
}

// Spawns the enemy prefab under its object: one when the level starts and
// one on each E. K destroys what it spawned.
@(component={menu="Loading Sample/Spawner"})
@(typ_guid={guid = "f18232ac-cfb9-41de-b32c-d49f3a20582a"})
LoadingDemoSpawner :: struct {
	using base: engine.CompData `inspect:"-"`,
	prefab:     engine.Asset_GUID,
	spacing:    f32,
	started:    bool `json:"-" inspect:"-"`,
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
	first := !s.started
	s.started = true
	// Autoplay: an enemy every 0.2 seconds, three in all, then all destroyed.
	auto_spawn := _autoplay.on && len(t.children) < 3 && int(s.elapsed / 0.2) > int(before / 0.2) && s.elapsed < 0.8
	auto_kill := _autoplay.on && before < AUTOPLAY_KILL_SECONDS && s.elapsed >= AUTOPLAY_KILL_SECONDS
	if first || input.key_pressed(SPAWN_KEY) || auto_spawn {
		n := len(t.children)
		if inst := engine.scene_instantiate_guid(s.prefab, s.owner); inst != {} {
			engine.transform_set_local_position(inst, {f32(n) * s.spacing, 0, 0})
		}
	}
	if input.key_pressed(KILL_KEY) || auto_kill {
		for child in t.children do engine.transform_destroy_later(engine.Transform_Handle(child.handle))
	}
}

// --- The wardrobe: skins loaded on demand ---------------------------------------
//
// Each level has a wardrobe of three skins, each a material with a texture of
// its own, named by Lazy fields: the level does not load them. Keys 1 to 3
// load one and put it on the enemies, and the skin worn before is released.
// The wardrobe's object is the status line at the bottom of the screen: it
// says what each skin's asset is doing, read from the asset manager.

SKIN_KEYS :: [3]input.Key{._1, ._2, ._3}
SKIN_NAMES :: [3]string{"Red", "Green", "Blue"}

@(component={menu="Loading Sample/Wardrobe"})
@(typ_guid={guid = "5e5196c4-d4e6-4493-adad-00d80da831a2"})
LoadingDemoWardrobe :: struct {
	using base: engine.CompData `inspect:"-"`,
	skins:      [3]engine.Lazy `ext:"mat"`,
	worn:       int `json:"-" inspect:"-"`, // 1 to 3, 0 for none
	elapsed:    f32 `json:"-" inspect:"-"`,
}

@(comp_update={component=LoadingDemoWardrobe})
comp_update_LoadingDemoWardrobe :: proc(dt: f32, w: ^LoadingDemoWardrobe) {
	before := w.elapsed
	w.elapsed += dt
	keys := SKIN_KEYS
	for key, i in keys do if input.key_pressed(key) do _wear(w, i + 1)
	// Autoplay: red at 0.3 seconds, green at 0.6, while the enemies are out.
	if _autoplay.on && before < 0.3 && w.elapsed >= 0.3 do _wear(w, 1)
	if _autoplay.on && before < 0.6 && w.elapsed >= 0.6 do _wear(w, 2)
	_, tx := engine.transform_get_comp(w.owner, text.Text)
	text.text_set(tx, _wardrobe_status(w))
}

// Gives back the skin worn: the level is unloaded.
@(comp_on_destroy={component=LoadingDemoWardrobe})
comp_on_destroy_LoadingDemoWardrobe :: proc(w: ^LoadingDemoWardrobe) {
	_wear(w, 0)
}

// Loads skin `n` (1 to 3), which the wardrobe counts while it is worn, and
// releases the one worn before. 0 takes the skin off.
@(private = "file")
_wear :: proc(w: ^LoadingDemoWardrobe, n: int) {
	if n == w.worn do return
	if n > 0 do engine.asset_load(w.skins[n - 1].ref)
	if w.worn > 0 do engine.asset_release(w.skins[w.worn - 1].ref)
	w.worn = n
}

// "Skins: Red worn · Green freed in 3 s · Blue not loaded"
@(private = "file")
_wardrobe_status :: proc(w: ^LoadingDemoWardrobe) -> string {
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "Skins:")
	names := SKIN_NAMES
	for skin, i in w.skins {
		strings.write_string(&b, " · " if i > 0 else " ")
		strings.write_string(&b, names[i])
		strings.write_byte(&b, ' ')
		_, loaded := engine.asset_loaded(skin.ref.guid)
		switch {
		case engine.asset_loading(skin.ref):
			strings.write_string(&b, "loading")
		case !loaded:
			strings.write_string(&b, "not loaded")
		case w.worn == i + 1:
			strings.write_string(&b, "worn")
		case:
			if seconds, waiting := engine.asset_unload_in(skin.ref.guid); waiting {
				fmt.sbprintf(&b, "freed in %d s", int(math.ceil(seconds)))
			} else {
				strings.write_string(&b, "loaded")
			}
		}
	}
	return strings.to_string(b)
}

// The skin the level's wardrobe has on, none when it has none.
@(private = "file")
_worn_skin :: proc() -> engine.PPtr {
	it := engine.pool_iterator(pool_get_LoadingDemoWardrobe(engine.ctx_world()))
	for w, _ in engine.pool_next(&it) do if w.enabled && w.worn > 0 do return w.skins[w.worn - 1].ref
	return {}
}

// On the enemy's body: its renderer wears the wardrobe's skin, or the
// prefab's own material when no skin is worn.
@(component={menu="Loading Sample/Skin"})
@(typ_guid={guid = "1b7146d9-76db-4191-86a0-ddff10477e27"})
LoadingDemoSkin :: struct {
	using base: engine.CompData `inspect:"-"`,
	own:        engine.PPtr `json:"-" inspect:"-"`, // the prefab's material
	worn:       engine.PPtr `json:"-" inspect:"-"`, // what the renderer has on
}

@(comp_awake={component=LoadingDemoSkin})
comp_awake_LoadingDemoSkin :: proc(s: ^LoadingDemoSkin) {
	_, mr := engine.transform_get_comp(s.owner, engine.MeshRenderer)
	if mr != nil && len(mr.materials) > 0 do s.own = mr.materials[0]
	s.worn = s.own
}

@(comp_update={component=LoadingDemoSkin})
comp_update_LoadingDemoSkin :: proc(dt: f32, s: ^LoadingDemoSkin) {
	want := _worn_skin()
	if want == {} do want = s.own
	if want == s.worn do return
	_, mr := engine.transform_get_comp(s.owner, engine.MeshRenderer)
	if mr == nil || len(mr.materials) == 0 do return
	mr.materials[0] = want
	s.worn = want
}

// --- Autoplay ------------------------------------------------------------------
//
// assets/demo_loading_autoplay.scene (assets/build/run_autoplay.buildprofile) plays the demo with no
// keys, to check a build: every level spawns three enemies, destroys them,
// and loads the other level once the Assets setting's unload_delay has freed
// what the enemies and the level before left (with the 5 second default, a
// level stays about 7 seconds). Before each switch the game logs what is
// loaded, and it quits after AUTOPLAY_LEVELS levels:
//
//   [Loading sample] level 3, Level A: 6 files, 102104 bytes
//
// The same level logs the same files and bytes every time it comes back.

// When the spawner destroys its enemies (LoadingDemoSpawner), and how long
// after the unload delay a level waits before it logs and switches.
AUTOPLAY_KILL_SECONDS :: 1.2
AUTOPLAY_MARGIN_SECONDS :: 1
AUTOPLAY_LEVELS :: 5

@(private = "file")
_autoplay: struct {
	on:     bool,
	levels: int,
}

@(private = "file")
_autoplay_begin :: proc() {
	_autoplay.on = true
}

// The editor's Play ends: the next run starts without autoplay.
@(phase={key=ExitingPlayMode})
loading_demo_exiting_play_mode :: proc() {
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
	it := engine.pool_iterator(pool_get_LoadingDemoWardrobe(engine.ctx_world()))
	for w, _ in engine.pool_next(&it) do log.infof("[Loading sample] %s", _wardrobe_status(w))
	// The sample's own files that are loaded, by name and count: in a build
	// every file sits under the export's folder, so the match is the sample's
	// assets folder.
	b := strings.builder_make(context.temp_allocator)
	for a in engine.assets_loaded() {
		path, known := engine.asset_db_get_path(uuid.Identifier(a.guid))
		if !known || !strings.contains(path, "loading_sample/assets/") do continue
		fmt.sbprintf(&b, " %s(%d)", path[strings.last_index_byte(path, '/') + 1:], a.count)
	}
	log.infof("[Loading sample] loaded:%s", strings.to_string(b))
	if _autoplay.levels < AUTOPLAY_LEVELS do return false
	gfx.request_quit()
	return true
}
