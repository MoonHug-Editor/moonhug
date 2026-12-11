package physics3d_editor

// The inspector rows of hull files (hull_jobs.odin):
// - a convex MeshCollider's Hulls row: the single convex hull of its mesh,
//   a hull file, or one part of any model. Its list offers the hull files
//   computed from the collider's mesh, Compute, which makes a new one with
//   CoACD and points the collider at it, and Pick a mesh, which takes any
//   model (a hull file, a hand-made one included) or any part (one hull).
//   Dropping a model or a part on the row does the same. Beneath it, the
//   jobs for the mesh and a note when the picked file is stale.
// - a hull file's Convex Hulls section: what it was computed from, its
//   settings, whether it is stale, and Recompute.
// - a model's Hull Files section: the hull files computed from its meshes.

import "base:runtime"
import "core:fmt"
import "core:path/filepath"
import "core:strings"
import "core:encoding/uuid"
import im "moonhug:external/odin-imgui"
import "moonhug:packages/engine"
import "moonhug:editor/inspector"
import "moonhug:editor/widgets"
import "moonhug:packages/engine/editor/mesh_editor"
import physics3d "moonhug:packages/physics3d"

// The settings the Compute popup shows, kept between uses.
@(private = "file")
_compute_settings := HULL_SETTINGS_DEFAULT

// A hull file's settings as its section edits them, until Recompute.
@(private = "file")
_edits: map[engine.Asset_GUID]Hull_Settings

// --- The collider's row ----------------------------------------------------------

hull_file_row :: proc(c: ^physics3d.MeshCollider) {
	ref, has := physics3d.mesh_collider_ref(c)
	if has {
		if file, made := hull_file_made(c.owner, ref, c.hulls); made do _set_hulls(c, {guid = file})
	}
	has_value := !engine.asset_guid_is_empty(c.hulls.guid)
	display := "Convex Hull"
	if has_value do display = _hulls_name(c.hulls)

	clicked, cleared, dropped_ok: bool
	dropped: string
	dropped_ref: engine.PPtr
	if inspector.picker_field_row("Hulls", display, has_value, &clicked, &cleared, nil, &dropped, &dropped_ref, &dropped_ok) {
		im.OpenPopup("hull_picker")
	}
	widgets.tooltip("The single convex hull of the mesh, a hull file (a model whose every mesh is one hull, made from the mesh with Compute or by hand), or one part of any model, which is one hull. Several hulls follow a concave shape, for a Rigidbody.")
	if clicked && has_value do engine.inspector_request_ping_asset(c.hulls.guid, max(c.hulls.local_id, 0))
	if cleared do _set_hulls(c, {})
	if dropped != "" && _is_model_file(dropped) {
		if guid, gok := engine.asset_db_get_guid(dropped); gok do _set_hulls(c, {guid = engine.Asset_GUID(guid)})
	}
	if dropped_ok {
		// A model row carries parts and clips: only a part is a mesh.
		_, is_part := engine.mesh_part_index(dropped_ref.guid, dropped_ref.local_id)
		if path, pok := engine.asset_db_get_path(uuid.Identifier(dropped_ref.guid)); pok && _is_model_file(path) && (dropped_ref.local_id == 0 || is_part) {
			_set_hulls(c, dropped_ref)
		}
	}

	open_compute, open_pick := false, false
	if im.BeginPopup("hull_picker") {
		if im.Selectable("Convex Hull", !has_value) do _set_hulls(c, {})
		if has {
			for file in hull_files_of(ref) {
				label := _file_name(file)
				if src, ok := hull_source(file); ok {
					if stale, sok := hull_source_stale(src); sok && stale do label = fmt.tprintf("%s (stale)", label)
				}
				if im.Selectable(strings.clone_to_cstring(fmt.tprintf("%s##%v", label, file), context.temp_allocator), c.hulls == {guid = file, local_id = physics3d.HULL_FILE}) {
					_set_hulls(c, {guid = file})
				}
			}
			im.Separator()
			if im.Selectable("Compute...") {
				if coacd_available() do open_compute = true
				else do coacd_missing_dialog()
			}
		} else {
			im.TextDisabled("Pick a mesh to compute hulls from it")
		}
		if im.Selectable("Pick a mesh...") do open_pick = true
		im.EndPopup()
	}
	if open_compute do im.OpenPopup("hull_compute")
	if open_pick do im.OpenPopup("hull_mesh_picker")
	if im.BeginPopup("hull_mesh_picker") {
		search := inspector.picker_search_bar()
		// The picker's row of a whole model has local id 0.
		if picked, ok := mesh_editor.mesh_picker_rows(search, {guid = c.hulls.guid, local_id = max(c.hulls.local_id, 0)}); ok {
			_set_hulls(c, picked)
			im.CloseCurrentPopup()
		}
		im.EndPopup()
	}
	if im.BeginPopup("hull_compute") {
		im.TextDisabled("Hulls of %s", strings.clone_to_cstring(_mesh_name(ref), context.temp_allocator))
		_settings_rows(&_compute_settings)
		if im.Button("Compute") {
			hull_compute(ref, _compute_settings, requester = c.owner, was = c.hulls)
			im.CloseCurrentPopup()
		}
		im.EndPopup()
	}

	if has {
		for line in hull_jobs_of(ref) do _job_line(line)
	}
	if !has_value || c.hulls.local_id != physics3d.HULL_FILE do return
	src, known := hull_source(c.hulls.guid)
	if !known do return
	if has && src.mesh != ref {
		inspector.field_row("")
		im.TextDisabled("Computed from another mesh, %s: the hulls are in its space", strings.clone_to_cstring(_mesh_name(src.mesh), context.temp_allocator))
	}
	path, pok := engine.asset_db_get_path(uuid.Identifier(c.hulls.guid))
	if !pok do return
	if _, _, busy := hull_job_of_target(path); busy do return
	if stale, sok := hull_source_stale(src); sok && stale {
		inspector.field_row("")
		im.TextDisabled("Stale: the mesh or its import changed")
		im.SameLine()
		if im.SmallButton("Recompute") {
			if coacd_available() do hull_compute(src.mesh, src.settings, target = path)
			else do coacd_missing_dialog()
		}
	}
}

