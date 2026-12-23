package inspector

import "base:runtime"
import "core:fmt"
import "core:mem"
import "core:reflect"
import "core:path/filepath"
import "core:encoding/uuid"
import strings "core:strings"
import im "moonhug:external/odin-imgui"
import "moonhug:editor/subassets"
import "moonhug:editor/widgets"
import assets "moonhug:libs/assets"
import core "moonhug:libs/core"
import "moonhug:libs/slots"
import clip "../clipboard"
import undo "moonhug:editor/undo"
import "moonhug:editor/icons"

InspectorMode :: enum {
    Asset,
    ImportSettings,
    Package,
}

// The Project Inspector instance being drawn or routed to, the first one
// otherwise (window_project_inspector.odin).
inspectorData: ^InspectorData = &_primary
inspector_changed: bool

// Set by the inspector loop before invoking a property drawer, so drawers can
// read field-level tags that aren't part of the (ptr, tid, label) signature.
// Currently used by the Ref_Local / Ref pickers to read `ref:"TypeName"`.
current_field_ref_target: string
// `pick:"scene"` / `pick:"project"` limits which picker tabs are assignable
// for core.Ref fields (no tag = both).
current_field_pick_mode: string
// Comma-separated allowed extensions from the field's `ext:"..."` tag; limits
// the Asset_GUID picker + drag-drop to matching files ("" = everything).
current_field_ext_filter: string
// `has:"..."` — the same list grammar as `ref:`, naming components an OBJECT
// must carry to be offered. For a `ref:"Transform"` field this is the filter:
// `ref:` says what is stored, `has:` says which objects qualify. Two tags,
// because one cannot say both without being ambiguous about what to store.
current_field_has_filter: string
// `expand` — an Asset_GUID row (or each element of an array of them) gets a
// foldout that opens the referenced asset's document right under it, edited
// in place with the same undo and live preview the Project Inspector gives
// it (asset_expand.odin). Opt-in per field: a material slot wants it, a mesh
// slot does not. Not `inline`, which flattens a nested struct's rows.
current_field_expand: bool
// Width a row's caller will draw AFTER the value on the same line (an expand
// arrow, an array element's remove button). A drawer that sizes its value to
// the remaining width subtracts this, so trailing buttons eat the field's
// space instead of adding to the row.
current_field_trailing_w: f32

// The tag variables above as one value, so a row drawn outside the generic
// loop (a proxy row for another component's field) publishes the field's
// tags the same way and puts the previous ones back.
Field_Tags :: struct {
    ref, pick, ext, has: string,
    expand: bool,
}

// Publishes `tag`'s picker tags for the drawer about to run. Returns what was
// there, for field_tags_restore.
field_tags_set :: proc(tag: reflect.Struct_Tag) -> (prev: Field_Tags) {
    prev = {current_field_ref_target, current_field_pick_mode, current_field_ext_filter, current_field_has_filter, current_field_expand}
    current_field_ref_target, _ = tag_value(tag, TAG_REF)
    current_field_pick_mode, _ = tag_value(tag, TAG_PICK)
    current_field_ext_filter, _ = tag_value(tag, TAG_EXT)
    current_field_has_filter, _ = tag_value(tag, TAG_HAS)
    current_field_expand = tag_has(tag, TAG_EXPAND)
    return prev
}

field_tags_restore :: proc(prev: Field_Tags) {
    current_field_ref_target = prev.ref
    current_field_pick_mode = prev.pick
    current_field_ext_filter = prev.ext
    current_field_has_filter = prev.has
    current_field_expand = prev.expand
}

InspectorData :: struct {
    mode: InspectorMode,
    filePath: string,
    fileData: any,
    doc: ^Asset_Doc, // .Asset mode: the registry document backing fileData
    statusMessage: string,
    settingsDoc: ^Asset_Doc, // .ImportSettings mode: the asset's import settings document (registry-owned)
    packageName: string, // .Package mode (owned)
    packageAssetCount: int,
    packageManifest: Plugin_Manifest_View, // .Package mode (owned, plugin_manifest.odin)
    // The path the editor last gave this Project Inspector instance to show
    // (project_inspectors_follow), owned. Per instance: a reopened instance
    // starts with none, so it loads what it shows again. `given_set` tells
    // an empty path given apart from none given yet.
    given:     string,
    given_set: bool,
    given_sub: core.Local_ID, // the sub-asset of that path it was given
}


// Asset preview pane: package editor subpackages register a drawer per
// source extension (lowercase, with dot). A matching drawer pins a Preview
// section to the BOTTOM of the Project Inspector, below whatever the mode
// draws (the audio Play/Stop buttons are the reference).
mapAssetPreview: map[string]proc(path: string)

// The selected sub-asset of `path` (0 = none), for Ctx.asset.sub. The editor
// installs it: the project selection lives there.
selected_sub: proc(path: string) -> core.Local_ID

init :: proc() {
    mapAssetPreview = make(map[string]proc(path: string))
    decorator_registry = make(DecoratorsMap)
    decorator_origin_registry = make(map[typeid][]string)
    init_decorators()
    _context_menu_registry = make(map[typeid][dynamic]Context_Menu_Entry)
    init_context_menu_registry()
    inspector_buttons = make(map[typeid][]Inspector_Button)
    _register_inspector_buttons()
    undo.set_asset_apply(asset_doc_apply_json)
    undo.set_asset_doc_lookup(asset_doc_payload_ptr)
    undo.driven_lanes = _undo_driven_lanes
    _registries_ready = true
}

// Set by init. A map compares equal to nil until its first insert, so the
// registration procs check this instead of the maps.
@(private) _registries_ready: bool

shutdown_registries :: proc() {
    multi_shutdown()
    _shutdown_context_menu_registry()
    drawers_reset()
    delete(mapAssetPreview)
    for _, v in decorator_registry {
        delete(v)
    }
    delete(decorator_registry)
    for _, v in decorator_origin_registry {
        delete(v)
    }
    delete(decorator_origin_registry)
    for _, v in inspector_buttons {
        delete(v)
    }
    delete(inspector_buttons)
    decorators_shutdown()
    // The load procs pin the default allocator: the shown file outlives frames.
    _data_free(&_primary)
    asset_docs_shutdown()
}

// Shows the asset at `filepath`, or its sub-asset `sub` when the file's
// sub-assets are documents (sub_asset_docs.odin). False when nothing loads.
load_from_file :: proc(filepath: string, sub: core.Local_ID = 0) -> bool {
    context.allocator = runtime.default_allocator()
    doc := asset_doc_get(filepath, sub)
    if doc != nil {
        delete(inspectorData.filePath)
        inspectorData.filePath = strings.clone(filepath)
        inspectorData.fileData = doc.data
        inspectorData.doc = doc
        inspectorData.settingsDoc = nil
        inspectorData.mode = .Asset
        // No "loaded" status: the file row right below says which asset this
        // is, and the load is logged. A status row here only pushes the path down.
        _set_status("")
        return true
    }
    // A sub-asset that is no document falls back to its file, without a
    // failure shown.
    if sub == 0 do _set_status(fmt.tprintf("Failed to load %s", filepath))
    return false
}

// A file the inspector can NAME but not edit: a scene. It carries no document
// — a scene is edited in the Hierarchy once opened — so the panel shows the
// file row and, keyed off the same path, whatever Preview drawer its extension
// registered. Without this a scene never reaches the inspector at all, and the
// preview registered for `.scene` could never run.
load_file_only :: proc(filepath: string) {
    context.allocator = runtime.default_allocator()
    delete(inspectorData.filePath)
    inspectorData.filePath = strings.clone(filepath)
    inspectorData.fileData = {}
    inspectorData.doc = nil
    inspectorData.settingsDoc = nil
    inspectorData.mode = .Asset
    _set_status("")
}

