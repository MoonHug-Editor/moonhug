package physics2d

import b2 "vendor:box2d"
import "moonhug:packages/engine"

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
