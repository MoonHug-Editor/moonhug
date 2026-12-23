package inspector

import "base:intrinsics"
import "core:fmt"
import "core:math"
import im "moonhug:external/odin-imgui"
import "moonhug:editor/widgets"
import core "moonhug:libs/core"
import "moonhug:libs/log"

Min_Value :: union { int, f64 }


// Holds an int, f32 or f64 field at `min_value` or above.
decorator_min :: proc(ctx: ^DrawContext, min_value: Min_Value) {
	if !field_shown(ctx) || ctx.is_pre do return
	if ctx.field_ptr == nil do return
	switch ctx.field_type {
	case typeid_of(int):
		v, ok := min_value.(int)
		if !ok do return
		ptr := cast(^int)ctx.field_ptr
		if ptr^ < v do ptr^ = v
	case typeid_of(f32):
		val: f32
		switch v in min_value {
		case int:  val = f32(v)
		case f64:  val = f32(v)
		}
		ptr := cast(^f32)ctx.field_ptr
		if ptr^ < val do ptr^ = val
	case typeid_of(f64):
		val: f64
		switch v in min_value {
		case int:  val = f64(v)
		case f64:  val = v
		}
		ptr := cast(^f64)ctx.field_ptr
		if ptr^ < val do ptr^ = val
	case:
	}
}

// Draws the field as a slider with a value box and holds it inside the range.
//
// widgets.slider_float replaces the drag field. int and f32 fields, anything
// else is left alone.
decorator_range :: proc(ctx: ^DrawContext, min_value: Min_Value, max_value: Min_Value) {
	if !ctx.is_pre do return
	if ctx.field_ptr == nil do return

	as_f32 :: proc(v: Min_Value) -> f32 {
		switch n in v {
		case int: return f32(n)
		case f64: return f32(n)
		}
		return 0
	}
	lo, hi := as_f32(min_value), as_f32(max_value)
	if hi <= lo do return

	label := ctx.field_label
	switch ctx.field_type {
	case typeid_of(f32):
		ptr := cast(^f32)ctx.field_ptr
		if widgets.slider_float(field_row(label), ptr, lo, hi) {
			mark_inspector_changed()
		}
	case typeid_of(int):
		ptr := cast(^int)ctx.field_ptr
		v := f32(ptr^)
		if widgets.slider_float(field_row(label), &v, lo, hi, "%.0f") {
			ptr^ = int(math.round(v))
			mark_inspector_changed()
		}
	case:
		return // not a numeric field: leave the normal drawer alone
	}
	ctx.is_visible = false
	ctx.handled_draw = true
}

// Draws `text` as a bold section heading above the field.
decorator_header :: proc(ctx: ^DrawContext, text:cstring = "") {
	if !field_shown(ctx) || !ctx.is_pre do return

	im.Dummy({0, 4})
	if widgets.font_headers != nil {
		im.PushFontFloat(widgets.font_headers, 0)
		im.TextUnformatted(text)
		im.PopFont()
	} else {
		im.TextUnformatted(text)
	}
}

// Shows `desc` as the field's tooltip.
decorator_tooltip :: proc(ctx: ^DrawContext, desc:cstring) {
	if !field_shown(ctx) || ctx.is_pre do return

	// Multi-row drawers (like unions) report hover for their own header row
	// so the tooltip does not cover their expanded child fields.
	if ctx.has_tooltip_hover {
		if ctx.tooltip_hovered do widgets.tooltip_unchecked(desc)
		return
	}

	// Through the shared tooltip so debug tooltips can add the tag that put this
	// decorator on the field.
	widgets.tooltip(desc)
}

// Draws `text` in a help box under the field (widgets.help_box). `kind` is
// "info" (the default), "warning" or "error" and picks the icon and color.
decorator_help :: proc(ctx: ^DrawContext, text: cstring, kind: cstring = "info") {
	if !field_shown(ctx) || ctx.is_pre do return
	k: widgets.Message_Kind
	switch string(kind) {
	case "info":    k = .Info
	case "warning": k = .Warning
	case "error":   k = .Error
	case:           fmt.panicf("decor:help kind=%q, it is info, warning or error", kind)
	}
	widgets.help_box(k, string(text))
}

// Draws a separator line above the field.
decorator_separator :: proc(ctx: ^DrawContext) {
	if ctx == nil do return
	if field_shown(ctx) && ctx.is_pre do im.Separator()
}

// Hides the field from the inspector.
@(reserved)
decorator_hide :: proc(ctx: ^DrawContext)
{
	if(ctx.is_pre)
	{
		ctx.is_visible = false
	}
}

