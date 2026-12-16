package physics3d

import b3 "vendor:box3d"
import "moonhug:packages/engine"

// The capsule's axis.
Capsule_Direction :: enum {
	X_Axis,
	Y_Axis,
	Z_Axis,
}

@(component={menu="Physics/CapsuleCollider", icon="PILL"})
@(typ_guid={guid = "91ddc047-6a91-4142-bc9c-d219570192b6"})
CapsuleCollider :: struct {
	using base:  engine.CompData `inspect:"-"`,
	radius:      f32,
	height:      f32, // total, caps included
	direction:   Capsule_Direction,
	center:      [3]f32,
	density:     f32,
	// How the surface slides and bounces (physics_material.odin). Unset is a
	// new Physics Material's defaults.
	material:    engine.Asset_GUID `ref:"PhysicsMaterial" expand`,
	is_trigger:  bool,
	layers:       u32 `decor:layers(domain="physics3d")`,
	using layer_overrides: Physics3D_Layer_Overrides `inline:""`,

	shape:       b3.ShapeId `json:"-" inspect:"-"`,
	static_body: b3.BodyId `json:"-" inspect:"-"`,
	built:       u64 `json:"-" inspect:"-"`, // _collider_sig of what the shape was built from
}

type_reset_CapsuleCollider :: proc(comp: ^CapsuleCollider) {
	type_cleanup_CapsuleCollider(comp)
	comp.layers = 1
	comp.radius = 0.5
	comp.height = 2
	comp.direction = .Y_Axis
	comp.density = 1
}

type_cleanup_CapsuleCollider :: proc(comp: ^CapsuleCollider) {
	_destroy_shape(&comp.shape, &comp.static_body)
	engine.comp_zero(comp)
}
