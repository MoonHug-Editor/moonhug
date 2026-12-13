package mhgui

// mhgui — the drawing half of UI (plugins/mhgui/docs/_index.md). The canvas tree (Canvas,
// RectTransform, CanvasRenderer, CanvasScaler, the rect walk and the canvas
// collector) is engine vocabulary (plugins/engine/ui_canvas.odin); this package owns
// graphics: Image, registered as a graphic type, and the LayoutGroup
// container.

import "core:encoding/uuid"
import "moonhug:packages/engine"

// The package's white texture (assets/resources/white.png, meta committed with it, under resources so every build that holds mhgui ships it):
// what an Image without a sprite draws.
WHITE_TEXTURE_GUID :: "6ae7892c-14e2-4fc9-93ae-bf60599a235a"

white_texture_guid :: proc() -> engine.Asset_GUID {
	@(static) guid: engine.Asset_GUID
	if engine.asset_guid_is_empty(guid) {
		if g, err := uuid.read(WHITE_TEXTURE_GUID); err == nil do guid = engine.Asset_GUID(g)
	}
	return guid
}


// The white texture and the shape material are used by guid from code: they
// are kept for the whole run, with the files they name, so no scene unload
// frees them.
@(phase={key=EngineInit})
mhgui_keep_loaded :: proc() {
	for text in ([]string{WHITE_TEXTURE_GUID, UI_SHAPE_MATERIAL_GUID}) {
		if id, err := uuid.read(text); err == nil do engine.asset_keep(engine.PPtr{guid = engine.Asset_GUID(id)})
	}
}
