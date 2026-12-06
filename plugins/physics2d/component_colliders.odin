package physics2d

// 2D colliders. A collider attaches to the nearest ancestor
// Rigidbody2D (its own transform included) as a shape, the compound-body
// rule, or, with no rigidbody anywhere above, to its own implicit STATIC
// body. Sizes are in world units (1 unit = 1 m = 100 px, plugins/engine/docs/FixedTick.md).
//
// Runtime ids are created by the fixed step and never serialized. An edit of
// a collider's fields or of its place on its body, at runtime or from the
// inspector while the game runs, builds its shape again on the next step
// (physics2d.odin, _collider_sig). `layers` and `layer_overrides` go into the
// live shape's filter without a rebuild.
//
// `layers` is the layers the collider is on, bits of this plugin's layer
// domain (layers.odin). The Physics 2D Layers asset the Physics 2D settings
// pick names the layers and holds the matrix of which pairs collide. What a
// collider collides with is that matrix plus its own and its rigidbody's
// `layer_overrides` (collision_mask).

import b2 "vendor:box2d"
import "moonhug:packages/engine"

@(component={menu="Physics2D/BoxCollider2D", icon="CHECK_BOX_OUTLINE_BLANK"})
@(typ_guid={guid = "1e2d0da1-9df6-4668-9f86-f76351378394"})
BoxCollider2D :: struct {
	using base:  engine.CompData `inspect:"-"`,
	size:        [2]f32,
	offset:      [2]f32,
	density:     f32,
	// How the surface slides and bounces (physics_material.odin). Unset is
	// the Rigidbody2D's material, then a new Physics Material 2D's defaults.
	material:    engine.Asset_GUID `ref:"PhysicsMaterial2D" expand`,
	is_trigger:  bool,
	layers:       u32 `decor:layers(domain="physics2d")`,
	using layer_overrides: Physics2D_Layer_Overrides `inline:""`,

	shape:       b2.ShapeId `json:"-" inspect:"-"`,
	static_body: b2.BodyId `json:"-" inspect:"-"`, // only when no ancestor RB
	built:       u64 `json:"-" inspect:"-"`,       // _collider_sig of what the shape was built from
}

type_reset_BoxCollider2D :: proc(comp: ^BoxCollider2D) {
	type_cleanup_BoxCollider2D(comp)
	comp.layers = 1
	comp.size = {1, 1}
	comp.density = 1
}

// Every collider's cleanup runs on destroy, removal, Reset and undo: the
// shape and the implicit static body go with the component, or they keep
// colliding as ghosts.
type_cleanup_BoxCollider2D :: proc(comp: ^BoxCollider2D) {
	_destroy_shape(&comp.shape, &comp.static_body)
	engine.comp_zero(comp)
}

@(component={menu="Physics2D/CircleCollider2D", icon="CIRCLE"})
@(typ_guid={guid = "657711b4-6689-479e-9eec-da439658cadf"})
CircleCollider2D :: struct {
	using base:  engine.CompData `inspect:"-"`,
	radius:      f32,
	offset:      [2]f32,
	density:     f32,
	// How the surface slides and bounces (physics_material.odin). Unset is
	// the Rigidbody2D's material, then a new Physics Material 2D's defaults.
	material:    engine.Asset_GUID `ref:"PhysicsMaterial2D" expand`,
	is_trigger:  bool,
	layers:       u32 `decor:layers(domain="physics2d")`,
	using layer_overrides: Physics2D_Layer_Overrides `inline:""`,

	shape:       b2.ShapeId `json:"-" inspect:"-"`,
	static_body: b2.BodyId `json:"-" inspect:"-"`,
	built:       u64 `json:"-" inspect:"-"`,
}

type_reset_CircleCollider2D :: proc(comp: ^CircleCollider2D) {
	type_cleanup_CircleCollider2D(comp)
	comp.layers = 1
	comp.radius = 0.5
	comp.density = 1
}

type_cleanup_CircleCollider2D :: proc(comp: ^CircleCollider2D) {
	_destroy_shape(&comp.shape, &comp.static_body)
	engine.comp_zero(comp)
}

