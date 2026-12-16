package physics3d

import "moonhug:packages/engine"

// Floats every dynamic body in a box of fluid, each fixed tick: lifts it by
// the weight of the fluid it pushes aside, slows it, and carries it along the
// flow.
@(component={menu="Physics/BuoyancyEffector", icon="WATER"})
@(typ_guid={guid = "d7941fed-bc9e-44f9-b358-984cda16478a"})
BuoyancyEffector :: struct {
	using base:   engine.CompData `inspect:"-"`,
	// The box's center, from the object's position, in world axes.
	offset:       [3]f32,
	// The box's size, in world axes. The fluid's surface is its top.
	size:         [3]f32,
	// The fluid's mass per cubic metre. A body heavier than this times its colliders' volume sinks.
	density:      f32 `decor:min(0)`,
	// Slows each body's motion through the fluid, per second, times the share of its volume under the surface.
	linear_drag:  f32 `decor:min(0)`,
	// Slows each body's turning, per second, times the share of its volume under the surface.
	angular_drag: f32 `decor:min(0)`,
	// The fluid's velocity, in metres per second. Drag carries the bodies along it.
	flow:         [3]f32,
	// The physics3d layers whose bodies it floats.
	layers:       u32 `decor:layers(domain="physics3d")`,
}

type_reset_BuoyancyEffector :: proc(e: ^BuoyancyEffector) {
	engine.comp_zero(e)
	e.size = {4, 2, 4}
	e.density = 2
	e.linear_drag = 1
	e.angular_drag = 1
	e.layers = ~u32(0)
}
