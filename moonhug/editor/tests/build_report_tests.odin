package editor_tests

// Build reports and plugin native libraries (docs/core/Plugins.md, "Build
// reports" and "Plugin manifest"): the reasons a build gives for its plugins
// match its set, a manifest's native_libraries reads and survives the
// manifest sync, and a report reads back as it was written. Files are written
// under moonhug/tests/fixtures and removed after.

import "core:os"
import "core:slice"
import "core:strings"
import "core:testing"
import "moonhug:editor/runconfig"
import "moonhug:prebuild/plugin_facts"

@(private = "file")
_TMP :: "moonhug/tests/fixtures/_build_report_tmp"

// The names of a set, sorted (temp).
@(private = "file")
_names :: proc(set: map[string]bool) -> []string {
	out := make([dynamic]string, context.temp_allocator)
	for name in set do append(&out, name)
	slice.sort(out[:])
	return out[:]
}

@(private = "file")
_reason_names :: proc(why: map[string]string) -> []string {
	out := make([dynamic]string, context.temp_allocator)
	for name in why do append(&out, name)
	slice.sort(out[:])
	return out[:]
}

// Every plugin of a build has one reason and every reason names a plugin of
// the build, for a build of the whole list and for one from roots. A root
// keeps the reason it was given, and the game is "the game".
@(test)
test_build_reasons_match_the_set :: proc(t: ^testing.T) {
	installed := plugin_facts.plugin_installed_folders()
	if len(installed) < 2 do return // no installed packages to build from
	host, other := installed[0].name, installed[1].name
	defer plugin_facts.build_roots_clear(host)

	plugin_facts.build_roots_clear(host)
	whole := _names(plugin_facts.build_plugins(host))
	why := plugin_facts.build_reasons(host)
	testing.expect_value(t, len(why), len(whole))
	testing.expect(t, slice.equal(_reason_names(why), whole), "the whole list's reasons name the plugins of its set")
	testing.expect_value(t, why[host], plugin_facts.BUILD_WHY_GAME)

	plugin_facts.build_roots_set_why(host, {{name = other, why = "probe root"}})
	rooted := _names(plugin_facts.build_plugins(host))
	rooted_why := plugin_facts.build_reasons(host)
	testing.expect(t, slice.equal(_reason_names(rooted_why), rooted), "a rooted build's reasons name the plugins of its set")
	testing.expect(t, slice.contains(rooted, other), "the root is in the set")
	testing.expect_value(t, rooted_why[other], "probe root")
	testing.expect_value(t, rooted_why[host], plugin_facts.BUILD_WHY_GAME)
	for name in rooted {
		testing.expectf(t, rooted_why[name] != "", "%s has a reason", name)
	}
}

@(private = "file")
_MANIFEST :: `{
  "name": "native_probe",
  "guid": "9b1f0c2e-0000-4000-8000-00000000c0de",
  "description": "",
  "dependencies": [],
  "dependencies_custom": ["custom_probe"],
  "native_libraries": {"web": ["probe_wasm.o", "vendor:probe/lib/probe.o"], "desktop": ["lib/probe.a"]}
}
`

// The manifest's native_libraries reads as a map from target to files.
@(test)
test_manifest_native_libraries_read :: proc(t: ^testing.T) {
	dir :: _TMP + "/native_probe"
	os.make_directory_all(dir)
	defer os.remove_all(_TMP)
	testing.expect(t, os.write_entire_file(dir + "/" + plugin_facts.PLUGIN_MANIFEST, transmute([]byte)string(_MANIFEST)) == nil)

	m, found, ok := plugin_facts.plugin_manifest_read(dir)
	testing.expect(t, found && ok, "the manifest reads")
	testing.expect(t, slice.equal(m.native_libraries["web"], []string{"probe_wasm.o", "vendor:probe/lib/probe.o"}), "web lists its two files in order")
	testing.expect(t, slice.equal(m.native_libraries["desktop"], []string{"lib/probe.a"}), "desktop lists its file")
	testing.expect_value(t, len(m.native_libraries), 2)
}

