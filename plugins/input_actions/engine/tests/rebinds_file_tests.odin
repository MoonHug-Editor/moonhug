package input_actions_engine_tests

// The rebinds' user file (input_actions/engine): written on a change, read
// back at the start of a run.

import "core:os"
import "core:strings"
import "core:testing"
import "moonhug:packages/engine"
import "moonhug:tests/common"
import actions "moonhug:packages/input_actions"
import keep "moonhug:packages/input_actions/engine"

@(private = "file")
_TMP :: "moonhug/tests/fixtures/_input_rebinds_tmp"

@(private = "file")
_asset :: proc() -> actions.Input_Actions {
	a: actions.Input_Actions
	player: actions.Mapping_Context = {name = strings.clone("Player")}
	jump := actions.Action{name = strings.clone("Jump"), value_type = .Digital}
	append(&jump.mappings, actions.Key_Mapping{key = actions.Key_Name(strings.clone("key:SPACE"))})
	append(&player.actions, jump)
	append(&a.contexts, player)
	return a
}

@(test)
test_rebinds_file_round_trip :: proc(t: ^testing.T) {
	engine.user_data_dir_set(_TMP)
	defer {
		engine.user_data_dir_set(_TMP)
		common.remove_tree(_TMP)
	}
	a := _asset()
	defer actions.type_cleanup_Input_Actions(&a)
	actions.actions_install(a)
	defer actions.actions_reset()
	defer actions.rebind_reset_all()

	jump := actions.action_id("Player", "Jump")
	keep.rebinds_load()
	testing.expect_value(t, actions.mapping_key(jump, 0), "key:SPACE")

	testing.expect_value(t, actions.rebind_set(jump, 0, "key:F"), actions.Rebind_Result.Ok)
	keep.rebinds_save()
	testing.expect(t, os.exists(_TMP + "/input.json"), "the rebinds are a file in the user data folder")

	// A new run: the memory is empty, the file brings the rebind back.
	actions.rebind_reset_all()
	engine.user_data_dir_set(_TMP)
	testing.expect_value(t, actions.mapping_key(jump, 0), "key:SPACE")
	keep.rebinds_load()
	testing.expect_value(t, actions.mapping_key(jump, 0), "key:F")

	// A reset of every mapping is saved as an empty list.
	actions.rebind_reset_all()
	keep.rebinds_save()
	engine.user_data_dir_set(_TMP)
	keep.rebinds_load()
	testing.expect_value(t, actions.mapping_key(jump, 0), "key:SPACE")
}
