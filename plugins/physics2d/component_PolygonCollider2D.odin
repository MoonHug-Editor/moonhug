package physics2d

import b2 "vendor:box2d"
import "moonhug:packages/engine"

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