// Prebuild's sync rewrites a manifest whose dependencies change, and the
// rewrite keeps native_libraries and dependencies_custom.
@(test)
test_manifest_sync_keeps_native_libraries :: proc(t: ^testing.T) {
	dir :: _TMP + "/native_probe"
	os.make_directory_all(dir)
	defer os.remove_all(_TMP)
	testing.expect(t, os.write_entire_file(dir + "/" + plugin_facts.PLUGIN_MANIFEST, transmute([]byte)string(_MANIFEST)) == nil)

	_, changed, ok := plugin_facts.plugin_manifest_sync({name = "native_probe", dir = dir}, {"engine"})
	testing.expect(t, ok && changed, "the sync rewrites the manifest for its new dependency")

	m, found, rok := plugin_facts.plugin_manifest_read(dir)
	testing.expect(t, found && rok, "the rewritten manifest reads")
	testing.expect(t, slice.equal(m.dependencies, []string{"engine"}), "the new dependency is written")
	testing.expect(t, slice.equal(m.dependencies_custom, []string{"custom_probe"}), "dependencies_custom stays")
	testing.expect(t, slice.equal(m.native_libraries["web"], []string{"probe_wasm.o", "vendor:probe/lib/probe.o"}), "native_libraries for the web stays")
	testing.expect(t, slice.equal(m.native_libraries["desktop"], []string{"lib/probe.a"}), "native_libraries for the desktop stays")
}

// A report written by report_save reads back field for field.
@(test)
test_report_read_round_trips :: proc(t: ^testing.T) {
	os.make_directory_all(_TMP)
	defer os.remove_all(_TMP)
	cwd, _ := os.get_working_directory(context.temp_allocator)
	path := strings.concatenate({cwd, "/", _TMP, "/probe_report.json"}, context.temp_allocator)

	r := runconfig.Build_Report {
		name             = "packages/probe/assets/build/web.buildprofile",
		target           = "web",
		optimization     = "speed",
		time             = "2026-12-12T10:00:00Z",
		seconds          = 12.5,
		out              = "builds/probe_web",
		data             = "builds/probe_web",
		plugins          = {{name = "engine", why = "a guid of it in scene packages/probe/assets/main.scene"}, {name = "physics2d", why = "dependency of probe"}},
		native_libraries = {{file = "box2d_wasm.o", plugin = "physics2d"}, {file = "libSDL3.a", plugin = ""}},
		totals           = {binary = 4000, data = 300, total = 4500, wasm_gzip = 1500},
		assets_left_out  = 7,
		files            = {{path = "builds/probe_web/index.wasm", size = 4000, gzip = 1500}, {path = "builds/probe_web_data/artifacts/ab/ab.bin", size = 200, asset = "packages/probe/assets/a.png", packed = "builds/probe_web/index.data"}},
		functions        = {{name = "probe::main", size = 900}},
		functions_note   = "probe note",
	}
	testing.expect(t, runconfig.report_save(path, r), "the report is written")

	back, ok := runconfig.report_read(path)
	if !testing.expect(t, ok, "the report reads") do return
	testing.expect_value(t, back.name, r.name)
	testing.expect_value(t, back.target, r.target)
	testing.expect_value(t, back.optimization, r.optimization)
	testing.expect_value(t, back.time, r.time)
	testing.expect_value(t, back.seconds, r.seconds)
	testing.expect_value(t, back.out, r.out)
	testing.expect_value(t, back.data, r.data)
	testing.expect(t, slice.equal(back.plugins, r.plugins), "the plugins and reasons")
	testing.expect(t, slice.equal(back.native_libraries, r.native_libraries), "the native libraries")
	testing.expect_value(t, back.totals, r.totals)
	testing.expect_value(t, back.assets_left_out, r.assets_left_out)
	testing.expect(t, slice.equal(back.files, r.files), "the files")
	testing.expect(t, slice.equal(back.functions, r.functions), "the functions")
	testing.expect_value(t, back.functions_note, r.functions_note)

	// The window's copy on its own allocator frees cleanly.
	owned, owned_ok := runconfig.report_read(path, context.allocator)
	testing.expect(t, owned_ok, "the report reads on the context allocator")
	runconfig.report_destroy(&owned, context.allocator)
}