load_import_settings :: proc(filepath: string) {
    context.allocator = runtime.default_allocator()
    // The shared document (import_settings_docs.odin): unapplied edits survive
    // clicking away and back, and the Sprite Editor edits the same one.
    if doc := import_settings_doc_get(filepath); doc != nil {
        delete(inspectorData.filePath)
        inspectorData.filePath = strings.clone(filepath)
        inspectorData.fileData = {}
        inspectorData.doc = nil
        inspectorData.settingsDoc = doc
        inspectorData.mode = .ImportSettings
        _set_status("")
    } else {
        _set_status(fmt.tprintf("No import settings for %s", filepath))
    }
}

// Package selected in the Project window's Packages section (docs/core/Plugins.md):
// shows the package inspector instead of an asset document.
load_package :: proc(name: string, assets_path: string, asset_count: int) {
    context.allocator = runtime.default_allocator()
    delete(inspectorData.filePath)
    inspectorData.filePath = strings.clone(assets_path)
    delete(inspectorData.packageName)
    inspectorData.packageName = strings.clone(name)
    inspectorData.packageAssetCount = asset_count
    plugin_manifest_free(&inspectorData.packageManifest)
    inspectorData.packageManifest = plugin_manifest_load(name)
    inspectorData.fileData = {}
    inspectorData.doc = nil
    inspectorData.settingsDoc = nil
    inspectorData.mode = .Package
    _set_status("")
}

// Re-reads the shown package's manifest: its dependencies' installed marks
// and its Used by change when a sample is installed or removed.
package_manifest_reload :: proc() {
    if inspectorData.mode != .Package do return
    plugin_manifest_free(&inspectorData.packageManifest)
    inspectorData.packageManifest = plugin_manifest_load(inspectorData.packageName)
}

// Shows nothing ("No file loaded"): the file the inspector showed left the
// project, so there is nothing left to edit or save.
unload :: proc() {
    context.allocator = runtime.default_allocator()
    delete(inspectorData.filePath)
    inspectorData.filePath = ""
    inspectorData.fileData = {}
    inspectorData.doc = nil
    inspectorData.settingsDoc = nil
    delete(inspectorData.packageName)
    inspectorData.packageName = ""
    inspectorData.mode = .Asset
    _set_status("")
}

// The status line's text, owned. It is read on LATER frames than the one that
// set it, so it cannot be temp-allocated: the temp allocator resets at the end
// of the frame, leaving a string whose length is non-zero and whose bytes are
// gone — which drew as a blank row above the file path.
_set_status :: proc(msg: string) {
    delete(inspectorData.statusMessage, runtime.default_allocator())
    inspectorData.statusMessage = msg == "" ? "" : strings.clone(msg, runtime.default_allocator())
}

get_file_path :: proc() -> string {
    return inspectorData.filePath
}

// p_open: the editor's show flag, so the dock tab's X can close the window
// (the menu package imports this one, so the flag is passed in).
// Preview pane's share of the window height, dragged via the splitter
// (the console/history splitter pattern).
_preview_split_ratio: f32 = 0.3

// The Project Inspector's content for the instance `inspectorData` points at.
// The window host draws Begin, End and the tab (window_project_inspector.odin).
_draw_project_inspector :: proc() {
    {
        // A registered preview pins to the window's bottom — the mode content
        // scrolls in a child above it.
        preview := _asset_preview_drawer()
        avail := im.GetContentRegionAvail()
        split_total := avail.y - widgets.SPLITTER_SIZE
        MIN_PANE :: f32(60)
        preview_h, body_h: f32
        if preview != nil {
            preview_h = split_total * _preview_split_ratio
            if preview_h < MIN_PANE do preview_h = MIN_PANE
            if preview_h > split_total - MIN_PANE do preview_h = split_total - MIN_PANE
            body_h = split_total - preview_h
            im.BeginChild("##inspector_body", {0, body_h})
        }
        // The rows are packed (field_row.odin). The preview under them keeps
        // the theme's spacing.
        compact_rows_push()
        switch inspectorData.mode {
        case .Asset:
            _draw_asset_inspector()
        case .ImportSettings:
            _draw_import_settings_inspector()
        case .Package:
            _draw_package_inspector()
        }
        compact_rows_pop()
        if preview != nil {
            im.EndChild()

            if widgets.splitter("##preview_split", false, &body_h, &preview_h, MIN_PANE, MIN_PANE) {
                _preview_split_ratio = preview_h / split_total
            }

            _preview_bar(filepath.base(inspectorData.filePath))
            preview(inspectorData.filePath)
        }
    }
}

// The preview's title bar: one dark row with the asset's name on its left.
// A preview drawer puts its controls on the right of the same row
// (preview_bar_controls), so the picture gets the rest of the pane.
@(private = "file") _preview_bar_min, _preview_bar_max: im.Vec2

@(private = "file")
_preview_bar :: proc(name: string) {
    pos := im.GetCursorScreenPos()
    size := im.Vec2{im.GetContentRegionAvail().x, im.GetFrameHeight()}
    _preview_bar_min, _preview_bar_max = pos, pos + size
    dl := im.GetWindowDrawList()
    im.DrawList_AddRectFilled(dl, pos, pos + size, im.GetColorU32(.TitleBg))
    pad := im.GetStyle().FramePadding
    im.DrawList_PushClipRect(dl, pos, pos + size, true)
    im.DrawList_AddText(dl, pos + pad, im.GetColorU32(.Text), strings.clone_to_cstring(name, context.temp_allocator))
    im.DrawList_PopClipRect(dl)
    im.Dummy(size)
}

// Moves the cursor onto the preview's title bar, `width` from its right
// edge: the controls a preview drawer draws next sit there, on one line, over
// the end of a long name. What the drawer draws after that line starts under
// the bar.
preview_bar_controls :: proc(width: f32) {
    if _preview_bar_max.x <= _preview_bar_min.x do return
    x := max(_preview_bar_max.x - width, _preview_bar_min.x)
    im.DrawList_AddRectFilled(im.GetWindowDrawList(), {x - 6, _preview_bar_min.y}, _preview_bar_max, im.GetColorU32(.TitleBg))
    im.SetCursorScreenPos({x, _preview_bar_min.y})
}

_asset_preview_drawer :: proc() -> proc(path: string) {
    if inspectorData.filePath == "" do return nil
    ext := strings.to_lower(filepath.ext(inspectorData.filePath), context.temp_allocator)
    return mapAssetPreview[ext] or_else nil
}

// The Samples tab, injected by the editor root at startup (the file ops and
// dir cache live there, and this package can't import the editor root): how
// many samples the package has, and their rows.
package_samples_count: proc(pkg_name: string) -> int
package_samples_draw: proc(pkg_name: string)

// Reveal a package in the Project window, injected the same way: select=false
// pings its row, select=true selects it.
package_reveal: proc(pkg_name: string, select: bool)

