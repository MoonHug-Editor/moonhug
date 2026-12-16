package physics2d

import "moonhug:packages/engine"

// Floats every dynamic body in a box of fluid, each fixed tick: lifts it by
// the weight of the fluid it pushes aside, slows it, and carries it along the
// flow.
@(component={menu="Physics2D/BuoyancyEffector2D", icon="WATER"})
@(typ_guid={guid = "a0a2a64a-b54c-4369-9ba1-c98ab325cdcf"})
BuoyancyEffector2D :: struct {
	using base:   engine.CompData `inspect:"-"`,
	// The box's center, from the object's position, in world axes.
	offset:       [2]f32,
	// The box's width and height, in world axes. The fluid's surface is its top.
	size:         [2]f32,
	// The fluid's mass per square metre. A body heavier than this times its colliders' area sinks.
	density:      f32 `decor:min(0)`,
	// Slows each body's motion through the fluid, per second, times the share of its area under the surface.
	linear_drag:  f32 `decor:min(0)`,
	// Slows each body's turning, per second, times the share of its area under the surface.
	angular_drag: f32 `decor:min(0)`,
	// The fluid's velocity, in metres per second. Drag carries the bodies along it.
	flow:         [2]f32,
	// The physics2d layers whose bodies it floats.
	layers:       u32 `decor:layers(domain="physics2d")`,
}

type_reset_BuoyancyEffector2D :: proc(e: ^BuoyancyEffector2D) {
	engine.comp_zero(e)
	e.size = {4, 2}
	e.density = 2
	e.linear_drag = 1
	e.angular_drag = 1
	e.layers = ~u32(0)
}
