package physics3d_tests

// Physics materials (physics_material.odin): the combine rules, the defaults
// of a collider with none, and a material reaching the solver.

import "core:encoding/uuid"
import "core:os"
import "core:testing"
import asset_pipeline "moonhug:editor/assets"
import "moonhug:packages/engine"
import common "moonhug:tests/common"
import physics3d ".."
import b3 "vendor:box3d"

@(private = "file")
_id :: proc(friction_combine, bounce_combine: physics3d.Material_Combine) -> u64 {
	s: b3.SurfaceMaterial
	physics3d.material_apply(&s, {friction_combine = friction_combine, bounce_combine = bounce_combine})
	return s.userMaterialId
}

@(test)
physics3d_material_combine :: proc(t: ^testing.T) {
	avg, mn, mul, mx := _id(.Average, .Average), _id(.Minimum, .Minimum), _id(.Multiply, .Multiply), _id(.Maximum, .Maximum)
	testing.expect_value(t, physics3d.material_combine(0.2, avg, 0.8, avg, false), f32(0.5))
	testing.expect_value(t, physics3d.material_combine(0.2, mn, 0.8, mn, false), f32(0.2))
	testing.expect_value(t, physics3d.material_combine(0.5, mul, 0.8, mul, false), f32(0.4))
	testing.expect_value(t, physics3d.material_combine(0.2, mx, 0.8, mx, false), f32(0.8))
	// The higher-ranked mode of the two wins, and a shape with no material is Average.
	testing.expect_value(t, physics3d.material_combine(0.2, avg, 0.8, mx, false), f32(0.8))
	testing.expect_value(t, physics3d.material_combine(0.25, mn, 0.5, mul, false), f32(0.125))
	testing.expect_value(t, physics3d.material_combine(0.2, 0, 0.8, 0, false), f32(0.5))
	// Friction and bounce modes are separate.
	split := _id(.Minimum, .Maximum)
	testing.expect_value(t, physics3d.material_combine(0.2, split, 0.8, split, false), f32(0.2))
	testing.expect_value(t, physics3d.material_combine(0.2, split, 0.8, split, true), f32(0.8))
	d := physics3d.material_of({})
	testing.expect_value(t, d.friction, f32(0.6))
	testing.expect_value(t, d.bounciness, f32(0))
}

// The settings' default material is what a collider gets when it names none.
@(test)
physics3d_default_material_setting :: proc(t: ^testing.T) {
	g := engine.Asset_GUID(uuid.read("8c2f5e01-71a3-4b9d-8e44-1f0a6b3c9d73") or_else uuid.Identifier{})
	physics3d.material_preview(g, {friction = 0.9, bounciness = 0.5})
	prev := physics3d.physics3d_settings.default_material
	defer physics3d.physics3d_settings.default_material = prev
	physics3d.physics3d_settings.default_material = g
	testing.expect_value(t, physics3d.material_of({}).friction, f32(0.9))
	physics3d.physics3d_settings.default_material = {}
	testing.expect_value(t, physics3d.material_of({}).friction, f32(0.6))
}

// A ball on a bouncy material comes back up after it hits the floor, one with
// none stays down.
@(test)
physics3d_material_bounces_ball :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	bouncy := engine.Asset_GUID(uuid.read("6a1e3c55-0d6e-4f1a-9a77-3b2c1d0e9f01") or_else uuid.Identifier{})
	physics3d.material_preview(bouncy, {friction = 0.6, bounciness = 1, bounce_combine = .Maximum})

	floor := engine.transform_new("Floor")
	engine.pool_get(&tc.world.transforms, engine.Handle(floor)).position = {0, -2, 0}
	_, box_ptr := engine.transform_add_comp(floor, .BoxCollider)
	box := cast(^physics3d.BoxCollider)box_ptr
	box.enabled = true
	box.size = {40, 1, 40}

	drop :: proc(tc: ^common.TestCtx, x: f32, material: engine.Asset_GUID) -> engine.Transform_Handle {
		ball := engine.transform_new("Ball")
		engine.pool_get(&tc.world.transforms, engine.Handle(ball)).position = {x, 3, 0}
		_, rb_ptr := engine.transform_add_comp(ball, .Rigidbody)
		(cast(^physics3d.Rigidbody)rb_ptr).enabled = true
		_, sp := engine.transform_add_comp(ball, .SphereCollider)
		s := cast(^physics3d.SphereCollider)sp
		s.enabled = true
		s.radius = 0.5
		s.material = material
		return ball
	}
	plain := drop(tc, -5, {})
	springy := drop(tc, 5, bouncy)

	low := [2]f32{100, 100}
	peak_after := [2]f32{-100, -100}
	for _ in 0 ..< 240 {
		physics3d.physics_step(1.0 / 60.0)
		for b, i in ([2]engine.Transform_Handle{plain, springy}) {
			y := engine.pool_get(&tc.world.transforms, engine.Handle(b)).position.y
			if y < low[i] {
				low[i] = y
				peak_after[i] = y
			} else {
				peak_after[i] = max(peak_after[i], y)
			}
		}
	}
	testing.expectf(t, peak_after[0] < low[0] + 0.3, "the plain ball stays down (low %v, peak after %v)", low[0], peak_after[0])
	testing.expectf(t, peak_after[1] > low[1] + 2, "the bouncy ball comes back up (low %v, peak after %v)", low[1], peak_after[1])
}