// Draws the field disabled: it shows its value and cannot be edited.
decorator_readonly :: proc(ctx: ^DrawContext) {
	if ctx.is_pre {
		im.BeginDisabled()
	}
    else {
		im.EndDisabled()
    }
}

// Draws a [4]f32 or [3]f32 field as one wide color swatch across the value
// column. A click opens the picker, which has the number fields.
decorator_color :: proc(ctx: ^DrawContext) {
	if !ctx.is_pre do return
	if ctx.field_ptr == nil do return
	label := ctx.field_label
	switch ctx.field_type {
	case typeid_of([4]f32):
		if color_swatch_field(field_row(label), cast(^[4]f32)ctx.field_ptr, alpha = true) {
			mark_inspector_changed()
		}
		ctx.is_visible = false
		ctx.handled_draw = true
	case typeid_of([3]f32):
		rgb := cast(^[3]f32)ctx.field_ptr
		rgba := [4]f32{rgb.x, rgb.y, rgb.z, 1}
		if color_swatch_field(field_row(label), &rgba, alpha = false) {
			rgb^ = rgba.xyz
			mark_inspector_changed()
		}
		ctx.is_visible = false
		ctx.handled_draw = true
	case:
	}
}

// A color as one swatch as wide as the item about to be drawn, with a popup
// picker behind a click. `row_label` is the row's "##id" label. Returns
// whether the color changed. A color with alpha shows half of the swatch
// see-through over a checkerboard.
//
// While the picker is open the row's undo bracket follows the picker's
// drags, not the swatch (field_edit_row_hold).
color_swatch_field :: proc(row_label: cstring, color: ^[4]f32, alpha: bool) -> (changed: bool) {
	size := im.Vec2{im.CalcItemWidth(), im.GetFrameHeight()}
	flags: im.ColorEditFlags = {.NoTooltip}
	flags += {.AlphaPreviewHalf} if alpha else {.NoAlpha}
	im.PushID(row_label)
	defer im.PopID()
	if im.ColorButton("##swatch", color^, flags, size) do im.OpenPopup("picker")
	if im.BeginPopup("picker") {
		field_edit_row_hold()
		picker: im.ColorEditFlags = {.AlphaBar, .AlphaPreviewHalf} if alpha else {.NoAlpha}
		if im.ColorPicker4("##picker", color, picker) do changed = true
		im.EndPopup()
	}
	return
}

// Edits a quaternion field ([4]f32) as XYZ Euler angles in degrees.
decorator_euler :: proc(ctx: ^DrawContext) {
	if !ctx.is_pre do return
	if ctx.field_ptr == nil do return
	if ctx.field_type != typeid_of([4]f32) do return

	quat_ptr := cast(^[4]f32)ctx.field_ptr
	euler := core.quat_to_euler_xyz(quat_ptr^)
	label := ctx.field_label
	if drag_float3(field_row(label), &euler, 0.1) {
		quat_ptr^ = core.quat_from_euler_xyz(euler.x, euler.y, euler.z)
		mark_inspector_changed()
	}

	ctx.is_visible = false
	ctx.handled_draw = true
}

// Draws a [4]f32 or [3]f32 field as a color picker shown in place.
@(reserved)
decorator_color_picker :: proc(ctx: ^DrawContext) {
	if !ctx.is_pre do return
	if ctx.field_ptr == nil do return
	label := ctx.field_label
	switch ctx.field_type {
	case typeid_of([4]f32):
		if im.ColorPicker4(field_row(label), cast(^[4]f32)ctx.field_ptr) {
			mark_inspector_changed()
		}
		ctx.is_visible = false
		ctx.handled_draw = true
	case typeid_of([3]f32):
		if im.ColorPicker3(field_row(label), cast(^[3]f32)ctx.field_ptr) {
			mark_inspector_changed()
		}
		ctx.is_visible = false
		ctx.handled_draw = true
	case:
	}
}

// Field-anchored action buttons: `decor:button(proc_name, label="", row=0, weight=1)`.
// decorator_gen qualifies proc_name with its package and emits the reference
// into decorators_generated.odin, so a renamed proc is a COMPILE error there —
// the tag itself travels with the field, so field renames cost nothing.
//
// Arity picks the payload: proc(), proc(^Component) or proc(^Component,
// ^Field) — the two-arg form receives a pointer to the field the tag sits on
// (the field always anchors PLACEMENT, whatever the proc needs). HIGHER row
// renders HIGHER on screen: rows >= 0 stack above the field (2 over 1 over
// 0), rows < 0 below it (-1 over -2) — decorator_gen position-sorts the
// emitted calls and routes negative rows to the post pass. Buttons sharing a
// `row` value render on one line, widths split by `weight` (row totals settle
// after one frame, the usual imgui deferred-layout pattern). The invocation
// is wrapped in the inspector's component snapshot/commit, so a button that
// mutates the component lands as ONE undo step.

