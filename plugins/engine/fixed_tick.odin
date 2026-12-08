package engine

import core "moonhug:libs/core"
import "moonhug:libs/input"
import "moonhug:libs/time"

// Fixed-rate simulation tick (plugins/engine/docs/FixedTick.md). ONE project tick rate — no
// independent per-system rates; coarse systems schedule with the divisor on
// their @(fixed_update) attribute instead. A game's loop and the editor's
// Simulate both run a frame's simulation through frame_tick, with the
// dispatchers update_gen generated for that game:
//
//   engine.frame_tick(__ticks, gfx.delta_time())
//
// @(update) stays per-frame for view-side work (tweens, camera, UI).

// The generated dispatchers of one runnable package, `__ticks` in its
// update_generated.odin. A stage nobody subscribes to is an empty proc.
Tick_Hooks :: struct {
	fixed_update: proc(dt: f32),
	update:       proc(dt: f32),
	late_update:  proc(dt: f32),
}

// One frame of simulation, the only place the order is written: the scene
// loads in progress (scene_load_async.odin), then the fixed
// ticks the accumulator owes (each latching input first), then the frame
// tick, then the late tick, then the objects transform_destroy_later queued.
// `dt` is the frame's real delta time, replaced by the capture step while a
// recording sets one (time.frame_real_dt). The game's time scale
// (moonhug/libs/time) applies here: the accumulator and the frame's procs get
// the scaled step, and the clocks advance before the procs of each stage run.
// `step` runs exactly one fixed tick and one frame tick at the fixed delta,
// ignoring the accumulator and the time scale, for the editor's Step button.
frame_tick :: proc(hooks: Tick_Hooks, measured_dt: f32, step := false) {
	// A debug build checks that no writer bypassed the enable hooks.
	when ODIN_DEBUG do enabled_verify()
	dt := time.frame_real_dt(measured_dt)
	scene_loads_step()
	fdt := fixed_dt()
	scaled_dt := time.scale_frame(dt)
	steps := 1 if step else fixed_frame_ticks(scaled_dt)
	for _ in 0 ..< steps {
		fixed_tick_begin()
		input.fixed_latch()
		if hooks.fixed_update != nil do hooks.fixed_update(fdt)
		fixed_tick_advance()
	}
	frame_dt := fdt if step else scaled_dt
	time.advance_frame(frame_dt, fdt if step else dt)
	if hooks.update != nil do hooks.update(frame_dt)
	if hooks.late_update != nil do hooks.late_update(frame_dt)
	transform_destroy_pending()
	assets_unused_frame()
	// The frame's updates are over. Objects attached to bones take their
	// places (component_BoneAttachment.odin), and canvases that changed are
	// made again once, before any view draws them (ui_canvas_cache.odin).
	bone_attachments_frame()
	canvas_frame_build()
}

// 60 rather than Unity's 50: with view interpolation deferred, 60 aligns
// 1:1 with 60 Hz displays (1:2 with 120 Hz ProMotion) so fixed-stepped
// motion shows no cadence judder. Revisit when interpolation lands.
FIXED_RATE_DEFAULT :: f32(60)

// Spiral-of-death guard: after a stall (window drag, debugger pause) at most
// this many catch-up ticks run and the REST OF THE BACKLOG IS DROPPED — the
// sim jumps rather than freezing the frame loop trying to catch up.
FIXED_MAX_CATCHUP_TICKS :: 5

_fixed: struct {
	rate:        f32,
	accumulator: f64,
	tick:        u64,
}

fixed_rate :: proc() -> f32 {
	if _fixed.rate > 0 do return _fixed.rate
	_ensure_time_settings()
	if time_settings.fixed_rate > 0 do return time_settings.fixed_rate
	return FIXED_RATE_DEFAULT
}

// Explicit override; wins over the Time project setting until reset to 0.
// Takes effect at the next frame's accumulation.
fixed_set_rate :: proc(hz: f32) {
	_fixed.rate = hz
}

fixed_dt :: proc() -> f32 {
	return 1.0 / fixed_rate()
}

// Index of the tick currently running (advance AFTER each tick). Divisor
// scheduling in the generated dispatcher reads this: `tick % N == 0`.
fixed_tick_index :: proc() -> u64 {
	return _fixed.tick
}

