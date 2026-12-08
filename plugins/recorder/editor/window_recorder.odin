package recorder_editor

// The Recorder window: Start and Stop, the settings every recorder shares,
// the list of recorders (add, turn on and off, reorder, remove) and the
// selected recorder's settings.
//
// Undo: the window draws under one undo owner, recorder_settings.recording,
// the way the Settings window draws a settings struct. A field row records
// its own step, and a change to the list is a structural edit of the owner.

import "core:fmt"
import "core:strings"
import im "moonhug:external/odin-imgui"
import "moonhug:editor/icons"
import "moonhug:editor/inspector"
import "moonhug:editor/undo"
import wnd "moonhug:editor/window"
import recorder "moonhug:packages/recorder"

@(private = "file")
_selected: int

@(private = "file")
_cstr :: proc(format: string, args: ..any) -> cstring {
	return strings.clone_to_cstring(fmt.tprintf(format, ..args), context.temp_allocator)
}

@(editor_window={id="recorder", title="Recorder", icon="VIDEOCAM", width=520, height=560})
recorder_window_draw :: proc(w: ^wnd.Window) {
	s := &recorder_settings.recording
	running := recorder.recording()

	if running {
		if im.Button(_cstr("%s Stop Recording", icons.ICON_MD_STOP)) do recording_stop()
		im.SameLine()
		n := recorder.frame_count()
		im.TextUnformatted(_cstr("frame %d, %.2f s", n, f32(n) / f32(max(recorder.session().fps, 1))))
	} else {
		if im.Button(_cstr("%s Start Recording", icons.ICON_MD_RECORD)) do recording_start()
		im.SameLine()
		// The take counter is no part of the undo owner: an undo step never
		// moves it back onto a take that is already written.
		take := i32(recorder_settings.take)
		im.SetNextItemWidth(110)
		if im.InputInt("Take", &take) do recorder_settings.take = max(int(take), 1)
	}
	im.Separator()

	im.BeginDisabled(running)
	defer im.EndDisabled()

	undo.push_raw_owner(s, typeid_of(recorder.Recorder_Settings))
	defer undo.pop_owner()

	inspector.draw_inspector(any{s, typeid_of(recorder.Recorder_Settings)})
	im.Separator()

	im.TextUnformatted("Recorders")
	im.SameLine()
	if im.SmallButton(_cstr("%s Add Recorder", icons.ICON_MD_ADD)) do im.OpenPopup("##recorder_add")
	if im.BeginPopup("##recorder_add") {
		for &k in recorder.kinds() {
			if im.MenuItem(strings.clone_to_cstring(k.name, context.temp_allocator)) {
				sess := inspector.structural_edit_begin("Add Recorder")
				_ = recorder.entry_add(s, &k)
				inspector.structural_edit_end(&sess)
				_selected = len(s.recorders) - 1
			}
		}
		im.EndPopup()
	}

	if len(s.recorders) == 0 {
		im.TextDisabled("No recorder. Add one to record.")
		return
	}
	_selected = clamp(_selected, 0, len(s.recorders) - 1)

	// The width of a row's three buttons with the gaps before them: the row's
	// name takes what is left, so the last button ends where the window's
	// content ends at any font size.
	style := im.GetStyle()
	buttons_w := f32(0)
	for icon in ([]cstring{icons.ICON_MD_EXPAND_LESS, icons.ICON_MD_EXPAND_MORE, icons.ICON_MD_DELETE}) {
		buttons_w += style.ItemSpacing.x + im.CalcTextSize(icon).x + style.FramePadding.x * 2
	}

	remove := -1
	swap := -1
	for &e, i in s.recorders {
		im.PushIDInt(i32(i))
		defer im.PopID()
		enabled := e.enabled
		if im.Checkbox("##enabled", &enabled) {
			sess := inspector.structural_edit_begin(enabled ? "Enable Recorder" : "Disable Recorder")
			e.enabled = enabled
			inspector.structural_edit_end(&sess)
		}
		im.SameLine()
		k := recorder.kind_find(e.kind)
		label := k.name if k != nil else "Recorder of a package that is not installed"
		if im.Selectable(strings.clone_to_cstring(label, context.temp_allocator), _selected == i, {}, {max(im.GetContentRegionAvail().x - buttons_w, 1), 0}) do _selected = i
		im.SameLine()
		im.BeginDisabled(i == 0)
		if im.SmallButton(icons.ICON_MD_EXPAND_LESS) do swap = i - 1
		im.EndDisabled()
		im.SameLine()
		im.BeginDisabled(i == len(s.recorders) - 1)
		if im.SmallButton(icons.ICON_MD_EXPAND_MORE) do swap = i
		im.EndDisabled()
		im.SameLine()
		if im.SmallButton(icons.ICON_MD_DELETE) do remove = i
	}
	if swap >= 0 {
		sess := inspector.structural_edit_begin("Move Recorder")
		s.recorders[swap], s.recorders[swap + 1] = s.recorders[swap + 1], s.recorders[swap]
		inspector.structural_edit_end(&sess)
		if _selected == swap do _selected = swap + 1
		else if _selected == swap + 1 do _selected = swap
	}
	if remove >= 0 {
		sess := inspector.structural_edit_begin("Remove Recorder")
		recorder.entry_remove(s, remove)
		inspector.structural_edit_end(&sess)
		if _selected >= len(s.recorders) do _selected = len(s.recorders) - 1
		if len(s.recorders) == 0 do return
	}

	im.Separator()
	e := &s.recorders[_selected]
	k := recorder.kind_find(e.kind)
	if k == nil {
		im.TextDisabled("%s", _cstr("No installed package has this kind of recorder (%s): its settings are kept as they are.", e.kind))
		return
	}
	recorder.entry_load(e)
	im.TextUnformatted(strings.clone_to_cstring(k.name, context.temp_allocator))
	inspector.draw_inspector(any{e.data, k.settings})
}

@(menu_item={path="Window/General/Recorder", help="Opens the Recorder: the list of recorders that record the running game's picture and sound"})
recorder_window_open :: proc() {
	wnd.open("recorder")
}

@(menu_item={path="Edit/Recorder/Start Recording", order=40, shortcut="F10", enabled=recording_can_start, help="Starts Play and records it with every enabled recorder of the Recorder window"})
recorder_menu_start :: proc() {
	_ = recording_start()
}

@(menu_item={path="Edit/Recorder/Stop Recording", order=41, enabled=recording, help="Ends the recording and stops Play"})
recorder_menu_stop :: proc() {
	recording_stop()
}

recording_can_start :: proc() -> bool {
	return !recorder.recording()
}
