package engine_tests

// User files and prefs (plugins/engine/user_data.odin): values of any type by
// key, written atomically with a backup, read over a type's reset defaults.

import "core:os"
import "core:strings"
import "core:testing"
import "moonhug:packages/engine"

@(private = "file")
_USER_TMP :: "moonhug/tests/fixtures/_user_data_tmp"

@(private = "file")
_Progress :: struct {
	level: int,
	name:  string,
	items: []string,
}

// Values of several types go in and come back, written to disk and read again
// after the files are forgotten. A missing key leaves the caller's default.
@(test)
test_prefs_round_trip :: proc(t: ^testing.T) {
	engine.user_data_dir_set(_USER_TMP)
	defer {
		engine.user_data_dir_set(_USER_TMP)
		_remove_tree(_USER_TMP)
	}

	engine.prefs_set("volume", f32(0.25))
	engine.prefs_set("language", "fi")
	engine.prefs_set("progress", _Progress{level = 3, name = "cave", items = {"key", "rope"}})
	testing.expect(t, engine.prefs_save(), "the prefs file is written")
	testing.expect(t, os.exists(_USER_TMP + "/prefs.json"), "as prefs.json in the user data folder")

	// Forgets the files in memory, so the reads below come from disk.
	engine.user_data_dir_set(_USER_TMP)

	v1, _ := engine.prefs_get("volume", f32(1))
	testing.expect_value(t, v1, 0.25)
	language, lfound := engine.prefs_get("language", "en")
	defer if lfound do delete(language)
	testing.expect(t, lfound && language == "fi", "a string comes back")
	p, pfound := engine.prefs_get("progress", _Progress{})
	defer {
		delete(p.name)
		for s in p.items do delete(s)
		delete(p.items)
	}
	testing.expect(t, pfound, "a struct comes back")
	testing.expect(t, p.level == 3 && p.name == "cave" && len(p.items) == 2 && p.items[1] == "rope", "with every field")

	missing, mfound := engine.prefs_get("nothing", 7)
	testing.expect(t, !mfound && missing == 7, "a missing key gives the default")
	// A value of another type gives the default too, with the mismatch logged.
	wrong, wfound := engine.prefs_get("language", 5)
	testing.expect(t, !wfound && wrong == 5, "a value that is no int gives the default")

	engine.prefs_delete("volume")
	testing.expect(t, !engine.prefs_has("volume") && engine.prefs_has("language"), "a deleted key is gone, the others stay")
}

// A struct is read over its type's reset defaults: a field the file lacks
// keeps its default, a field the type lacks is skipped. A game update that
// adds or removes a field still reads the file.
@(test)
test_user_file_reads_over_defaults :: proc(t: ^testing.T) {
	engine.user_data_dir_set(_USER_TMP)
	defer {
		engine.user_data_dir_set(_USER_TMP)
		_remove_tree(_USER_TMP)
	}
	os.make_directory_all(_USER_TMP)
	// TextureSettings' reset turns srgb on: a file from before the field, and
	// a field the type no longer has.
	testing.expect(t, os.write_entire_file(_USER_TMP + "/prefs.json", transmute([]u8)string(`{"tex": {"filter": 1, "gone": 5}}`)) == nil)

	ts, found := engine.prefs_get("tex", engine.TextureSettings{})
	defer engine.type_cleanup_TextureSettings(&ts)
	testing.expect(t, found, "the struct reads")
	testing.expect(t, ts.filter == .Nearest, "the stored field")
	testing.expect(t, ts.srgb, "a field the file lacks keeps its reset default")
}

// A write keeps the previous file as .bak, and a file that does not parse is
// read from its .bak.
@(test)
test_user_file_backup :: proc(t: ^testing.T) {
	engine.user_data_dir_set(_USER_TMP)
	defer {
		engine.user_data_dir_set(_USER_TMP)
		_remove_tree(_USER_TMP)
	}
	engine.user_file_set("saves/slot1", "coins", 10)
	testing.expect(t, engine.user_file_save("saves/slot1"), "first write, into a folder made for it")
	engine.user_file_set("saves/slot1", "coins", 20)
	testing.expect(t, engine.user_file_save("saves/slot1"), "second write")
	path :: _USER_TMP + "/saves/slot1.json"
	backup, err := os.read_entire_file(path + ".bak", context.temp_allocator)
	testing.expect(t, err == nil && strings.contains(string(backup), "10"), "the previous file is the backup")

	// A write cut off part way.
	testing.expect(t, os.write_entire_file(path, transmute([]u8)string(`{"coins": 2`)) == nil)
	engine.user_data_dir_set(_USER_TMP)
	v2, _ := engine.user_file_get("saves/slot1", "coins", 0)
	testing.expect_value(t, v2, 10)

	files := engine.user_files_list("saves")
	testing.expect(t, len(files) == 1 && files[0].name == "saves/slot1", "the folder lists the file by the name the procs take")

	engine.user_file_delete("saves/slot1")
	testing.expect(t, !os.exists(path) && !os.exists(path + ".bak"), "a deleted file goes with its backup")
	testing.expect_value(t, len(engine.user_files_list("saves")), 0)

	// A file set and not written is listed, as user_file_exists says.
	engine.user_file_set("saves/new", "coins", 1)
	testing.expect(t, engine.user_file_exists("saves/new"), "it exists before its first write")
	files = engine.user_files_list("saves")
	testing.expect(t, len(files) == 1 && files[0].name == "saves/new" && files[0].size == 0, "and is listed")
}
