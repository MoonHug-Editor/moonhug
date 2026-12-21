package scene_tools

// Camera Solo (Live) Preview in Edit Mode + RenderFeed live status readout:
// - Clicking "Solo Preview" on any `engine.Camera` in the Inspector previews
//   that camera live in the Game window without mutating `RenderFeed.camera`
//   or enabling/disabling any scene components.
// - Automatically clears on entering Play Mode or when the camera is removed.

import "core:fmt"
import im "moonhug:external/odin-imgui"
import "moonhug:editor/inspector"
import "moonhug:editor/simulate"
import "moonhug:editor/widgets"
import "moonhug:packages/engine"

@(private = "file")
_solo_camera: engine.Transform_Handle

camera_solo_set :: proc(tH: engine.Transform_Handle) {
	_solo_camera = tH
}

camera_solo_clear :: proc() {
	_solo_camera = {}
}

camera_solo_get :: proc() -> engine.Transform_Handle {
	return _solo_camera
}

// Resolves the currently soloed Camera (works in both Edit Mode and Play Mode).
@(private = "package")
camera_solo_active :: proc() -> ^engine.Camera {
	if _solo_camera == {} do return nil
	w := engine.ctx_world()
	if w == nil || !engine.pool_valid(&w.transforms, engine.Handle(_solo_camera)) {
		_solo_camera = {}
		return nil
	}
	_, cam := engine.transform_get_comp(_solo_camera, engine.Camera)
	if cam == nil {
		_solo_camera = {}
		return nil
	}
	return cam
}

@(phase={key=ExitingEditMode, order=10, mode=Editor})
_camera_solo_on_play :: proc() {
	_solo_camera = {}
}

@(phase={key=ExitingPlayMode, order=10, mode=Editor})
_camera_solo_on_stop :: proc() {
	_solo_camera = {}
}

@(phase={key=SceneLoaded, order=10, mode=Editor})
_camera_solo_on_scene_loaded :: proc() {
	_solo_camera = {}
}

@(property_drawer={type=engine.Camera, order="middle"})
property_drawer_Camera_solo :: proc(ctx: ^inspector.Ctx) {
	inspector.draw(ctx)
	cam := cast(^engine.Camera)ctx.ptr
	if cam == nil do return
	owner := engine.Transform_Handle(cam.owner)
	is_solo := _solo_camera == owner && owner != {}

	im.Spacing()
	if is_solo {
		im.PushStyleColorImVec4(.Button, {0.82, 0.45, 0.14, 1.0})
		im.PushStyleColorImVec4(.ButtonHovered, {0.92, 0.54, 0.20, 1.0})
		im.PushStyleColorImVec4(.ButtonActive, {0.72, 0.38, 0.10, 1.0})
	}
	label: cstring = "Stop Solo" if is_solo else "Solo Preview"
	if im.Button(label) {
		if is_solo {
			_solo_camera = {}
		} else {
			_solo_camera = owner
		}
	}
	if is_solo {
		im.PopStyleColor(3)
	}
	widgets.tooltip("Preview this camera live in the Game window without modifying the scene.")
	if is_solo {
		im.SameLine()
		im.TextDisabledUnformatted("Previewing in Game window")
	}
}

@(property_drawer={type=engine.RenderFeed, order="middle"})
property_drawer_RenderFeed_status :: proc(ctx: ^inspector.Ctx) {
	inspector.draw(ctx)
	rf := cast(^engine.RenderFeed)ctx.ptr
	if rf == nil do return
	w := engine.ctx_world()
	if w == nil do return

	if solo := camera_solo_active(); solo != nil && engine.camera_render_feed(rf.render_feed) == engine.MAIN_LANE {
		if tr := engine.pool_get(&w.transforms, engine.Handle(solo.owner)); tr != nil {
			im.Spacing()
			im.TextDisabledUnformatted(fmt.ctprintf("Solo: %s", tr.name))
		}
		return
	}
	if !simulate.is_active() do return

	if cam_h, ok := engine.render_feed_last_camera(rf.render_feed); ok {
		if tr := engine.pool_get(&w.transforms, engine.Handle(cam_h)); tr != nil {
			im.Spacing()
			im.TextDisabledUnformatted(fmt.ctprintf("Live Camera: %s", tr.name))
		}
	}
}
