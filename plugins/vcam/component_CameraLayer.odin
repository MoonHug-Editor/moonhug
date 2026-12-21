package vcam

import engine "moonhug:packages/engine"

// Ordered selection layers for cameras on the same channel.
// Higher layers always win over lower layers; Timeline sits below Override so
// gameplay/debug/photo-mode overrides can still take over when needed.
Camera_Layer :: enum u8 {
	Base     = 0, // default gameplay follow / orbit
	Zone     = 1, // room / area trigger volumes
	Action   = 2, // aiming, lock-on, dialogue, interaction
	Timeline = 3, // Sequencer / Timeline camera tracks
	Override = 4, // hard code / debug / photo-mode overrides
}

// Optional component placed alongside an `engine.Camera` to control its
// selection layer and within-layer order on its channel. Plain `Camera`
// components without `CameraLayer` still work out of the box on `Base` (order 0).
@(component={max=64, menu="Camera/CameraLayer", icon="VIDEOCAM"})
@(typ_guid={guid = "b2c84e19-7d3a-4f05-a612-8e4c1d9b3f52"})
CameraLayer :: struct {
	using base:    engine.CompData `inspect:"-"`,
	layer:         Camera_Layer,
	// Deliberate ordering within the same layer (e.g. inner alcove = 1 over room = 0).
	order:         i8,
	// Monotonic activation sequence used only as a deterministic tie-breaker
	// when two active cameras share the same (layer, order).
	activated_seq: u64 `json:"-" inspect:"-"`,
	_was_active:   bool `json:"-" inspect:"-"`,
}

type_reset_CameraLayer :: proc(cl: ^CameraLayer) {
	cl.layer = .Base
	cl.order = 0
	cl.activated_seq = 0
	cl._was_active = false
}

type_cleanup_CameraLayer :: proc(cl: ^CameraLayer) {
	engine.comp_zero(cl)
}