// Package inspector (docs/core/Plugins.md): shown when a package is selected in
// the Project window's Packages section (left-pane node or right-pane row). A
// header with the package's name, then three tabs: Description, Dependencies
// and Samples. The Samples tab shows only for a package that has samples.
_draw_package_inspector :: proc() {
    tc :: proc(s: string) -> cstring { return strings.clone_to_cstring(s, context.temp_allocator) }
    m := &inspectorData.packageManifest
    name := inspectorData.packageName

    // Header: the name, large, then where it lives and how many assets it
    // has, inset from the window's edges.
    PAD :: f32(6)
    im.Dummy({0, PAD})
    im.Indent(PAD)
    im.PushFontFloat(widgets.font_headers, widgets.FONT_SIZE * 1.6)
    im.TextUnformatted(tc(name))
    im.PopFont()
    im.Dummy({0, 2})
    location := fmt.tprintf("packages/%s", name)
    if n := inspectorData.packageAssetCount; n > 0 do location = fmt.tprintf("%s · %d %s", location, n, "asset" if n == 1 else "assets")
    im.TextDisabledUnformatted(tc(location))
    if has_dependency_graph() {
        im.Dummy({0, 4})
        if im.Button(tc(fmt.tprintf("%s Show Dependency Graph", icons.ICON_MD_HUB))) {
            open_dependency_graph(.Plugin, name)
        }
    }
    missing := 0
    for d in m.dependencies do if !d.installed do missing += 1
    switch {
    case !m.found:
        im.TextDisabledUnformatted(tc(fmt.tprintf("No mh_plugin.json (mh deps %s makes it)", name)))
    case !m.ok:
        im.TextColored({1, 0.4, 0.4, 1}, "mh_plugin.json does not parse")
    case missing > 0:
        im.TextColoredUnformatted({1, 0.75, 0.3, 1}, tc(fmt.tprintf("%s %d dependencies not installed", icons.ICON_MD_WARNING, missing)))
    }
    im.Unindent(PAD)
    im.Dummy({0, PAD})
    im.Separator()
    im.Dummy({0, PAD})

    if !im.BeginTabBar("##pkg_tabs") do return
    defer im.EndTabBar()
    // Each tab's content sits in a child as tall as what it draws, padded
    // from the tab bar and from both of the window's sides.
    tab_begin :: proc(label: cstring) -> bool {
        if !im.BeginTabItem(label) do return false
        // Padding and no background: read by BeginChild only, popups inside
        // keep the style's.
        im.PushStyleVarImVec2(.WindowPadding, {PAD, PAD})
        im.PushStyleColorImVec4(.ChildBg, {})
        im.BeginChild("##pkg_tab_body", {0, 0}, {.AlwaysUseWindowPadding, .AutoResizeY})
        im.PopStyleColor()
        im.PopStyleVar()
        return true
    }
    tab_end :: proc() {
        im.EndChild()
        im.EndTabItem()
    }
    if tab_begin("Description###pkg_description") {
        if m.description != "" {
            im.TextWrappedUnformatted(tc(m.description))
        } else {
            im.TextDisabled("No description")
        }
        tab_end()
    }
    deps_label := fmt.tprintf("Dependencies (%d)###pkg_dependencies", len(m.dependencies))
    if missing > 0 do deps_label = fmt.tprintf("%s Dependencies (%d)###pkg_dependencies", icons.ICON_MD_WARNING, len(m.dependencies))
    if tab_begin(tc(deps_label)) {
        _draw_package_dependencies(m)
        tab_end()
    }
    samples := package_samples_count(name) if package_samples_count != nil else 0
    if samples > 0 && package_samples_draw != nil && tab_begin(tc(fmt.tprintf("Samples (%d)###pkg_samples", samples))) {
        package_samples_draw(name)
        tab_end()
    }
}

// The Dependencies tab (docs/core/Plugins.md, "Plugin manifest"): what `mh
// deps` gathered as a table (name, and a dot under Compile, Tests or Content
// for what needs it, none for a hand-written entry), then the installed
// plugins that use this one. A row pings its package in the Project window, a
// double click selects it.
@(private = "file")
_draw_package_dependencies :: proc(m: ^Plugin_Manifest_View) {
    tc :: proc(s: string) -> cstring { return strings.clone_to_cstring(s, context.temp_allocator) }
    if !m.ok {
        im.TextDisabled("No manifest to read")
        return
    }
    if _dependencies_foldout(fmt.tprintf("Needs (%d)###pkg_needs", len(m.dependencies))) {
        _draw_dependency_table("##pkg_deps_table", m.dependencies)
        im.TreePop()
    }
    im.Dummy({0, 6})
    if _dependencies_foldout(fmt.tprintf("Used by (%d)###pkg_used_by", len(m.used_by))) {
        _draw_dependency_table("##pkg_used_by_table", m.used_by)
        im.TreePop()
    }
}

// A table's foldout, open at first, its title in the header font. When it
// returns true the caller ends it with im.TreePop().
@(private = "file")
_dependencies_foldout :: proc(title: string) -> bool {
    im.PushFontFloat(widgets.font_headers, 0)
    defer im.PopFont()
    return row_foldout(strings.clone_to_cstring(title, context.temp_allocator), default_open = true)
}

// Name, then Compile, Tests, Content for the scopes some row marks: a dot
// under what needs the row's plugin, the headers say what missing it costs.
// Headers sort, once per click (imgui's sort specs).
@(private = "file")
_draw_dependency_table :: proc(id: cstring, rows: []Plugin_Dependency) {
    tc :: proc(s: string) -> cstring { return strings.clone_to_cstring(s, context.temp_allocator) }
    if len(rows) == 0 {
        im.Indent()
        im.TextDisabled("none")
        im.Unindent()
        return
    }
    // The scope columns, only those some row marks. The sort maps a visible
    // column back to its scope (1 compile, 2 tests, 3 content).
    Scope :: struct {
        scope: int,
        label: cstring,
        tip:   cstring,
    }
    all := [?]Scope{
        {1, "Compile", "An import from the plugin's code. The build stops without it."},
        {2, "Tests", "An import from tests/ only. The test build stops without it, the editor and the game are fine."},
        {3, "Content", "A guid the plugin owns, in an asset or in code. What uses it does not load without it, the build is fine."},
    }
    marked :: proc(d: Plugin_Dependency, scope: int) -> bool {
        switch scope {
        case 1: return d.compile
        case 2: return d.tests
        case 3: return d.content
        }
        return false
    }
    shown: [3]Scope
    n := 0
    for sc in all {
        for d in rows do if marked(d, sc.scope) {
            shown[n] = sc
            n += 1
            break
        }
    }

    if !im.BeginTable(id, i32(1 + n), im.TableFlags_SizingFixedFit | im.TableFlags_RowBg | im.TableFlags_BordersInnerH | im.TableFlags_Sortable) do return
    im.TableSetupColumn("Name", im.TableColumnFlags{.WidthStretch, .DefaultSort})
    for sc in shown[:n] do im.TableSetupColumn(sc.label)
    // Headers by hand, so each carries its tooltip.
    im.TableNextRow({.Headers})
    im.TableSetColumnIndex(0)
    im.TableHeader("Name")
    for sc, i in shown[:n] {
        im.TableSetColumnIndex(i32(i + 1))
        im.TableHeader(sc.label)
        widgets.tooltip(sc.tip)
    }
    if specs := im.TableGetSortSpecs(); specs != nil && specs.SpecsDirty {
        if specs.SpecsCount > 0 {
            col := int(specs.Specs.ColumnIndex)
            scope := 0 if col == 0 else shown[col - 1].scope
            plugin_dependencies_sort(rows, scope, specs.Specs.SortDirection == .Descending)
        }
        specs.SpecsDirty = false
    }
    for d in rows {
        im.TableNextRow()
        im.TableNextColumn()
        if d.installed {
            // Click pings the package's row in the Project window, double click
            // selects it.
            if im.Selectable(tc(fmt.tprintf("%s##dep_%s", d.name, d.name)), false, {.SpanAllColumns, .AllowDoubleClick}) && package_reveal != nil {
                package_reveal(d.name, im.IsMouseDoubleClicked(.Left))
            }
        } else {
            im.TextColoredUnformatted({1, 0.75, 0.3, 1}, tc(fmt.tprintf("%s %s", icons.ICON_MD_WARNING, d.name)))
            widgets.tooltip("Not installed: what this plugin uses from it will not load. mh setup relinks every committed plugin.")
        }
        if d.custom do widgets.tooltip("Custom: written by hand in mh_plugin.json (dependencies_custom).")
        for sc in shown[:n] {
            im.TableNextColumn()
            if marked(d, sc.scope) do _dot()
        }
    }
    im.EndTable()
}

