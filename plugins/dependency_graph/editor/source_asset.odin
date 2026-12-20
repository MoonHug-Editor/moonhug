package dependency_graph_editor

// Asset Reference Viewer source (Unreal Reference Viewer style):
// - Forward (Uses) for the selected asset is scanned on demand from that 1 file (< 0.2 ms)
// - Full forward/reverse (Used by) index runs on a background thread so large
//   projects never stall the editor UI.

import "base:runtime"
import "core:encoding/uuid"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"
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

// Resolves a path from `assets.asset_db.guid_to_path` to an existing disk path.
// `guid_to_path` usually stores project-relative paths (e.g. "packages/..."),
// so check `rel_path` directly before prepending `root`. Temp.
@(private = "file")
_resolve_asset_disk_path :: proc(root, rel_path: string) -> string {
	if os.exists(rel_path) do return rel_path
	if root != "" && !filepath.is_abs(rel_path) {
		joined, _ := filepath.join({root, rel_path}, context.temp_allocator)
		if os.exists(joined) do return joined
	}
	return rel_path
}

// --- Background async scanner ---

@(private = "file")
_Scan_Item :: struct {
	guid: core.Asset_GUID,
	path: string, // owned
}

@(private = "file")
_Async_Scan :: struct {
	mutex:    sync.Mutex,
	running:  bool,
	done:     bool,
	th:       ^thread.Thread,
	items:    [dynamic]_Scan_Item,
	known:    map[core.Asset_GUID]bool,
	result:   Asset_Ref_Index,
}

@(private = "file")
_async_scan: _Async_Scan

asset_ref_index_scanning :: proc() -> bool {
	return _async_scan.running
}

// Snapshots AssetDB paths on the main thread and scans files on a worker thread.
asset_ref_index_start_async :: proc() {
	if _async_scan.running do return
	alloc := runtime.default_allocator()
	context.allocator = alloc

	clear(&_async_scan.items)
	delete(_async_scan.known)
	_async_scan.known = make(map[core.Asset_GUID]bool, len(assets.asset_db.guid_to_path), alloc)

	root := assets.asset_db.root_path
	for guid, rel_path in assets.asset_db.guid_to_path {
		g := core.Asset_GUID(guid)
		_async_scan.known[g] = true
		if !_is_scannable_asset_ext(rel_path) do continue
		disk := _resolve_asset_disk_path(root, rel_path)
		append(&_async_scan.items, _Scan_Item{
			guid = g,
			path = strings.clone(disk, alloc),
		})
	}

	_async_scan.running = true
	_async_scan.done = false
	_async_scan.th = thread.create(proc(th: ^thread.Thread) {
		alloc := runtime.default_allocator()
		res: Asset_Ref_Index
		res.forward = make(map[core.Asset_GUID][dynamic]core.Asset_GUID, 64, alloc)
		res.reverse = make(map[core.Asset_GUID][dynamic]core.Asset_GUID, 64, alloc)
		res.known = make(map[core.Asset_GUID]bool, len(_async_scan.known), alloc)
		for g, _ in _async_scan.known do res.known[g] = true

		found := make([dynamic]uuid.Identifier, context.temp_allocator)
		for item in _async_scan.items {
			data, err := os.read_entire_file(item.path, context.temp_allocator)
			if err != nil do continue
			clear(&found)
			extract_uuids_from_text(string(data), &found)
			for ref_id in found {
				ref_g := core.Asset_GUID(ref_id)
				if ref_g == item.guid do continue
				if !(ref_g in res.known) {
					if _, is_type := core.get_typeid_by_guid_ok(ref_id); is_type do continue
				}
				if !(item.guid in res.forward) do res.forward[item.guid] = make([dynamic]core.Asset_GUID, alloc)
				append(&res.forward[item.guid], ref_g)

				if !(ref_g in res.reverse) do res.reverse[ref_g] = make([dynamic]core.Asset_GUID, alloc)
				append(&res.reverse[ref_g], item.guid)
			}
			free_all(context.temp_allocator)
		}
		res.built = true

		sync.mutex_lock(&_async_scan.mutex)
		_async_scan.result = res
		_async_scan.done = true
		sync.mutex_unlock(&_async_scan.mutex)
	})
	thread.start(_async_scan.th)
}

