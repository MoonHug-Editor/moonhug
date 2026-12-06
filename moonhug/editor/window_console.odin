package editor

import "core:fmt"
import "core:strings"
import "core:path/filepath"
import "core:time"
import im "moonhug:external/odin-imgui"
import "moonhug:editor/widgets"
import "moonhug:libs/log"
import "moonhug:editor/icons"
import wnd "moonhug:editor/window"
import core "moonhug:libs/core"
import "moonhug:editor/keymap"
import "moonhug:editor/script_editor"

// Editor-wide: every Console copy shows and sets the same choice.
_console_clear_on_play: bool = true

// One Console copy's own state.
@(private = "file")
_Console_Window :: struct {
	last_count:    int `json:"-"`, // entries shown last frame: more means new ones to scroll to
	show_info:     bool,
	show_warning:  bool,
	show_error:    bool,
	filter:        [256]u8 `json:"-"`,
	selected_id:   u64 `json:"-"`,  // log.Entry.id of the row shown in the detail pane
	scroll_to_sel: bool `json:"-"`, // scroll the selected row into view next frame
	split_ratio:   f32,  // rows pane share of the rows/detail split
}

// The copy being drawn.
@(private = "file")
_cv: ^_Console_Window

// A log level's color and icon, the same as a help box of that kind.
_console_level_color :: proc(level: log.Level) -> im.Vec4 {
	return widgets.message_color(_console_message_kind(level))
}

// How far a message's colour moves from its level's colour toward the
// theme's text: in a row and the detail pane, and in the selected row.
@(private = "file") ROW_LIFT :: f32(0.4)
@(private = "file") ROW_SELECTED_LIFT :: f32(0.75)

// A message's text colour: its level's hue, moved by `lift` toward the
// theme's text colour, which raises the contrast in a dark and a light theme
// alike. The level icons keep the plain level colour.
_console_text_color :: proc(level: log.Level, lift: f32) -> im.Vec4 {
	return _mix(_console_level_color(level), im.GetStyleColorVec4(.Text)^, lift)
}

@(private = "file")
_mix :: proc(a, b: im.Vec4, t: f32) -> im.Vec4 {
	return a + (b - a) * t
}

_console_level_icon :: proc(level: log.Level) -> string {
	return widgets.message_icon(_console_message_kind(level))
}

_console_message_kind :: proc(level: log.Level) -> widgets.Message_Kind {
	switch level {
	case .Info:    return .Info
	case .Warning: return .Warning
	case .Error:   return .Error
	}
	return .Info
}

// The raw codepoint of each level icon, for per-glyph metric lookups.
_console_level_codepoint :: proc(level: log.Level) -> rune {
	for r in _console_level_icon(level) do return r // single-rune icon strings
	return 0
}

// The source line, for copying: "procedure (at path/to/file.odin:42)".
_console_loc_line :: proc(entry: log.Entry) -> cstring {
	return fmt.ctprintf("%s (at %s:%d)", _console_loc_name(entry), entry.loc.file_path, entry.loc.line)
}

// What logged it: the procedure, or the file's name when there is none.
_console_loc_name :: proc(entry: log.Entry) -> string {
	return entry.loc.procedure if entry.loc.procedure != "" else filepath.base(entry.loc.file_path)
}

// The badge of an entry about several items: an empty button at the row's
// right end, the count in its tooltip. A click opens a menu of them, and
// picking one pings it: the hierarchy reveals a transform, the Project window
// an asset, the way a reference field's click does. With Shift held, the
// pick selects the item instead.
@(private = "file")
_console_items_badge :: proc(entry: log.Entry, row_start: im.Vec2, row_w, row_h: f32) {
	style := im.GetStyle()
	label := fmt.ctprintf("##items_%d", entry.id)
	h := im.GetTextLineHeight() + style.FramePadding.y
	w := h
	im.SetCursorScreenPos(im.Vec2{row_start.x + row_w - w - style.ItemSpacing.x, row_start.y + (row_h - h) * 0.5})
	popup := fmt.ctprintf("console_items_%d", entry.id)
	if im.Button(label, im.Vec2{w, h}) do im.OpenPopup(popup)
	widgets.tooltip(fmt.ctprintf("%d items\nClick: ping\nShift+click: select", len(entry.items)))
	if im.BeginPopup(popup) {
		for it in entry.items {
			if im.Selectable(strings.clone_to_cstring(it.label, context.temp_allocator)) do _console_ping_or_select(it)
		}
		im.EndPopup()
	}
}

