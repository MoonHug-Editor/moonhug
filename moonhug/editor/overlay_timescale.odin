package editor

import "base:runtime"
import "core:fmt"
import "core:strconv"
import "core:strings"
import im "moonhug:external/odin-imgui"
import core "moonhug:libs/core"
import mh_time "moonhug:libs/time"
import "moonhug:editor/icons"
import "moonhug:editor/widgets"

DEFAULT_TIME_SCALE_PRESETS :: "0.1, 0.5, 1, 2, 5"
TIME_SCALE_MAX_PRESETS     :: 32
TIME_SCALE_MIN             :: f32(0)
TIME_SCALE_MAX             :: f32(100)

Time_Scale_Prefs :: struct {
	presets: string,
}

@(user_settings = {name = "Time Scale"})
time_scale_prefs := Time_Scale_Prefs{
	presets = DEFAULT_TIME_SCALE_PRESETS,
}

@(private = "file")
_ts_edit_buf: [256]u8

@(private = "file")
_ts_static_ptr: rawptr

@(init)
_init_timescale_overlay :: proc "contextless" () {
	_ts_static_ptr = raw_data(time_scale_prefs.presets)
}

// Parse comma- or whitespace-separated non-negative floats from `raw` into `out`.
parse_time_scale_presets :: proc(raw: string, out: []f32) -> int {
	count := 0
	s := raw
	for len(s) > 0 && count < len(out) {
		// Skip separators (spaces, tabs, commas, semicolons).
		i := 0
		for i < len(s) && (s[i] == ' ' || s[i] == '\t' || s[i] == ',' || s[i] == ';') {
			i += 1
		}
		s = s[i:]
		if len(s) == 0 do break

		// Scan token up to next separator.
		j := 0
		for j < len(s) && s[j] != ' ' && s[j] != '\t' && s[j] != ',' && s[j] != ';' {
			j += 1
		}
		tok := s[:j]
		s = s[j:]

		if val, ok := strconv.parse_f32(tok); ok && val >= 0 {
			out[count] = clamp(val, TIME_SCALE_MIN, TIME_SCALE_MAX)
			count += 1
		}
	}
	return count
}

@(private = "file")
_set_time_scale_presets :: proc(raw: string) {
	old := time_scale_prefs.presets
	if old != "" && raw_data(old) != _ts_static_ptr {
		delete(old, runtime.default_allocator())
	}
	time_scale_prefs.presets = strings.clone(raw, runtime.default_allocator())
	core.user_settings_save("Time Scale", &time_scale_prefs, typeid_of(Time_Scale_Prefs))
}

@(private = "file")
_sync_edit_buf :: proc() {
	_ts_edit_buf = {}
	n := min(len(time_scale_prefs.presets), len(_ts_edit_buf) - 1)
	copy(_ts_edit_buf[:n], time_scale_prefs.presets[:n])
}

// Time Scale overlay: editable number + minimal preset buttons + dropdown
// settings to customize the preset list (persisted in UserSettings/time_scale.json).
@(scene_overlay = {id = "Time Scale", order = 400})
draw_timescale_overlay :: proc(vertical: bool) {
	im.PushID("##timescale_overlay")
	defer im.PopID()

	cur := mh_time.time_scale()

	// Editable number readout matching OVERLAY_BUTTON_SIZE height.
	pad_y := max(f32(0), (OVERLAY_BUTTON_SIZE - im.GetFontSize()) * 0.5)
	im.PushStyleVarImVec2(.FramePadding, im.Vec2{4, pad_y})
	im.SetNextItemWidth(vertical ? OVERLAY_SPLIT_WIDTH : 44)
	val := cur
	if im.DragFloat("##scale", &val, 0.05, TIME_SCALE_MIN, TIME_SCALE_MAX, "%.3g") {
		mh_time.set_time_scale(clamp(val, TIME_SCALE_MIN, TIME_SCALE_MAX))
		cur = mh_time.time_scale()
	}
	im.PopStyleVar()
	widgets.tooltip(_overlay_item_tooltip("Time scale (drag or double-click to edit)"))

	// Minimal preset buttons.
	presets_buf: [TIME_SCALE_MAX_PRESETS]f32
	n_presets := parse_time_scale_presets(time_scale_prefs.presets, presets_buf[:])

	im.PushStyleVarImVec2(.FramePadding, im.Vec2{5, 0})
	for i in 0 ..< n_presets {
		p := presets_buf[i]
		if !vertical do im.SameLine(0, 2)
		im.PushIDInt(i32(i))
		active := abs(cur - p) < 1e-4
		label := fmt.ctprintf("%g", p)
		btn_w: f32 = vertical ? OVERLAY_SPLIT_WIDTH : 0
		if active {
			im.PushStyleColorImVec4(.Button, im.GetStyleColorVec4(.ButtonActive)^)
		}
		if im.Button(label, im.Vec2{btn_w, OVERLAY_BUTTON_SIZE}) {
			mh_time.set_time_scale(p)
			cur = p
		}
		if active {
			im.PopStyleColor()
		}
		widgets.tooltip(_overlay_item_tooltip(fmt.ctprintf("Set time scale to %g", p)))
		im.PopID()
	}
	im.PopStyleVar()

	// Dropdown settings button.
	if !vertical do im.SameLine(0, 2)
	im.PushStyleVarImVec2(.FramePadding, im.Vec2{0, 0})
	arrow_w: f32 = vertical ? OVERLAY_SPLIT_WIDTH : OVERLAY_ARROW_WIDTH + 4
	open_settings := im.Button("##ts_arrow", im.Vec2{arrow_w, OVERLAY_BUTTON_SIZE})
	widgets.icon_draw_centered(icons.ICON_MD_EXPAND_MORE, im.GetItemRectMin(), im.GetItemRectMax())
	im.PopStyleVar()
	widgets.tooltip(_overlay_item_tooltip("Time scale presets"))

	if open_settings {
		_sync_edit_buf()
		im.OpenPopup("##timescale_settings")
	}

	if im.BeginPopup("##timescale_settings") {
		im.SeparatorText("Time Scale Presets")
		im.SetNextItemWidth(180)
		if im.InputText("##presets", cstring(raw_data(_ts_edit_buf[:])), len(_ts_edit_buf), {}) {
			edited := string(cstring(raw_data(_ts_edit_buf[:])))
			_set_time_scale_presets(edited)
		}
		widgets.tooltip("Comma- or space-separated time scale buttons (e.g. 0.1, 0.5, 1, 2, 5)")
		if im.Button("Reset") {
			_set_time_scale_presets(DEFAULT_TIME_SCALE_PRESETS)
			_sync_edit_buf()
		}
		im.EndPopup()
	}
}
