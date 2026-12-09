package prefabs_example

import "moonhug:packages/engine"

// Components declared outside the engine package, for the tests that check
// such components behave like engine ones in prefabs, overrides and undo.

// An authored value and a runtime one.
@(component={menu="Prefabs Example/Test Mover"})
@(typ_guid={guid = "f7e121c2-f92a-4fe3-8b5a-2051948e40e4"})
TestMover :: struct {
    using base: engine.CompData `inspect:"-"`,
    speed: f32,
    dir:   [2]f32 `inspect:"-"`,
}

type_reset_TestMover :: proc(comp: ^TestMover) {
    comp.speed = 3
}

// References to objects of its own prefab, and to a prefab asset.
@(component={menu="Prefabs Example/Test Rig"})
@(typ_guid={guid = "6ebcc4bd-eb83-4f31-b445-3c057a442b17"})
TestRig :: struct {
    using base: engine.CompData `inspect:"-"`,
    turret:            engine.Ref_Local `ref:"Transform"`,
    shoot_from:        engine.Ref_Local `ref:"Transform"`,
    projectile_prefab: engine.Asset_GUID `ref:"Transform"`,
}

type_reset_TestRig :: proc(comp: ^TestRig) {
}

// A reference held outside the object it points at.
@(component={menu="Prefabs Example/Test Ref Holder"})
@(typ_guid={guid = "6cbf76d0-29b7-4bfd-92d0-abcc13a48012"})
TestRefHolder :: struct {
    using base: engine.CompData `inspect:"-"`,
    target: engine.Ref_Local `ref:"Transform"`,
}

type_reset_TestRefHolder :: proc(comp: ^TestRefHolder) {
}