// Shift selects, a plain click pings.
@(private = "file")
_console_ping_or_select :: proc(it: log.Item) {
	if im.GetIO().KeyShift {
		_console_select(it)
	} else {
		_console_ping(it)
	}
}

@(private = "file")
_console_select :: proc(it: log.Item) {
	if it.object != {} {
		core.inspector_request_select(it.object)
	} else if it.asset != {} {
		core.inspector_request_select_asset(it.asset)
	}
}

@(private = "file")
_console_ping :: proc(it: log.Item) {
	if it.object != {} {
		core.inspector_request_ping(it.object)
	} else if it.asset != {} {
		core.inspector_request_ping_asset(it.asset)
	}
}

// Local wall-clock "[hh:mm:ss]" prefix for a log entry.
_console_time_str :: proc(t: time.Time) -> string {
	h, m, s := log.local_clock_from_time(t)
	return fmt.tprintf("[%02d:%02d:%02d]", h, m, s)
}

@(editor_window={id="Console", title="Console", icon="LIST_ALT"})
console_window_draw :: proc(w: ^wnd.Window) {
	_cv = wnd.state(w, _Console_Window{show_info = true, show_warning = true, show_error = true, split_ratio = 0.72}, saved = true)
	if im.Button("Clear") {
		log.clear()
		_cv.last_count = 0
	}
	im.SameLine()
	widgets.toggle_button("Clear on Play", &_console_clear_on_play)

	// Each level toggle carries how many entries it filters, so a hidden
	// level still says it has something. Counted per frame: the entry list is
	// small and a running tally would have to follow clear() and intake too.
	counts: [log.Level]int
	for entry in log.entries do counts[entry.level] += 1
	btn_labels := [3]cstring{
		_console_count_label(icons.ICON_MD_INFO, counts[.Info]),
		_console_count_label(icons.ICON_MD_WARNING, counts[.Warning]),
		_console_count_label(icons.ICON_MD_ERROR, counts[.Error]),
	}

	style := im.GetStyle()
	btn_width: f32
	for lbl in btn_labels {
		// hide_text_after_double_hash: the ### id suffix is not drawn.
		btn_width += im.CalcTextSize(lbl, nil, true, -1).x + style.FramePadding.x * 2
	}
	btn_width += style.ItemSpacing.x * 2

	im.SameLine()
	im.Dummy(im.Vec2{style.ItemSpacing.x * 8, 0})
	im.SameLine()
	avail_x := im.GetContentRegionAvail().x
	cursor_x := im.GetCursorPosX()
	filter_width := avail_x - btn_width - style.ItemSpacing.x
	im.SetNextItemWidth(filter_width)
	im.InputText("##filter", cstring(raw_data(_cv.filter[:])), len(_cv.filter))
	im.SameLine()
	im.SetCursorPosX(cursor_x + avail_x - btn_width)

	widgets.toggle_button(btn_labels[0], &_cv.show_info)
	im.SameLine()
	widgets.toggle_button(btn_labels[1], &_cv.show_warning, im.Vec4{0.957, 0.737, 0.008, 1})
	im.SameLine()
	widgets.toggle_button(btn_labels[2], &_cv.show_error, im.Vec4{0.827, 0.133, 0.133, 1})

	// Zero horizontal inner padding so rows sit flush against the left border
	// (keep the default vertical padding for top/bottom breathing room).
	child_pad := widgets.window_padding()
	child_pad.x = 0
	im.PushStyleVarImVec2(.WindowPadding, child_pad)
	// Resizable split between the log rows and the detail pane below.
	avail := im.GetContentRegionAvail()
	split_total := avail.y - widgets.SPLITTER_SIZE
	scroll_h := split_total * _cv.split_ratio
	MIN_PANE :: f32(60)
	if scroll_h < MIN_PANE do scroll_h = MIN_PANE
	if scroll_h > split_total - MIN_PANE do scroll_h = split_total - MIN_PANE
	detail_h := split_total - scroll_h
	im.BeginChild("ConsoleScroll", im.Vec2{0, scroll_h}, {.Borders})
	im.PopStyleVar()

	filter_terms := widgets.search_terms(string(cstring(raw_data(_cv.filter[:]))))

	// The entries the filter and the level toggles let through, in order.
	// Every row has one height, so only the rows on screen are drawn.
	shown := make([dynamic]int, 0, len(log.entries), context.temp_allocator)
	for entry, i in log.entries do if _console_entry_shown(_cv, entry, filter_terms) do append(&shown, i)

	row_h := im.GetTextLineHeightWithSpacing() * 2
	// From one row's top to the next: the row and the gap under it.
	pitch := row_h + im.GetStyle().ItemSpacing.y
	sel_visible := false
	for i, k in shown do if log.entries[i].id == _cv.selected_id {
		sel_visible = true
		// The keys moved the selection: its row comes into view.
		if _cv.scroll_to_sel {
			top, scroll, view_h := f32(k) * pitch, im.GetScrollY(), im.GetWindowHeight()
			if top < scroll || top + row_h > scroll + view_h do im.SetScrollY(max(top - (view_h - row_h) * 0.5, 0))
		}
		break
	}
	_cv.scroll_to_sel = false

	clipper: im.ListClipper
	im.ListClipper_Begin(&clipper, i32(len(shown)), pitch)
	for im.ListClipper_Step(&clipper) do for visible_row in clipper.DisplayStart ..< clipper.DisplayEnd {
		if int(visible_row) >= len(shown) do break
		entry := log.entries[shown[visible_row]]

		// A large level icon spanning both text rows in a left column, then
		// "[hh:mm:ss] message" and a dimmed source line. Alternate rows are
		// the live window bg darkened by ALT_ROW_MUL, keyed off the theme so
		// it tracks whatever background is in use.
		row_start := im.GetCursorScreenPos()
		is_row_selected := entry.id == _cv.selected_id
		if is_row_selected {
			sel := im.GetStyleColorVec4(.Header)^
			p_max := im.Vec2{row_start.x + im.GetContentRegionAvail().x, row_start.y + row_h}
			im.DrawList_AddRectFilled(im.GetWindowDrawList(), row_start, p_max, im.GetColorU32ImVec4(sel))
		} else if visible_row % 2 == 1 {
			ALT_ROW_MUL :: 0.98
			bg := im.GetStyleColorVec4(.WindowBg)^
			alt := im.Vec4{bg.x * ALT_ROW_MUL, bg.y * ALT_ROW_MUL, bg.z * ALT_ROW_MUL, 1}
			p_max := im.Vec2{row_start.x + im.GetContentRegionAvail().x, row_start.y + row_h}
			im.DrawList_AddRectFilled(im.GetWindowDrawList(), row_start, p_max, im.GetColorU32ImVec4(alt))
		}

		// Icon column: left pad, visible glyph, right pad. The glyph is placed
		// by its VISIBLE box (X0/X1, Y0/Y1 are visible offsets from the cursor)
		// so the font's side-bearing doesn't skew it, and vertically centered
		// against the two text rows.
		ICON_PAD_L :: f32(10) // gap left of the icon
		ICON_PAD_R :: f32(8)  // gap between icon and text
		icon_c := strings.clone_to_cstring(_console_level_icon(entry.level), context.temp_allocator)
		im.PushFontFloat(editor_icon_font_lg, ICON_FONT_SIZE_LG) // explicit 26px base
		g := im.FontBaked_FindGlyph(im.GetFontBaked(), im.Wchar(_console_level_codepoint(entry.level)))
		icon_col_w := ICON_PAD_L + (g.X1 - g.X0) + ICON_PAD_R
		icon_pos := im.Vec2{
			row_start.x + ICON_PAD_L - g.X0,
			row_start.y + (row_h - (g.Y0 + g.Y1)) * 0.5,
		}
		im.DrawList_AddText(im.GetWindowDrawList(), icon_pos, im.GetColorU32ImVec4(_console_level_color(entry.level)), icon_c)
		im.PopFont()

		row_w := im.GetContentRegionAvail().x

		// Text column to the right of the icon.
		im.SetCursorScreenPos(im.Vec2{row_start.x + icon_col_w, row_start.y})
		im.BeginGroup()
		// A message of several lines shows its first one here, all of them in
		// the detail pane: the row is two text lines high.
		first, _, rest := strings.partition(entry.message, "\n")
		cmsg := fmt.ctprintf("%s  %s%s", _console_time_str(entry.time), first, " ..." if rest != "" else "")
		// Colours from the theme: the level's hue moved toward its text, and
		// the source line in its disabled text. On the selected row both move
		// further toward the text, to read on the highlight.
		text := im.GetStyleColorVec4(.Text)^
		im.TextColoredUnformatted(_console_text_color(entry.level, ROW_SELECTED_LIFT if is_row_selected else ROW_LIFT), cmsg)
		source_color := _mix(im.GetStyleColorVec4(.TextDisabled)^, text, 0.5 if is_row_selected else 0)
		link := _console_source_layout(_console_loc_name(entry), " (at ", entry.loc.file_path, int(entry.loc.line), ")", source_color)
		im.EndGroup()

		// Reserve exactly row_h of vertical space (regardless of text height)
		// via a real item — an invisible button, so the whole row is also the
		// click target selecting the entry for the detail pane. The items
		// badge draws after it, on top, at the row's right end.
		im.SetCursorScreenPos(row_start)
		// The badge sits on top of the row: without this the row takes its
		// hover and clicks, since imgui gives them to the first item. The
		// source link is no item: it tests the mouse itself, so a plain
		// click on it still reaches the row.
		im.SetNextItemAllowOverlap()
		if im.InvisibleButton(fmt.ctprintf("##crow_%d", entry.id), im.Vec2{max(row_w, 1), row_h}) {
			_cv.selected_id = entry.id
			// What the message is about: a click pings it, a double click
			// selects it. The first item when there are several.
			if len(entry.items) > 0 do _console_ping(entry.items[0])
		}
		// A double click selects what the message is about, or, for a
		// message about nothing, opens where it was logged in the script
		// editor.
		if im.IsItemHovered() && im.IsMouseDoubleClicked(.Left) {
			if len(entry.items) > 0 {
				_console_select(entry.items[0])
			} else if entry.loc.file_path != "" && entry.loc.line > 0 {
				script_editor.open_source(entry.loc.file_path, int(entry.loc.line), "Console")
			}
		}
		// Right click: the row's menu. It opens on the row it was clicked on.
		if im.BeginPopupContextItem(fmt.ctprintf("##crow_menu_%d", entry.id)) {
			_cv.selected_id = entry.id
			if im.MenuItem("Copy") do im.SetClipboardText(console_entry_text(entry, false))
			if im.MenuItem("Copy With Source") do im.SetClipboardText(console_entry_text(entry, true))
			if im.MenuItem("Copy All Shown") do im.SetClipboardText(console_shown_text(_cv, filter_terms))
			im.EndPopup()
		}
		_console_source_link(link, entry.loc.file_path, int(entry.loc.line), source_color)
		// One item needs no badge: the row's click and double click
		// cover it.
		if len(entry.items) > 1 do _console_items_badge(entry, row_start, row_w, row_h)
		// The next row starts exactly one pitch down, whatever this one drew.
		// The empty item is what tells imgui the window reaches that far.
		im.SetCursorScreenPos(im.Vec2{row_start.x, row_start.y + row_h})
		im.Dummy(im.Vec2{0, 0})
	}
	im.ListClipper_End(&clipper)

	// Follow new entries only while nothing is selected — otherwise the
	// auto-scroll fights keyboard navigation. Esc deselects to resume.
	n := len(log.entries)
	if n > _cv.last_count && n > 0 && !sel_visible {
		im.SetScrollY(f32(len(shown)) * pitch)
	}
	_cv.last_count = n

	im.EndChild()

	// Draggable splitter between rows and detail.
	if widgets.splitter("##console_split", false, &scroll_h, &detail_h, MIN_PANE, MIN_PANE) {
		_cv.split_ratio = scroll_h / split_total
	}

	// The keys are the "Console" keymap's commands (the end of this file).

	// Bottom detail pane: full message + source + call stack of the
	// selected entry. No border and no child padding — the splitter gap
	// separates it from the rows above. The text's own breathing room is
	// the read-only input's FramePadding (_draw_console_detail).
	im.PushStyleVarImVec2(.WindowPadding, im.Vec2{0, 0})
	im.BeginChild("ConsoleDetail", im.Vec2{0, 0})
	im.PopStyleVar()
	_draw_console_detail()
	im.EndChild()
}