// The Rigidbody's mass is the body's, on the next step, whatever the
// colliders' density computes, and a live edit follows with the inertia
// scaled in proportion.
@(test)
physics3d_explicit_mass :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	ball := engine.transform_new("Ball")
	_, rb_ptr := engine.transform_add_comp(ball, .Rigidbody)
	rb := cast(^physics3d.Rigidbody)rb_ptr
	rb.enabled = true
	testing.expect_value(t, rb.mass, f32(1))
	rb.mass = 5
	_, sp := engine.transform_add_comp(ball, .SphereCollider)
	s := cast(^physics3d.SphereCollider)sp
	s.enabled = true
	s.radius = 0.5
	s.density = 1

	physics3d.physics_step(1.0 / 60.0)
	body, ok := physics3d.body_of(ball)
	testing.expect(t, ok, "the body exists")
	testing.expect_value(t, b3.Body_GetMass(body), f32(5))
	i5 := b3.Body_GetMassData(body).inertia[0, 0]

	rb.mass = 2
	physics3d.physics_step(1.0 / 60.0)
	testing.expect_value(t, b3.Body_GetMass(body), f32(2))
	i2 := b3.Body_GetMassData(body).inertia[0, 0]
	testing.expectf(t, abs(i2 / i5 - 0.4) < 1e-4, "the inertia scales with the mass (%v -> %v)", i5, i2)
}

// A scene load loads the materials its colliders name through asset_load. A
// data asset of another type is left alone.
@(test)
physics3d_material_loads_through_asset_load :: proc(t: ^testing.T) {
	dir :: "moonhug/tests/fixtures/_physics3d_material_load_tmp"
	defer common.remove_tree(dir)
	os.make_directory(dir)
	ice :: `{"__type_guid": "2f42e801-bc46-42c0-ba13-d3d8c3e2a2c6", "friction": 0.05}`
	other :: `{"__type_guid": "00000000-1111-4222-8333-444444444444", "friction": 0.9}`
	testing.expect(t, os.write_entire_file(dir + "/Ice.asset", transmute([]byte)string(ice)) == nil)
	testing.expect(t, os.write_entire_file(dir + "/Other.asset", transmute([]byte)string(other)) == nil)
	engine.asset_db_init(dir)
	defer engine.asset_db_shutdown()
	asset_pipeline.asset_db_refresh()
	ice_raw, ok1 := engine.asset_db_get_guid(dir + "/Ice.asset")
	other_raw, ok2 := engine.asset_db_get_guid(dir + "/Other.asset")
	if !testing.expect(t, ok1 && ok2, "both assets are in the asset db") do return
	ice_ref := engine.PPtr{guid = engine.Asset_GUID(ice_raw)}
	other_ref := engine.PPtr{guid = engine.Asset_GUID(other_raw)}
	defer engine.asset_unload(ice_ref)

	testing.expect(t, engine.asset_load(ice_ref), "a load proc knows .asset files")
	engine.asset_load(other_ref)
	defer engine.asset_release(ice_ref)
	defer engine.asset_release(other_ref)
	row, loaded := engine.asset_loaded(ice_ref.guid)
	testing.expectf(t, loaded && row.entries == 1, "the material is in the cache, got %v", row)
	_, other_loaded := engine.asset_loaded(other_ref.guid)
	testing.expect(t, !other_loaded, "an asset of another type is not")
	testing.expect_value(t, physics3d.material_of(ice_ref.guid).friction, f32(0.05))
}
