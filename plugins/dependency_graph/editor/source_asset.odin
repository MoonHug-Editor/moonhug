package dependency_graph_editor

// Asset Reference Viewer source (Unreal Reference Viewer style):
// Lazily scans text assets in `assets.asset_db` for referenced asset GUIDs,
// building forward (Uses) and reverse (Used by) maps plus missing-ref detection.

import "base:runtime"
import "core:encoding/uuid"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "moonhug:libs/assets"
import "moonhug:libs/core"

Asset_Ref_Index :: struct {
	built:   bool,
	forward: map[core.Asset_GUID][dynamic]core.Asset_GUID, // asset -> referenced assets (including missing)
	reverse: map[core.Asset_GUID][dynamic]core.Asset_GUID, // asset -> assets referencing it
	known:   map[core.Asset_GUID]bool,                     // assets present in asset_db
}

asset_ref_index_destroy :: proc(idx: ^Asset_Ref_Index, allocator := context.allocator) {
	context.allocator = allocator
	for _, list in idx.forward do delete(list)
	delete(idx.forward)
	for _, list in idx.reverse do delete(list)
	delete(idx.reverse)
	delete(idx.known)
	idx^ = {}
}

// Extracts unique UUIDs from `src` (jumping between '-' positions). Temp.
extract_uuids_from_text :: proc(src: string, out: ^[dynamic]uuid.Identifier) {
	is_hex :: #force_inline proc(c: u8) -> bool {
		return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
	}
	seen := make(map[uuid.Identifier]bool, context.temp_allocator)
	UUID_LEN :: 36
	pos := 0
	for pos + UUID_LEN <= len(src) {
		rel := strings.index_byte(src[pos:], '-')
		if rel < 0 do break
		dash := pos + rel
		start := dash - 8
		if start < pos || start + UUID_LEN > len(src) {
			pos = dash + 1
			continue
		}
		if src[start + 13] != '-' || src[start + 18] != '-' || src[start + 23] != '-' {
			pos = dash + 1
			continue
		}
		if (start > 0 && is_hex(src[start - 1])) || (start + UUID_LEN < len(src) && is_hex(src[start + UUID_LEN])) {
			pos = dash + 1
			continue
		}
		ok := true
		for k in 0 ..< UUID_LEN {
			if k == 8 || k == 13 || k == 18 || k == 23 do continue
			if !is_hex(src[start + k]) {
				ok = false
				break
			}
		}
		if ok {
			if id, err := uuid.read(src[start:start + UUID_LEN]); err == nil && id != {} && !(id in seen) {
				seen[id] = true
				append(out, id)
			}
			pos = start + UUID_LEN
		} else {
			pos = dash + 1
		}
	}
}

@(private = "file")
_is_scannable_asset_ext :: proc(path: string) -> bool {
	ext := strings.to_lower(filepath.ext(path), context.temp_allocator)
	switch ext {
	case ".scene", ".mat", ".asset", ".buildprofile", ".shadergraph", ".anim", ".mixer",
	     ".timeline", ".inputactions", ".blackboard", ".renderpipeline", ".json", ".prefab",
	     ".layers", ".profile", ".settings":
		return true
	}
	return false
}

// Rebuilds the forward/reverse asset reference index from `assets.asset_db`.
asset_ref_index_rebuild :: proc(idx: ^Asset_Ref_Index, allocator := context.allocator) {
	asset_ref_index_destroy(idx, allocator)
	context.allocator = allocator
	idx.forward = make(map[core.Asset_GUID][dynamic]core.Asset_GUID)
	idx.reverse = make(map[core.Asset_GUID][dynamic]core.Asset_GUID)
	idx.known = make(map[core.Asset_GUID]bool)

	for guid, _ in assets.asset_db.guid_to_path {
		idx.known[core.Asset_GUID(guid)] = true
	}

	// Collect type GUIDs so we don't flag component/struct __type_guid values as
	// "missing assets".
	is_type_guid :: proc(id: uuid.Identifier) -> bool {
		_, ok := core.get_typeid_by_guid_ok(id)
		return ok
	}

	root := assets.asset_db.root_path
	found := make([dynamic]uuid.Identifier, context.temp_allocator)
	for guid, rel_path in assets.asset_db.guid_to_path {
		if !_is_scannable_asset_ext(rel_path) do continue
		full := rel_path
		if root != "" && !filepath.is_abs(rel_path) {
			full, _ = filepath.join({root, rel_path}, context.temp_allocator)
		}
		data, err := os.read_entire_file(full, context.temp_allocator)
		if err != nil do continue

		clear(&found)
		extract_uuids_from_text(string(data), &found)
		src_g := core.Asset_GUID(guid)
		for ref_id in found {
			ref_g := core.Asset_GUID(ref_id)
			if ref_g == src_g do continue
			// Skip registered type GUIDs (e.g. __type / __type_guid) — only keep
			// known asset GUIDs or unresolved non-type GUIDs (missing asset refs).
			if !(ref_g in idx.known) && is_type_guid(ref_id) do continue

			if !(src_g in idx.forward) do idx.forward[src_g] = make([dynamic]core.Asset_GUID)
			append(&idx.forward[src_g], ref_g)

			if !(ref_g in idx.reverse) do idx.reverse[ref_g] = make([dynamic]core.Asset_GUID)
			append(&idx.reverse[ref_g], src_g)
		}
	}
	idx.built = true
}

