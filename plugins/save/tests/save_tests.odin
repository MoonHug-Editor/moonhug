package save_tests

// Save slots (plugins/save/save.odin): each slot its own file in the saves
// folder, kept apart from prefs and from the other slots.

import "core:os"
import "core:testing"
import "moonhug:packages/engine"
import save "moonhug:packages/save"
import common "moonhug:tests/common"

@(private = "file")
_SAVE_TMP :: "moonhug/tests/fixtures/_save_tmp"

@(test)
test_save_slots :: proc(t: ^testing.T) {
	engine.user_data_dir_set(_SAVE_TMP)
	defer {
		engine.user_data_dir_set(_SAVE_TMP)
		common.remove_tree(_SAVE_TMP)
	}

	save.set("slot1", "coins", 10)
	save.set("slot2", "coins", 25)
	engine.prefs_set("coins", 99)
	testing.expect(t, save.exists("slot1") && !save.exists("slot3"), "a slot exists once it holds a value")
	testing.expect(t, save.write("slot1") && save.write("slot2"), "both slots are written")
	testing.expect(t, os.exists(_SAVE_TMP + "/saves/slot1.json") && os.exists(_SAVE_TMP + "/saves/slot2.json"), "each slot is its own file in the saves folder")

	// Read back from disk.
	engine.user_data_dir_set(_SAVE_TMP)
	v1, _ := save.get("slot1", "coins", 0)
	testing.expect_value(t, v1, 10)
	v2, _ := save.get("slot2", "coins", 0)
	testing.expect_value(t, v2, 25)
	v3, _ := save.get("slot2", "gems", 7)
	testing.expect_value(t, v3, 7)
	testing.expect(t, !engine.prefs_has("coins"), "prefs never written are not read back, and slots are not prefs")

	slots := save.list()
	testing.expect(t, len(slots) == 2 && slots[0].slot == "slot1" && slots[1].slot == "slot2", "the slots list by name")
	testing.expect(t, slots[0].size > 0, "with their size")

	save.delete_slot("slot1")
	testing.expect(t, !save.exists("slot1") && save.exists("slot2"), "a deleted slot is gone, the other stays")
	testing.expect_value(t, len(save.list()), 1)

	// A name a player gives a save is a value in the slot.
	save.set("slot3", "name", "My / Save..2")
	listed := false
	for s in save.list() do if s.slot == "slot3" do listed = true
	testing.expect(t, listed, "a slot not written yet is listed")
	testing.expect(t, save.write("slot3"), "it writes")
	engine.user_data_dir_set(_SAVE_TMP)
	name, found := save.get("slot3", "name", "")
	defer if found do delete(name)
	testing.expect(t, found && name == "My / Save..2", "the typed name comes back as data")
	testing.expect_value(t, len(save.list()), 2)
}
