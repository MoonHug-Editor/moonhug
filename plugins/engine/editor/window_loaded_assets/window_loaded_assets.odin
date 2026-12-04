package window_loaded_assets

// The Loaded Assets window: the asset manager's table (moonhug:libs/assets,
// asset_manager.odin) while the editor runs and while a game plays. One row
// per loaded asset file: its name, type, size, count and the files that name
// it. A freed asset leaves the list on the next frame.
//
// - A click pings the asset in the Project window, a double click selects it.
// - The search matches the name and the type.
// - The headers sort, by size first.
// - The tooltip of a count lists the files that name the asset. The rest of
//   its count are holds: a level's load, a spawned instance, code.

import "core:encoding/uuid"
import "core:fmt"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import im "moonhug:external/odin-imgui"
import core "moonhug:libs/core"
import engine "moonhug:packages/engine"
import wnd "moonhug:editor/window"

@(private = "file")
_State :: struct {
	search:    [128]u8,
	sort_col:  i32,
	sort_desc: bool,
}

@(private = "file")
_Row :: struct {
	using asset: engine.Loaded_Asset,
	name:        string,
}

@(private = "file")
_Col :: enum i32 {
	Name,
	Type,
	Size,
	Count,
	Entries,
}

@(private = "file")
_cstr :: proc(format: string, args: ..any) -> cstring {
	return strings.clone_to_cstring(fmt.tprintf(format, ..args), context.temp_allocator)
}

// "12.4 MB", "830 KB", "512 B".
@(private = "file")
_size :: proc(bytes: int) -> string {
	switch {
	case bytes >= 1024 * 1024: return fmt.tprintf("%.1f MB", f64(bytes) / (1024 * 1024))
	case bytes >= 1024:        return fmt.tprintf("%.0f KB", f64(bytes) / 1024)
	case bytes > 0:            return fmt.tprintf("%d B", bytes)
	}
	return "-"
}

// The file name of the asset, or its guid when the asset database does not
// know it.
@(private = "file")
_name :: proc(guid: core.Asset_GUID) -> string {
	if path, ok := engine.asset_db_get_path(uuid.Identifier(guid)); ok do return filepath.base(path)
	return uuid.to_string(uuid.Identifier(guid), context.temp_allocator)
}

@(editor_window={id="loaded_assets", title="Loaded Assets", icon="STACKS", width=760, height=420})
loaded_assets_window_draw :: proc(w: ^wnd.Window) {
	st := wnd.state(w, _State{sort_col = i32(_Col.Size), sort_desc = true})

	loaded := engine.assets_loaded()
	query := strings.to_lower(string(cstring(&st.search[0])), context.temp_allocator)
	rows := make([dynamic]_Row, 0, len(loaded), context.temp_allocator)
	total := 0
	for a in loaded {
		r := _Row{asset = a, name = _name(a.guid)}
		total += a.bytes
		if query != "" && !strings.contains(strings.to_lower(r.name, context.temp_allocator), query) && !strings.contains(r.type, query) do continue
		append(&rows, r)
	}

	im.TextUnformatted(_cstr("%d files, %s", len(loaded), _size(total)))
	im.SameLine()
	im.SetNextItemWidth(220)
	im.InputTextWithHint("##search", "Search name or type", cstring(&st.search[0]), len(st.search))
	if engine.assets_counted() {
		im.SameLine()
		im.TextDisabled("counting and freeing")
	}
	im.Separator()
	if len(rows) == 0 {
		im.TextDisabled("No asset is loaded." if len(loaded) == 0 else "No loaded asset matches the search.")
		return
	}

	flags := im.TableFlags_BordersInnerH | im.TableFlags_RowBg | im.TableFlags_SizingStretchProp | im.TableFlags_ScrollY | im.TableFlags_Sortable
	if !im.BeginTable("##loaded_assets", 5, flags) do return
	defer im.EndTable()
	im.TableSetupScrollFreeze(0, 1)
	im.TableSetupColumn("Name", {}, 5)
	im.TableSetupColumn("Type", {}, 1.2)
	im.TableSetupColumn("Size", {.DefaultSort, .PreferSortDescending}, 1.5)
	im.TableSetupColumn("Count", {.PreferSortDescending}, 1)
	im.TableSetupColumn("Entries", {.PreferSortDescending}, 1)
	im.TableHeadersRow()
	if specs := im.TableGetSortSpecs(); specs != nil && specs.SpecsCount > 0 {
		st.sort_col = i32(specs.Specs.ColumnIndex)
		st.sort_desc = specs.Specs.SortDirection == .Descending
		specs.SpecsDirty = false
	}
	_sort(rows[:], _Col(st.sort_col), st.sort_desc)

	for r in rows {
		im.TableNextRow()
		im.TableNextColumn()
		if im.Selectable(_cstr("%s##%v", r.name, r.guid), false, {.SpanAllColumns, .AllowDoubleClick}) {
			if im.IsMouseDoubleClicked(.Left) {
				core.inspector_request_select_asset(r.guid)
			} else {
				core.inspector_request_ping_asset(r.guid)
			}
		}
		im.TableNextColumn()
		im.TextUnformatted(_cstr("%s", r.type if r.type != "" else "-"))
		im.TableNextColumn()
		im.TextUnformatted(_cstr("%s", _size(r.bytes)))
		im.TableNextColumn()
		im.TextUnformatted(_cstr("%d", r.count))
		if im.IsItemHovered() do _count_tooltip(r)
		im.TableNextColumn()
		im.TextUnformatted(_cstr("%d", r.entries))
	}
}

// Who keeps the asset loaded: the files that name it, then the holds.
@(private = "file")
_count_tooltip :: proc(r: _Row) {
	by := engine.asset_named_by(r.guid)
	if !im.BeginTooltip() do return
	defer im.EndTooltip()
	if r.count == 0 {
		im.TextUnformatted("No count: loaded on first use, or left at 0 outside a game.")
		return
	}
	for g in by do im.TextUnformatted(_cstr("Named by %s", _name(g)))
	if holds := r.count - len(by); holds > 0 {
		im.TextUnformatted(_cstr("%d %s: a level's load, a spawned instance or code", holds, "hold" if holds == 1 else "holds"))
	}
}

@(private = "file")
_sort :: proc(rows: []_Row, col: _Col, desc: bool) {
	less :: proc(a, b: _Row, col: _Col) -> bool {
		switch col {
		case .Name:    return a.name < b.name
		case .Type:    return a.type < b.type || (a.type == b.type && a.name < b.name)
		case .Size:    return a.bytes < b.bytes
		case .Count:   return a.count < b.count
		case .Entries: return a.entries < b.entries
		}
		return false
	}
	context.user_index = int(col) | (1 << 8 if desc else 0)
	slice.cold_sort_by(rows, proc(a, b: _Row) -> bool {
		col := _Col(context.user_index & 0xff)
		if context.user_index & (1 << 8) != 0 do return less(b, a, col)
		return less(a, b, col)
	})
}

@(menu_item={path="Window/General/Loaded Assets", help="Opens the list of loaded assets with their size and count, which a game frees at count 0"})
loaded_assets_window_open :: proc() {
	wnd.open("loaded_assets")
}