// Gap between the pane edge and the detail text. The pane itself has no
// padding, so this is set on whatever draws the text.
@(private = "file") DETAIL_TEXT_PAD :: im.Vec2{8, 8}

_draw_console_detail :: proc() {
	sel: ^log.Entry
	for &e in log.entries {
		if e.id == _cv.selected_id {
			sel = &e
			break
		}
	}
	if sel == nil {
		im.SetCursorPos(im.GetCursorPos() + DETAIL_TEXT_PAD)
		im.TextDisabled("Select a log entry to see details")
		return
	}

	// The detail text is in the level's colour moved toward the theme's text
	// colour, so it keeps the level's hue and gains contrast in a dark and a
	// light theme alike.
	im.PushStyleColorImVec4(.Text, _console_text_color(sel.level, ROW_LIFT))
	defer im.PopStyleColor()

	// One read-only, frameless multiline input as tall as its text holds the
	// whole detail: the message, where it was logged and the call stack, so
	// any part of it is selectable and copied in one piece. Plain im.Text
	// can't be mouse-selected, and a selection cannot cross two items. The
	// input draws its text invisible: the lines are drawn over it in their
	// own colours, the message in the level's and the rest dimmed, with each
	// file:line a link that Ctrl+click (Cmd+click on macOS) opens in the
// script editor.
	text_color := im.GetStyleColorVec4(.Text)^
	source_color := im.GetStyleColorVec4(.TextDisabled)^
	lines := make([dynamic]Detail_Line, context.temp_allocator)
	for line in strings.split_lines(fmt.tprintf("%s  %s", _console_time_str(sel.time), sel.message), context.temp_allocator) {
		append(&lines, Detail_Line{text = line, color = text_color})
	}
	_detail_link_line(&lines, _console_loc_name(sel^), " (at ", sel.loc.file_path, int(sel.loc.line), ")", source_color)
	if stack := log.entry_stack(sel); len(stack) > 0 {
		for line in stack {
			if name, file, at, ok := log.stack_line_location(line); ok {
				_detail_link_line(&lines, name, "  ", file, at, "", source_color)
			} else {
				append(&lines, Detail_Line{text = line, color = source_color})
			}
		}
	} else if sel.owns_loc {
		append(&lines, Detail_Line{text = "Call stack: available in debug app builds only (run app with -debug).", color = source_color})
	} else if !ODIN_DEBUG {
		append(&lines, Detail_Line{text = "Call stack: available in debug editor builds only (build with -debug).", color = source_color})
	} else {
		append(&lines, Detail_Line{text = "No call stack captured.", color = source_color})
	}
	b := strings.builder_make(context.temp_allocator)
	for l, i in lines {
		if i > 0 do strings.write_byte(&b, '\n')
		strings.write_string(&b, l.text)
	}
	text := strings.to_string(b)
	buf := strings.clone_to_cstring(text, context.temp_allocator)

	// The rows each line wraps into at the input's wrap width, as the input
	// wraps them: the text is drawn over the input's own, row by row.
	font := im.GetFont()
	font_size := im.GetFontSize()
	line_h := im.GetTextLineHeight()
	wrap := max(im.GetContentRegionAvail().x - 2 * DETAIL_TEXT_PAD.x, 1)
	rows := make([dynamic]Detail_Row, context.temp_allocator)
	for &l, li in lines {
		l.cs = strings.clone_to_cstring(l.text, context.temp_allocator)
		bytes := ([^]u8)(l.cs)
		n := len(l.text)
		at := 0
		for {
			stop := n
			if at < n {
				end := im.Font_CalcWordWrapPosition(font, font_size, cstring(&bytes[at]), cstring(&bytes[n]), wrap)
				stop = max(int(uintptr(rawptr(end)) - uintptr(rawptr(bytes))), at + 1)
			}
			append(&rows, Detail_Row{line = li, from = at, to = stop})
			at = stop
			for at < n && (bytes[at] == ' ' || bytes[at] == '\t') do at += 1
			if at >= n do break
		}
	}
	height := f32(len(rows)) * line_h

	// The pane has no padding of its own: the gap above is set here, the gap
	// at the left is the input's frame padding.
	im.SetCursorPosY(im.GetCursorPosY() + DETAIL_TEXT_PAD.y)
	im.PushStyleVarImVec2(.FramePadding, {DETAIL_TEXT_PAD.x, 0})
	im.PushStyleVar(.FrameBorderSize, 0)
	im.PushStyleColorImVec4(.FrameBg, im.Vec4{0, 0, 0, 0})
	im.PushStyleColorImVec4(.Text, im.Vec4{0, 0, 0, 0})
	im.PushIDInt(i32(sel.id))
	im.InputTextMultiline("##console_detail_text", buf, uint(len(text) + 1), im.Vec2{-1, height}, {.ReadOnly, .WordWrap})
	im.PopID()
	im.PopStyleColor(2)
	im.PopStyleVar(2)
	origin := im.GetItemRectMin() + im.Vec2{DETAIL_TEXT_PAD.x, 0}
	im.Dummy(DETAIL_TEXT_PAD)

	// The rows in pieces: before the link, the link, after it. A link that
	// wraps over rows lights as one when the mouse is on any of its pieces.
	Piece :: struct {
		at, size: im.Vec2,
		line:     int,
		link:     bool,
		begin:    cstring,
		end:      cstring,
	}
	pieces := make([dynamic]Piece, context.temp_allocator)
	lit_line := -1
	for r, ri in rows {
		l := &lines[r.line]
		bytes := ([^]u8)(l.cs)
		pos := origin + im.Vec2{0, f32(ri) * line_h}
		cuts := [4]int{r.from, clamp(l.link_from, r.from, r.to), clamp(l.link_to, r.from, r.to), r.to}
		for k in 0 ..< 3 {
			a, z := cuts[k], cuts[k + 1]
			if z <= a do continue
			p := Piece{at = pos, line = r.line, link = k == 1 && l.file != "", begin = cstring(&bytes[a]), end = cstring(&bytes[z])}
			p.size = {im.CalcTextSize(p.begin, p.end).x, line_h}
			if p.link && lit_line < 0 && _console_link_under(p.at, p.size) && _console_link_open(l.file, l.line) do lit_line = r.line
			append(&pieces, p)
			pos.x += p.size.x
		}
	}
	draw := im.GetWindowDrawList()
	for p in pieces {
		color := im.GetColorU32ImVec4(lines[p.line].color)
		if p.link && p.line == lit_line {
			color = im.GetColorU32(.TextLink)
			_console_link_underline(p.at, {p.size.x, im.GetFontSize()})
		}
		im.DrawList_AddText(draw, p.at, color, p.begin, p.end)
	}
}

