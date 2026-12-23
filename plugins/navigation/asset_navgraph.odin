package navigation

// `.navgraph` asset: serialized baked navigation graph referenced by `NavSurface`.
// Saved on Bake when `NavSurface.graph_asset` is assigned, and loaded automatically
// at runtime / scene load without re-baking.

import "base:runtime"
import "core:os"
import "moonhug:libs/log"
import ser "moonhug:libs/serialization"
import engine "moonhug:packages/engine"
import rc "moonhug:packages/navigation/recast"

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
	recast_mesh:    rc.Nav_Mesh,
	point_graph:    Point_Graph,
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
	rc.nav_mesh_destroy(&a.recast_mesh)
	point_graph_destroy(&a.point_graph)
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

@(private = "file")
_clone_nav_mesh :: proc(src: ^rc.Nav_Mesh, dst: ^rc.Nav_Mesh) {
	rc.nav_mesh_destroy(dst)
	if src == nil do return
	dst.cfg = src.cfg
	dst.origin = src.origin
	dst.tile_width = src.tile_width
	dst.tile_height = src.tile_height
	dst.tiles_x = src.tiles_x
	dst.tiles_z = src.tiles_z
	if len(src.tiles) > 0 {
		dst.tiles = make([dynamic]rc.Nav_Tile, len(src.tiles), runtime.default_allocator())
		for &st, i in src.tiles {
			dt := &dst.tiles[i]
			dt.tx = st.tx
			dt.tz = st.tz
			dt.bmin = st.bmin
			dt.bmax = st.bmax
			dt.input_hash = st.input_hash
			if len(st.verts) > 0 {
				dt.verts = make([dynamic][3]f32, len(st.verts), runtime.default_allocator())
				copy(dt.verts[:], st.verts[:])
			}
			if len(st.polys) > 0 {
				dt.polys = make([dynamic]rc.Nav_Poly, len(st.polys), runtime.default_allocator())
				copy(dt.polys[:], st.polys[:])
			}
			if len(st.base_verts) > 0 {
				dt.base_verts = make([dynamic][3]f32, len(st.base_verts), runtime.default_allocator())
				copy(dt.base_verts[:], st.base_verts[:])
			} else if len(st.verts) > 0 {
				dt.base_verts = make([dynamic][3]f32, len(st.verts), runtime.default_allocator())
				copy(dt.base_verts[:], st.verts[:])
			}
			if len(st.base_polys) > 0 {
				dt.base_polys = make([dynamic]rc.Nav_Poly, len(st.base_polys), runtime.default_allocator())
				copy(dt.base_polys[:], st.base_polys[:])
			} else if len(st.polys) > 0 {
				dt.base_polys = make([dynamic]rc.Nav_Poly, len(st.polys), runtime.default_allocator())
				copy(dt.base_polys[:], st.polys[:])
			}
			if len(st.cut_intra_portals) > 0 {
				dt.cut_intra_portals = make([dynamic]rc.Nav_Portal, len(st.cut_intra_portals), runtime.default_allocator())
				copy(dt.cut_intra_portals[:], st.cut_intra_portals[:])
			}
			if len(st.portals) > 0 {
				dt.portals = make([dynamic]rc.Nav_Portal, len(st.portals), runtime.default_allocator())
				copy(dt.portals[:], st.portals[:])
			}
			if len(st.poly_portal_start) > 0 {
				dt.poly_portal_start = make([dynamic]i32, len(st.poly_portal_start), runtime.default_allocator())
				copy(dt.poly_portal_start[:], st.poly_portal_start[:])
			}
			if len(st.poly_portal_count) > 0 {
				dt.poly_portal_count = make([dynamic]i32, len(st.poly_portal_count), runtime.default_allocator())
				copy(dt.poly_portal_count[:], st.poly_portal_count[:])
			}
		}
	}
	if len(src.off_mesh_links) > 0 {
		dst.off_mesh_links = make([dynamic]rc.Off_Mesh_Connection, len(src.off_mesh_links), runtime.default_allocator())
		copy(dst.off_mesh_links[:], src.off_mesh_links[:])
	}
}

