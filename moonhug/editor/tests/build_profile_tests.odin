package editor_tests

// Build profiles (docs/core/Plugins.md, "Build profiles"): what profile_read
// takes from a .buildprofile file. The file is written here and removed after.

import "core:encoding/uuid"
import "core:os"
import "core:path/filepath"
import "core:testing"
import "moonhug:editor/runconfig"

@(private = "file")
_PROFILE_DIR :: "moonhug/tests/fixtures/_build_profile_tmp"

@(private = "file")
_profile_write :: proc(t: ^testing.T, name, text: string) -> string {
	os.make_directory(_PROFILE_DIR)
	cwd, _ := os.get_working_directory(context.temp_allocator)
	path, _ := filepath.join({cwd, _PROFILE_DIR, name}, context.temp_allocator)
	testing.expect(t, os.write_entire_file(path, transmute([]byte)text) == nil)
	return path
}

// The scenes in order, the first the start scene, and the settings
// overrides with their values as text.
@(test)
test_build_profile_read_scenes_and_settings :: proc(t: ^testing.T) {
	path := _profile_write(t, "probe.buildprofile", `{
  "__type_guid": "5265c5c7-f89d-41cd-9577-128c04618be8",
  "target": 1,
  "scenes": [
    {"guid": "5addeff6-c57f-4ee7-ad67-1a35dfc96b8b", "local_id": 0},
    {"guid": "0f1e2d3c-4b5a-4978-8695-a4b3c2d1e0f9", "local_id": 0}
  ],
  "optimization": 4,
  "plugins": ["physics2d"],
  "steps": ["app/version_stamp", "app/zip_page"],
  "settings": [
    {"name": "Physics 2D", "values": "{\"gravity\": [0, -20]}"},
    {"name": "rendering", "values": "{\"pipeline\": \"00000000-0000-0000-0000-000000000000\"}"}
  ]
}`)
	defer {
		os.remove(path)
		os.remove(_PROFILE_DIR)
	}

	p, ok := runconfig.profile_read(path)
	testing.expect(t, ok)
	if testing.expect_value(t, len(p.steps), 2) {
		testing.expect_value(t, p.steps[0], "app/version_stamp")
		testing.expect_value(t, p.steps[1], "app/zip_page")
	}
	if !ok do return
	testing.expect_value(t, p.target, runconfig.Build_Target.Web)
	testing.expect_value(t, p.optimization, runconfig.Build_Optimization.Speed)
	testing.expect_value(t, len(p.scenes), 2)
	if len(p.scenes) == 2 {
		testing.expect_value(t, uuid.to_string(uuid.Identifier(p.scenes[0].guid), context.temp_allocator), "5addeff6-c57f-4ee7-ad67-1a35dfc96b8b")
		testing.expect_value(t, uuid.to_string(uuid.Identifier(p.scenes[1].guid), context.temp_allocator), "0f1e2d3c-4b5a-4978-8695-a4b3c2d1e0f9")
	}
	testing.expect_value(t, len(p.settings), 2)
	if len(p.settings) == 2 {
		testing.expect_value(t, p.settings[0].name, "Physics 2D")
		testing.expect_value(t, p.settings[0].values, `{"gravity": [0, -20]}`)
		testing.expect_value(t, p.settings[1].name, "rendering")
	}
	testing.expect_value(t, len(p.plugins), 1)
	testing.expect_value(t, p.out, "builds/probe")
}

// A field of the wrong kind stops the read: a scene that is not a whole
// asset, or a settings list that is not a list of objects.
@(test)
test_build_profile_read_rejects_bad_fields :: proc(t: ^testing.T) {
	// The editor saves a reference to a whole asset as its guid alone.
	plain := _profile_write(t, "plain.buildprofile", `{"scenes": ["5addeff6-c57f-4ee7-ad67-1a35dfc96b8b"]}`)
	if pp, pok := runconfig.profile_read(plain); testing.expect(t, pok, "a scene written as a guid reads") {
		testing.expect_value(t, len(pp.scenes), 1)
	}
	sub := _profile_write(t, "sub.buildprofile", `{"scenes": [{"guid": "5addeff6-c57f-4ee7-ad67-1a35dfc96b8b", "local_id": 3}]}`)
	flat := _profile_write(t, "flat.buildprofile", `{"settings": ["Physics 2D"]}`)
	single := _profile_write(t, "single.buildprofile", `{"scenes": {"guid": "5addeff6-c57f-4ee7-ad67-1a35dfc96b8b", "local_id": 0}}`)
	defer {
		os.remove(sub)
		os.remove(flat)
		os.remove(single)
		os.remove(_PROFILE_DIR)
	}
	_, sub_ok := runconfig.profile_read(sub)
	testing.expect(t, !sub_ok, "a sub-asset scene")
	_, flat_ok := runconfig.profile_read(flat)
	testing.expect(t, !flat_ok, "a settings entry that is not an object")
	_, single_ok := runconfig.profile_read(single)
	testing.expect(t, !single_ok, "scenes that are not a list")
}

// A step adds its flag to the build's own, and the first flags stay.
@(test)
test_build_step_adds_a_flag :: proc(t: ^testing.T) {
	cfg := runconfig.Config{flags = {"-debug"}}
	b := runconfig.Build{moment = .Before, cfg = &cfg}
	runconfig.step_add_flag(&b, "-define:MH_ENGINE_VERSION=1.2.3")
	if testing.expect_value(t, len(cfg.flags), 2) {
		testing.expect_value(t, cfg.flags[0], "-debug")
		testing.expect_value(t, cfg.flags[1], "-define:MH_ENGINE_VERSION=1.2.3")
	}
	// A plugin joins the build's extra plugins once.
	runconfig.step_add_plugin(&b, "version_stamp")
	runconfig.step_add_plugin(&b, "version_stamp")
	if testing.expect_value(t, len(cfg.plugins), 1) do testing.expect_value(t, cfg.plugins[0], "version_stamp")
	// So does an asset.
	runconfig.step_add_asset(&b, "22073e17-4d3a-44ab-a230-03bea296e8b7")
	runconfig.step_add_asset(&b, "22073e17-4d3a-44ab-a230-03bea296e8b7")
	testing.expect_value(t, len(cfg.assets), 1)
}

// The steps of a package are its procs marked @(build_step), and only those.
@(test)
test_build_steps_scan_reads_marked_procs :: proc(t: ^testing.T) {
	ROOT :: "moonhug/tests/fixtures/_build_steps_tmp"
	DIR :: ROOT + "/game/build_steps"
	os.make_directory_all(DIR)
	defer os.remove_all(ROOT)
	werr := os.write_entire_file(DIR + "/steps.odin", `package build_steps

helper :: proc() {}

@(build_step)
stamp :: proc(b: ^rc.Build) {
}

// A comment between the mark and the proc.
@(build_step)
// zips the page
zip_page :: proc(b: ^rc.Build) {}
`)
	testing.expect(t, werr == nil)
	steps := runconfig.build_steps_scan(ROOT, context.temp_allocator)
	if testing.expect_value(t, len(steps), 2) {
		testing.expect_value(t, steps[0], "game/stamp")
		testing.expect_value(t, steps[1], "game/zip_page")
	}
}
