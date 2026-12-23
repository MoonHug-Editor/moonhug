package navigation_recast

// Pure-Odin 3D Tiled Recast NavMesh core types and configuration.
//
// Pipeline:
//   Triangles -> Heightfield (raster) -> Compact_Heightfield (compact)
//   -> Regions (region) -> Contour_Set (contour) -> Poly_Mesh (polymesh)
//   -> Tiled Nav_Mesh (navmesh) -> A* + Funnel Queries (query).

POLY_MAX_VERTS  :: 6
NULL_AREA       :: u8(0)
WALKABLE_AREA   :: u8(63) // default walkable area (tag 0 when mapped to MoonHug nav tags)
NOT_CONNECTED   :: u8(63)
BORDER_REG      :: u16(0x8000)
BORDER_VERTEX   :: u32(0x10000)
AREA_BORDER     :: u32(0x20000)
CONTOUR_REG_MASK :: u32(0xFFFF)
EXT_LINK        :: u16(0x8000)
NULL_NEI        :: u16(0xFFFF)

Triangle :: struct {
	a, b, c: [3]f32,
}

Area_Box :: struct {
	bmin, bmax: [3]f32,
	area:       u8, // NULL_AREA = not walkable; 1..63 = walkable area/tag
}

Off_Mesh_Connection :: struct {
	start:           [3]f32,
	end:             [3]f32,
	radius:          f32,
	cost_multiplier: f32,
	area:            u8,
	kind:            u8,
	arc_height:      f32,
	bidirectional:   bool,
}

Config :: struct {
	bmin:                   [3]f32,
	bmax:                   [3]f32,
	cell_size:              f32, // XZ voxel size (e.g. 0.25 - 0.3)
	cell_height:            f32, // Y voxel size (e.g. 0.2)
	agent_radius:           f32, // world-space clearance radius
	agent_height:           f32, // world-space headroom height
	max_slope_deg:          f32, // maximum walkable slope angle in degrees
	max_climb:              f32, // maximum vertical step height
	tile_size:              i32, // voxels per tile along X and Z (0 = single tile)
	min_region_area:        i32, // minimum cell count for an isolated region
	merge_region_area:      i32, // small regions under this size merge with neighbors
	max_edge_len:           f32, // max contour edge length in world units (0 = unlimited)
	max_simplification_err: f32, // max contour simplification error in voxels
	max_verts_per_poly:     i32, // 3..POLY_MAX_VERTS (default 6)
}

config_default :: proc(bmin, bmax: [3]f32) -> Config {
	return Config{
		bmin                   = bmin,
		bmax                   = bmax,
		cell_size              = 0.2,
		cell_height            = 0.1,
		agent_radius           = 0.4,
		agent_height           = 1.8,
		max_slope_deg          = 45.0,
		max_climb              = 0.4,
		tile_size              = 48,
		min_region_area        = 4,
		merge_region_area      = 16,
		max_edge_len           = 12.0,
		max_simplification_err = 1.3,
		max_verts_per_poly     = POLY_MAX_VERTS,
	}
}

// -----------------------------------------------------------------------------
// Solid Heightfield (per-column linked list of vertical solid spans)
// -----------------------------------------------------------------------------

Span :: struct {
	smin: u16, // lower voxel bound
	smax: u16, // upper voxel bound
	area: u8,  // NULL_AREA or walkable area id (1..63)
	next: i32, // index into Heightfield.spans, or -1
}

Heightfield :: struct {
	width:       i32,
	height:      i32, // Z dimension in voxels
	bmin, bmax:  [3]f32,
	cs, ch:      f32,
	columns:     [dynamic]i32,  // head index per (x + z*width), -1 if empty
	spans:       [dynamic]Span, // pool of spans
}

heightfield_destroy :: proc(hf: ^Heightfield) {
	if hf == nil do return
	delete(hf.columns)
	delete(hf.spans)
	hf^ = {}
}

// -----------------------------------------------------------------------------
// Compact Heightfield (open air spaces above walkable solid spans)
// -----------------------------------------------------------------------------

Compact_Cell :: struct {
	index: i32, // first span index in Compact_Heightfield.spans
	count: i32, // number of open spans in this column
}

Compact_Span :: struct {
	y:     u16, // floor height in voxels
	h:     u16, // ceiling clearance in voxels (0xFFFF = open sky)
	reg:   u16, // region id
	con:   u32, // 4x6-bit packed neighbor layer indices (NOT_CONNECTED = 63)
}

Compact_Heightfield :: struct {
	width:           i32,
	height:          i32,
	bmin, bmax:      [3]f32,
	cs, ch:          f32,
	walkable_height: i32,
	walkable_climb:  i32,
	border_size:     i32,
	max_distance:    u16,
	max_regions:     u16,
	cells:           [dynamic]Compact_Cell,
	spans:           [dynamic]Compact_Span,
	areas:           [dynamic]u8,
	dist:            [dynamic]u16,
}

compact_heightfield_destroy :: proc(chf: ^Compact_Heightfield) {
	if chf == nil do return
	delete(chf.cells)
	delete(chf.spans)
	delete(chf.areas)
	delete(chf.dist)
	chf^ = {}
}

