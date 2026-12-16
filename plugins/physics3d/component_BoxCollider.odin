package physics3d

// 3D box collider. Attaches to the nearest ancestor Rigidbody (its own
// transform included) as a shape, or to its own implicit STATIC body when
// there is no rigidbody above. Sizes are in world units (1 unit = 1 m).

import b3 "vendor:box3d"
import "moonhug:packages/engine"

@(component={menu="Physics/BoxCollider", icon="CHECK_BOX_OUTLINE_BLANK"})
@(typ_guid={guid = "13101cd5-e0a6-49d4-a310-953001ebae6b"})
BoxCollider :: struct {
	using base:  engine.CompData `inspect:"-"`,
	size:        [3]f32,
	center:      [3]f32,
	density:     f32,
	// How the surface slides and bounces (physics_material.odin). Unset is a
	// new Physics Material's defaults.
	material:    engine.Asset_GUID `ref:"PhysicsMaterial" expand`,
	is_trigger:  bool,
	layers:       u32 `decor:layers(domain="physics3d")`,
	using layer_overrides: Physics3D_Layer_Overrides `inline:""`,

	shape:       b3.ShapeId `json:"-" inspect:"-"`,
	static_body: b3.BodyId `json:"-" inspect:"-"`, // only when no ancestor RB
	built:       u64 `json:"-" inspect:"-"`, // _collider_sig of what the shape was built from
}

type_reset_BoxCollider :: proc(comp: ^BoxCollider) {
	type_cleanup_BoxCollider(comp)
	comp.layers = 1
	comp.size = {1, 1, 1}
	comp.density = 1
}

// Every collider's cleanup runs on destroy, removal, Reset and undo: the
// shape and the implicit static body go with the component, or they keep
// colliding as ghosts.
type_cleanup_BoxCollider :: proc(comp: ^BoxCollider) {
	_destroy_shape(&comp.shape, &comp.static_body)
	engine.comp_zero(comp)
}
