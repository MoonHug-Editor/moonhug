package physics3d_tests

// Hull files on a U: a job writes a `.glb` beside the model with one mesh
// per hull and its source in the .meta, a Rigidbody carries the hulls one
// shape each, a recompute keeps the file's guid, a changed mesh import makes
// the file stale, a cancelled job writes nothing, and jobs run side by side.
// The fixture is a closed U, 3 x 3 x 1 around its origin, two posts on a bar.
//
// Only the first test runs the real CoACD tool, which checks its flags and
// the hulls it makes. It skips when CoACD is not built (mh setup --coacd),
// which mh test reports after the summary. The others test the job handling
// with a stand-in that writes the U's three hulls at once (fake_coacd.sh), so
// the suite never waits for a decomposition. Each test starts with no job
// state: the teardown resets it.

import "core:os"
import "core:testing"
import "moonhug:packages/engine"
import asset_pipeline "moonhug:editor/assets"
import common "moonhug:tests/common"
import "moonhug:editor/tasks"
import physics3d ".."
import physics3d_editor "moonhug:packages/physics3d/editor"
import b3 "vendor:box3d"

@(private = "file")
_SRC_DIR :: "moonhug/tests/fixtures/_hull_file_tmp"
@(private = "file")
_U :: _SRC_DIR + "/u_shape.gltf"
@(private = "file")
_HULLS :: _SRC_DIR + "/u_shape_hulls.glb"
@(private = "file")
_GUID :: "6b1f3c52-2d0e-4c55-9a43-7b9e8d2f4a10"
@(private = "file") _FAKE_COACD :: ("plugins/physics3d/tests/fake_coacd.ps1" when ODIN_OS == .Windows else "plugins/physics3d/tests/fake_coacd.sh")
@(private = "file") _SETTINGS :: physics3d_editor.Hull_Settings{max_hulls = 8, concavity = 0.05, remesh_resolution = 50}

@(private = "file")
_u_setup :: proc(t: ^testing.T) -> (guid: engine.Asset_GUID, ok: bool) {
	os.make_directory(_SRC_DIR)
	bytes, rerr := os.read_entire_file("moonhug/tests/fixtures/meshes/u_shape.gltf", context.temp_allocator)
	testing.expect(t, rerr == nil, "reads the U fixture")
	if rerr != nil do return {}, false
	testing.expect(t, os.write_entire_file(_U, bytes) == nil)
	meta := `{"guid": "` + _GUID + `", "importer": "mesh", "settings": {"__type_guid": "fadd5659-ad40-4e00-95c7-908efc8e8631", "scale": 1}}`
	testing.expect(t, os.write_entire_file(_U + ".meta", transmute([]byte)string(meta)) == nil)
	asset_pipeline.asset_pipeline_init()
	engine.asset_db_init(_SRC_DIR)
	g, gok := engine.asset_db_get_guid(_U)
	testing.expect(t, gok, "the U is in the asset db")
	if !gok do return {}, false
	testing.expect(t, asset_pipeline.asset_pipeline_import_asset(_U), "the U imports")
	return engine.Asset_GUID(g), true
}

@(private = "file")
_u_teardown :: proc() {
	physics3d_editor.hull_jobs_reset()
	engine.asset_db_shutdown()
	common.remove_tree(_SRC_DIR)
	common.remove_tree(engine.library_dir())
}

// Waits for the jobs, then runs the frame start's refresh and imports,
// which register and import a new hull file.
@(private = "file")
_finish :: proc() {
	physics3d_editor.hull_jobs_wait()
	asset_pipeline.asset_pipeline_reimport_pending()
}