// Says what computing hull files needs, for a hull button pressed without
// CoACD. Hull files already in the project work without it.
coacd_missing_dialog :: proc() {
	widgets.dialog_open({
		title       = "CoACD is not built",
		description = "Computing hull files needs CoACD, which the editor runs in the background. Build it once with make setup COACD=1 (mh setup --coacd). It needs cmake and downloads about 1 GB the first time. Hull files already in the project work without it.",
		buttons     = {
			{label = "Copy Command", action = proc() { im.SetClipboardText("make setup COACD=1") }},
			{label = "OK", is_default = true, is_cancel = true},
		},
	})
}

@(private = "file")
_set_hulls :: proc(c: ^physics3d.MeshCollider, hulls: engine.PPtr) {
	// A reference with no part names the whole file, which `hulls` writes as
	// HULL_FILE: the id that makes an export ship every part of the file.
	hulls := hulls
	if hulls.local_id == 0 && !engine.asset_guid_is_empty(hulls.guid) do hulls.local_id = physics3d.HULL_FILE
	if c.hulls == hulls do return
	c.hulls = hulls
	inspector.mark_inspector_changed()
	inspector.record_nested_override(&c.hulls, typeid_of(engine.PPtr), "hulls", true)
}

// One job or failure: the file it writes, its state, and Cancel or Dismiss.
@(private = "file")
_job_line :: proc(line: Hull_Job_Line) {
	im.PushID(strings.clone_to_cstring(line.target, context.temp_allocator))
	defer im.PopID()
	inspector.field_row("")
	im.TextDisabled("%s", strings.clone_to_cstring(fmt.tprintf("%s: %v, %s", filepath.base(line.target), line.state, line.detail), context.temp_allocator))
	im.SameLine()
	switch line.state {
	case .Queued, .Running:
		if im.SmallButton("Cancel") do hull_job_cancel(line.target)
	case .Failed, .Cancelled:
		if im.SmallButton("Dismiss") do hull_job_dismiss(line.target)
	}
}

@(private = "file")
_settings_rows :: proc(s: ^Hull_Settings) -> (changed: bool) {
	if im.DragInt(inspector.field_row("Max Hulls"), &s.max_hulls, 0.2, 2, 256) do changed = true
	widgets.tooltip("The most hulls the mesh is split into.")
	if im.DragFloat(inspector.field_row("Concavity"), &s.concavity, 0.002, 0.01, 1, "%.3f") do changed = true
	widgets.tooltip("How far, as a fraction of the mesh's size, a hull may stray from the surface before it is cut. Lower is closer and slower.")
	if im.DragInt(inspector.field_row("Remesh Resolution"), &s.remesh_resolution, 0.2, HULL_REMESH_MIN, HULL_REMESH_MAX) do changed = true
	widgets.tooltip("For a mesh that is not closed, which most game meshes are: it is first rebuilt as a closed surface on a grid of this many cells along its longest side. Finer keeps thin parts and costs time, coarser is faster and may close up thin parts. A closed mesh skips this.")
	s.max_hulls = clamp(s.max_hulls, 2, 256)
	s.concavity = clamp(s.concavity, 0.01, 1)
	s.remesh_resolution = clamp(s.remesh_resolution, HULL_REMESH_MIN, HULL_REMESH_MAX)
	return
}

// --- The model's sections --------------------------------------------------------