Capsule_Direction :: enum {
	Vertical,
	Horizontal,
}

@(component={menu="Physics2D/CapsuleCollider2D", icon="PILL"})
@(typ_guid={guid = "11cbe045-afe7-413a-837e-167ca23b7ca1"})
CapsuleCollider2D :: struct {
	using base:  engine.CompData `inspect:"-"`,
	size:        [2]f32, // width x height, round ends included
	direction:   Capsule_Direction,
	offset:      [2]f32,
	density:     f32,
	// How the surface slides and bounces (physics_material.odin). Unset is
	// the Rigidbody2D's material, then a new Physics Material 2D's defaults.
	material:    engine.Asset_GUID `ref:"PhysicsMaterial2D" expand`,
	is_trigger:  bool,
	layers:       u32 `decor:layers(domain="physics2d")`,
	using layer_overrides: Physics2D_Layer_Overrides `inline:""`,

	shape:       b2.ShapeId `json:"-" inspect:"-"`,
	static_body: b2.BodyId `json:"-" inspect:"-"`,
	built:       u64 `json:"-" inspect:"-"`,
}

type_reset_CapsuleCollider2D :: proc(comp: ^CapsuleCollider2D) {
	type_cleanup_CapsuleCollider2D(comp)
	comp.layers = 1
	comp.size = {1, 2}
	comp.density = 1
}

type_cleanup_CapsuleCollider2D :: proc(comp: ^CapsuleCollider2D) {
	_destroy_shape(&comp.shape, &comp.static_body)
	engine.comp_zero(comp)
}

// Any simple polygon as a solid shape: a closed path of `points` in the
// collider's space, around `offset`. box2d collides convex polygons of at
// most 8 vertices, so the path is partitioned into such pieces
// (polygon.odin), one shape each on the body. A path that is not a simple
// polygon (self-intersecting, all on a line) builds nothing and says so in
// the log, until it is edited. Transform scale applies per axis.
@(component={menu="Physics2D/PolygonCollider2D", icon="PENTAGON"})
@(typ_guid={guid = "2db4c7a5-5189-4f3f-a96f-36f1b3c13b20"})
PolygonCollider2D :: struct {
	using base:  engine.CompData `inspect:"-"`,
	points:      [dynamic][2]f32,
	offset:      [2]f32,
	density:     f32,
	// How the surface slides and bounces (physics_material.odin). Unset is
	// the Rigidbody2D's material, then a new Physics Material 2D's defaults.
	material:    engine.Asset_GUID `ref:"PhysicsMaterial2D" expand`,
	is_trigger:  bool,
	layers:       u32 `decor:layers(domain="physics2d")`,
	using layer_overrides: Physics2D_Layer_Overrides `inline:""`,

	shapes:      [dynamic]b2.ShapeId `json:"-" inspect:"-"`, // one per convex piece
	static_body: b2.BodyId `json:"-" inspect:"-"`,
	built:       u64 `json:"-" inspect:"-"`,
	// The sync logged why the shapes cannot be built and stops trying, until
	// a Reset or an undo write clears the component.
	build_failed: bool `json:"-" inspect:"-"`,
}

// Fills a new polygon collider's points from the sprite its object shows:
// the outline of the sprite's opaque pixels. The physics2d/sprites
// integration subpackage installs it in the editor. Unset, or false for an
// object without a sprite, a new collider starts as a pentagon.
polygon_sprite_outline: proc(owner: engine.Transform_Handle, points: ^[dynamic][2]f32) -> bool

type_reset_PolygonCollider2D :: proc(comp: ^PolygonCollider2D) {
	type_cleanup_PolygonCollider2D(comp)
	comp.layers = 1
	comp.density = 1
	if polygon_sprite_outline != nil && polygon_sprite_outline(comp.owner, &comp.points) do return
	polygon_regular(&comp.points, 5, 0.5)
}

type_cleanup_PolygonCollider2D :: proc(comp: ^PolygonCollider2D) {
	_destroy_shapes(&comp.shapes, &comp.static_body)
	if comp.points != nil do delete(comp.points)
	engine.comp_zero(comp)
}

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