// Appends "name<before>file:line<after>" with file:line as its link, or the
// name alone when there is no place to open.
@(private = "file")
_detail_link_line :: proc(lines: ^[dynamic]Detail_Line, name, before, file: string, line: int, after: string, color: im.Vec4) {
	if file == "" || line <= 0 {
		append(lines, Detail_Line{text = name, color = color})
		return
	}
	link := fmt.tprintf("%s:%d", file, line)
	from := len(name) + len(before)
	append(lines, Detail_Line{
		text = fmt.tprintf("%s%s%s%s", name, before, link, after), color = color,
		file = file, line = line, link_from = from, link_to = from + len(link),
	})
}


// One line of the detail text: its text and colour, and the file:line it
// names, if any, with the bytes of the text that show it.
@(private = "file")
Detail_Line :: struct {
	text:               string,
	cs:                 cstring,
	color:              im.Vec4,
	file:               string,
	line:               int,
	link_from, link_to: int,
}

// One row of the detail text as it wraps: a byte range of one line.
@(private = "file")
Detail_Row :: struct {
	line, from, to: int,
}

// Where a link sits: the place _console_source_layout left for its text.
@(private = "file")
Source_Link :: struct {
	at, size: im.Vec2,
	label:    cstring, // "file:line", "" when there is no place to open
}

