package inspector

import "core:c"
import "core:fmt"
import "core:mem"
import "core:reflect"
import "base:runtime"
import strings "core:strings"
import im "moonhug:external/odin-imgui"
import "moonhug:editor/widgets"
import core "moonhug:libs/core"

ICON_MD_DRAG_INDICATOR :: "\ue945" // drag_indicator (array row reorder grip)

// Row-reorder drag, identified by the array's field pointer. The data is NOT
// touched while dragging: rows keep their order, an insertion line (hierarchy
// style) marks the target slot, and the drop applies one move inside a
// comp_snapshot/comp_commit pair — a single undo step.
_reorder_array: rawptr
_reorder_index: int  // source row
_reorder_target: int // insertion slot 0..count, recomputed every drawn frame
_reorder_row_left: f32

REORDER_LINE_COLOR :: im.Vec4{1, 0.8, 0, 1} // hierarchy's drop indicator

// Applies the pending move when the mouse is released. Runs at the top of the
// array's draw, so the slot shown by last frame's line is what lands.
_reorder_apply_if_released :: proc(array_ptr: rawptr, data: rawptr, elem_size: int, count: int) {
	if _reorder_array != array_ptr || im.IsMouseDown(.Left) do return
	from := _reorder_index
	slot := _reorder_target
	_reorder_array = nil
	_reorder_index = -1

	to := slot > from ? slot - 1 : slot
	if from == to || from < 0 || from >= count || to < 0 || to >= count do return
	sess := structural_edit_begin("Reorder Element")
	move_array_element(data, elem_size, from, to)
	structural_edit_end(&sess)
}

// Insertion slot past the last row. Runs right after the row loop, so the
// cursor sits below everything the last element drew - expanded contents
// included - and the line lands after all of it, like the between-row lines.
_draw_reorder_tail :: proc(array_ptr: rawptr, count: int) {
	if _reorder_array != array_ptr || _reorder_target != count do return
	dl := im.GetWindowDrawList()
	x1 := im.GetWindowPos().x + im.GetWindowWidth() - widgets.window_padding().x
	y := im.GetCursorScreenPos().y - im.GetStyle().ItemSpacing.y * 0.5
	im.DrawList_AddLine(dl, im.Vec2{_reorder_row_left, y}, im.Vec2{x1, y},
		im.GetColorU32ImVec4(REORDER_LINE_COLOR), 3.0)
}

// One grip per array row, shared by dynamic and fixed arrays. Transparent at
// rest, tinted on the source row while a drag is live. Rows draw top to bottom,
// so the target slot is the first row whose grip center is below the mouse.
_draw_reorder_grip :: proc(array_ptr: rawptr, i: int, count: int) {
	style := im.GetStyle()
	held := _reorder_array == array_ptr && _reorder_index == i
	im.PushStyleColorImVec4(.Button,
		held ? style.Colors[im.Col.ButtonActive] : im.Vec4{0, 0, 0, 0})
	im.Button(ICON_MD_DRAG_INDICATOR + "###drag")
	im.PopStyleColor(1)

	if im.IsItemActivated() {
		_reorder_array = array_ptr
		_reorder_index = i
		_reorder_target = i
	}
	if _reorder_array == array_ptr {
		rect_min := im.GetItemRectMin()
		rect_max := im.GetItemRectMax()
		if i == 0 {
			_reorder_target = count // sentinel: below the last row
			_reorder_row_left = rect_min.x
		}
		if _reorder_target == count && im.GetMousePos().y < (rect_min.y + rect_max.y) * 0.5 {
			_reorder_target = i
			dl := im.GetWindowDrawList()
			x1 := im.GetWindowPos().x + im.GetWindowWidth() - widgets.window_padding().x
			y := rect_min.y - style.ItemSpacing.y * 0.5
			im.DrawList_AddLine(dl, im.Vec2{rect_min.x, y}, im.Vec2{x1, y},
				im.GetColorU32ImVec4(REORDER_LINE_COLOR), 3.0)
		}
	}
	im.SameLine()
}

// draw_inspector_array draws a dynamic or fixed array field. Called from the inspector when a field type is an array.
draw_inspector_array :: proc(field_ptr: rawptr, field_tid: typeid, label: cstring) {
	draw_inspector_array_multi(field_ptr, field_tid, label, 0)
}