// A dot centered in its column.
@(private = "file")
_dot :: proc() {
    DOT :: "\u2022"
    w := im.CalcTextSize(DOT).x
    im.SetCursorPosX(im.GetCursorPosX() + (im.GetContentRegionAvail().x - w) * 0.5)
    im.TextUnformatted(DOT)
}

// The open file, by NAME. The full path is a folder listing the Project window
// already shows, and at inspector width it wrapped or clipped — the name is
// what identifies the asset. The path stays one hover away. A star marks
// unsaved edits.
_draw_file_row :: proc(dirty: bool) {
    label := filepath_base(inspectorData.filePath)
    // A sub-asset of that file: the file, then the sub-asset.
    if doc := inspectorData.doc; doc != nil && doc.ref.local_id != 0 {
        if s, ok := subassets.get(doc.ref); ok do label = fmt.tprintf("%s / %s", label, s.name)
    }
    if dirty do label = fmt.tprintf("%s *", label)
    im.TextUnformatted(strings.clone_to_cstring(label, context.temp_allocator))
    widgets.tooltip(strings.clone_to_cstring(inspectorData.filePath, context.temp_allocator), im.HoveredFlags_ForTooltip)
}

_draw_asset_inspector :: proc() {
    // Undo may have swapped the document payload since last frame.
    if inspectorData.doc != nil {
        inspectorData.fileData = inspectorData.doc.data
    }

    // No Save or Discard button: the tab menu has both for the asset shown
    // (session/documents.odin), File/Save (Ctrl+S) writes every dirty file,
    // and the star after the path and on the tab is the pending mark.
    if inspectorData.statusMessage != "" {
        im.TextUnformatted(strings.clone_to_cstring(inspectorData.statusMessage, context.temp_allocator))
        im.Separator()
    }

    if inspectorData.filePath != "" {
        _draw_file_row(inspectorData.doc != nil && inspectorData.doc.dirty)
    } else {
        im.TextColored(im.Vec4{1, 0, 0, 1}, "No file loaded")
    }

    im.Separator()

    if inspectorData.doc != nil {
        draw_asset_doc(inspectorData.doc)
    } else if inspectorData.fileData.data != nil {
        // No document behind the data (a package window): plain rows, no undo owner.
        draw_inspector(inspectorData.fileData)
    }
}

// The body of an asset document: its rows and whole-document undo, with the
// type's on_changed proc told after a frame that edited it. Drawn by the
// Project Inspector for its open file and by an `expand` foldout under a
// component's reference row (asset_expand.odin), so both edit the same
// document and an unsaved change shows in both.
draw_asset_doc :: proc(doc: ^Asset_Doc) {
    if doc == nil || doc.data.data == nil do return
    // Whole-document undo: _undo_finalize_widget after each drawer snapshots
    // and commits against this owner, exactly like the component inspector.
    undo.push_asset_owner(doc.ref, doc.data.data, doc.data.id)
    // What its reference fields may pick among local sub-assets: a
    // sub-asset's document, those of the same file. A file's, none.
    prev_scope := sub_asset_scope
    sub_asset_scope = {set = doc.ref.local_id != 0, owner = doc.ref.guid}
    defer sub_asset_scope = prev_scope
    // A sub-asset whose file is not open and cannot be written to
    // (subassets.Provider.save) is shown, not edited.
    // One its importer makes (no store either) is never edited.
    read_only, imported := false, false
    if doc.ref.local_id != 0 && !subassets.editable(doc.ref.guid) {
        p, _, has := subassets.of(doc.ref.guid)
        read_only = !has || p.save == nil
        imported = has && p.save == nil && p.store == nil
    }
    if imported {
        im.TextDisabledUnformatted(fmt.ctprintf("The import of %s makes this. Duplicate it to edit a copy.", filepath_base(doc.path)))
        im.BeginDisabled()
    } else if read_only {
        im.TextDisabledUnformatted(fmt.ctprintf("Open %s to edit this.", filepath_base(doc.path)))
        im.BeginDisabled()
    }
    prev_changed := inspector_changed
    inspector_changed = false
    draw_inspector(doc.data)
    if inspector_changed {
        asset_doc_mark_edited(doc)
        asset_doc_changed(doc)
    }
    inspector_changed |= prev_changed
    if read_only do im.EndDisabled()
    undo.pop_owner()
}

_draw_import_settings_inspector :: proc() {
    doc := inspectorData.settingsDoc
    if doc == nil do return
    doc.touched = true // shown this frame: import_settings_track looks at it
    // The settings type's registered steps funnel the body
    // (inspector_funnel.odin); the ctx carries the asset for them.
    if has_drawer(doc.data.id) {
        guid: core.Asset_GUID
        if g, ok := assets.asset_db_get_guid(inspectorData.filePath); ok {
            guid = core.Asset_GUID(g)
        }
        actx := Ctx{
            ptr    = doc.data.data,
            tid    = doc.data.id,
            label  = "Import Settings",
            asset  = {
                settings = true,
                path     = inspectorData.filePath,
                guid     = guid,
                sub      = selected_sub(inspectorData.filePath) if selected_sub != nil else 0,
            },
            _chain = _chain_of(doc.data.id),
        }
        _funnel_draw(&actx)
        return
    }
    draw_default_import_settings()
}

// The asset funnel's base: Apply / Revert + file row + the reflected settings.
// Apply and Revert are live only while the settings differ from the .meta.
draw_default_import_settings :: proc() {
    doc := inspectorData.settingsDoc
    if doc == nil do return
    im.BeginDisabled(!doc.dirty)
    if im.Button("Apply", im.Vec2{60, 0}) {
        if import_settings_apply(doc) {
            _set_status(fmt.tprintf("Reimported %s", inspectorData.filePath))
        } else {
            _set_status(fmt.tprintf("Failed to save settings for %s", inspectorData.filePath))
        }
    }
    im.SameLine()
    if im.Button("Revert", im.Vec2{60, 0}) do import_settings_revert(doc)
    im.EndDisabled()
    im.SameLine()

    if inspectorData.statusMessage != "" {
        im.TextUnformatted(strings.clone_to_cstring(inspectorData.statusMessage, context.temp_allocator))
    }

    im.Separator()

    if inspectorData.filePath != "" {
        _draw_file_row(doc.dirty)
    }

    im.Separator()

    if doc.data.data != nil {
        // The settings' fields, each its own row. Not the settings type's
        // chain: that is what called this.
        draw_inspector_default(doc.data.data, doc.data.id, "Import Settings", "")
    }

}

mark_inspector_changed :: proc() {
    inspector_changed = true
}

consume_inspector_changed :: proc() -> bool {
    changed := inspector_changed
    inspector_changed = false
    return changed
}

is_changed_flag_set :: proc() -> bool {
    return inspector_changed
}