// Polls the background scan on the main thread. Returns true when a newly
// completed index was swapped into `idx`.
asset_ref_index_poll :: proc(idx: ^Asset_Ref_Index, allocator := context.allocator) -> bool {
	if !_async_scan.running do return false
	finished := false
	res: Asset_Ref_Index
	{
		sync.mutex_lock(&_async_scan.mutex)
		if _async_scan.done {
			finished = true
			res = _async_scan.result
			_async_scan.result = {}
			_async_scan.done = false
		}
		sync.mutex_unlock(&_async_scan.mutex)
	}
	if !finished do return false

	if _async_scan.th != nil {
		thread.join(_async_scan.th)
		thread.destroy(_async_scan.th)
		_async_scan.th = nil
	}
	for item in _async_scan.items do delete(item.path, runtime.default_allocator())
	clear(&_async_scan.items)
	delete(_async_scan.known)
	_async_scan.known = nil
	_async_scan.running = false

	asset_ref_index_destroy(idx, allocator)
	idx^ = res
	return true
}

// Fast single-file forward scan so selecting an asset shows its Uses
// immediately without waiting for the background reverse scan. Temp.
@(private = "file")
_scan_single_asset_forward :: proc(guid: core.Asset_GUID) -> []core.Asset_GUID {
	rel_path, ok := assets.asset_db_get_path(uuid.Identifier(guid))
	if !ok || !_is_scannable_asset_ext(rel_path) do return nil
	disk := _resolve_asset_disk_path(assets.asset_db.root_path, rel_path)
	data, err := os.read_entire_file(disk, context.temp_allocator)
	if err != nil do return nil
	found := make([dynamic]uuid.Identifier, context.temp_allocator)
	extract_uuids_from_text(string(data), &found)
	out := make([dynamic]core.Asset_GUID, context.temp_allocator)
	for ref_id in found {
		ref_g := core.Asset_GUID(ref_id)
		if ref_g == guid do continue
		if _, known := assets.asset_db_get_path(ref_id); !known {
			if _, is_type := core.get_typeid_by_guid_ok(ref_id); is_type do continue
		}
		append(&out, ref_g)
	}
	return out[:]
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
	minimal := true,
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

	center := add_asset_node(&g, target_guid, 0, true, allocator)
	g.center_idx = center
	node_of[target_guid] = center

	// If the background index isn't ready yet, still show immediate 1-hop Uses
	// from scanning the selected file alone (< 0.2 ms).
	if !idx.built {
		for ref_g in _scan_single_asset_forward(target_guid) {
			if ref_g in node_of do continue
			ni := add_asset_node(&g, ref_g, 1, false, allocator)
			node_of[ref_g] = ni
			ek := Edge_Kind.Missing if g.nodes[ni].missing else Edge_Kind.Asset
			why := fmt.tprintf("%s references %s", g.nodes[center].title, g.nodes[ni].title)
			graph_add_edge(&g, center, ni, ek, "missing" if g.nodes[ni].missing else "ref", why, allocator)
		}
		graph_layout(&g)
		return
	}

	// Forward BFS: Uses (+1 .. +depth_cap)
	{
		queue := make([dynamic]struct{ g: core.Asset_GUID, d: int }, context.temp_allocator)
		append(&queue, {target_guid, 0})
		for qi := 0; qi < len(queue); qi += 1 {
			cur := queue[qi]
			if cur.d >= depth_cap do continue
			for ref_g in idx.forward[cur.g] {
				if ref_g in node_of do continue
				ni := add_asset_node(&g, ref_g, cur.d + 1, false, allocator)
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
				ni := add_asset_node(&g, user_g, -(cur.d + 1), false, allocator)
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

	graph_mark_redundant_edges(&g)
	graph_layout(&g)
	if minimal do graph_apply_filters(&g, 0, true, false, true)
	return
}