// The array field, multi-selection aware.
//
// `array_offset` locates this array field on a peer object. Element storage is
// somewhere else entirely for a dynamic array (its own allocation), so the peer
// list is rebased onto each peer's storage before the rows draw — after that,
// element i is at i*elem_size on every object and the rows multi-edit like any
// other field.
//
// Unity's model, which this follows: the array is NOT hidden under a
// multi-selection. Rows are drawn up to the SHORTEST length across the
// selection, each row showing its own mixed-value dash. Rows past that length
// have no counterpart to edit, so they are not shown.
//
// `inline` (the field's `inline` tag) draws the elements at the field's level
// with no foldout and no size line, the way an inline struct draws its fields.
draw_inspector_array_multi :: proc(field_ptr: rawptr, field_tid: typeid, label: cstring, array_offset: uintptr, inline := false) {
	ti := runtime.type_info_base(type_info_of(field_tid))

	if info, ok := ti.variant.(^runtime.Type_Info_Dynamic_Array); ok {
		da := (^runtime.Raw_Dynamic_Array)(field_ptr)
		draw_dynamic_array(da, info.elem, field_ptr, field_tid, label, array_offset, inline)
	} else if info, ok := ti.variant.(^runtime.Type_Info_Array); ok {
		draw_fixed_array(field_ptr, info.count, info.elem, field_tid, label, array_offset, inline)
	} else {
		im.TextColored(im.Vec4{1, 0, 0, 1}, "Not an array type")
	}
}

// is_array_type returns true if the typeid is a dynamic or fixed array.
is_array_type :: proc(tid: typeid) -> bool {
	ti := runtime.type_info_base(type_info_of(tid))
	_, is_dyn := ti.variant.(^runtime.Type_Info_Dynamic_Array)
	_, is_fixed := ti.variant.(^runtime.Type_Info_Array)
	return is_dyn || is_fixed
}

// A list's length, dimmed, after its name on the foldout's row.
@(private = "file")
_array_count_text :: proc(text: string) {
	im.SameLine()
	im.AlignTextToFramePadding()
	im.TextDisabled("%s", strings.clone_to_cstring(text, context.temp_allocator))
}

draw_fixed_array :: proc(ptr: rawptr, count: int, elem_ti: ^runtime.Type_Info, field_tid: typeid, label: cstring, array_offset: uintptr = 0, inline := false) {
	if !inline {
		tree_open := row_foldout(label)
		draw_field_context_menu(ptr, field_tid)
		_array_count_text(fmt.tprintf("[%d]", count))
		if !tree_open do return
	}
	defer if !inline do im.TreePop()

	readonly := core.inspector_is_readonly()
	_reorder_apply_if_released(ptr, ptr, elem_ti.size, count)

	// The storage IS the field, and the length is fixed by the type, so every
	// peer has the same count — only the base moves.
	multi_prev := multi_rebase_to_fixed_array(array_offset)
	defer multi_rebase_end(multi_prev)

	for i in 0 ..< count {
		im.PushIDInt(c.int(i))
		if !readonly do _draw_reorder_grip(ptr, i, count)
		elem_ptr := rawptr(uintptr(ptr) + uintptr(i * elem_ti.size))
		sub_label := fmt.tprintf("[%d]", i)
		draw_array_element(elem_ptr, elem_ti.id, strings.clone_to_cstring(sub_label, context.temp_allocator), uintptr(i * elem_ti.size))
		im.PopID()
	}
	_draw_reorder_tail(ptr, count)
}

// What the "+ Add" and "x" buttons DO, separated from the buttons so they can be
// driven without a UI.
//
// `peers` is the PRE-REBASE list, whose bases are component bases: the op finds
// each peer's array at `base + array_offset`. The rebased list the rows use
// points at element storage instead, and also drops peers whose array is empty —
// which are exactly the peers an Add must still reach.
//
// Every selected object grows or shrinks too, so a new row is immediately
// editable across the whole selection rather than being hidden by truncation,
// and the whole thing is ONE undo step rather than one per object.
array_add_element :: proc(da: ^runtime.Raw_Dynamic_Array, array_offset: uintptr, elem_ti: ^runtime.Type_Info, peers: []Multi_Peer) {
	multi_array_structural(.Append, da, array_offset, elem_ti, 0, peers, "Add Element")
}

array_remove_element :: proc(da: ^runtime.Raw_Dynamic_Array, array_offset: uintptr, elem_ti: ^runtime.Type_Info, index: int, peers: []Multi_Peer) {
	multi_array_structural(.Remove, da, array_offset, elem_ti, index, peers, "Remove Element")
}

ARRAY_REMOVE_BTN_W :: f32(24)