@(private)
// Rows whose value lands from a popup with no gesture on the row itself:
// asset and reference pickers, and enum combos.
_is_picker_type :: proc(tid: typeid) -> bool {
    return tid == typeid_of(core.Asset_GUID) ||
           tid == typeid_of(core.PPtr) ||
           tid == typeid_of(core.Lazy) ||
           tid == typeid_of(core.Ref) ||
           tid == typeid_of(core.Ref_Local) ||
           tid == typeid_of(slots.Slot) ||
           is_enum_type(tid)
}

// Text color of a field that a prefab instance overrides, and of its bar in
// the gutter (gutter.odin). One value for the generic loop,
// custom rows and the hierarchy's own markers.
OVERRIDE_TEXT_COLOR :: im.Vec4{0.4, 0.8, 1.0, 1.0}

// The override bar of a row that started at `row_min` and whose last drawn
// item is the row's bottom: a nested struct's bar spans its child rows.
// Nothing when the row drew nothing below its start.
override_gutter_bar :: proc(row_min: im.Vec2) {
    gutter_bar(.Override, row_min, {row_min.x, im.GetItemRectMax().y}, OVERRIDE_TEXT_COLOR)
}

// The field a prefab override NAMES for a row. For most rows it is the row's
// own value. For a row inside a dynamic-array element (a state in `layers`) no
// dotted path reaches the value, so the override names the whole array — the
// granularity the undo step records too — and Revert restores the array.
Override_Field :: struct {
    ptr:  rawptr,
    tid:  typeid,
    path: string,
}

// Tints the label when the ambient prefab context overrides `path`, and
// remembers where the row starts for its override bar. Pair with
// override_marker_pop, which draws the bar.
override_marker_push :: proc(path: string) -> bool {
    host_tH := core.inspector_get_nested_host()
    nested_lid := core.inspector_get_nested_local_id()
    if host_tH == {} || nested_lid == 0 || path == "" do return false
    if !override_is_overridden(host_tH, nested_lid, path) do return false
    override_style_push()
    return true
}

override_marker_pop :: proc(pushed: bool) {
    override_style_pop(pushed)
}

// Where the rows wrapped in override_style_push start, innermost last.
@(private = "file")
_override_row_starts: [8]im.Vec2

@(private = "file")
_override_row_depth: int

// The override styling of a row about to draw: the text tint, and the row's
// start for the bar override_style_pop draws in the gutter. For rows that
// know they are overridden (the hierarchy's transform rows).
override_style_push :: proc() {
    assert(_override_row_depth < len(_override_row_starts), "inspector: override rows nest at most 8 deep")
    _override_row_starts[_override_row_depth] = im.GetCursorScreenPos()
    _override_row_depth += 1
    im.PushStyleColorImVec4(im.Col.Text, OVERRIDE_TEXT_COLOR)
}

// Ends a row started with override_style_push (when `pushed`): pops the tint
// and draws the row's override bar.
override_style_pop :: proc(pushed: bool) {
    if !pushed do return
    im.PopStyleColor(1)
    _override_row_depth -= 1
    override_gutter_bar(_override_row_starts[_override_row_depth])
}

// A value row the generic field loop does not draw — a custom tree's row, or a
// PROXY row showing another component's field — with everything the loop puts
// around a field: the override marker, the shared row transaction, the
// override record on commit, and the right-click menu (Reset, Revert / Apply
// on prefab content, Copy / Paste). A custom row that calls field_edit_row
// alone records the override but shows no marker and offers no Revert, so the
// user has to find the field elsewhere to see or undo what they did here.
//
// Offset is 0: custom trees clear the multi-edit peers around their rows.
custom_field_row :: proc(
    ptr: rawptr,
    tid: typeid,
    label: string,
    drawer: proc(ptr: rawptr, tid: typeid, label: cstring),
    draw_label: cstring,
    record: Override_Field,
) -> (finished: bool) {
    pushed := override_marker_push(record.path)
    finished = field_edit_row(ptr, tid, 0, label, drawer, draw_label)
    record_nested_override(record.ptr, record.tid, record.path, finished)
    draw_field_context_menu(ptr, tid, record.path, record)
    override_marker_pop(pushed)
    return finished
}

// The prefab-instance context of a component the inspector is NOT drawing — a
// PROXY row, where a panel shows some other component's field (the timeline
// animator's per-track binding rows). Push the pair before the row and restore
// it after, the way the hierarchy inspector does for the component it owns.
//
// Both halves have to come from that component's own instance. The host decides
// which prefab the override lands on, and a lid from another namespace does not
// fail the lookup: nested_scene_locate_root_override projects it into the host's
// namespace, where it names an unrelated object. So inheriting the drawn
// component's context is silently wrong as soon as the two live in different
// instances, and records nothing at all when only the proxy is prefab content.
//
// A component outside any instance yields a zero host, which makes
// record_nested_override a no-op — the right outcome for plain scene content,
// and for a component ADDED to an instance, which is not prefab content either.
nested_context_for_comp :: proc(comp: core.Handle) -> (host: core.Transform_Handle, lid: core.Local_ID) {
    return override_component_context(comp)
}

// Records a prefab-instance override for a field whose edit just committed, so
// the override marker / Revert / Apply light up immediately instead of after a
// save. No-op for non-nested content.
//
// `committed` is the caller's commit signal, from Field_Commit (see
// field_commit_state): the generic loop passes what _undo_finalize_widget
// detected, the transform wrappers what their own commit branch decided.
// Recording is a CONSEQUENCE of committing, never its own detection — that
// split is what let the transform fields miss overrides.
//
// When the edit CREATED the override (as opposed to updating an existing one),
// the undo step is told, so undo takes the record away with the value.
record_nested_override :: proc(field_ptr: rawptr, field_tid: typeid, property_path: string, committed: bool) {
    if !committed || property_path == "" || field_ptr == nil do return

    host_tH := core.inspector_get_nested_host()
    nested_lid := core.inspector_get_nested_local_id()
    if host_tH == {} || nested_lid == 0 do return

    override_record(host_tH, nested_lid, property_path, field_ptr, field_tid)
}

// THE commit predicate for an inspector field widget, in one place. Every
// field-edit boundary is one of these two events:
//
//   Field_Commit.Drag_Released — the widget owned the edit and gave it back
//     (imgui's IsItemDeactivatedAfterEdit: drag release, InputText Enter/blur).
//   Field_Commit.Value_Applied — the value changed without the widget holding
//     focus (typed digits applied inline, drawer wrote through immediately).
//
// The two are NOT interchangeable to callers: the rotation wrapper ends its
// euler cache on a released drag and not on an inline write. Returning WHICH
// event happened, rather than a bare bool, is what lets every wrapper share this
// detection while keeping its own commit strategy — the duplication that
// previously let one wrapper consume the changed flag another wrapper needed to
// read.
Field_Commit :: enum {
    None,
    Drag_Released,
    Value_Applied,
}

// `changed`: did the value change this frame. Pass the caller's OWN signal —
// a wrapper that consumed the package flag (the transform wrappers) has to,
// since the flag reads false by then. field_commit_state() uses the package
// flag and is what the generic field loop wants.
field_commit_state_of :: proc(changed: bool) -> Field_Commit {
    if im.IsItemDeactivatedAfterEdit() do return .Drag_Released
    if changed && !im.IsItemActive() do return .Value_Applied
    return .None
}

// Commit state from the package changed flag (generic field loop).
field_commit_state :: proc() -> Field_Commit {
    return field_commit_state_of(inspector_changed)
}

