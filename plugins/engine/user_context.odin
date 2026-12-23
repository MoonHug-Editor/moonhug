package engine

import "base:runtime"
import "moonhug:libs/time"
import core "moonhug:libs/core"

UserContext :: struct {
    world         : ^World,
    // The world the game runs in. A preview, thumbnail, or prefab stage swaps
    // `world` and leaves this one, so game hooks (component_lifecycle.odin)
    // never run on non-game content.
    game_world    : ^World,
    scene_manager : SceneManager,
    // When non-nil, ctx_scene_manager() returns this instead of &scene_manager
    // (used by isolated Prefab Stage worlds).
    active_sm     : ^SceneManager,
    // TRUE IN THE EDITOR BINARY, false in the standalone app. Unity's
    // Application.isEditor: fixed per binary, unaffected by Simulate. Set by each
    // binary's main (and by the test bootstrap, which exercises editor behaviour).
    is_editor : bool,
    // Unity's Application.isPlaying. The app sets it once at startup (true for
    // the process lifetime). The editor's Simulate sets it at Start and clears it
    // at Stop - it stays true while paused, pause being a separate condition.
    // Changes go through application_set_playing, which runs the game's awake
    // and comp_on_destroy passes.
    // "Is this a simulation?" is not stored anywhere: it is is_playing &&
    // is_editor.
    is_playing : bool,
    undo          : rawptr,
    // Saved main-world undo stack while a Prefab Stage has swapped `undo`.
    main_undo     : rawptr,
    // Recorded gizmo shapes for this context's views (libs/gizmos).
    gizmos        : Gizmo_Buffer,
}

// Unity's Application.isEditor: true in the editor binary, false in a standalone
// build. Constant for the lifetime of the process — entering Simulate does not
// change it.
application_is_editor :: proc() -> bool {
    uc := ctx_get()
    return uc != nil && uc.is_editor
}

// Unity's Application.isPlaying - see the field. This is the one component code
// should ask. Application.isFocused is core.application_is_focused
// (re-exported here), owned by the input layer.
application_is_playing :: proc() -> bool {
    uc := ctx_get()
    return uc != nil && uc.is_playing
}

ctx_get :: proc() -> ^UserContext {
    return cast(^UserContext)context.user_ptr
}

ctx_world :: proc() -> ^World {
    return ctx_get().world
}

ctx_scene_manager :: proc() -> ^SceneManager {
    uc := ctx_get()
    if uc.active_sm != nil do return uc.active_sm
    return &uc.scene_manager
}

// True when ctx_world() is currently routed to an isolated Prefab Stage world
// rather than the main game world.
ctx_in_prefab_stage :: proc() -> bool {
    uc := ctx_get()
    return uc != nil && uc.active_sm != nil
}

Main_World_Guard :: struct {
    prev_world: ^World,
    prev_sm:    ^SceneManager,
    prev_undo:  rawptr,
}

// Temporarily routes ctx_world(), ctx_scene_manager(), and undo.get() back to
// the main game world while an isolated Prefab Stage is active. Used by
// Simulation, Game View, Scene View context pass, and workspace persistence.
ctx_main_world_begin :: proc() -> Main_World_Guard {
    uc := ctx_get()
    if uc == nil do return {}
    g := Main_World_Guard{
        prev_world = uc.world,
        prev_sm    = uc.active_sm,
        prev_undo  = uc.undo,
    }
    if uc.game_world != nil do uc.world = uc.game_world
    uc.active_sm = nil
    if uc.main_undo != nil do uc.undo = uc.main_undo
    return g
}

ctx_main_world_end :: proc(g: Main_World_Guard) {
    uc := ctx_get()
    if uc == nil do return
    uc.world = g.prev_world
    uc.active_sm = g.prev_sm
    uc.undo = g.prev_undo
}

// Gizmos record into the current user context's buffer (core.gizmo_buffer).
@(init)
_install_gizmo_buffer_slot :: proc "contextless" () {
	context = runtime.default_context()
	core.set_game_clock(proc() -> f64 { return time.now(.Fixed) })
	core.set_gizmo_buffer_slot(proc() -> ^core.Gizmo_Buffer {
		uc := ctx_get()
		if uc == nil do return nil
		return &uc.gizmos
	})
}
