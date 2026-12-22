package navigation

// `.navgraph` asset: serialized baked navigation graph referenced by `NavSurface`.
// Saved on Bake when `NavSurface.graph_asset` is assigned, and loaded automatically
// at runtime / scene load without re-baking.

import "base:runtime"
import "core:os"
import "moonhug:libs/log"
import ser "moonhug:libs/serialization"
import engine "moonhug:packages/engine"

NAV_GRAPH_ASSET_VERSION :: u32(1)

@(typ_guid={guid = "4f2c9a18-7d3e-4b65-a901-8e5c2d7f1a63"})
@(asset={menu = "Navigation/NavGraph", file = "NavGraph.navgraph"})
Nav_Graph_Asset :: struct {
	version:   u32,
	kind:      Nav_Graph_Kind,
	plane:     Nav_Plane,
	layout:    Grid_Layout,
	origin:    [3]f32,
	cell_size: f32,
	width:          i32,
	height:         i32,
	cells:          [dynamic]Grid_Cell,
	off_mesh_links: [dynamic]Grid_Off_Mesh_Link,
}

type_reset_Nav_Graph_Asset :: proc(a: ^Nav_Graph_Asset) {
	type_cleanup_Nav_Graph_Asset(a)
	a.version = NAV_GRAPH_ASSET_VERSION
	a.kind = .Grid
	a.plane = .XZ_3D
	a.layout = .Square
	a.cell_size = 1.0
}

type_cleanup_Nav_Graph_Asset :: proc(a: ^Nav_Graph_Asset) {
	delete(a.cells)
	delete(a.off_mesh_links)
	a^ = {}
}

nav_graph_asset_from_grid :: proc(g: ^Grid_Graph) -> (a: Nav_Graph_Asset) {
	type_reset_Nav_Graph_Asset(&a)
	if g == nil do return a
	a.kind = .Grid
	a.plane = g.plane
	a.layout = g.layout
	a.origin = g.origin
	a.cell_size = g.cell_size
	a.width = g.width
	a.height = g.height
	if len(g.cells) > 0 {
		a.cells = make([dynamic]Grid_Cell, len(g.cells), runtime.default_allocator())
		for c, i in g.cells {
			// Strip runtime-only blocker counts when serializing baked data.
			a.cells[i] = Grid_Cell{walkable = c.walkable, tag = c.tag, elevation = c.elevation}
		}
	}
	if len(g.off_mesh_links) > 0 {
		a.off_mesh_links = make([dynamic]Grid_Off_Mesh_Link, len(g.off_mesh_links), runtime.default_allocator())
		copy(a.off_mesh_links[:], g.off_mesh_links[:])
	}
	return a
}

nav_graph_asset_to_grid :: proc(a: ^Nav_Graph_Asset, g: ^Grid_Graph) -> bool {
	if a == nil || g == nil do return false
	if a.width <= 0 || a.height <= 0 || len(a.cells) != int(a.width) * int(a.height) do return false
	grid_graph_destroy(g)
	g.plane = a.plane
	g.layout = a.layout
	g.origin = a.origin
	g.cell_size = max(a.cell_size, f32(0.1))
	g.width = a.width
	g.height = a.height
	g.cells = make([dynamic]Grid_Cell, len(a.cells), runtime.default_allocator())
	copy(g.cells[:], a.cells[:])
	if len(a.off_mesh_links) > 0 {
		g.off_mesh_links = make([dynamic]Grid_Off_Mesh_Link, len(a.off_mesh_links), runtime.default_allocator())
		copy(g.off_mesh_links[:], a.off_mesh_links[:])
	}
	return true
}

nav_graph_asset_save_file :: proc(path: string, g: ^Grid_Graph) -> bool {
	if path == "" || g == nil do return false
	a := nav_graph_asset_from_grid(g)
	defer type_cleanup_Nav_Graph_Asset(&a)
	if !ser.save_to_file(path, a) {
		log.warningf("[Navigation] Failed to write NavGraph asset to %s", path)
		return false
	}
	return true
}

nav_graph_asset_load_file :: proc(path: string, g: ^Grid_Graph) -> bool {
	if path == "" || g == nil do return false
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return false
	a, ok := engine.asset_parse_as(data, Nav_Graph_Asset)
	if !ok do return false
	defer type_cleanup_Nav_Graph_Asset(&a)
	return nav_graph_asset_to_grid(&a, g)
}