@(private = "file")
_Button_Row_State :: struct {
	frame:     i32, // frame the accumulators belong to
	accum_w:   f32,
	accum_n:   int,
	total_w:   f32, // last completed frame's totals — sizing source
	total_n:   int,
	row_avail: f32, // content width at the row's first button
}

@(private = "file")
_Button_Row_Key :: struct {
	field: rawptr,
	row:   int,
}

@(private = "file")
_button_rows: map[_Button_Row_Key]_Button_Row_State

// One warning per action proc when a button is drawn on a struct its proc
// doesn't take — the polymorphic call compiles for any first-param type, so
// this mismatch (e.g. ^Component proc on a NESTED struct's field) is only
// detectable at draw time and would otherwise hide the button silently.
@(private = "file")
_button_owner_warned: map[rawptr]bool

decorators_shutdown :: proc() {
	delete(_button_rows)
	_button_rows = {}
	delete(_button_owner_warned)
	_button_owner_warned = {}
}

// Not generic, so the imports they use count as used with no button declared.
@(private = "file")
_button_owner_warn :: proc(action: rawptr, label: cstring, owner, wanted: typeid) {
	if _button_owner_warned[action] do return
	_button_owner_warned[action] = true
	log.warningf("decor:button \"%s\": field belongs to %v but the proc takes ^%v — button hidden (use the owning struct's type, or proc())",
		label, owner, wanted)
}

@(private = "file")
_button_id :: proc(label: cstring, row, n: int) -> cstring {
	return fmt.ctprintf("%s##btn_%d_%d", label, row, n)
}

// Draws a button on the field's row that calls `action`, placed by `row` and
// sized by `weight` (see the comment above _Button_Row_State).
decorator_button :: proc(ctx: ^DrawContext, action: $P, label := cstring(""), row := 0, weight := f32(1))
	where intrinsics.type_is_proc(P) {
	if !field_shown(ctx) do return
	// Above-field rows draw in the pre pass, below-field rows in post.
	if ctx.is_pre != (row >= 0) do return
	if ctx.owner_ptr == nil do return

	when intrinsics.type_proc_parameter_count(P) > 0 {
		if ctx.owner_type != typeid_of(intrinsics.type_elem_type(intrinsics.type_proc_parameter_type(P, 0))) {
			_button_owner_warn(transmute(rawptr)action, label, ctx.owner_type, typeid_of(intrinsics.type_elem_type(intrinsics.type_proc_parameter_type(P, 0))))
			return
		}
	}

	key := _Button_Row_Key{field = ctx.field_ptr, row = row}
	st := _button_rows[key]
	frame := i32(im.GetFrameCount())
	if st.frame != frame {
		st.total_w = st.accum_w
		st.total_n = st.accum_n
		st.accum_w = 0
		st.accum_n = 0
		st.frame = frame
	}
	first_in_row := st.accum_n == 0
	if first_in_row {
		st.row_avail = im.GetContentRegionAvail().x
	} else {
		im.SameLine()
	}
	st.accum_w += weight
	st.accum_n += 1
	_button_rows[key] = st

	total_w := max(st.total_w, weight)
	total_n := max(st.total_n, 1)
	spacing := im.GetStyle().ItemSpacing.x
	width := (st.row_avail - spacing * f32(total_n - 1)) * weight / total_w

	if im.Button(_button_id(label, row, st.accum_n), im.Vec2{width, 0}) {
		sess := structural_edit_begin(string(label))
		when intrinsics.type_proc_parameter_count(P) == 2 {
			CompPtr :: intrinsics.type_proc_parameter_type(P, 0)
			FieldPtr :: intrinsics.type_proc_parameter_type(P, 1)
			if ctx.field_type == typeid_of(intrinsics.type_elem_type(FieldPtr)) && ctx.field_ptr != nil {
				action(cast(CompPtr)ctx.owner_ptr, cast(FieldPtr)ctx.field_ptr)
			}
		} else when intrinsics.type_proc_parameter_count(P) == 1 {
			CompPtr :: intrinsics.type_proc_parameter_type(P, 0)
			action(cast(CompPtr)ctx.owner_ptr)
		} else {
			action()
		}
		structural_edit_end(&sess)
	}
	// A button has no tooltip of its own, so the empty text draws nothing
	// outside debug tooltips.
	widgets.tooltip("")
}