draw_dynamic_array :: proc(da: ^runtime.Raw_Dynamic_Array, elem_ti: ^runtime.Type_Info, field_ptr: rawptr, field_tid: typeid, label: cstring, array_offset: uintptr = 0, inline := false) {
	if !inline {
		tree_open := row_foldout(label)
		draw_field_context_menu(field_ptr, field_tid)
		// The length on the list's own row, so a folded list says how long
		// it is. Mixed across a selection, it is the mixed marker.
		if multi_active() && multi_array_len_mixed(array_offset, da.len) {
			_array_count_text(fmt.tprintf("[%s]", MIXED_VALUE_TEXT))
		} else {
			_array_count_text(fmt.tprintf("[%d]", da.len))
		}
		if !tree_open do return
	}
	defer if !inline do im.TreePop()

	// Rows are drawn up to the SHORTEST length across the selection: past that
	// there is no counterpart on some object, so there is nothing to edit. The
	// size row says so rather than silently showing a short list.
	// Both questions are asked BEFORE the rebase: they are about the array fields
	// on the peer OBJECTS, and the rebase replaces those with element storage.
	// It can also empty the peer list (a peer whose array is empty has no rows
	// to pair with), so "is this a multi-selection" has to be captured here too.
	is_multi := multi_active()
	len_mixed := is_multi && multi_array_len_mixed(array_offset, da.len)
	multi_prev, common_len := multi_rebase_to_dynamic_array(array_offset, da.len, elem_ti.size)
	defer multi_rebase_end(multi_prev)

	if inline {
		// No size line: the rows are the field's content.
	} else if len_mixed {
		// The dash is the mixed marker every other field uses. The counts spell
		// out what it means for a list, since "mixed length" alone does not say
		// why some rows are missing.
		im.TextDisabled("Size: %s - this object %d, showing %d common",
			MIXED_VALUE_TEXT, da.len, common_len)
	}

	readonly := core.inspector_is_readonly()

	// Reorder stays single-object: it permutes rows, and a permutation of one
	// array means nothing on a peer whose contents differ. Unity suppresses drag
	// reordering under a multi-selection for the same reason.
	reorder_readonly := readonly || is_multi

	_reorder_apply_if_released(field_ptr, da.data, elem_ti.size, da.len)

	draw_count := common_len if is_multi else da.len

	to_remove := -1
	for i in 0 ..< draw_count {
		im.PushIDInt(c.int(i))
		// The row's first line, where the remove button goes whatever the
		// element draws under it.
		row_pos := im.GetCursorScreenPos()
		if !reorder_readonly do _draw_reorder_grip(field_ptr, i, da.len)
		elem_ptr := rawptr(uintptr(da.data) + uintptr(i * elem_ti.size))
		// Every element keeps the fold column before its index, empty unless
		// it folds, so the indices of a list line up. An element that folds
		// carries its index as the foldout's name, whose arrow goes in the
		// column. Any other element has the index, then its value.
		im.SetCursorPosX(im.GetCursorPosX() + fold_column_w())
		folds := element_folds(elem_ti.id)
		// After a folding element's index, with a gap: the same place folded
		// and unfolded.
		REMOVE_GAP :: f32(12)
		remove_x := im.GetCursorScreenPos().x + im.CalcTextSize(fmt.ctprintf("%d", i)).x + REMOVE_GAP
		if !folds {
			im.AlignTextToFramePadding()
			im.Text("%d:", i)
			im.SameLine()
		}
		// The remove button and, with `expand` on the array field, the arrow
		// take their width from the element, not from the row.
		expands := expand_shown(elem_ptr, elem_ti.id)
		trailing := ARRAY_REMOVE_BTN_W + (expands ? EXPAND_BTN_W : 0)
		current_field_trailing_w = trailing
		im.SetNextItemWidth(im.GetContentRegionAvail().x - trailing)
		draw_array_element(elem_ptr, elem_ti.id, folds ? fmt.ctprintf("%d###val", i) : "##val", uintptr(i * elem_ti.size))
		current_field_trailing_w = 0
		open := false
		if expands {
			im.SameLine(0, 0)
			ref, _ := expand_ref(elem_ptr, elem_ti.id)
			open = expand_arrow(ref)
		}
		// The remove button: after a value on the same line, and for a
		// folding element after its index on the row's first line. That
		// element has drawn its rows under the line by now, so the button is
		// placed there and the cursor put back after it.
		after := im.GetCursorScreenPos()
		if folds {
			im.SetCursorScreenPos({remove_x, row_pos.y})
		} else {
			im.SameLine(0, 0)
		}
		if readonly {
			im.BeginDisabled(true)
		}
		if im.Button("x", {ARRAY_REMOVE_BTN_W, 0}) {
			to_remove = i
		}
		if readonly {
			im.EndDisabled()
		}
		if folds do im.SetCursorScreenPos(after)
		if open {
			ref, _ := expand_ref(elem_ptr, elem_ti.id)
			draw_expanded_asset(ref)
		}
		im.PopID()
	}
	_draw_reorder_tail(field_ptr, draw_count)

	if readonly {
		im.BeginDisabled(true)
	}
	if im.Button("+ Add") && !readonly {
		array_add_element(da, array_offset, elem_ti, multi_prev.peers)
	}
	if readonly {
		im.EndDisabled()
	}

	if to_remove >= 0 && !readonly {
		array_remove_element(da, array_offset, elem_ti, to_remove, multi_prev.peers)
	}
}