// Lays out "name<before>file:line<after>" as one line of text in `color`,
// leaving the place of file:line empty for _console_source_link, which comes
// after any item the link must sit on top of.
@(private = "file")
_console_source_layout :: proc(name, before, file: string, line: int, after: string, color: im.Vec4) -> Source_Link {
	if file == "" || line <= 0 {
		im.TextColoredUnformatted(color, strings.clone_to_cstring(name, context.temp_allocator))
		return {}
	}
	im.TextColoredUnformatted(color, fmt.ctprintf("%s%s", name, before))
	im.SameLine(0, 0)
	link := Source_Link{at = im.GetCursorScreenPos(), label = fmt.ctprintf("%s:%d", file, line)}
	link.size = im.CalcTextSize(link.label)
	im.Dummy(link.size)
	if after != "" {
		im.SameLine(0, 0)
		im.TextColoredUnformatted(color, strings.clone_to_cstring(after, context.temp_allocator))
	}
	return link
}

// The link in the place `link` left, in the text's colour, lit as a link
// while Ctrl or Cmd is held over it (_console_link_open).
@(private = "file")
_console_source_link :: proc(link: Source_Link, file: string, line: int, color: im.Vec4) {
	if link.label == "" do return
	lit := _console_link_under(link.at, link.size) && _console_link_open(file, line)
	if lit do _console_link_underline(link.at, link.size)
	shown := im.GetColorU32(.TextLink) if lit else im.GetColorU32ImVec4(color)
	im.DrawList_AddText(im.GetWindowDrawList(), link.at, shown, link.label)
}

