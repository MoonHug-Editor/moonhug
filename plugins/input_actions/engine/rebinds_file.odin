package input_actions_engine

// Keeps the player's rebinds (input_actions rebind.odin) in a user file, so a
// controls screen needs no code for it: the rebinds are read when the game
// starts, and written whenever one changes. The file is `input` in the user
// data folder, and its key `rebinds` holds the list. The folder compiles
// only with the engine plugin installed (docs/core/Plugins.md).

import "moonhug:packages/engine"
import actions "moonhug:packages/input_actions"

// The user file, and the key of the list in it.
REBINDS_FILE :: "input"
REBINDS_KEY :: "rebinds"

@(private = "file") _loaded: bool
// The rebinds' version the file holds.
@(private = "file") _saved_at: u64

// Before the actions resolve: the first update of a run reads the file, a
// later one writes it when a rebind changed.
@(update={order=-10001})
rebinds_keep :: proc(dt: f32) {
	if !_loaded {
		_loaded = true
		rebinds_load()
		return
	}
	if actions.rebinds_version() == _saved_at do return
	rebinds_save()
}

// Reads the file into the plugin. No file, or no list in it, leaves every
// mapping on the asset's control.
rebinds_load :: proc() {
	// The list read is copied by rebinds_apply: temp memory holds it.
	context.allocator = context.temp_allocator
	list, _ := engine.user_file_get(REBINDS_FILE, REBINDS_KEY, []actions.Rebind{})
	actions.rebinds_apply(list)
	_saved_at = actions.rebinds_version()
}

// Writes the rebinds to the file now.
rebinds_save :: proc() {
	engine.user_file_set(REBINDS_FILE, REBINDS_KEY, actions.rebinds())
	engine.user_file_save(REBINDS_FILE)
	_saved_at = actions.rebinds_version()
}

// The game stops: the next run reads the file again.
@(phase={key=engine.Phase.ExitingPlayMode, mode=Editor})
_stop :: proc() {
	_loaded = false
}