// The U upright on a floor, carried by its MeshCollider with `hulls`.
@(private = "file")
_drop_u :: proc(tc: ^common.TestCtx, mesh, hulls: engine.Asset_GUID) -> (body: engine.Transform_Handle, mc: ^physics3d.MeshCollider) {
	floor := engine.transform_new("Floor")
	engine.pool_get(&tc.world.transforms, engine.Handle(floor)).position = {0, -2, 0}
	_, box_ptr := engine.transform_add_comp(floor, .BoxCollider)
	(cast(^physics3d.BoxCollider)box_ptr).size = {20, 1, 20}

	// Upright, bar down, at y = 2.
	body = engine.transform_new("U")
	engine.pool_get(&tc.world.transforms, engine.Handle(body)).position = {0, 2, 0}
	_, rb_ptr := engine.transform_add_comp(body, .Rigidbody)
	(cast(^physics3d.Rigidbody)rb_ptr).use_gravity = true
	_, mc_ptr := engine.transform_add_comp(body, .MeshCollider)
	mc = cast(^physics3d.MeshCollider)mc_ptr
	mc.mesh = engine.PPtr{guid = mesh}
	mc.convex = true
	mc.hulls = engine.PPtr{guid = hulls, local_id = physics3d.HULL_FILE}
	return
}

@(test)
physics3d_hull_file_carries_a_u :: proc(t: ^testing.T) {
	if !os.exists(physics3d_editor.COACD_EXE) {
		common.skip(t, "CoACD is not built, mh setup --coacd builds it")
		return
	}
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	guid, ok := _u_setup(t)
	defer _u_teardown()
	if !ok do return

	testing.expect(t, physics3d_editor.hull_compute({guid = guid}, _SETTINGS), "the job queues")
	_finish()
	file, fok := engine.asset_db_get_guid(_HULLS)
	testing.expect(t, fok, "the hull file is beside the model and registered")
	if !fok do return
	hulls, hok := physics3d.mesh_hulls({guid = engine.Asset_GUID(file), local_id = physics3d.HULL_FILE})
	testing.expect(t, hok, "the hull file loads as a model")
	for h in hulls {
		lo, hi := h[0], h[0]
		for p in h do lo, hi = {min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z)}, {max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z)}
		testing.expectf(t, lo.x > -1.55 && hi.x < 1.55 && lo.y > -1.55 && hi.y < 1.55 && lo.z > -0.55 && hi.z < 0.55, "a hull lies in the U's bounds, %v to %v", lo, hi)
		// The gap between the posts is x in (-0.5, 0.5) above y = -0.5.
		testing.expectf(t, !(lo.x < -0.3 && hi.x > 0.3 && hi.y > 0.3), "no hull spans the gap, %v to %v", lo, hi)
	}

	body, mc := _drop_u(tc, guid, engine.Asset_GUID(file))
	for _ in 0 ..< 180 do physics3d.physics_step(1.0 / 60.0)
	testing.expectf(t, len(mc.shapes) >= 3 && len(mc.shapes) <= 8, "a U is at least its bar and two posts, got %d shapes", len(mc.shapes))
	for sh in mc.shapes do testing.expect(t, b3.Shape_GetType(sh) == .hullShape, "each hull is a shape")
	// The floor's top is at -1.5 and the U's half height is 1.5.
	y := engine.pool_get(&tc.world.transforms, engine.Handle(body)).position.y
	testing.expectf(t, y > -0.1 && y < 0.1, "the U stands on the floor, y = %v", y)
}

