package navigation

// `NavModifierVolume`: axis-aligned box volume that marks overlapping navigation
// cells as `Not_Walkable` or assigns a navigation `tag` (0..31, e.g. Mud, Water,
// Road) during `NavSurface` baking.

import engine "moonhug:packages/engine"

Nav_Modifier_Mode :: enum u8 {
	Not_Walkable, // Marks cells inside the box as blocked (invisible wall / hazard)
	Set_Tag,      // Assigns `tag` (0..31) to walkable cells inside the box
}

@(component={max=64, menu="Navigation/NavModifierVolume", icon="LAYERS"})
@(typ_guid={guid = "8d1f3c72-4a90-4e6b-b518-3c9e7a2d6f04"})
NavModifierVolume :: struct {
	using base: engine.CompData `inspect:"-"`,
	mode:       Nav_Modifier_Mode `decor:tooltip(desc="Not_Walkable blocks cells inside this box; Set_Tag assigns a navigation tag (0..31) for per-agent masks and penalties.")`,
	tag:        u8 `show_if:"mode=Set_Tag" decor:range(0, 31) decor:tooltip(desc="Navigation tag index (0..31) assigned to walkable cells inside this volume.")`,
	size:       [3]f32 `decor:tooltip(desc="World-space box size centered on this object's Transform.")`,
}

type_reset_NavModifierVolume :: proc(v: ^NavModifierVolume) {
	v.mode = .Set_Tag
	v.tag = 2 // Default to amber tag 2 (e.g. Mud / Rough)
	v.size = {4, 4, 4}
}

type_cleanup_NavModifierVolume :: proc(v: ^NavModifierVolume) {
	engine.comp_zero(v)
}

// Applies all enabled `NavModifierVolume` components in `world` to `g`.
grid_apply_modifier_volumes :: proc(g: ^Grid_Graph, world: ^engine.World) {
	if g == nil || world == nil || len(g.cells) == 0 do return

	it := engine.pool_iterator(pool_get_NavModifierVolume(world))
	for vol, _ in engine.pool_next(&it) {
		if !vol.enabled do continue
		tH := engine.Transform_Handle(vol.owner)
		if !engine.transform_active_in_hierarchy(tH) do continue

		tw := engine.transform_world(tH)
		half := [3]f32{
			abs(vol.size.x * tw.scale.x) * 0.5,
			abs(vol.size.y * tw.scale.y) * 0.5,
			abs(vol.size.z * tw.scale.z) * 0.5,
		}
		vmin := tw.position - half
		vmax := tw.position + half

		for gy in 0 ..< g.height {
			for gx in 0 ..< g.width {
				idx := int(gy * g.width + gx)
				p := grid_cell_center(g, gx, gy)
				if p.x < vmin.x || p.x > vmax.x || p.y < vmin.y || p.y > vmax.y || p.z < vmin.z || p.z > vmax.z {
					continue
				}
				switch vol.mode {
				case .Not_Walkable:
					g.cells[idx].walkable = false
				case .Set_Tag:
					if g.cells[idx].walkable {
						g.cells[idx].tag = vol.tag & 31
					}
				}
			}
		}
	}
}