// The key held to open a file:line link: Ctrl, or Cmd on macOS, where
// imgui reports either one as the other.
@(private = "file")
LINK_KEY :: "Cmd" when ODIN_OS == .Darwin else "Ctrl"

// Whether the mouse is on a file:line link at `at`, `size`, hit-tested by
// hand so a plain click goes through to the row or the text under it. The
// detail text is a multiline input, a child window of its own, and stays the
// active item after a selection.
@(private = "file")
_console_link_under :: proc(at, size: im.Vec2) -> bool {
	return im.IsWindowHovered(im.HoveredFlags_ChildWindows | im.HoveredFlags_AllowWhenBlockedByActiveItem) && im.IsMouseHoveringRect(at, at + size)
}

// The link under the mouse: it says LINK_KEY+click opens it. With Ctrl or
// Cmd held it is lit, with the hand cursor, and a click opens the file at
// the line in the script editor (External Tools > Script Editor in
// Settings). Returns whether it is lit: the caller draws it in the theme's
// link colour, underlined (_console_link_underline).
@(private = "file")
_console_link_open :: proc(file: string, line: int) -> bool {
	widgets.tooltip_unchecked(fmt.ctprintf("%s+click opens %s:%d in the script editor", LINK_KEY, file, line))
	io := im.GetIO()
	if !io.KeyCtrl && !io.KeySuper do return false
	im.SetMouseCursor(.Hand)
	if im.IsMouseClicked(.Left) do script_editor.open_source(file, line, "Console")
	return true
}