nav_graph_asset_from_recast :: proc(nm: ^rc.Nav_Mesh) -> (a: Nav_Graph_Asset) {
	type_reset_Nav_Graph_Asset(&a)
	if nm == nil do return a
	a.kind = .Recast
	a.plane = .XZ_3D
	_clone_nav_mesh(nm, &a.recast_mesh)
	return a
}

nav_graph_asset_to_recast :: proc(a: ^Nav_Graph_Asset, nm: ^rc.Nav_Mesh) -> bool {
	if a == nil || nm == nil || a.kind != .Recast do return false
	if len(a.recast_mesh.tiles) == 0 do return false
	_clone_nav_mesh(&a.recast_mesh, nm)
	return true
}

nav_graph_asset_save_recast_file :: proc(path: string, nm: ^rc.Nav_Mesh) -> bool {
	if path == "" || nm == nil do return false
	a := nav_graph_asset_from_recast(nm)
	defer type_cleanup_Nav_Graph_Asset(&a)
	if !ser.save_to_file(path, a) {
		log.warningf("[Navigation] Failed to write Recast NavGraph asset to %s", path)
		return false
	}
	return true
}

nav_graph_asset_load_recast_file :: proc(path: string, nm: ^rc.Nav_Mesh) -> bool {
	if path == "" || nm == nil do return false
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return false
	a, ok := engine.asset_parse_as(data, Nav_Graph_Asset)
	if !ok do return false
	defer type_cleanup_Nav_Graph_Asset(&a)
	return nav_graph_asset_to_recast(&a, nm)
}

@(private = "file")
_clone_point_graph :: proc(src, dst: ^Point_Graph) {
	point_graph_destroy(dst)
	if src == nil do return
	dst.max_distance = src.max_distance
	if len(src.nodes) > 0 {
		dst.nodes = make([dynamic]Point_Node, len(src.nodes), runtime.default_allocator())
		for &sn, i in src.nodes {
			dst.nodes[i] = Point_Node{
				position = sn.position,
				walkable = sn.walkable,
				tag      = sn.tag,
			}
			if len(sn.edges) > 0 {
				dst.nodes[i].edges = make([dynamic]Point_Edge, len(sn.edges), runtime.default_allocator())
				copy(dst.nodes[i].edges[:], sn.edges[:])
			}
		}
	}
}

nav_graph_asset_from_point :: proc(pg: ^Point_Graph) -> (a: Nav_Graph_Asset) {
	type_reset_Nav_Graph_Asset(&a)
	if pg == nil do return a
	a.kind = .Point
	a.plane = .XZ_3D
	_clone_point_graph(pg, &a.point_graph)
	return a
}

nav_graph_asset_to_point :: proc(a: ^Nav_Graph_Asset, pg: ^Point_Graph) -> bool {
	if a == nil || pg == nil || a.kind != .Point do return false
	_clone_point_graph(&a.point_graph, pg)
	return true
}

nav_graph_asset_save_point_file :: proc(path: string, pg: ^Point_Graph) -> bool {
	if path == "" || pg == nil do return false
	a := nav_graph_asset_from_point(pg)
	defer type_cleanup_Nav_Graph_Asset(&a)
	if !ser.save_to_file(path, a) {
		log.warningf("[Navigation] Failed to write Point NavGraph asset to %s", path)
		return false
	}
	return true
}

nav_graph_asset_load_point_file :: proc(path: string, pg: ^Point_Graph) -> bool {
	if path == "" || pg == nil do return false
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return false
	a, ok := engine.asset_parse_as(data, Nav_Graph_Asset)
	if !ok do return false
	defer type_cleanup_Nav_Graph_Asset(&a)
	return nav_graph_asset_to_point(&a, pg)
}
