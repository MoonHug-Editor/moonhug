package physics3d

import "moonhug:packages/engine"

// Pushes every dynamic body in a sphere away from the object's position, or
// pulls it in, each fixed tick.
@(component={menu="Physics/PointEffector", icon="RADIO_BUTTON_CHECKED"})
@(typ_guid={guid = "ee7b0fbf-f5ef-4d23-abef-c463e51d59a3"})
PointEffector :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The sphere's radius, around the object's position.
	radius:     f32 `decor:min(0)`,
	// Newtons on each body inside. Positive pushes away from the center, negative pulls in.
	force:      f32,
	// How the force changes with the distance from the center.
	falloff:    Effector_Falloff,
	// Slows each body inside, per second, as linear damping does. 0 is none.
	drag:       f32 `decor:min(0)`,
	// The physics3d layers whose bodies it pushes.
	layers:     u32 `decor:layers(domain="physics3d")`,
}

type_reset_PointEffector :: proc(e: ^PointEffector) {
	engine.comp_zero(e)
	e.radius = 1
	e.force = -10
	e.layers = ~u32(0)
}