@(private = "file")
_console_link_underline :: proc(at, size: im.Vec2) {
	y := at.y + size.y - 1
	im.DrawList_AddLine(im.GetWindowDrawList(), {at.x, y}, {at.x + size.x, y}, im.GetColorU32(.TextLink))
}

// Clears the log when "Clear on Play" is on. Both ways of playing call it:
// a build-and-run from the toolbar, and Simulate as it leaves edit mode.
// Simulate fires that AFTER its own checks pass, so a start that fails with
// "no sim host" leaves the error where it can be read.
console_clear_on_play :: proc() {
	if !_console_clear_on_play do return
	log.clear()
}

// "<icon> 12" for a level toggle. Capped at 999+ so the toggles keep one width
// once the log is long. The ### id keeps the button's id stable while the
// count changes, so a press is not lost on the frame a new entry lands.
_console_count_label :: proc(icon: cstring, n: int) -> cstring {
	if n > 999 do return fmt.ctprintf("%s 999+###%s", icon, icon)
	return fmt.ctprintf("%s %d###%s", icon, n, icon)
}

// An entry as the row menu copies it: "[hh:mm:ss] message", and with
// `source` the line under it, "procedure (at file:line)". Temp.
console_entry_text :: proc(entry: log.Entry, source: bool) -> cstring {
	if !source do return fmt.ctprintf("%s  %s", _console_time_str(entry.time), entry.message)
	return fmt.ctprintf("%s  %s\n%s", _console_time_str(entry.time), entry.message, _console_loc_line(entry))
}