// Whether a list element of this type draws as a foldout: a struct that
// reaches the funnel's end of chain, where a nested struct folds under its
// name (draw_inspector_default).
element_folds :: proc(tid: typeid) -> bool {
	return !is_row_kind(tid) && len(_chain_of(tid)) == 0 && reflect.is_struct(type_info_of(tid))
}

// draw_array_element draws one element the way the field loop draws a field:
// its chain, an empty one for a type without steps, inside the row's edit.
// The reorder grip and the remove button sit outside it.
//
// `elem_offset` is the element's byte offset within the array's element storage.
// The peer list has already been rebased onto each peer's storage, so this
// addresses the same element on every selected object.
draw_array_element :: proc(ptr: rawptr, elem_tid: typeid, label: cstring, elem_offset: uintptr = 0) {
	prev_changed := inspector_changed
	inspector_changed = false
	ectx := Ctx{ptr = ptr, tid = elem_tid, label = label, offset = elem_offset, name = "Element", nested = true, _row = true, _element = true, _chain = _chain_of(elem_tid)}
	_draw_row(&ectx)
	if prev_changed || inspector_changed do inspector_changed = true
	if !ectx.menu_drawn do draw_field_context_menu(ptr, elem_tid)
}

append_dynamic_array_element :: proc(da: ^runtime.Raw_Dynamic_Array, elem_ti: ^runtime.Type_Info) -> bool {
	elem_size := elem_ti.size
	if elem_size == 0 do return false

	// Use context allocator if the array's allocator was never set (e.g. after JSON load or default-init)
	if da.allocator.procedure == nil do da.allocator = context.allocator

	new_len := da.len + 1
	if new_len > da.cap {
		new_cap := max(da.cap * 2, 1)
		new_data, err := mem.alloc(new_cap * elem_size, mem.DEFAULT_ALIGNMENT, da.allocator)
		if err != .None do return false
		if da.len > 0 do mem.copy(new_data, da.data, da.len * elem_size)
		old_data := da.data
		da.data = new_data
		da.cap = new_cap
		mem.free(old_data, da.allocator)
	}
	if da.data == nil do return false

	slot := rawptr(uintptr(da.data) + uintptr(da.len * elem_size))
	mem.zero(slot, elem_size)
	da.len = new_len
	return true
}

// Removes the element at `from` and re-inserts it at `to`, shifting the range
// between them by one slot.
move_array_element :: proc(data: rawptr, elem_size: int, from, to: int) {
	if from == to || from < 0 || to < 0 || elem_size == 0 || data == nil do return
	tmp, err := mem.alloc_bytes(elem_size, mem.DEFAULT_ALIGNMENT, context.temp_allocator)
	if err != .None do return
	src := rawptr(uintptr(data) + uintptr(from * elem_size))
	dst := rawptr(uintptr(data) + uintptr(to * elem_size))
	mem.copy(raw_data(tmp), src, elem_size)
	if to < from {
		// shift [to, from) right by one
		mem.copy(rawptr(uintptr(data) + uintptr((to + 1) * elem_size)), dst, (from - to) * elem_size)
	} else {
		// shift (from, to] left by one
		mem.copy(src, rawptr(uintptr(data) + uintptr((from + 1) * elem_size)), (to - from) * elem_size)
	}
	mem.copy(dst, raw_data(tmp), elem_size)
}

remove_dynamic_array_element :: proc(da: ^runtime.Raw_Dynamic_Array, elem_ti: ^runtime.Type_Info, index: int) {
	if index < 0 || index >= da.len do return
	elem_size := elem_ti.size
	src := rawptr(uintptr(da.data) + uintptr((index + 1) * elem_size))
	dst := rawptr(uintptr(da.data) + uintptr(index * elem_size))
	n_bytes := (da.len - 1 - index) * elem_size
	if n_bytes > 0 {
		mem.copy(dst, src, n_bytes)
	}
	last_slot := rawptr(uintptr(da.data) + uintptr((da.len - 1) * elem_size))
	mem.zero(last_slot, elem_size)
	da.len -= 1
}