@(property_drawer={type=engine.MeshSettings, order="middle"})
property_drawer_MeshSettings_hulls :: proc(ctx: ^inspector.Ctx) {
	inspector.draw(ctx)
	if !ctx.asset.settings || ctx.asset.sub != 0 do return
	if src, ok := hull_source(ctx.asset.guid); ok {
		_hull_file_section(ctx.asset.guid, ctx.asset.path, src)
		return
	}
	files := hull_files_of_model(ctx.asset.guid)
	if len(files) == 0 do return
	im.Separator()
	im.SeparatorText("Hull Files")
	widgets.tooltip("The hull files computed from this model's meshes. Click one to find it in the Project window.")
	for file in files {
		label := _file_name(file)
		if src, ok := hull_source(file); ok {
			label = fmt.tprintf("%s, %s", label, _mesh_name(src.mesh))
			if stale, sok := hull_source_stale(src); sok && stale do label = fmt.tprintf("%s (stale)", label)
		}
		if im.Selectable(strings.clone_to_cstring(fmt.tprintf("%s##%v", label, file), context.temp_allocator)) {
			engine.inspector_request_ping_asset(file)
		}
	}
}

// A hull file's source, settings and state, and Recompute.
@(private = "file")
_hull_file_section :: proc(guid: engine.Asset_GUID, path: string, src: Hull_Source) {
	im.Separator()
	im.SeparatorText("Convex Hulls")
	widgets.tooltip("This model is a hull file: each of its meshes is one convex hull, computed by CoACD from the source mesh. A convex MeshCollider of that mesh picks it in Hulls.")

	inspector.field_row("Source")
	if im.Selectable(strings.clone_to_cstring(fmt.tprintf("%s##source", _mesh_name(src.mesh)), context.temp_allocator), false, {}, {0, 0}) {
		engine.inspector_request_ping_asset(src.mesh.guid, src.mesh.local_id)
	}
	widgets.tooltip("The mesh the hulls were computed from, in whose space they are. Click to find it in the Project window.")
	inspector.field_row("Hulls")
	im.Text("%d", i32(len(engine.mesh_parts(guid))))

	edit, editing := _edits[guid]
	if !editing do edit = src.settings
	if _settings_rows(&edit) {
		if _edits == nil do _edits = make(map[engine.Asset_GUID]Hull_Settings, runtime.default_allocator())
		_edits[guid] = edit
	}

	inspector.field_row("")
	if state, detail, busy := hull_job_of_target(path); busy {
		im.TextDisabled("%s", strings.clone_to_cstring(fmt.tprintf("%v, %s", state, detail), context.temp_allocator))
		im.SameLine()
		if state == .Queued || state == .Running {
			if im.SmallButton("Cancel") do hull_job_cancel(path)
			return
		}
		if im.SmallButton("Dismiss") do hull_job_dismiss(path)
		inspector.field_row("")
	}
	stale, sok := hull_source_stale(src)
	switch {
	case !sok:          im.TextDisabled("The source mesh cannot be read")
	case edit != src.settings: im.TextDisabled("Recompute to apply the settings")
	case stale:         im.TextDisabled("Stale: the mesh or its import changed")
	case:               im.TextDisabled("Up to date")
	}
	inspector.field_row("")
	im.BeginDisabled(!sok)
	if im.Button("Recompute") {
		if coacd_available() {
			hull_compute(src.mesh, edit, target = path)
			delete_key(&_edits, guid)
		} else {
			coacd_missing_dialog()
		}
	}
	im.EndDisabled()
}

// --- Names -------------------------------------------------------------------------

// A model as its file's name, a part as "model/part". Temp-allocated.
@(private = "file")
_hulls_name :: proc(ref: engine.PPtr) -> string {
	if ref.local_id == physics3d.HULL_FILE do return _file_name(ref.guid)
	for p in engine.mesh_parts(ref.guid) do if p.id == ref.local_id do return fmt.tprintf("%s/%s", _file_name(ref.guid), p.name)
	return fmt.tprintf("%s/(missing part)", _file_name(ref.guid))
}

@(private = "file")
_file_name :: proc(guid: engine.Asset_GUID) -> string {
	path, ok := engine.asset_db_get_path(uuid.Identifier(guid))
	if !ok do return "(missing)"
	return filepath.stem(path)
}

// A mesh as "model" or "model, part". Temp-allocated.
@(private = "file")
_mesh_name :: proc(mesh: engine.PPtr) -> string {
	model := _file_name(mesh.guid)
	if mesh.local_id == 0 do return model
	for p in engine.mesh_parts(mesh.guid) do if p.id == mesh.local_id do return fmt.tprintf("%s, %s", model, p.name)
	return fmt.tprintf("%s, (missing part)", model)
}

@(private = "file")
_is_model_file :: proc(path: string) -> bool {
	ext := strings.to_lower(filepath.ext(path), context.temp_allocator)
	return ext == ".glb" || ext == ".gltf"
}
