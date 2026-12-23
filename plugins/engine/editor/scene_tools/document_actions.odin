package scene_tools

// The engine's side of session.Document_Actions: the open documents are the
// scene manager's loaded scenes. Installed through @(provider_install).

import "moonhug:editor/session"
import "moonhug:packages/engine"

@(provider_install)
install_document_actions :: proc() {
	session.set_document_actions({
		open_paths      = _doc_open_paths,
		snapshot_active = _doc_snapshot_active,
		active_path     = _doc_active_path,
	})
}

@(private = "file")
_doc_open_paths :: proc() -> []string {
	sm := engine.ctx_scene_manager()
	if sm == nil do return {}
	prefab_scene := pick_only_scene()
	out := make([dynamic]string, 0, sm.count, context.temp_allocator)
	for i in 0 ..< sm.count {
		scene := sm.loaded[i]
		if scene == nil || !engine.sm_scene_is_valid(scene) || len(scene.path) == 0 do continue
		// Don't persist an active In-Context Prefab Mode scene into open_scene_guids.
		if prefab_scene != nil && scene == prefab_scene do continue
		append(&out, scene.path)
	}
	return out[:]
}

@(private = "file")
_doc_snapshot_active :: proc() -> (path: string, data: []byte, ok: bool) {
	scene := engine.sm_scene_get_active()
	if scene == nil do return "", nil, false
	snapshot, sok := engine.scene_serialize(scene)
	return scene.path, snapshot if sok else nil, true
}

@(private = "file")
_doc_active_path :: proc() -> (path: string, ok: bool) {
	scene := engine.sm_scene_get_active()
	if scene == nil do return "", false
	return scene.path, true
}
