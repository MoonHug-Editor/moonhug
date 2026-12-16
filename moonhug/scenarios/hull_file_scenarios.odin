package scenarios

// Hull files from the inspector (plugins/physics3d/editor/hull_sections.odin):
// a convex MeshCollider's Hulls row computes one with CoACD and takes it,
// the hull file's inspector shows what it came from, and its model's
// inspector lists it. Skips without CoACD (mh setup --coacd). Without
// CoACD, Compute... says how to build it in a dialog.

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import "core:time"

@(private = "file")
_U_GUID :: "6b1f3c52-2d0e-4c55-9a43-7b9e8d2f4a10"

// Two objects with a convex MeshCollider of the U each, their Hulls unset.
@(private = "file")
_SCENE :: `{
  "root": 1, "next_local_id": 20,
  "transforms": [
    {"local_id": 1, "name": "Root", "is_active": true, "position": [0,0,0], "rotation": [0,0,0,1], "scale": [1,1,1], "render_layer": 1,
     "parent": {"pptr": {"local_id": 0, "guid": "00000000-0000-0000-0000-000000000000"}},
     "children": [{"pptr": {"local_id": 2, "guid": "00000000-0000-0000-0000-000000000000"}}, {"pptr": {"local_id": 3, "guid": "00000000-0000-0000-0000-000000000000"}}],
     "components": []},
    {"local_id": 2, "name": "U", "is_active": true, "position": [0,0,0], "rotation": [0,0,0,1], "scale": [1,1,1], "render_layer": 1,
     "parent": {"pptr": {"local_id": 1, "guid": "00000000-0000-0000-0000-000000000000"}},
     "children": [], "components": [{"local_id": 10}]},
    {"local_id": 3, "name": "V", "is_active": true, "position": [4,0,0], "rotation": [0,0,0,1], "scale": [1,1,1], "render_layer": 1,
     "parent": {"pptr": {"local_id": 1, "guid": "00000000-0000-0000-0000-000000000000"}},
     "children": [], "components": [{"local_id": 11}]}
  ],
  "nested_scenes": [], "breadcrumbs": [],
  "components": [
    {"__type": "d6e5cf75-88a6-45e3-ac22-93aaa6b21a05", "base": {"enabled": true, "local_id": 10}, "convex": true, "density": 1.0, "layers": 1,
     "mesh": {"guid": "` + _U_GUID + `", "local_id": 0}, "hulls": {"guid": "00000000-0000-0000-0000-000000000000", "local_id": 0}},
    {"__type": "d6e5cf75-88a6-45e3-ac22-93aaa6b21a05", "base": {"enabled": true, "local_id": 11}, "convex": true, "density": 1.0, "layers": 1,
     "mesh": {"guid": "` + _U_GUID + `", "local_id": 0}, "hulls": {"guid": "00000000-0000-0000-0000-000000000000", "local_id": 0}}
  ]
}`

