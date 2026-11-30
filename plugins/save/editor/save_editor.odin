package save_editor

// The save plugin in the editor: Edit > Delete Game Saves removes every slot
// of the editor's runs, after asking. The editor's runs keep their saves in
// the project (engine.USER_DATA_DEV_DIR), never in a shipped game's folder.

import "core:fmt"
import "moonhug:editor/widgets"
import "moonhug:libs/log"
import "moonhug:packages/engine"
import save "moonhug:packages/save"

@(menu_item={path="Edit/Delete Game Saves", order=101, help="Deletes every save slot the game wrote while running in the editor"})
save_delete_all_menu :: proc() {
	slots := save.list()
	if len(slots) == 0 {
		log.infof("[Save] no save slots in %s/%s", engine.user_data_dir(), save.SAVES_DIR)
		return
	}
	widgets.dialog_open({
		title = "Delete Game Saves",
		description = fmt.tprintf("Delete the %d save %s in %s/%s? They cannot be brought back.", len(slots), "slot" if len(slots) == 1 else "slots", engine.user_data_dir(), save.SAVES_DIR),
		buttons = {
			{label = "Delete", action = _delete_all},
			{label = "Cancel", is_default = true, is_cancel = true},
		},
	})
}

@(private = "file")
_delete_all :: proc() {
	slots := save.list()
	for s in slots do save.delete_slot(s.slot)
	log.infof("[Save] deleted %d save %s", len(slots), "slot" if len(slots) == 1 else "slots")
}
