package physics2d

// 2D box collider. Attaches to the nearest ancestor Rigidbody2D (its own
// transform included) as a shape, or to its own implicit STATIC body when
// there is no rigidbody above. Sizes are in world units (1 unit = 1 m = 100 px).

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
