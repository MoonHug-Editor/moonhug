package physics2d

import "moonhug:packages/engine"

// Pushes every dynamic body in a circle away from the object's position, or
// pulls it in, each fixed tick.
@(component={menu="Physics2D/PointEffector2D", icon="RADIO_BUTTON_CHECKED"})
@(typ_guid={guid = "c168943e-b06d-4302-b433-35ebb8fdfc32"})
PointEffector2D :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The circle's radius, around the object's position.
	radius:     f32 `decor:min(0)`,
	// Newtons on each body inside. Positive pushes away from the center, negative pulls in.
	force:      f32,
	// How the force changes with the distance from the center.
	falloff:    Effector_Falloff,
	// Slows each body inside, per second, as linear damping does. 0 is none.
	drag:       f32 `decor:min(0)`,
	// The physics2d layers whose bodies it pushes.
	layers:     u32 `decor:layers(domain="physics2d")`,
}

type_reset_PointEffector2D :: proc(e: ^PointEffector2D) {
	engine.comp_zero(e)
	e.radius = 1
	e.force = -10
	e.layers = ~u32(0)
}
