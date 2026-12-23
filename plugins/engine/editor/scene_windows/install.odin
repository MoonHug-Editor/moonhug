package scene_windows

// The engine's Scene windows behind the shell's session.Scene_Windows: the
// Hierarchy and Inspector windows, the Component menu, the Edit menu's scene
// half and the hierarchy state the shell reaches. Installed through
// @(provider_install).

import "moonhug:editor/session"
// Links the engine's boot and shutdown (session.Host_Lifecycle), which
// installs itself from @(init) and has no generated entry point of its own.

@(provider_install)
install_scene_windows :: proc() {
	session.set_scene_windows({
		frame_begin          = proc() {
			inspector_frame_begin()
			hierarchy_frame_begin()
		},
		register_menus       = _register_menus,
		shutdown             = _shutdown,
		edit_can             = edit_can,
		edit_run             = edit_run,
		edit_stack_clear     = hierarchy_edit_stack_clear,
		reveal               = _hierarchy_open_ancestors,
		scroll_to_selection  = hierarchy_scroll_to_selection,
		apply_pending_select = hierarchy_apply_pending_select,
		rename_active        = proc() -> bool { return _hv.rename_target != _HANDLE_NONE },
		reset_input_gates    = proc() {
			_hv.rename_target = _HANDLE_NONE
			_hv.rename_just_finished = false
		},
		draw_scene_header    = prefab_mode_draw_scene_bar,
		prefab_camera_guid   = prefab_mode_camera_guid,
	})
}

@(private = "file")
_register_menus :: proc() {
	register_component_menus()
}

@(private = "file")
_shutdown :: proc() {
	shutdown_hierarchy_windows()
}
