package animation_editor

// The glyphs of the Animation window's rows. Pure apart from the icon
// lookup, so a test checks which glyph a row gets without drawing.
//
// - A row's leading glyph sits before its label. An Object row shows what its
//   target is: a scene object, a bone, or the object glyph again when the
//   target does not resolve (drawn in the warning colour). A Channel row shows
//   its property: the move, rotate and scale tool glyphs for Position,
//   Rotation (and Euler) and Scale, its component's glyph for a component
//   field. A Lane row has none.
// - A collapsed Object row's strip after its name lists what the target animates: one
//   Transform glyph when it has a Position, Rotation, Scale or Euler row, and
//   one glyph per component with an animated field, once per component type,
//   all in the order the rows appear.
// - A component's glyph is the one its inspector header shows
//   (scene_windows.component_icon), found from the channel's component type
//   guid through engine.component_registry.

import "core:encoding/uuid"
import engine "moonhug:packages/engine"
import anim "moonhug:packages/animation"
import "moonhug:editor/icons"
import "moonhug:packages/engine/editor/scene_windows"

Sheet_Glyph_Kind :: enum {
	None,
	Object,    // a scene object target
	Bone,      // a bone target
	Missing,   // a target that does not resolve
	Transform, // the strip's entry for every transform row of a target
	Position,
	Rotation,  // a Rotation or Euler row
	Scale,
	Component, // a component field, `component` names the component
}

Sheet_Glyph :: struct {
	kind:      Sheet_Glyph_Kind,
	component: string, // the component type guid of a .Component glyph, borrowed from the clip
}

// What an Object row's target resolves to, for its leading glyph.
Sheet_Target_Kind :: enum {
	Object,
	Bone,
	Missing,
}

// The glyph before the label of row `r` of `clip`. `target` says what an
// Object row's target resolves to, the other kinds ignore it.
sheet_row_glyph :: proc(clip: ^anim.AnimationClip, r: Sheet_Row, target: Sheet_Target_Kind = .Object) -> Sheet_Glyph {
	switch r.kind {
	case .Object:
		switch target {
		case .Object:  return {kind = .Object}
		case .Bone:    return {kind = .Bone}
		case .Missing: return {kind = .Missing}
		}
	case .Channel:
		return _sheet_channel_glyph(&clip.channels[r.ch])
	case .Lane:
		return {}
	}
	unreachable()
}

// The strip after the name of `target`'s Object row: a Transform glyph when
// the target has a transform row, a glyph per component with an animated
// field, once each, in row (channel) order.
sheet_target_glyphs :: proc(clip: ^anim.AnimationClip, target: string, allocator := context.allocator) -> []Sheet_Glyph {
	out := make([dynamic]Sheet_Glyph, allocator)
	outer: for &c in clip.channels {
		if c.target != target do continue
		g := Sheet_Glyph{kind = .Transform}
		if anim.animation_channel_is_property(&c) do g = {kind = .Component, component = c.component}
		for have in out {
			if have.kind == g.kind && have.component == g.component do continue outer
		}
		append(&out, g)
	}
	return out[:]
}

// The icon font glyph of `g`, "" for .None.
sheet_glyph_icon :: proc(g: Sheet_Glyph) -> cstring {
	switch g.kind {
	case .None:      return ""
	case .Object:    return icons.ICON_MD_DEPLOYED_CODE
	case .Missing:   return icons.ICON_MD_DEPLOYED_CODE
	case .Bone:      return icons.ICON_MD_ACCESSIBILITY_NEW
	case .Transform: return icons.ICON_MD_DRAG_PAN
	case .Position:  return icons.ICON_MD_OPEN_WITH
	case .Rotation:  return icons.ICON_MD_ROTATE_RIGHT
	case .Scale:     return icons.ICON_MD_OPEN_IN_FULL
	case .Component:
		guid, err := uuid.read(g.component)
		if err != nil do return icons.ICON_MD_COMPONENT
		for d, key in engine.component_registry {
			if d.tid != nil && d.type_guid == guid do return scene_windows.component_icon(key)
		}
		return icons.ICON_MD_COMPONENT
	}
	unreachable()
}

@(private = "file")
_sheet_channel_glyph :: proc(ch: ^anim.Animation_Channel) -> Sheet_Glyph {
	if anim.animation_channel_is_property(ch) do return {kind = .Component, component = ch.component}
	switch ch.path {
	case .Position:         return {kind = .Position}
	case .Rotation, .Euler: return {kind = .Rotation}
	case .Scale:            return {kind = .Scale}
	}
	unreachable()
}
