package drawers

// A Bone_Name field in the Inspector: a dropdown, as an enum field is, that
// opens a list of the bones of the Skeleton the field's component works on
// (bone_field_skeleton). The list is the
// skeleton's tree, a search field over it, and None. A name the skeleton
// does not have shows in the warning colour. With no skeleton to list, the
// field is a text field. The field loop wraps the drawer in field_edit_row,
// so a pick is one undo step.

import "core:fmt"
import "core:reflect"
import "core:strings"
import im "moonhug:external/odin-imgui"
import "moonhug:editor/inspector"
import "moonhug:editor/undo"
import "moonhug:editor/widgets"
import core "moonhug:libs/core"
import "moonhug:packages/engine"

@(private = "file") _search: [64]u8

@(private = "file")
_WARN_COL :: im.Vec4{1, 0.6, 0.2, 1}

@(property_drawer={type=engine.Bone_Name})
property_drawer_Bone_Name :: proc(ctx: ^inspector.Ctx) {
	name := cast(^engine.Bone_Name)ctx.ptr
	id := inspector.field_row(ctx.label)
	skeleton: ^engine.Skeleton
	if o, ok := undo.current_owner(); ok && o.kind == .Pooled do skeleton = bone_field_skeleton(o.handle)
	if skeleton == nil {
		// Nothing to list: the name is typed.
		buf: [256]u8
		if !inspector.current_field_mixed do copy(buf[:], string(name^))
		im.SetNextItemWidth(im.GetContentRegionAvail().x)
		if im.InputTextWithHint(id, "No Skeleton here or above", cstring(raw_data(buf[:])), len(buf)) {
			_set(name, string(cstring(raw_data(buf[:]))))
		}
		return
	}
	bones := engine.skeleton_bones(skeleton)
	_, known := engine.skeleton_find(skeleton, string(name^))
	shown := "None"
	if inspector.current_field_mixed {
		shown = "—"
	} else if name^ != "" {
		shown = string(name^) if known else fmt.tprintf("%s (not in the skeleton)", name^)
	}
	missing := !inspector.current_field_mixed && name^ != "" && !known
	if missing do im.PushStyleColorImVec4(.Text, _WARN_COL)
	im.SetNextItemWidth(im.GetContentRegionAvail().x)
	open := im.BeginCombo(id, strings.clone_to_cstring(shown, context.temp_allocator), {.HeightLargest})
	if missing do im.PopStyleColor()
	if !open {
		widgets.tooltip("The bone, from the Skeleton on this object or the nearest one above it")
		return
	}
	defer im.EndCombo()

	if im.IsWindowAppearing() {
		_search = {}
		im.SetKeyboardFocusHere()
	}
	im.SetNextItemWidth(-1)
	im.InputTextWithHint("##bone_search", "Search", cstring(raw_data(_search[:])), len(_search))
	query := strings.to_lower(strings.trim_space(string(cstring(raw_data(_search[:])))), context.temp_allocator)

	if im.BeginChild("##bone_list", {0, 320}, {}, {}) {
		if query == "" && im.Selectable("None", name^ == "") {
			_set(name, "")
			im.CloseCurrentPopup()
		}
		// The tree as the skeleton lists it, a parent before its children,
		// each indented by its depth. A search shows the matching bones flat.
		depth := make([]int, len(bones), context.temp_allocator)
		for b, i in bones {
			if b.parent >= 0 do depth[i] = depth[b.parent] + 1
			if query != "" && !strings.contains(strings.to_lower(b.name, context.temp_allocator), query) do continue
			im.PushIDInt(i32(i))
			if query == "" do im.SetCursorPosX(im.GetCursorPosX() + f32(depth[i]) * 10)
			if im.Selectable(strings.clone_to_cstring(b.name, context.temp_allocator), b.name == string(name^)) {
				_set(name, b.name)
				im.CloseCurrentPopup()
			}
			im.PopID()
		}
	}
	im.EndChild()
}

// The Skeleton a component with a bone name field works on, by the rule the
// runtime uses: the one a `ref:"Skeleton"` field of the component names,
// when it is set, else the one on the component's object, else the nearest
// one above it. `handle` is the component, or a transform. Nil for none.
bone_field_skeleton :: proc(handle: engine.Handle) -> ^engine.Skeleton {
	w := engine.ctx_world()
	if !engine.world_pool_valid(w, handle) do return nil
	object := engine.Transform_Handle(handle)
	if handle.type_key != .Transform {
		base := cast(^engine.CompData)engine.world_pool_get(w, handle)
		if base == nil do return nil
		object = engine.Transform_Handle(base.owner)
		tid := core.get_typeid_by_type_key(handle.type_key)
		if tid != nil && reflect.is_struct(type_info_of(tid)) {
			for f in reflect.struct_fields_zipped(tid) {
				if f.type.id != typeid_of(engine.Ref_Local) do continue
				if spec, _ := inspector.tag_value(f.tag, inspector.TAG_REF); spec != "Skeleton" do continue
				ref := cast(^engine.Ref_Local)(uintptr(base) + f.offset)
				if ref.handle.type_key == .Skeleton && engine.world_pool_valid(w, ref.handle) {
					return cast(^engine.Skeleton)engine.world_pool_get(w, ref.handle)
				}
			}
		}
	}
	s, _ := engine.skeleton_above(object)
	return s
}

// Component strings live on context.allocator, as the string drawer's do.
@(private = "file")
_set :: proc(name: ^engine.Bone_Name, value: string) {
	if !inspector.current_field_mixed do delete(string(name^))
	name^ = engine.Bone_Name(strings.clone(value))
	inspector.mark_inspector_changed()
}
