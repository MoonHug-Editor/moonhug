package vcam

import engine "moonhug:packages/engine"

// Ordered selection layers for data-driven cameras on the same RenderFeed.
// Higher layers always win over lower layers; Timeline sits below Override so
// gameplay/debug/photo-mode overrides can still take over when needed.
Camera_Layer :: enum u8 {
	Base     = 0, // default gameplay follow / orbit
	Zone     = 1, // room / area trigger volumes
	Action   = 2, // aiming, lock-on, dialogue, interaction
	Timeline = 3, // Sequencer / Timeline camera tracks
	Override = 4, // hard code / debug / photo-mode overrides
}

// Optional data-driven component placed alongside an `engine.Camera` so
// `CameraLayerManager` automatically selects it by `(layer, priority)` on
// `render_feed` while enabled. Cameras without `CameraLayer` stay passive
// and are driven by `RenderFeed.camera`, `vcam_set`, or `TrackCamera`.
@(component={max=64, menu="Camera/CameraLayer", icon="VIDEOCAM"})
@(typ_guid={guid = "b2c84e19-7d3a-4f05-a612-8e4c1d9b3f52"})
CameraLayer :: struct {
	using base:    engine.CompData `inspect:"-"`,
	// RenderFeed this camera competes for (empty uses Main).
	render_feed:   string `decor:tooltip(desc="RenderFeed this camera competes for when enabled (empty uses Main).")`,
	layer:         Camera_Layer `decor:tooltip(desc="Selection tier (higher layer always wins over lower layer).")`,
	// Deliberate priority within the same layer (e.g. inner alcove = 1 over room = 0).
	priority:      i8 `decor:tooltip(desc="Priority within the same layer (higher wins).")`,
	// Monotonic activation sequence used only as a deterministic tie-breaker
	// when two active cameras share the same (layer, priority).
	activated_seq: u64 `json:"-" inspect:"-"`,
	_was_active:   bool `json:"-" inspect:"-"`,
}

type_reset_CameraLayer :: proc(cl: ^CameraLayer) {
	cl.layer = .Base
	cl.priority = 0
	cl.activated_seq = 0
	cl._was_active = false
}

type_cleanup_CameraLayer :: proc(cl: ^CameraLayer) {
	delete(cl.render_feed)
	engine.comp_zero(cl)
}