@(test)
hull_file_computed_from_a_collider :: proc(t: ^testing.T) {
	r := begin(t)
	if !os.exists("plugins/physics3d/external/bin/" + ODIN_OS_STRING + "-" + ("arm64" when ODIN_ARCH == .arm64 else "x86_64") + "/coacd" + (".exe" when ODIN_OS == .Windows else "")) {
		skip(t, "CoACD is not built, mh setup --coacd builds it")
		return
	}
	project_copy(r, "moonhug/tests/fixtures/meshes/u_shape.gltf", "packages/game/assets/u_shape.gltf")
	project_write(r, "packages/game/assets/u_shape.gltf.meta", `{"guid": "` + _U_GUID + `", "importer": "mesh", "settings": {"__type_guid": "fadd5659-ad40-4e00-95c7-908efc8e8631", "scale": 1}}`)
	project_write(r, "packages/game/assets/U.scene", _SCENE)
	editor_start(r)
	call(r, "open_scene", `{"path":"packages/game/assets/U.scene"}`)
	call(r, "select", `{"name":"U"}`)
	frames(r, 3)

	// The Hulls row's value, which opens its list while unset, then
	// Compute... in the list, then Compute in the settings.
	_, has_row := item_rect(r, "Inspector", "Hulls")
	if !testing.expect(t, has_row, "a convex MeshCollider has a Hulls row") do return
	value, has_value := item_rect(r, "Inspector", "Convex Hull")
	if !testing.expect(t, has_value, "reading Convex Hull while unset") do return
	click(r, value.x + value[2] / 2, value.y + value[3] / 2)
	frames(r, 2)
	_, offers_hull := item_rect(r, "popup", "Convex Hull")
	testing.expect(t, offers_hull, "the list offers the single convex hull")
	compute, offers := item_rect(r, "popup", "Compute...")
	if !testing.expect(t, offers, "and Compute") do return
	click(r, compute.x + compute[2] / 2, compute.y + compute[3] / 2)
	frames(r, 2)
	_, asks := item_rect(r, "popup", "Max Hulls")
	testing.expect(t, asks, "Compute asks for the settings")
	go, has_go := item_rect(r, "popup", "Compute")
	if !testing.expect(t, has_go, "with a Compute button") do return
	click(r, go.x + go[2] / 2, go.y + go[3] / 2)

	// The file is written beside the model and the collider takes it.
	made: Wait
	picked := ""
	for waiting(r, &made, 60 * time.Second) {
		frames(r, 5)
		picked = as_string(at(call(r, "get_property", `{"name":"U","component":"MeshCollider","path":"hulls"}`), "value", "guid"))
		if picked != "" && picked != "00000000-0000-0000-0000-000000000000" do break
	}
	testing.expect(t, os.exists(project_path(r, "packages/game/assets/u_shape_hulls.glb")), "the hull file is beside the model")
	testing.expectf(t, picked != "" && picked != "00000000-0000-0000-0000-000000000000", "the collider takes it, hulls %q", picked)
	_, named := item_rect(r, "Inspector", "u_shape_hulls")
	testing.expect(t, named, "and its row names it")

	// The hull file's inspector: its source and Recompute.
	select_asset(r, "packages/game/assets/u_shape_hulls.glb")
	window_open(r, "Project Inspector")
	frames(r, 3)
	for label in ([]string{"Convex Hulls", "Source", "Up to date", "Recompute"}) {
		_, shown := item_rect(r, "Project Inspector", label)
		testing.expectf(t, shown, "the hull file's inspector shows %q", label)
	}

	// The model's inspector lists it.
	select_asset(r, "packages/game/assets/u_shape.gltf")
	frames(r, 3)
	_, listed := item_rect(r, "Project Inspector", "Hull Files")
	testing.expect(t, listed, "the model's inspector has a Hull Files section")
	_, lists := item_rect(r, "Project Inspector", fmt.tprintf("u_shape_hulls, u_shape"))
	testing.expect(t, lists, "which lists the file and its mesh")

	// Pick a mesh... takes a part of any model as one hull, on the second
	// collider: the U's own part.
	call(r, "select", `{"name":"V"}`)
	window_open(r, "Inspector")
	frames(r, 3)
	value, has_value = item_rect(r, "Inspector", "Convex Hull")
	if !testing.expect(t, has_value, "the second collider's Hulls reads Convex Hull") do return
	click(r, value.x + value[2] / 2, value.y + value[3] / 2)
	frames(r, 2)
	pick, offers_pick := item_rect(r, "popup", "Pick a mesh...")
	if !testing.expect(t, offers_pick, "the list offers Pick a mesh") do return
	click(r, pick.x + pick[2] / 2, pick.y + pick[3] / 2)
	frames(r, 2)
	part, lists_part := item_rect(r, "popup", "u_shape/U")
	if !testing.expect(t, lists_part, "the picker lists the U's part") do return
	click(r, part.x + part[2] / 2, part.y + part[3] / 2)
	frames(r, 3)
	_, shows_part := item_rect(r, "Inspector", "u_shape/U")
	testing.expect(t, shows_part, "the Hulls row names the part")

	for message in log_errors(r) do testing.expectf(t, false, "the editor reported: %s", message)
	editor_quit(r)
}

// Without CoACD, Compute... opens a dialog that says how to build it, in
// place of the settings.
@(test)
hull_file_compute_without_coacd :: proc(t: ^testing.T) {
	r := begin(t)
	r.env = {"MH_COACD=/nonexistent/coacd"}
	project_copy(r, "moonhug/tests/fixtures/meshes/u_shape.gltf", "packages/game/assets/u_shape.gltf")
	project_write(r, "packages/game/assets/u_shape.gltf.meta", `{"guid": "` + _U_GUID + `", "importer": "mesh", "settings": {"__type_guid": "fadd5659-ad40-4e00-95c7-908efc8e8631", "scale": 1}}`)
	project_write(r, "packages/game/assets/U.scene", _SCENE)
	editor_start(r)
	call(r, "open_scene", `{"path":"packages/game/assets/U.scene"}`)
	call(r, "select", `{"name":"U"}`)
	window_open(r, "Inspector")
	frames(r, 3)

	value, has_value := item_rect(r, "Inspector", "Convex Hull")
	if !testing.expect(t, has_value, "reading Convex Hull while unset") do return
	click(r, value.x + value[2] / 2, value.y + value[3] / 2)
	frames(r, 2)
	compute, offers := item_rect(r, "popup", "Compute...")
	if !testing.expect(t, offers, "the list offers Compute") do return
	click(r, compute.x + compute[2] / 2, compute.y + compute[3] / 2)
	frames(r, 3)

	asked := call(r, "dialog")
	testing.expectf(t, as_bool(at(asked, "open")) && strings.contains(as_string(at(asked, "title")), "CoACD"), "Compute says CoACD is missing: %v", asked)
	_, settings := item_rect(r, "popup", "Max Hulls")
	testing.expect(t, !settings, "and asks for no settings")
	call(r, "dialog", `{"press":"OK"}`)
	frames(r, 3)
	closed := call(r, "dialog")
	testing.expectf(t, !as_bool(at(closed, "open")), "OK closes it: %v", closed)
	testing.expect(t, !os.exists(project_path(r, "packages/game/assets/u_shape_hulls.glb")), "and no hull file is written")

	for message in log_errors(r) do testing.expectf(t, false, "the editor reported: %s", message)
	editor_quit(r)
}