compact_set_con :: proc(s: ^Compact_Span, dir: int, i: int) {
	shift := u32(dir) * 6
	s.con = (s.con & ~(u32(0x3F) << shift)) | ((u32(i) & 0x3F) << shift)
}

compact_get_con :: proc(s: Compact_Span, dir: int) -> int {
	shift := u32(dir) * 6
	return int((s.con >> shift) & 0x3F)
}

// 4-neighbor directions (matching Recast convention: -X, +Z, +X, -Z).
@(rodata)
DIR_OFFSET_X := [4]i32{-1, 0, 1, 0}
@(rodata)
DIR_OFFSET_Z := [4]i32{0, 1, 0, -1}

// -----------------------------------------------------------------------------
// Contours
// -----------------------------------------------------------------------------

Contour_Vert :: struct {
	x, y, z: i32, // voxel coordinates
	reg:     u32, // neighbor region / border flags
}

Contour :: struct {
	verts: [dynamic]Contour_Vert,
	reg:   u16,
	area:  u8,
}

Contour_Set :: struct {
	conts:       [dynamic]Contour,
	bmin, bmax:  [3]f32,
	cs, ch:      f32,
	width:       i32,
	height:      i32,
	border_size: i32,
}

contour_set_destroy :: proc(cset: ^Contour_Set) {
	if cset == nil do return
	for &c in cset.conts {
		delete(c.verts)
	}
	delete(cset.conts)
	cset^ = {}
}

// -----------------------------------------------------------------------------
// Convex Polygon Mesh (per-tile intermediate)
// -----------------------------------------------------------------------------

Poly_Mesh :: struct {
	verts:      [dynamic][3]u16, // quantized voxel vertices
	polys:      [dynamic]u16,    // nvp*2 per poly: [v0..v_{nvp-1}, nei0..nei_{nvp-1}]
	regs:       [dynamic]u16,
	areas:      [dynamic]u8,
	npolys:     int,
	nvp:        int,
	bmin, bmax: [3]f32,
	cs, ch:     f32,
	border_size: i32,
}

poly_mesh_destroy :: proc(pm: ^Poly_Mesh) {
	if pm == nil do return
	delete(pm.verts)
	delete(pm.polys)
	delete(pm.regs)
	delete(pm.areas)
	pm^ = {}
}

// -----------------------------------------------------------------------------
// Runtime Tiled NavMesh
// -----------------------------------------------------------------------------

Poly_Ref :: struct {
	tile: i32,
	poly: i32,
}

POLY_REF_INVALID :: Poly_Ref{tile = -1, poly = -1}

Nav_Portal :: struct {
	target:          Poly_Ref,
	edge:            u8,    // local polygon edge index (0..vert_count-1) or 255 for off-mesh link
	is_off_mesh:     bool,
	link_kind:       u8,
	arc_height:      f32,
	cost_multiplier: f32,
	area:            u8,
	start_pos:       [3]f32, // for off-mesh links
	end_pos:         [3]f32, // for off-mesh links
}

Nav_Poly :: struct {
	verts:      [POLY_MAX_VERTS]u16,
	neis:       [POLY_MAX_VERTS]u16, // intra-tile neighbor poly index, or NULL_NEI
	vert_count: u8,
	area:       u8, // 0..31 navigation tag (mapped from Recast area)
	center:     [3]f32,
	bmin, bmax: [3]f32,
}

Nav_Tile :: struct {
	tx, tz:     i32,
	bmin, bmax: [3]f32,
	input_hash: u64,
	verts:             [dynamic][3]f32,
	polys:             [dynamic]Nav_Poly,
	// Uncut base snapshot for fast real-time 2D polygon Navmesh Cutting (no re-voxelization).
	base_verts:        [dynamic][3]f32,
	base_polys:        [dynamic]Nav_Poly,
	cut_intra_portals: [dynamic]Nav_Portal,
	// Cross-tile, T-junction & off-mesh portals indexed by poly index.
	portals:           [dynamic]Nav_Portal,
	poly_portal_start: [dynamic]i32,
	poly_portal_count: [dynamic]i32,
}

Nav_Mesh :: struct {
	cfg:              Config,
	origin:           [3]f32,
	tile_width:       f32,
	tile_height:      f32,
	tiles_x:          i32,
	tiles_z:          i32,
	tiles:            [dynamic]Nav_Tile,
	off_mesh_links:   [dynamic]Off_Mesh_Connection,
}

nav_tile_destroy :: proc(tile: ^Nav_Tile) {
	if tile == nil do return
	delete(tile.verts)
	delete(tile.polys)
	delete(tile.base_verts)
	delete(tile.base_polys)
	delete(tile.cut_intra_portals)
	delete(tile.portals)
	delete(tile.poly_portal_start)
	delete(tile.poly_portal_count)
	tile^ = {}
}

nav_mesh_destroy :: proc(nm: ^Nav_Mesh) {
	if nm == nil do return
	for &t in nm.tiles {
		nav_tile_destroy(&t)
	}
	delete(nm.tiles)
	delete(nm.off_mesh_links)
	nm^ = {}
}
