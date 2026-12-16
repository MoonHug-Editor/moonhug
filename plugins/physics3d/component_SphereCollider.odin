package physics3d

import b3 "vendor:box3d"
import "moonhug:packages/engine"

@(component={menu="Physics/SphereCollider", icon="CIRCLE"})
@(typ_guid={guid = "8295fbf3-a792-4f02-9bea-b63fc056b99f"})
SphereCollider :: struct {
	using base:  engine.CompData `inspect:"-"`,
	radius:      f32,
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

type_reset_SphereCollider :: proc(comp: ^SphereCollider) {
	type_cleanup_SphereCollider(comp)
	comp.layers = 1
	comp.radius = 0.5
	comp.density = 1
}

type_cleanup_SphereCollider :: proc(comp: ^SphereCollider) {
	_destroy_shape(&comp.shape, &comp.static_body)
	engine.comp_zero(comp)
}
