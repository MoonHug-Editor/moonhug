package physics2d

import "moonhug:packages/engine"

// Pushes every dynamic body in a box with one force, each fixed tick.
@(component={menu="Physics2D/AreaEffector2D", icon="WAVES"})
@(typ_guid={guid = "045643aa-2c30-4146-8589-b130f5b9787f"})
AreaEffector2D :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The box's center, from the object's position, in world axes.
	offset:     [2]f32,
	// The box's width and height, in world axes.
	size:       [2]f32,
	// Newtons on each body inside, in world axes.
	force:      [2]f32,
	// Slows each body inside, per second, as linear damping does. 0 is none.
	drag:       f32 `decor:min(0)`,
	// The physics2d layers whose bodies it pushes.
	layers:     u32 `decor:layers(domain="physics2d")`,
}

type_reset_AreaEffector2D :: proc(e: ^AreaEffector2D) {
	engine.comp_zero(e)
	e.size = {1, 1}
	e.force = {0, 10}
	e.layers = ~u32(0)
}