// Sorted list of all asset paths currently in AssetDB. Temp.
list_all_assets :: proc() -> []string {
	out := make([dynamic]string, context.temp_allocator)
	for path, _ in assets.asset_db.path_to_guid {
		append(&out, path)
	}
	slice.sort(out[:])
	return out[:]
}

// Builds a focused Asset Reference graph centered on `target_guid`.
build_asset_graph :: proc(
	idx: ^Asset_Ref_Index,
	target_guid: core.Asset_GUID,
	max_depth: int,
	allocator := context.allocator,
) -> (g: Dep_Graph) {
	context.allocator = allocator
	g.center_idx = -1
	if target_guid == {} do return

	depth_cap := clamp(max_depth, 1, 5)
	target_path, has_path := assets.asset_db_get_path(uuid.Identifier(target_guid))
	target_title := filepath.base(target_path) if has_path else "Missing Asset"
	g.title = strings.clone(target_title)
	g.subtitle = strings.clone(target_path if has_path else uuid.to_string(uuid.Identifier(target_guid), context.temp_allocator))

	node_of := make(map[core.Asset_GUID]int, context.temp_allocator)
	add_asset_node :: proc(
		g: ^Dep_Graph,
		idx: ^Asset_Ref_Index,
		guid: core.Asset_GUID,
		layer: int,
		is_center: bool,
		allocator: runtime.Allocator,
	) -> int {
		path, ok := assets.asset_db_get_path(uuid.Identifier(guid))
		missing := !ok
		title := filepath.base(path) if ok else "Missing Asset"
		sub := path if ok else uuid.to_string(uuid.Identifier(guid), context.temp_allocator)
		col := COL_MISSING if missing else (COL_CENTER if is_center else (COL_USED_BY if layer < 0 else COL_ASSET))
		kind := "missing" if missing else "asset"
		id_str := path if ok else sub
		ni := graph_add_node(g, id_str, title, sub, kind, layer, col, allocator)
		g.nodes[ni].asset_guid = guid
		g.nodes[ni].missing = missing
		if missing {
			short_id := sub[:min(len(sub), 13)]
			graph_node_add_row(g, ni, "guid", fmt.tprintf("%s...", short_id), allocator)
		} else {
			ext := filepath.ext(path)
			if ext != "" do graph_node_add_row(g, ni, "type", ext, allocator)
			pkg := plugin_of_report_path(path)
			if pkg != "" do graph_node_add_row(g, ni, "pkg", pkg, allocator)
		}
		return ni
	}

	center := add_asset_node(&g, idx, target_guid, 0, true, allocator)
	g.center_idx = center
	node_of[target_guid] = center

	// Forward BFS: Uses (+1 .. +depth_cap)
	{
		queue := make([dynamic]struct{ g: core.Asset_GUID, d: int }, context.temp_allocator)
		append(&queue, {target_guid, 0})
		for qi := 0; qi < len(queue); qi += 1 {
			cur := queue[qi]
			if cur.d >= depth_cap do continue
			for ref_g in idx.forward[cur.g] {
				if ref_g in node_of do continue
				ni := add_asset_node(&g, idx, ref_g, cur.d + 1, false, allocator)
				node_of[ref_g] = ni
				append(&queue, {ref_g, cur.d + 1})
			}
		}
	}

	// Reverse BFS: Used by (-1 .. -depth_cap)
	{
		queue := make([dynamic]struct{ g: core.Asset_GUID, d: int }, context.temp_allocator)
		append(&queue, {target_guid, 0})
		for qi := 0; qi < len(queue); qi += 1 {
			cur := queue[qi]
			if cur.d >= depth_cap do continue
			for user_g in idx.reverse[cur.g] {
				if user_g in node_of do continue
				ni := add_asset_node(&g, idx, user_g, -(cur.d + 1), false, allocator)
				node_of[user_g] = ni
				append(&queue, {user_g, cur.d + 1})
			}
		}
	}

	// Wire edges between included asset nodes.
	for src_g, refs in idx.forward {
		fi, fhas := node_of[src_g]
		if !fhas do continue
		for ref_g in refs {
			ti, thas := node_of[ref_g]
			if !thas do continue
			missing := g.nodes[ti].missing
			ek := Edge_Kind.Missing if missing else Edge_Kind.Asset
			why := fmt.tprintf("%s references %s", g.nodes[fi].title, g.nodes[ti].title)
			graph_add_edge(&g, fi, ti, ek, "missing" if missing else "ref", why, allocator)
		}
	}

	graph_layout(&g)
	return
}
