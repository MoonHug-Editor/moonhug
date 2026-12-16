package physics3d

import "moonhug:packages/engine"

// Pushes every dynamic body in a box with one force, each fixed tick.
@(component={menu="Physics/AreaEffector", icon="WAVES"})
@(typ_guid={guid = "324ab1ef-1635-41ed-908d-c59e02cee653"})
AreaEffector :: struct {
	using base: engine.CompData `inspect:"-"`,
	// The box's center, from the object's position, in world axes.
	offset:     [3]f32,
	// The box's size, in world axes.
	size:       [3]f32,
	// Newtons on each body inside, in world axes.
	force:      [3]f32,
	// Slows each body inside, per second, as linear damping does. 0 is none.
	drag:       f32 `decor:min(0)`,
	// The physics3d layers whose bodies it pushes.
	layers:     u32 `decor:layers(domain="physics3d")`,
}

type_reset_AreaEffector :: proc(e: ^AreaEffector) {
	engine.comp_zero(e)
	e.size = {1, 1, 1}
	e.force = {0, 10, 0}
	e.layers = ~u32(0)
}
