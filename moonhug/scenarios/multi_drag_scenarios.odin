package scenarios

// Dragging several selected assets from the Project window
// (moonhug/editor/window_project.odin, _project_drag_items): the drag carries
// every selected asset, so a drop into the Hierarchy places each of them in
// one undo step, and a drop on a folder moves each of them.

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:testing"

@(test)
several_assets_drag_as_one :: proc(t: ^testing.T) {
	r := begin(t)
	for name in ([]string{"Crate", "Barrel", "Main"}) {
		project_write(r, fmt.tprintf("packages/game/assets/%s.scene", name), fmt.tprintf(`{{
  "root": 1, "next_local_id": 5,
  "transforms": [{{
    "local_id": 1, "name": %q, "is_active": true,
    "position": [0,0,0], "rotation": [0,0,0,1], "scale": [1,1,1], "render_layer": 1,
    "parent": {{"pptr": {{"local_id": 0, "guid": "00000000-0000-0000-0000-000000000000"}}}},
    "children": [], "components": []
  }}],
  "nested_scenes": [], "breadcrumbs": [], "components": []
}}`, name))
	}
	project_write(r, "packages/game/assets/Props/.keep", "")
	editor_start(r)
	call(r, "open_scene", `{"path":"packages/game/assets/Main.scene"}`)
	frames(r, 5)
	call(r, "ping_asset", `{"path":"packages/game/assets/Crate.scene"}`)
	frames(r, 3)

	crate, has_crate := item_rect(r, "Project", "Crate.scene")
	barrel, has_barrel := item_rect(r, "Project", "Barrel.scene")
	if !testing.expect(t, has_crate && has_barrel, "the Project window lists both prefabs") do return
	_select_both(r, crate, barrel)

	// Both into the Hierarchy's empty space: one instance of each, in one
	// undo step.
	hier, shown := window_rect(r, "Hierarchy")
	if !testing.expect(t, shown, "the Hierarchy is open") do return
	top := as_int(at(call(r, "undo_history"), "top"))
	drag_mouse(r, crate.x + 20, crate.y + crate[3] / 2, hier.x + hier[2] / 2, hier.y + hier[3] - 20, release = false)
	_, says := item_rect(r, "tooltip", "2 assets")
	testing.expect(t, says, "the drag carries both")
	call(r, "input", `{"steps":[{"type":"up"},{"type":"wait","frames":3}]}`)
	for name in ([]string{"Crate", "Barrel"}) {
		list, _ := at(call(r, "list_objects", fmt.tprintf(`{{"name":%q}}`, name)), "objects").(json.Array)
		testing.expectf(t, len(list) == 1, "the drop placed %s, %d of it", name, len(list))
	}
	testing.expectf(t, as_int(at(call(r, "undo_history"), "top")) == top + 1, "in one undo step")

	// Both onto the Props folder: both move there. The placed objects took
	// the selection, so the two are selected again first.
	_select_both(r, crate, barrel)
	folder, has_folder := item_rect(r, "Project", "Props")
	if !testing.expect(t, has_folder, "the Project window lists Props") do return
	// From Crate: a press on Barrel right after its click would be a double
	// click, which opens it.
	drag_mouse(r, crate.x + 20, crate.y + crate[3] / 2, folder.x + 10, folder.y + folder[3] / 2, release = false)
	_, moves := item_rect(r, "tooltip", "Move 2 items to Props")
	testing.expect(t, moves, "the drag says it moves both")
	call(r, "input", `{"steps":[{"type":"up"},{"type":"wait","frames":5}]}`)
	for name in ([]string{"Crate", "Barrel"}) {
		testing.expectf(t, os.exists(project_path(r, fmt.tprintf("packages/game/assets/Props/%s.scene", name))), "%s is in Props", name)
		testing.expectf(t, !os.exists(project_path(r, fmt.tprintf("packages/game/assets/%s.scene", name))), "and no longer beside Main")
	}

	call(r, "invoke_menu", `{"path":"File/Save"}`)
	frames(r, 3)
	for message in log_errors(r) do testing.expectf(t, false, "the editor reported: %s", message)
	editor_quit(r)
}

// Crate, then Barrel with the shortcut key held: both selected.
@(private = "file")
_select_both :: proc(r: ^Run, crate, barrel: [4]f64) {
	click(r, crate.x + 20, crate.y + crate[3] / 2)
	call(r, "input", fmt.tprintf(`{{"steps":[{{"type":"key","name":%q}},{{"type":"move","x":%v,"y":%v}},{{"type":"wait","frames":1}},{{"type":"down"}},{{"type":"up"}},{{"type":"key","name":%q,"down":false}},{{"type":"wait","frames":3}}]}}`,
		SHORTCUT_KEY, barrel.x + 20, barrel.y + barrel[3] / 2, SHORTCUT_KEY))
}