// The job writes the stand-in's three boxes as a model with three meshes,
// the .meta says where they came from, the U stands on them, a recompute
// keeps the guid, and the collider that asked takes the new file.
@(test)
physics3d_hull_file_jobs :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	physics3d_editor.coacd_exe = _FAKE_COACD
	defer physics3d_editor.coacd_exe = physics3d_editor.COACD_EXE
	guid, ok := _u_setup(t)
	defer _u_teardown()
	if !ok do return

	asker := engine.transform_new("Asker")
	testing.expect(t, physics3d_editor.hull_compute({guid = guid}, _SETTINGS, requester = asker), "the job queues")
	lines := physics3d_editor.hull_jobs_of({guid = guid})
	testing.expectf(t, len(lines) == 1 && lines[0].state == .Queued, "the mesh lists its queued job, %v", lines)
	_finish()
	g, fok := engine.asset_db_get_guid(_HULLS)
	testing.expect(t, fok, "the hull file is beside the model and registered")
	if !fok do return
	file := engine.Asset_GUID(g)

	src, sok := physics3d_editor.hull_source(file)
	testing.expect(t, sok, "its .meta says what it was computed from")
	testing.expect(t, src.mesh == engine.PPtr{guid = guid} && src.settings == _SETTINGS, "the U, with the job's settings")
	stale, rok := physics3d_editor.hull_source_stale(src)
	testing.expect(t, rok && !stale, "and it is up to date")
	listed := physics3d_editor.hull_files_of({guid = guid})
	testing.expect(t, len(listed) == 1 && listed[0] == file, "the U lists it")
	made, mok := physics3d_editor.hull_file_made(asker, {guid = guid}, {})
	testing.expect(t, mok && made == file, "the asker takes it")
	_, again := physics3d_editor.hull_file_made(asker, {guid = guid}, {})
	testing.expect(t, !again, "once")

	hulls, hok := physics3d.mesh_hulls({guid = file, local_id = physics3d.HULL_FILE})
	testing.expectf(t, hok && len(hulls) == 3, "one hull per mesh, got %d", len(hulls))
	if len(hulls) == 3 {
		// The bar, as the stand-in writes it, through the file and its import.
		lo, hi := hulls[0][0], hulls[0][0]
		for p in hulls[0] do lo, hi = {min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z)}, {max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z)}
		testing.expectf(t, _near(lo, {-1.5, -1.5, -0.5}) && _near(hi, {1.5, -0.5, 0.5}), "the first hull is the bar, %v to %v", lo, hi)
	}

	body, mc := _drop_u(tc, guid, file)
	for _ in 0 ..< 180 do physics3d.physics_step(1.0 / 60.0)
	testing.expectf(t, len(mc.shapes) == 3, "a shape per hull, got %d", len(mc.shapes))
	y := engine.pool_get(&tc.world.transforms, engine.Handle(body)).position.y
	testing.expectf(t, y > -0.1 && y < 0.1, "the U stands on the floor, y = %v", y)

	more := physics3d_editor.Hull_Settings{max_hulls = 4, concavity = 0.1, remesh_resolution = 50}
	testing.expect(t, physics3d_editor.hull_compute({guid = guid}, more, target = _HULLS), "a recompute queues")
	_finish()
	again_guid, _ := engine.asset_db_get_guid(_HULLS)
	testing.expect(t, engine.Asset_GUID(again_guid) == file, "the recomputed file keeps its guid")
	src, _ = physics3d_editor.hull_source(file)
	testing.expect(t, src.settings == more, "and takes the new settings")
	testing.expect(t, len(physics3d_editor.hull_files_of({guid = guid})) == 1, "no second file")

	// A deleted hull file leaves the list at the next refresh.
	os.remove(_HULLS)
	os.remove(_HULLS + ".meta")
	asset_pipeline.asset_db_refresh()
	testing.expect(t, len(physics3d_editor.hull_files_of({guid = guid})) == 0, "a deleted hull file is no longer listed")
}

// A part of any model is one hull: here the U's own part, the U's convex
// hull, which a Rigidbody carries without any file.
@(test)
physics3d_hull_part :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	guid, ok := _u_setup(t)
	defer _u_teardown()
	if !ok do return
	parts := engine.mesh_parts(guid)
	if !testing.expect(t, len(parts) == 1, "the U has one part") do return

	_, mc := _drop_u(tc, guid, guid)
	mc.hulls.local_id = parts[0].id
	hulls, hok := physics3d.mesh_hulls(mc.hulls)
	testing.expectf(t, hok && len(hulls) == 1, "a part is one hull, got %d", len(hulls))
	for _ in 0 ..< 10 do physics3d.physics_step(1.0 / 60.0)
	testing.expectf(t, len(mc.shapes) == 1 && !mc.build_failed, "it builds one hull shape, got %d", len(mc.shapes))
}