// The row drawer for a type: the funnel from the top, every registered step
// and then the default drawing (inspector_funnel.odin). For custom rows that
// pass a drawer to field_edit_row or property_row.
resolve_property_drawer :: proc(tid: typeid) -> proc(ptr: rawptr, tid: typeid, label: cstring) {
    return draw_value
}

// The chain's end for a value that is not a struct: the row the field loop
// draws for a kind without steps. An enum's combo (its edit is the row's,
// opened around the chain), an array's list and a union's variant picker
// (rows of their own), a pointer's target, or the value's text.
draw_kind_default :: proc(ctx: ^Ctx) {
    switch {
    case is_enum_type(ctx.tid):
        draw_inspector_enum(ctx.ptr, ctx.tid, ctx.label)
    case is_array_type(ctx.tid):
        draw_inspector_array_multi(ctx.ptr, ctx.tid, ctx.label, ctx.offset, inline = ctx.inline)
        ctx.menu_drawn = true
    case is_union_type(ctx.tid):
        // A union's payload type can differ per object — see multi_suspend.
        mprev := multi_suspend()
        ctx.tooltip_hovered = draw_inspector_union(ctx.ptr, ctx.tid, ctx.label)
        ctx.has_tooltip_hover = true
        multi_resume(mprev)
        ctx.menu_drawn = true
    case reflect.is_pointer(type_info_of(ctx.tid)):
        draw_inspector(any{ctx.ptr, ctx.tid}, "", ctx.path_prefix)
        ctx.menu_drawn = true
    case:
        draw_value_text(ctx.ptr, ctx.tid, ctx.label)
    }
}

// A value's text, for a kind with no row of its own.
draw_value_text :: proc(ptr: rawptr, tid: typeid, label: cstring) {
    c_str := strings.clone_to_cstring(fmt.tprintf("%s: %v", label, any{ptr, tid}))
    defer delete(c_str)
    im.TextUnformatted(c_str)
}

draw_default_inspector :: proc(ptr: rawptr, tid: typeid, label: cstring) {
    a := any{ptr, tid}
    draw_inspector(a, label, "")
}

Field_Undo :: struct {
    active: bool,
    sess:   undo.Edit_Session,
}

// Reset / Paste / Revert from the field's context menu. These write from a
// popup rather than a drag, so the whole write is bracketed here in one call -
// the session picks field or whole-owner granularity from where field_ptr
// lands. The override provider brackets its Revert with these too.
field_undo_begin :: proc(field_ptr: rawptr, field_tid: typeid, label: string) -> Field_Undo {
    targets := make([dynamic]undo.Edit_Target, 0, multi_peer_count() + 1, context.temp_allocator)
    if o, ok := undo.current_owner(); ok {
        switch o.kind {
        case .None:
        case .Pooled:
            append(&targets, undo.edit_target_pooled(o.handle, field_ptr, field_tid))
        case .Asset:
            append(&targets, undo.Edit_Target{
                kind = .Asset, asset = o.asset, asset_tid = o.asset_tid,
                field_ptr = field_ptr, field_tid = field_tid,
            })
        case .Raw:
            append(&targets, undo.Edit_Target{
                kind = .Raw, raw_ptr = o.base_ptr, raw_tid = o.raw_tid,
                field_ptr = field_ptr, field_tid = field_tid,
            })
        }
    }
    if len(targets) == 0 do return {}
    return Field_Undo{active = true, sess = undo.edit_session_begin(targets[:], label)}
}

field_undo_end :: proc(u: Field_Undo) {
    if !u.active do return
    s := u.sess
    undo.edit_session_end(&s)
}

@(private)
_draw_field_context_menu_reset :: proc(field_ptr: rawptr, field_tid: typeid, readonly: bool, record: Override_Field) -> bool {
    full_ti := type_info_of(field_tid)
    check_ti := runtime.type_info_base(full_ti)
    check_tid := field_tid
    if ptr_info, ok := check_ti.variant.(^runtime.Type_Info_Pointer); ok {
        check_tid = ptr_info.elem.id
        full_ti = type_info_of(check_tid)
        check_ti = runtime.type_info_base(full_ti)
    }
    fixed_count := 0
    elem_size := 0
    is_fixed_array := false
    is_dyn_array := false
    if info, ok := check_ti.variant.(^runtime.Type_Info_Array); ok {
        check_ti = runtime.type_info_base(info.elem)
        check_tid = info.elem.id
        fixed_count = info.count
        elem_size = int(info.elem.size)
        is_fixed_array = true
    } else if info, ok := check_ti.variant.(^runtime.Type_Info_Dynamic_Array); ok {
        check_ti = runtime.type_info_base(info.elem)
        check_tid = info.elem.id
        elem_size = int(info.elem.size)
        is_dyn_array = true
    }
    if key, ok := core.get_type_key_by_typeid(check_tid); ok && core.type_has_reset(key) {
        if im.MenuItem("Reset", nil, false, !readonly) {
            u := field_undo_begin(field_ptr, field_tid, "Reset")
            if is_fixed_array {
                for i in 0 ..< fixed_count {
                    p := rawptr(uintptr(field_ptr) + uintptr(i * elem_size))
                    core.type_reset(key, p)
                }
            } else if is_dyn_array {
                da := (^runtime.Raw_Dynamic_Array)(field_ptr)
                for i in 0 ..< da.len {
                    p := rawptr(uintptr(da.data) + uintptr(i * elem_size))
                    core.type_reset(key, p)
                }
            } else {
                core.type_reset(key, field_ptr)
            }
            field_undo_end(u)
            // Reset is an ordinary value edit: on prefab-instance content it
            // creates an override like typing a value would.
            record_nested_override(record.ptr, record.tid, record.path, true)
            mark_inspector_changed()
        }
        return true
    }
    if reflect.is_integer(check_ti) || reflect.is_float(check_ti) || reflect.is_boolean(check_ti) ||
       reflect.is_enum(check_ti) {
        if im.MenuItem("Reset", nil, false, !readonly) {
            u := field_undo_begin(field_ptr, field_tid, "Reset")
            if is_fixed_array {
                if record.path == "scale" && check_tid == typeid_of(f32) && fixed_count == 3 {
                    (cast(^[3]f32)(field_ptr))^ = {1, 1, 1}
                } else if record.path == "rotation" && check_tid == typeid_of(f32) && fixed_count == 4 {
                    (cast(^[4]f32)(field_ptr))^ = core.QUAT_IDENTITY
                } else {
                    mem.zero(field_ptr, full_ti.size)
                }
            } else if is_dyn_array {
                da := (^runtime.Raw_Dynamic_Array)(field_ptr)
                if da.data != nil && da.len > 0 {
                    mem.zero(da.data, da.len * elem_size)
                }
            } else {
                mem.zero(field_ptr, full_ti.size)
            }
            field_undo_end(u)
            // Reset is an ordinary value edit: on prefab-instance content it
            // creates an override like typing a value would.
            record_nested_override(record.ptr, record.tid, record.path, true)
            mark_inspector_changed()
        }
        return true
    }
    return false
}

