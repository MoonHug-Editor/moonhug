package recorder_editor

// The Recorder window: Start and Stop, the settings every recorder shares,
// the list of recorders (add, turn on and off, reorder, remove) and the
// selected recorder's settings.

import "core:fmt"
import "core:strings"
import im "moonhug:external/odin-imgui"
import "moonhug:editor/icons"
import "moonhug:editor/inspector"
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
	s := &recorder_settings
	running := recorder.recording()

	if running {
		if im.Button(_cstr("%s Stop Recording", icons.ICON_MD_STOP)) do recording_stop()
		im.SameLine()
		n := recorder.frame_count()
		im.TextUnformatted(_cstr("frame %d, %.2f s", n, f32(n) / f32(max(recorder.session().fps, 1))))
	} else {
		if im.Button(_cstr("%s Start Recording", icons.ICON_MD_RECORD)) do recording_start()
		im.SameLine()
		im.TextDisabled("%s", _cstr("take %d", s.take))
	}
	im.Separator()

	im.BeginDisabled(running)
	defer im.EndDisabled()

	inspector.draw_inspector(any{s, typeid_of(recorder.Settings)})
	im.Separator()

	im.TextUnformatted("Recorders")
	im.SameLine()
	if im.SmallButton(_cstr("%s Add Recorder", icons.ICON_MD_ADD)) do im.OpenPopup("##recorder_add")
	if im.BeginPopup("##recorder_add") {
		for k in recorder.kinds() {
			if im.MenuItem(strings.clone_to_cstring(k.name, context.temp_allocator)) {
				if recorder.entry_add(s, k.name) != nil do _selected = len(s.recorders) - 1
			}
		}
		im.EndPopup()
	}

	if len(s.recorders) == 0 {
		im.TextDisabled("No recorder. Add one to record.")
		return
	}
	_selected = clamp(_selected, 0, len(s.recorders) - 1)

	remove := -1
	swap := -1
	for &e, i in s.recorders {
		im.PushIDInt(i32(i))
		defer im.PopID()
		_ = im.Checkbox("##enabled", &e.enabled)
		im.SameLine()
		known := recorder.kind_find(e.kind) != nil
		label := e.kind if known else fmt.tprintf("%s (not installed)", e.kind)
		if im.Selectable(strings.clone_to_cstring(label, context.temp_allocator), _selected == i, {}, {im.GetContentRegionAvail().x - 90, 0}) do _selected = i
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
		s.recorders[swap], s.recorders[swap + 1] = s.recorders[swap + 1], s.recorders[swap]
		if _selected == swap do _selected = swap + 1
		else if _selected == swap + 1 do _selected = swap
	}
	if remove >= 0 {
		recorder.entry_remove(s, remove)
		if _selected >= len(s.recorders) do _selected = len(s.recorders) - 1
		if len(s.recorders) == 0 do return
	}

	im.Separator()
	e := &s.recorders[_selected]
	k := recorder.kind_find(e.kind)
	if k == nil {
		im.TextDisabled("%s", _cstr("No package installs the %s recorder: its settings are kept as they are.", e.kind))
		return
	}
	recorder.entry_load(e)
	im.TextUnformatted(strings.clone_to_cstring(e.kind, context.temp_allocator))
	inspector.draw_inspector(any{e.data, k.settings})
	recorder.entry_store(e)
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
