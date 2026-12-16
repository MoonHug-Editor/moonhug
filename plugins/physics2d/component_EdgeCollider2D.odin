package physics2d

import b2 "vendor:box2d"
import "moonhug:packages/engine"

// An open line of `points` in the collider's space, around `offset`: ground
// outlines. Two-sided (the default), each edge is a segment shape that
// stops a body from either side. Not two-sided, the line is box2d's chain,
// smooth across its corners so a body sliding along never catches on one,
// and one-sided: the solid side is to the right of the path's direction, so
// a floor's points run from right to left, and a body behind the line passes
// through it. The chain's ends continue straight for a body sliding off them.
@(component={menu="Physics2D/EdgeCollider2D", icon="TIMELINE"})
@(typ_guid={guid = "d3835978-f15b-4a58-b33a-774f6a83daf4"})
EdgeCollider2D :: struct {
	using base:  engine.CompData `inspect:"-"`,
	points:      [dynamic][2]f32,
	offset:      [2]f32,
	two_sided:   bool `decor:tooltip(desc="Collide from both sides. Off, the line is one-sided and smooth across its corners, so a body sliding along it never catches on one: the solid side is to the right of the path's direction.")`,
	// How the surface slides and bounces (physics_material.odin). Unset is
	// the Rigidbody2D's material, then a new Physics Material 2D's defaults.
	material:    engine.Asset_GUID `ref:"PhysicsMaterial2D" expand`,
	layers:       u32 `decor:layers(domain="physics2d")`,
	using layer_overrides: Physics2D_Layer_Overrides `inline:""`,

	chain:       b2.ChainId `json:"-" inspect:"-"`,
	// The segment shapes: the chain's, or one per edge when two-sided.
	segments:    [dynamic]b2.ShapeId `json:"-" inspect:"-"`,
	static_body: b2.BodyId `json:"-" inspect:"-"`,
	built:       u64 `json:"-" inspect:"-"`,
}

type_reset_EdgeCollider2D :: proc(comp: ^EdgeCollider2D) {
	type_cleanup_EdgeCollider2D(comp)
	comp.layers = 1
	comp.two_sided = true
	clear(&comp.points)
	append(&comp.points, [2]f32{-0.5, 0}, [2]f32{0.5, 0})
}

type_cleanup_EdgeCollider2D :: proc(comp: ^EdgeCollider2D) {
	_destroy_chain(&comp.chain, &comp.segments, &comp.static_body)
	if comp.points != nil do delete(comp.points)
	engine.comp_zero(comp)
}