// `record` is the field a prefab override names when it is not the row's own
// value (see Override_Field). Zero means the row itself.
draw_field_context_menu :: proc(field_ptr: rawptr, field_tid: typeid, property_path: string = "", record := Override_Field{}) {
    record := record
    if record.ptr == nil do record = {field_ptr, field_tid, property_path}
    popup_id := strings.clone_to_cstring(fmt.tprintf("##vcp_%x", uintptr(field_ptr)), context.temp_allocator)
    im.OpenPopupOnItemClick(popup_id, im.PopupFlags_MouseButtonRight)
    if im.BeginPopup(popup_id) {
        // A driven row (driven.odin) shows a value that is not the object's
        // own. Reset, Paste, Revert and Apply would write the object's own
        // value, which the row hides, and Copy would copy it. The menu offers
        // the key items alone, as the transform rows do.
        if dv := driven_query_field(field_ptr, field_tid); dv.state != .None {
            if !driven_add_key_item(dv.owner, dv.offset, dv.tid, &dv.start) do im.TextDisabled("No actions")
            im.EndPopup()
            return
        }
        // A field the shown clip can key (driven.odin): keys the value the
        // row shows.
        if driven_add_key_item_field(field_ptr, field_tid) {
            im.Separator()
        }
        readonly := core.inspector_is_readonly()
        if _draw_field_context_menu_reset(field_ptr, field_tid, readonly, record) {
            im.Separator()
        }

        host_tH := core.inspector_get_nested_host()
        nested_lid := core.inspector_get_nested_local_id()
        if host_tH != {} && nested_lid != 0 && property_path != "" {
            // Per plugins/engine/docs/PrefabsSpec.md §3.2, overrides live at the root scene
            // level only. The provider walks up to the root native NS and looks
            // for the breadcrumb-keyed override that root holds for this field.
            if override_is_overridden(host_tH, nested_lid, property_path) {
                if im.MenuItem("Revert", nil, false, true) {
                    override_revert(host_tH, nested_lid, property_path, record.ptr, record.tid)
                    mark_inspector_changed()
                }
                // Apply pushes the override into a prefab on the field's chain.
                // Flat menu items (not a submenu), one per target, ordered
                // closest -> base. The last target is the file that owns the
                // row — applying there bakes the value in ("Apply to Scene X").
                // Every other target records an override in that prefab ("Apply
                // as Override in X"), variants included.
                for tgt in override_apply_targets(host_tH, nested_lid) {
                    name := "scene"
                    if p, pok := assets.asset_db_get_path(uuid.Identifier(tgt.guid)); pok {
                        name = filepath.stem(p)
                    }
                    text := tgt.is_owner \
                        ? fmt.tprintf("Apply to Scene '%s'", name) \
                        : fmt.tprintf("Apply as Override in '%s'", name)
                    label := strings.clone_to_cstring(text, context.temp_allocator)
                    if im.MenuItem(label, nil, false, true) {
                        override_apply(host_tH, nested_lid, property_path, tgt.guid)
                        mark_inspector_changed()
                    }
                }
                im.Separator()
            }
        }

        if im.MenuItem("Copy") {
            clip.copy(any{field_ptr, field_tid})
        }
        can := clip.can_paste(field_tid) && !readonly
        if im.MenuItem("Paste", nil, false, can) {
            clip.paste(any{field_ptr, field_tid})
        }
        im.EndPopup()
    }
}

draw_inspector :: proc(a: any, label: cstring = "", path_prefix: string = "") {
    xAny := a
    ptr, tid := reflect.any_data(xAny)
    tInfo := type_info_of(tid)

    isPointer := reflect.is_pointer(tInfo)
    if isPointer {
        im.Indent(20)
        draw_inspector(reflect.deref(xAny), "", path_prefix)
        im.Unindent(20)
        return
    }

    // The type's chain draws it (inspector_funnel.odin), an empty chain for
    // a type without steps.
    cctx := Ctx{ptr = ptr, tid = tid, label = label, path_prefix = path_prefix, _chain = _chain_of(tid)}
    _funnel_draw(&cctx)
}