// A changed import of the model makes its hull file stale.
@(test)
physics3d_hull_file_goes_stale :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	physics3d_editor.coacd_exe = _FAKE_COACD
	defer physics3d_editor.coacd_exe = physics3d_editor.COACD_EXE
	guid, ok := _u_setup(t)
	defer _u_teardown()
	if !ok do return
	physics3d_editor.hull_compute({guid = guid}, _SETTINGS)
	_finish()
	g, fok := engine.asset_db_get_guid(_HULLS)
	if !fok do return
	src, _ := physics3d_editor.hull_source(engine.Asset_GUID(g))

	settings, gok := engine.asset_pipeline_get_settings(_U, context.temp_allocator)
	testing.expect(t, gok, "reads the U's settings")
	if !gok do return
	(cast(^engine.MeshSettings)settings.data).scale = 2
	testing.expect(t, asset_pipeline.asset_pipeline_save_settings(_U, settings), "Apply writes the meta")
	testing.expect(t, asset_pipeline.asset_pipeline_import_asset(_U), "the new scale reimports the U")
	stale, rok := physics3d_editor.hull_source_stale(src)
	testing.expect(t, rok && stale, "the hull file is stale")
}

// A cancelled job writes no file and says so until it is dismissed.
@(test)
physics3d_hull_file_cancel :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	physics3d_editor.coacd_exe = _FAKE_COACD
	defer physics3d_editor.coacd_exe = physics3d_editor.COACD_EXE
	guid, ok := _u_setup(t)
	defer _u_teardown()
	if !ok do return

	physics3d_editor.hull_compute({guid = guid}, _SETTINGS)
	physics3d_editor.hull_job_cancel(_HULLS)
	state, _, has := physics3d_editor.hull_job_of_target(_HULLS)
	testing.expectf(t, has && state == .Cancelled, "the job is cancelled, %v", state)
	_finish()
	testing.expect(t, !os.exists(_HULLS), "and wrote nothing")
	physics3d_editor.hull_job_dismiss(_HULLS)
	_, _, has = physics3d_editor.hull_job_of_target(_HULLS)
	testing.expect(t, !has, "Dismiss forgets it")
}

// With two jobs allowed at once, two run side by side, each with its own
// line in the status bar, into two files.
@(test)
physics3d_hull_file_jobs_side_by_side :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)
	physics3d_editor.coacd_exe = _FAKE_COACD
	defer physics3d_editor.coacd_exe = physics3d_editor.COACD_EXE
	before := physics3d.physics3d_settings.decompositions_at_once
	defer physics3d.physics3d_settings.decompositions_at_once = before
	physics3d.physics3d_settings.decompositions_at_once = 2
	guid, ok := _u_setup(t)
	defer _u_teardown()
	if !ok do return

	physics3d_editor.hull_compute({guid = guid}, _SETTINGS)
	physics3d_editor.hull_compute({guid = guid}, {max_hulls = 3, concavity = 0.05, remesh_resolution = 50})
	lines := tasks.collect() // the status bar's call, which starts queued jobs
	testing.expectf(t, len(lines) == 2, "one status line each, got %d", len(lines))
	_finish()
	testing.expect(t, os.exists(_HULLS) && os.exists(_SRC_DIR + "/u_shape_hulls_2.glb"), "two files, the second numbered")
	testing.expect(t, len(physics3d_editor.hull_files_of({guid = guid})) == 2, "the U lists both")
}

@(private = "file")
_near :: proc(a, b: [3]f32) -> bool {
	return abs(a.x - b.x) < 1e-4 && abs(a.y - b.y) < 1e-4 && abs(a.z - b.z) < 1e-4
}
