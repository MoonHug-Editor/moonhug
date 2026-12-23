package navigation

// `NavPoint`: waypoint node component collected by a `NavSurface` when
// `graph_kind == .Point`. Lets designers place explicit sparse navigation nodes
// with optional per-node tags and walkability.

import engine "moonhug:packages/engine"

@(component={max=1024, menu="Navigation/NavPoint", icon="TRIP_ORIGIN"})
@(typ_guid={guid = "8d3e5a71-2c4b-4f90-a162-7e9d3b5c8f24"})
NavPoint :: struct {
	using base: engine.CompData `inspect:"-"`,
	walkable:   bool `decor:tooltip(desc="Whether agents can traverse this waypoint node.")`,
	tag:        u8 `decor:range(0, 31) decor:tooltip(desc="Area/tag index (0..31) applied to this waypoint (e.g. tag 2 for Mud penalty).")`,
	radius:     f32 `decor:min(0.05) decor:tooltip(desc="Visual gizmo radius in the Scene window.")`,
}

type_reset_NavPoint :: proc(p: ^NavPoint) {
	p.walkable = true
	p.tag = 0
	p.radius = 0.25
}

type_cleanup_NavPoint :: proc(p: ^NavPoint) {
	engine.comp_zero(p)
}