// The funnel's end of chain for a struct: the reflected field loop. Never
// re-enters the funnel for the struct itself — that is what makes a step
// around it non-recursive. Each field runs its own chain. A nested field
// (`ctx.nested`, from the field loop) folds under its name unless tagged
// inline, with the field's context menu on the header.
draw_inspector_default :: proc(ptr: rawptr, tid: typeid, label: cstring, path_prefix: string, ctx: ^Ctx = nil) {
    // The defers are at proc scope: inside an `if` block they would run at
    // the end of the block, before the fields draw.
    nested := ctx != nil && ctx.nested
    folds := nested && !ctx.inline
    // A struct that is not a field of another starts a field area: its rows
    // are in the gutter, the fold column left of their labels. A panel that
    // opened the gutter itself (a component's body) already has it, and this
    // one joins it. So every panel that draws a struct's fields gets the
    // same rows, and what it draws around them stays at its edge.
    gutter: Gutter_Scope
    if !nested do gutter = gutter_begin()
    defer if !nested do gutter_end(gutter)
    if nested do ctx.menu_drawn = true // the header's menu, or none for inline
    if folds {
        tree_open := row_foldout(label)
        draw_field_context_menu(ptr, tid, path_prefix)
        if !tree_open do return
    }
    defer if folds do im.TreePop()
    // Fields inside are located from the struct's start on each peer:
    // ctx.offset is absolute, the stack takes the step from here.
    delta: uintptr
    if nested do delta = ctx.offset - _multi_base_offset
    prev_off := multi_push_offset(delta)
    defer multi_pop_offset(prev_off)
    // An array element's fields: inspector buttons with show_in_array=false
    // skip them.
    prev_in_elem := _in_array_element
    if ctx != nil && ctx._element do _in_array_element = true
    defer _in_array_element = prev_in_elem
    names := reflect.struct_field_names(tid)
    types := reflect.struct_field_types(tid)
    count := len(names)

    // @(inspector_button) rows >= 0 frame this struct's draw from the TOP —
    // wherever it appears (component, nested field, array element); buttons
    // with show_in_array=false skip array elements.
    draw_inspector_buttons(tid, ptr, above = true, element_ctx = _in_array_element)

    for fi in 0..<count {
        // A slot (moonhug/libs/slots) and its inline field, `_name`, are one
        // row under the slot's name (slot_row.odin). While the slot is not
        // connected the row is the inline field's, drawn as any field is,
        // so `i` is that field.
        i := fi
        slot: Slot_Row
        if types[fi].id == typeid_of(slots.Slot) {
            slot = slot_row_of(ptr, tid, fi, path_prefix)
            if slot.inline_index >= 0 && slot.ptr^ == slots.INLINE do i = slot.inline_index
        }
        // What hides the row are the tags of the field the row is for: the
        // slot's on a slot's row, not its inline field's, whose `inspect:"-"`
        // only keeps it from a row of its own.
        {
            own := reflect.struct_field_at(tid, fi)
            inspect_val, has_inspect := tag_value(own.tag, TAG_INSPECT)
            if has_inspect && inspect_val == "-" {
                continue
            }
            json_val, has_json := tag_value(own.tag, TAG_JSON)
            if !has_inspect && has_json && json_val == "-" {
                continue
            }
            // `show_if`: the row is for another state of the struct.
            if !field_show_if(own.tag, ptr, tid) do continue
        }
        field_info := reflect.struct_field_at(tid, i)

        field_name := names[i]
        // What the row is called: the slot's name on a slot's row.
        c_field_name := strings.clone_to_cstring(names[fi])
        defer delete(c_field_name)
        // Shown as words, addressed by its name (field_names.odin).
        row_label := row_label_push(c_field_name, strings.clone_to_cstring(field_display_name(names[fi]), context.temp_allocator))
        defer row_label_pop(row_label)
        field_type := types[i]

        field_ptr := rawptr(uintptr(ptr) + field_info.offset)

        full_path := path_prefix == "" ? field_name : strings.concatenate({path_prefix, ".", field_name}, context.temp_allocator)

        nested_lid := core.inspector_get_nested_local_id()
        host_tH := core.inspector_get_nested_host()
        is_field_overridden := false
        if nested_lid != 0 && host_tH != {} {
            is_field_overridden = override_is_overridden(host_tH, nested_lid, full_path)
            // A slot's row shows its inline field while the slot is not
            // connected. The instance may override the slot itself (it was
            // connected in the prefab): the row is marked for that too, and
            // the link button reverts it (slot_row_link).
            if i != fi && !is_field_overridden do is_field_overridden = override_is_overridden(host_tH, nested_lid, slot.path)
        }

		ctx := DrawContext{is_visible = true, is_pre = true, field_ptr = field_ptr, field_type = field_type.id, field_label = c_field_name, owner_ptr = ptr, owner_type = tid}

        im.PushID(c_field_name)
        prev_changed_outside := inspector_changed
        inspector_changed = false
        if slot.ptr != nil do slot_row_begin(&slot)

        if is_field_overridden do override_style_push()

        // A decorator that draws the row itself writes the value before the
        // row's transaction can look at it, so the "before" is taken here.
        // Only rows with a decorator pay for the snapshot.
        pre_before: []byte
        // A driven field (driven.odin): the decorator draws on the driven
        // buffer instead of the live field, as field_edit_row's drawer does.
        decorator_dv: Driven_Value
        if decorators, has := decorator_registry[tid]; has && i < len(decorators) && decorators[i] != nil {
            decorator_dv = driven_query_field(field_ptr, field_type.id)
            if decorator_dv.state == .None do pre_before = undo.capture_json(field_ptr, field_type.id)
        }
        defer if pre_before != nil do delete(pre_before)
        decorator_driven_changed := false
        if decorator_dv.state != .None {
            multi_clear_mixed()
            decorator_driven_changed = consume_inspector_changed()
            ctx.field_ptr = &decorator_dv.value
            if decorator_dv.state == .Editable do ctx.field_ptr = driven_edit_buffer(field_ptr, &decorator_dv.value)
        }

        // Grouped for the same reason field_edit_row groups its drawer: a
        // decorator that draws the row (color, range) may emit several items,
        // and the row's transaction below must see them as one gesture.
        if decorator_dv.state != .None {
            driven_draw_begin(decorator_dv.state, decorator_dv.own)
            run_field_decorators(tid, i, &ctx)
            // A decorator that only adds to the row (a header) leaves the
            // field to the row's own drawer below, which marks it. The marks
            // go here only when the decorator drew the field.
            driven_draw_end(decorator_dv.state, decorator_dv.keyed, marks = ctx.handled_draw)
            // The row draws no other menu: "Add Key" keys the driven value.
            if ctx.handled_draw do driven_context_menu(field_ptr, &decorator_dv)
            // The object did not change: an edit of the buffer is dropped
            // (read-only) or goes to driven_commit at the gesture's end.
            consume_inspector_changed()
            if decorator_driven_changed do mark_inspector_changed()
            if ctx.handled_draw {
                if decorator_dv.state == .Editable {
                    driven_edit_finish(field_ptr, ctx.field_ptr, &decorator_dv)
                } else {
                    // A lane the driver leaves to the object is an ordinary
                    // edit of it, with its prefab override.
                    active, finished := driven_gesture_state()
                    ended := driven_own_lanes_edit(field_ptr, ctx.field_ptr, &decorator_dv, multi_offset_of(field_ptr, ptr), field_name, active, finished)
                    record_nested_override(field_ptr, field_type.id, full_path, ended)
                }
            }
            ctx.field_ptr = field_ptr
        } else {
            // A group that drew nothing still takes a line of spacing, which
            // put a gap above every row no decorator draws. The cursor goes
            // back for one.
            before_y := im.GetCursorPosY()
            im.BeginGroup()
            run_field_decorators(tid, i, &ctx)
            im.EndGroup()
            if im.GetItemRectSize().y <= 0 do im.SetCursorPosY(before_y)
            if ctx.handled_draw do driven_mark_field(field_ptr, field_type.id)
        }

        row_popup_done := false

        if ctx.is_visible {
            // Field-level picker tags apply through EVERY drawer path — a
            // [dynamic]Asset_GUID `ext:"mat"` field reaches the guid drawer
            // via draw_inspector_array, and the elements must still filter.
            prev_tags := field_tags_set(field_info.tag)
            defer field_tags_restore(prev_tags)

            // The field's chain draws it inside the row's edit
            // (inspector_funnel.odin), an empty chain for a type without
            // steps: the chain end draws the kind's own row.
            // The innermost step owns this row, so its @(property_drawer) is
            // what debug tooltips name for anything the row hovers. A type
            // without steps keeps the enclosing origin.
            steps := has_drawer(field_type.id)
            origin_prev: string
            if steps do origin_prev = widgets.ui_origin_push(drawer_origin(field_type.id))
            defer if steps do widgets.ui_origin_pop(origin_prev)

            // Group the row's widgets so the field context menu below
            // binds to the WHOLE row. A step can emit several items (e.g.
            // Ref_Local: picker button + "X" clear) and OpenPopupOnItemClick
            // only tests the last one — right-click would then work only on
            // the tiny X (or only when no value meant no X).
            expands := expand_shown(field_ptr, field_type.id)
            if expands do current_field_trailing_w = EXPAND_BTN_W
            im.BeginGroup()
            fctx := Ctx{
                ptr         = field_ptr,
                tid         = field_type.id,
                label       = c_field_name,
                path_prefix = full_path,
                offset      = multi_offset_of(field_ptr, ptr),
                name        = names[fi],
                path        = full_path,
                nested      = true,
                inline      = tag_has(field_info.tag, TAG_INLINE),
                _row        = true,
                _chain      = _chain_of(field_type.id),
            }
            _draw_row(&fctx)
            im.EndGroup()
            current_field_trailing_w = 0
            row_popup_done = fctx.menu_drawn
            ctx.has_tooltip_hover = fctx.has_tooltip_hover
            ctx.tooltip_hovered = fctx.tooltip_hovered
            // The arrow sits in the space the row left for it, and the
            // document draws below, outside the row's transaction: its
            // rows must not read as edits of this reference field.
            if expands {
                ref, _ := expand_ref(field_ptr, field_type.id)
                im.SameLine(0, 0)
                if expand_arrow(ref) do draw_expanded_asset(ref)
            }
            if !row_popup_done {
                draw_field_context_menu(field_ptr, field_type.id, full_path)
            }
        } else if ctx.handled_draw && decorator_dv.state == .None {
            // A decorator drew this field itself. It is still a VALUE edit, so
            // it gets the same transaction every other row does — the drawer
            // already ran, so the row is driven with a nil drawer.
            multi_offset := multi_offset_of(field_ptr, ptr)
            prev_path := field_edit_set_path(full_path)
            finished := field_edit_row(field_ptr, field_type.id, multi_offset,
                                       field_name, nil, c_field_name, pre_before)
            field_edit_set_path(prev_path)
            record_nested_override(field_ptr, field_type.id, full_path, finished)
            draw_field_context_menu(field_ptr, field_type.id, full_path)
        }

        override_style_pop(is_field_overridden)

        if slot.ptr != nil do slot_row_link(&slot, multi_offset_of(slot.ptr, ptr))

        if prev_changed_outside || inspector_changed do inspector_changed = true
        im.PopID()

        ctx.is_pre = false
        run_field_decorators(tid, i, &ctx)
    }

    // @(inspector_button) rows < 0 close this struct's draw from the BOTTOM.
    draw_inspector_buttons(tid, ptr, above = false, element_ctx = _in_array_element)
}