// A tick starts: the Fixed clock (moonhug/libs/time) steps, and gizmos the
// previous tick recorded go. They stayed up to here so frames that run no
// tick still show them.
fixed_tick_begin :: proc() {
	core.in_fixed_tick = true
	// The Fixed clock steps with the tick, before the tick's procs read it.
	time.advance_fixed(fixed_dt())
	if uc := ctx_get(); uc != nil do gizmo_buffer_clear_lifetime(&uc.gizmos, .Fixed_Tick)
}

fixed_tick_advance :: proc() {
	_fixed.tick += 1
	core.in_fixed_tick = false
}

// True while a fixed tick runs (libs/gizmos records with .Fixed_Tick then).
// Consume a frame's dt and return how many fixed ticks to run now (0..max).
// The fractional remainder stays in the accumulator for the next frame.
fixed_frame_ticks :: proc(frame_dt: f32) -> int {
	_fixed.accumulator += f64(frame_dt)
	dt := f64(fixed_dt())
	n := 0
	for _fixed.accumulator >= dt {
		_fixed.accumulator -= dt
		n += 1
	}
	if n > FIXED_MAX_CATCHUP_TICKS {
		n = FIXED_MAX_CATCHUP_TICKS
		_fixed.accumulator = 0
	}
	return n
}

// Tests / playmode restarts.
fixed_reset :: proc() {
	_fixed = {}
	time.reset()
	// The last tick's gizmos describe a run that ended, and the game clock
	// restarts, so its timed gizmos go too.
	if uc := ctx_get(); uc != nil {
		gizmo_buffer_clear_lifetime(&uc.gizmos, .Fixed_Tick)
		gizmo_buffer_clear_clock(&uc.gizmos, .Game)
	}
}

// Runs a proc every frame, with the frame's delta time in seconds.
//
// `order` sorts procs across all packages. For view-side work: tweens, camera,
// UI. Simulation belongs in @(fixed_update). The proc is a system,
// `proc(dt: f32)`, and loops over what it updates itself. The per-component
// shape is @(comp_update).
@(extension_point={attribute="update", target="proc", fields="order"})
Update_Proc :: proc(dt: f32)

// Runs a proc every frame for every enabled instance of one component type,
// with the frame's delta time in seconds.
//
// `component = T` names a @(component) or @(poolable) type (every alive
// instance of a poolable runs), and the proc is `proc(dt: f32, c: ^T)`,
// named `comp_update_<T>` (the generator enforces it). `order` sorts it among every @(update)
// and @(comp_update) proc. The generated loop lives in update_generated.odin
// next to the dispatcher.
@(extension_point={attribute="comp_update", target="proc", fields="order component"})
Comp_Update_Proc :: proc(dt: f32, c: rawptr)

// Runs a proc every frame after every @(update) proc, the last stage before
// the frame renders, with the frame's delta time in seconds.
//
// For work that reads what the frame tick produced: a camera following its
// target, UI laid out from final transforms. `order` works as for @(update).
// The per-component shape is @(comp_late_update).
@(extension_point={attribute="late_update", target="proc", fields="order"})
Late_Update_Proc :: proc(dt: f32)

// @(late_update) for every enabled instance of one component type:
// `component = T`, `proc(dt: f32, c: ^T)` named `comp_late_update_<T>`, as for
// @(comp_update).
@(reserved)
@(extension_point={attribute="comp_late_update", target="proc", fields="order component"})
Comp_Late_Update_Proc :: proc(dt: f32, c: rawptr)

// Runs a proc on the fixed simulation tick, with the fixed step in seconds.
//
// `order` sorts procs across all packages, and `divisor = N` runs it on every
// Nth tick only, for coarse systems. The tick rate is one project setting,
// Project Settings > Time. The per-component shape is @(comp_fixed_update).
@(extension_point={attribute="fixed_update", target="proc", fields="order divisor"})
Fixed_Update_Proc :: proc(fixed_dt: f32)

// @(fixed_update) for every enabled instance of one component type:
// `component = T`, `proc(fixed_dt: f32, c: ^T)` named
// `comp_fixed_update_<T>`. `order` and `divisor` work as for
// @(fixed_update).
@(extension_point={attribute="comp_fixed_update", target="proc", fields="order divisor component"})
Comp_Fixed_Update_Proc :: proc(fixed_dt: f32, c: rawptr)

// Play ended: the next run starts every clock from 0 at scale 1. Timed gizmos
// on the game clock go with it, since their expiry times belong to the run
// that ended.
@(phase={key=ExitingPlayMode})
time_exiting_play_mode :: proc() {
	time.reset()
	if uc := ctx_get(); uc != nil do gizmo_buffer_clear_clock(&uc.gizmos, .Game)
}