// Every entry the window's level toggles and filter show, one per line,
// oldest first. Temp.
console_shown_text :: proc(cv: ^_Console_Window, filter_terms: []string) -> cstring {
	b := strings.builder_make(context.temp_allocator)
	for entry in log.entries {
		if !_console_entry_shown(cv, entry, filter_terms) do continue
		fmt.sbprintf(&b, "%s  %s\n", _console_time_str(entry.time), entry.message)
	}
	return strings.clone_to_cstring(strings.to_string(b), context.temp_allocator)
}

// Whether the copy's level toggles and text filter show the entry.
@(private = "file")
_console_entry_shown :: proc(cv: ^_Console_Window, entry: log.Entry, filter_terms: []string) -> bool {
	switch entry.level {
	case .Info:
		if !cv.show_info do return false
	case .Warning:
		if !cv.show_warning do return false
	case .Error:
		if !cv.show_error do return false
	}
	return widgets.search_match(entry.message, filter_terms)
}

// --- Commands and keymap -------------------------------------------------------
//
// The keymap resolver runs these before the windows draw (editor/keymap). They
// act on the last clicked Console copy, which is the focused one while its
// keymap resolves. The rows are the ones its filters show.

// The last clicked copy's state, nil before its first draw.
@(private = "file")
_console_keys_window :: proc() -> ^_Console_Window {
	w := wnd.last("Console")
	if w == nil do return nil
	return (^_Console_Window)(w.data)
}

// Up and Down select the previous or next shown row. With nothing selected
// both start at the newest.
@(private = "file")
_console_nav_step :: proc(step: int) {
	cv := _console_keys_window()
	if cv == nil do return
	filter_terms := widgets.search_terms(string(cstring(raw_data(cv.filter[:]))))
	visible_ids := make([dynamic]u64, 0, len(log.entries), context.temp_allocator)
	for entry in log.entries do if _console_entry_shown(cv, entry, filter_terms) do append(&visible_ids, entry.id)
	if len(visible_ids) == 0 do return
	cur := -1
	for id, i in visible_ids {
		if id == cv.selected_id {
			cur = i
			break
		}
	}
	next := cur + step
	if cur == -1 {
		cv.selected_id = visible_ids[len(visible_ids) - 1]
	} else if next >= 0 && next < len(visible_ids) {
		cv.selected_id = visible_ids[next]
	}
	cv.scroll_to_sel = true
}

@(command={name="Console/Select Down", palette=false, help="Selects the next entry"})
console_select_down :: proc() { _console_nav_step(1) }

@(command={name="Console/Select Up", palette=false, help="Selects the previous entry"})
console_select_up :: proc() { _console_nav_step(-1) }

// Escape clears the selection, so the rows follow new entries again.
@(command={name="Console/Clear Selection", enabled=console_can_clear_selection, help="Deselects the entry, so the list follows new entries again"})
console_clear_selection :: proc() { _console_keys_window().selected_id = 0 }

console_can_clear_selection :: proc() -> bool {
	cv := _console_keys_window()
	if cv == nil do return keymap.disabled("The Console is not open")
	if cv.selected_id == 0 do return keymap.disabled("No entry is selected")
	return true
}

@(keymap={name="Console", window="Console"})
console_keymap :: proc(km: ^keymap.Keymap) {
	keymap.bind(km, "Down", "Console/Select Down", repeat = true)
	keymap.bind(km, "Up", "Console/Select Up", repeat = true)
	keymap.bind(km, "Escape", "Console/Clear Selection")
}
