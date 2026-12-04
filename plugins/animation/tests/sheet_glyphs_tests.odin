package animation_tests

// The glyphs of the Animation window's rows (editor/sheet_glyphs.odin): the
// glyph before each row's label, and the strip after an Object row's name
// that lists what its target animates.

import "core:encoding/uuid"
import "core:testing"
import "moonhug:packages/engine"
import "moonhug:editor/icons"
import anim "moonhug:packages/animation"
import animation_editor "moonhug:packages/animation/editor"

@(private = "file")
_SG_COMP_A :: "11111111-1111-4111-8111-111111111111"
@(private = "file")
_SG_COMP_B :: "22222222-2222-4222-8222-222222222222"

@(private = "file")
_sg_transform :: proc(clip: ^anim.AnimationClip, target: string, path: anim.Animation_Path) {
	append(&clip.channels, anim.Animation_Channel{target = target, path = path})
}

@(private = "file")
_sg_field :: proc(clip: ^anim.AnimationClip, target, component, field: string) {
	append(&clip.channels, anim.Animation_Channel{target = target, component = component, field = field})
}

@(private = "file")
_sg_expect :: proc(t: ^testing.T, got: []animation_editor.Sheet_Glyph, want: []animation_editor.Sheet_Glyph, loc := #caller_location) {
	if !testing.expect_value(t, len(got), len(want), loc) do return
	for w, i in want {
		testing.expect_value(t, got[i].kind, w.kind, loc)
		testing.expect_value(t, got[i].component, w.component, loc)
	}
}

@(test)
test_sheet_target_glyphs :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	clip := anim.AnimationClip{length = 1, frame_rate = 10}
	clip.channels = make([dynamic]anim.Animation_Channel, context.temp_allocator)
	// "a": transform rows only, Position on two channels.
	_sg_transform(&clip, "a", .Position)
	_sg_transform(&clip, "a", .Rotation)
	_sg_transform(&clip, "a", .Position)
	// "b": two fields of one component.
	_sg_field(&clip, "b", _SG_COMP_A, "speed")
	_sg_field(&clip, "b", _SG_COMP_A, "weight")
	// "c": a component field, transform rows, another component, the first again.
	_sg_field(&clip, "c", _SG_COMP_B, "x")
	_sg_transform(&clip, "c", .Scale)
	_sg_field(&clip, "c", _SG_COMP_A, "speed")
	_sg_transform(&clip, "c", .Euler)
	_sg_field(&clip, "c", _SG_COMP_B, "y")

	_sg_expect(t, animation_editor.sheet_target_glyphs(&clip, "a", context.temp_allocator), {{kind = .Position}, {kind = .Rotation}})
	_sg_expect(t, animation_editor.sheet_target_glyphs(&clip, "b", context.temp_allocator), {{kind = .Component, component = _SG_COMP_A}})
	_sg_expect(t, animation_editor.sheet_target_glyphs(&clip, "c", context.temp_allocator), {
		{kind = .Component, component = _SG_COMP_B},
		{kind = .Scale},
		{kind = .Component, component = _SG_COMP_A},
		{kind = .Rotation},
	})
	_sg_expect(t, animation_editor.sheet_target_glyphs(&clip, "none", context.temp_allocator), {})
}

@(test)
test_sheet_row_glyph :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	clip := anim.AnimationClip{length = 1, frame_rate = 10}
	clip.channels = make([dynamic]anim.Animation_Channel, context.temp_allocator)
	_sg_transform(&clip, "a", .Position)
	_sg_transform(&clip, "a", .Rotation)
	_sg_transform(&clip, "a", .Euler)
	_sg_transform(&clip, "a", .Scale)
	_sg_field(&clip, "a", _SG_COMP_A, "speed")

	Row :: animation_editor.Sheet_Row
	obj := Row{kind = .Object, target = "a", ch = -1, lane = -1}
	testing.expect_value(t, animation_editor.sheet_row_glyph(&clip, obj, .Object).kind, animation_editor.Sheet_Glyph_Kind.Object)
	testing.expect_value(t, animation_editor.sheet_row_glyph(&clip, obj, .Bone).kind, animation_editor.Sheet_Glyph_Kind.Bone)
	testing.expect_value(t, animation_editor.sheet_row_glyph(&clip, obj, .Missing).kind, animation_editor.Sheet_Glyph_Kind.Missing)

	want := [?]animation_editor.Sheet_Glyph_Kind{.Position, .Rotation, .Rotation, .Scale, .Component}
	for k, i in want {
		g := animation_editor.sheet_row_glyph(&clip, Row{kind = .Channel, target = "a", ch = i, depth = 1, lane = -1})
		testing.expect_value(t, g.kind, k)
	}
	field := animation_editor.sheet_row_glyph(&clip, Row{kind = .Channel, target = "a", ch = 4, depth = 1, lane = -1})
	testing.expect_value(t, field.component, _SG_COMP_A)

	lane := animation_editor.sheet_row_glyph(&clip, Row{kind = .Lane, target = "a", ch = 0, depth = 2, lane = 1})
	testing.expect_value(t, lane.kind, animation_editor.Sheet_Glyph_Kind.None)
	testing.expect_value(t, animation_editor.sheet_glyph_icon(lane), cstring(""))
	// An unknown component falls back to the generic component glyph.
	testing.expect_value(t, animation_editor.sheet_glyph_icon(field), icons.ICON_MD_COMPONENT)

	// A registered component's glyph is its inspector header's.
	skel := uuid.to_string(engine.component_registry[.Skeleton].type_guid, context.temp_allocator)
	testing.expect_value(t, animation_editor.sheet_glyph_icon({kind = .Component, component = skel}), icons.ICON_MD_ACCESSIBILITY_NEW)
}
