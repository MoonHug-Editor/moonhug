package physics3d_editor

// Hull files (packages/physics3d/mesh_hulls.odin) computed by CoACD
// (plugins/physics3d/external/CoACD, MIT) from a model's mesh.
//
// - A hull file is a `.glb` beside its model, one mesh per hull, committed
//   like any model. A game and a fresh clone read it as a model, so only
//   whoever computes hulls needs CoACD, which `mh setup --coacd` builds.
// - Its .meta keeps what it was computed from under HULL_META_KEY
//   (Hull_Source): the mesh, the CoACD settings and a hash of the mesh and
//   settings. The inspectors list a mesh's hull files from it, and a file
//   whose hash no longer matches its mesh is stale until it is recomputed.
// - CoACD runs as child processes, at most the Physics 3D settings'
//   Decompositions At Once at a time. The editor never waits for them: the
//   status bar shows each running job, its stage and a Cancel button
//   (editor/tasks). A recomputed file keeps its guid, so every collider that
//   names it takes the new hulls.

import "base:runtime"
import "core:bytes"
import "core:encoding/endian"
import "core:encoding/json"
import "core:encoding/uuid"
import "core:fmt"
import "core:hash/xxhash"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import "moonhug:packages/engine"
import "moonhug:editor/tasks"
import asset_pipeline "moonhug:editor/assets"
import assets "moonhug:libs/assets"
import "moonhug:libs/log"
import physics3d "moonhug:packages/physics3d"
import b3 "vendor:box3d"
import cgltf "vendor:cgltf"

COACD_EXE :: #directory + "/../external/bin/" + ODIN_OS_STRING + "-" + ("arm64" when ODIN_ARCH == .arm64 else "x86_64") + "/coacd" + (".exe" when ODIN_OS == .Windows else "")

// The tool a job runs: CoACD, or in tests of the job handling a stand-in
// that writes fixed hulls at once (tests/fake_coacd.sh), so the suite does
// not wait for real decompositions.
coacd_exe := COACD_EXE

// Names another tool for every job when set, read once at start. Scenarios
// set it to a missing path to see the editor without CoACD.
COACD_ENV :: "MH_COACD"

@(init, private = "file")
_coacd_from_env :: proc "contextless" () {
	context = runtime.default_context()
	if path := os.get_env(COACD_ENV, runtime.default_allocator()); path != "" do coacd_exe = path
}

// Whether the tool a job runs is there.
coacd_available :: proc() -> bool {
	return os.exists(coacd_exe)
}

// CoACD's random sampling seed. Fixed, so a mesh gives the same hulls on
// every machine.
@(private = "file") _SEED :: "0"

// Bumped when the fixed parameters of a decomposition or the hull file's
// layout change: it is part of the source hash, so older files read as stale.
HULL_FILE_VERSION :: 1

// The .meta key of a hull file's Hull_Source.
HULL_META_KEY :: "convex_hulls"

// CoACD's settings for one hull file.
Hull_Settings :: struct {
	// The most hulls the mesh is split into.
	max_hulls:         i32,
	// How far, as a fraction of the mesh's size, a hull may stray from the
	// surface before it is cut.
	concavity:         f32,
	// The grid a mesh that is not closed is rebuilt on, in cells along its
	// longest side.
	remesh_resolution: i32,
}

HULL_SETTINGS_DEFAULT :: Hull_Settings{max_hulls = 8, concavity = 0.05, remesh_resolution = 50}
HULL_REMESH_MIN :: 20
HULL_REMESH_MAX :: 100

// What a hull file was computed from.
Hull_Source :: struct {
	// The model and its part (0 is the whole model): the hulls are in its space.
	mesh:        engine.PPtr,
	settings:    Hull_Settings,
	// hull_source_hash of the mesh and settings when the file was computed.
	source_hash: u64,
}

Hull_Job_State :: enum {
	Queued,
	Running,
	Failed,
	Cancelled,
}

@(private = "file")
_Job :: struct {
	source:    Hull_Source,
	// The hull file the job writes, beside the model.
	target:    string,
	// The collider owner that asked, and its `hulls` then: it takes the new
	// file when its row draws next, if it still names the same.
	requester: engine.Transform_Handle,
	was:       engine.PPtr,
	name:      string,
	process:   os.Process,
	dir:       string,
	started:   time.Tick,
	stage:     string,
	log_read:  int,
	last_read: time.Tick,
}

// A job that failed or was cancelled, shown until a new job for its target.
@(private = "file")
_Outcome :: struct {
	mesh:   engine.PPtr,
	target: string,
	state:  Hull_Job_State,
	error:  string,
}

// A file a collider asked for, made: the collider takes it (hull_file_made).
@(private = "file")
_Made :: struct {
	requester: engine.Transform_Handle,
	mesh:      engine.PPtr,
	was:       engine.PPtr,
	file:      engine.Asset_GUID,
}

@(private = "file")
_jobs: struct {
	queue:    [dynamic]^_Job, // in order: the first starts next
	running:  [dynamic]^_Job,
	outcomes: [dynamic]_Outcome,
	made:     [dynamic]_Made,
}

@(provider_install)
_install_hull_jobs :: proc() {
	tasks.register(_task_source)
}

// --- Hull files and what they came from ----------------------------------------

// Every hull file's source, by its guid, read from the metas: all of them at
// the first lookup, then one model's when it changes, arrives or goes.
@(private = "file")
_index: struct {
	files: map[engine.Asset_GUID]Hull_Source,
	built: bool,
}

// The current hash of a mesh and settings, by both, until its model changes.
@(private = "file")
_Hash_Key :: struct {
	mesh:     engine.PPtr,
	settings: Hull_Settings,
}

@(private = "file")
_hashes: map[_Hash_Key]u64

// A model that changes updates its own entry and drops its meshes' hashes.
// Its .meta may have gained or lost a source: a hull file written, or a
// commit pulled.
@(asset_on_changed)
asset_on_changed_hull_files :: proc(guid: engine.Asset_GUID, path: string, change: engine.Asset_Change) {
	if !_is_model_path(path) do return
	context.allocator = runtime.default_allocator()
	gone := make([dynamic]_Hash_Key, context.temp_allocator)
	for key in _hashes do if key.mesh.guid == guid do append(&gone, key)
	for key in gone do delete_key(&_hashes, key)
	if !_index.built do return
	if change == .Removed {
		delete_key(&_index.files, guid)
		return
	}
	_index_update(guid, path)
}

@(private = "file")
_index_update :: proc(guid: engine.Asset_GUID, path: string) {
	context.allocator = runtime.default_allocator()
	if src, ok := _meta_source_read(path); ok {
		_index.files[guid] = src
	} else {
		delete_key(&_index.files, guid)
	}
}

@(private = "file")
_is_model_path :: proc(path: string) -> bool {
	ext := strings.to_lower(filepath.ext(path), context.temp_allocator)
	return ext == ".glb" || ext == ".gltf"
}

@(private = "file")
_index_ensure :: proc() {
	if _index.built do return
	context.allocator = runtime.default_allocator()
	clear(&_index.files)
	for path, guid in assets.asset_db.path_to_guid {
		if _is_model_path(path) do _index_update(engine.Asset_GUID(guid), path)
	}
	_index.built = true
}

// What a hull file was computed from. ok=false for a model that is no hull
// file the editor computed, such as a hand-made one.
hull_source :: proc(file: engine.Asset_GUID) -> (Hull_Source, bool) {
	_index_ensure()
	src, ok := _index.files[file]
	return src, ok
}

// The hull files computed from a mesh, ordered by path, temp-allocated.
hull_files_of :: proc(mesh: engine.PPtr) -> []engine.Asset_GUID {
	_index_ensure()
	out := make([dynamic]engine.Asset_GUID, context.temp_allocator)
	for file, src in _index.files do if src.mesh == mesh do append(&out, file)
	slice.sort_by(out[:], proc(a, b: engine.Asset_GUID) -> bool { return _path_of(a) < _path_of(b) })
	return out[:]
}

// The hull files computed from any mesh of a model, ordered by path,
// temp-allocated.
hull_files_of_model :: proc(model: engine.Asset_GUID) -> []engine.Asset_GUID {
	_index_ensure()
	out := make([dynamic]engine.Asset_GUID, context.temp_allocator)
	for file, src in _index.files do if src.mesh.guid == model do append(&out, file)
	slice.sort_by(out[:], proc(a, b: engine.Asset_GUID) -> bool { return _path_of(a) < _path_of(b) })
	return out[:]
}

@(private = "file")
_path_of :: proc(guid: engine.Asset_GUID) -> string {
	path, _ := engine.asset_db_get_path(uuid.Identifier(guid))
	return path
}

// The hash of a mesh as its model's file stores it and of the settings: equal
// hashes mean CoACD makes equal hulls. Cached until the model reimports.
// ok=false when the model cannot be read.
hull_source_hash :: proc(mesh: engine.PPtr, settings: Hull_Settings) -> (hash: u64, ok: bool) {
	key := _Hash_Key{mesh, settings}
	if h, cached := _hashes[key]; cached do return h, true
	source := engine.asset_db_get_path(uuid.Identifier(mesh.guid)) or_return
	got := engine.asset_pipeline_get_settings(source, context.temp_allocator) or_return
	if got.id != typeid_of(engine.MeshSettings) do return 0, false
	ms := cast(^engine.MeshSettings)got.data
	gltf := _gltf_load(source)
	if gltf == nil do return 0, false
	defer cgltf.free(gltf)
	mesh_hash := _mesh_hash(gltf, ms, mesh.local_id) or_return
	inputs := struct {
		mesh:              u64,
		part:              i64,
		version:           i32,
		max_hulls:         i32,
		concavity:         f32,
		remesh_resolution: i32,
		scale:             f32,
		pad:               i32, // zero, so no stray padding byte is hashed
	}{
		mesh              = mesh_hash,
		part              = i64(mesh.local_id),
		version           = HULL_FILE_VERSION,
		max_hulls         = settings.max_hulls,
		concavity         = settings.concavity,
		remesh_resolution = settings.remesh_resolution,
		scale             = ms.scale if ms.scale > 0 else 1,
	}
	h := u64(xxhash.XXH3_64_default(([^]byte)(&inputs)[:size_of(inputs)]))
	context.allocator = runtime.default_allocator()
	_hashes[key] = h
	return h, true
}

// Whether a hull file's mesh or the meaning of its settings changed since it
// was computed. ok=false when its model cannot be read.
hull_source_stale :: proc(src: Hull_Source) -> (stale: bool, ok: bool) {
	h := hull_source_hash(src.mesh, src.settings) or_return
	return h != src.source_hash, true
}

// A hull file's source in its .meta.
@(private = "file")
_meta_source_read :: proc(path: string) -> (src: Hull_Source, ok: bool) {
	v := asset_pipeline.asset_meta_value(path, HULL_META_KEY, context.temp_allocator) or_return
	obj := v.(json.Object) or_return
	mesh := obj["mesh"].(json.Object) or_return
	guid_text := mesh["guid"].(json.String) or_return
	id, uerr := uuid.read(string(guid_text))
	if uerr != nil do return {}, false
	src.mesh.guid = engine.Asset_GUID(id)
	src.mesh.local_id = engine.Local_ID(mesh["local_id"].(json.Integer) or_return)
	src.settings.max_hulls = i32(obj["max_hulls"].(json.Integer) or_return)
	#partial switch c in obj["concavity"] {
	case json.Float:   src.settings.concavity = f32(c)
	case json.Integer: src.settings.concavity = f32(c)
	case:              return {}, false
	}
	src.settings.remesh_resolution = i32(obj["remesh_resolution"].(json.Integer) or_return)
	hash_text := obj["source_hash"].(json.String) or_return
	h, hok := strconv.parse_u64_of_base(string(hash_text), 16)
	if !hok do return {}, false
	src.source_hash = h
	return src, true
}

// An asset's guid from its .meta, before the asset db has registered it.
@(private = "file")
_meta_guid :: proc(path: string) -> (guid: engine.Asset_GUID, ok: bool) {
	v := asset_pipeline.asset_meta_value(path, "guid", context.temp_allocator) or_return
	text := v.(json.String) or_return
	id, err := uuid.read(string(text))
	return engine.Asset_GUID(id), err == nil
}

@(private = "file")
_meta_source_write :: proc(path: string, src: Hull_Source) -> bool {
	context.allocator = context.temp_allocator
	mesh := make(json.Object)
	mesh["guid"] = json.String(uuid.to_string(uuid.Identifier(src.mesh.guid)))
	mesh["local_id"] = json.Integer(src.mesh.local_id)
	obj := make(json.Object)
	obj["mesh"] = mesh
	obj["max_hulls"] = json.Integer(src.settings.max_hulls)
	// Rounded through the text the field shows, so the file reads the same
	// on every platform.
	concavity, _ := strconv.parse_f64(fmt.tprintf("%.4f", src.settings.concavity))
	obj["concavity"] = json.Float(concavity)
	obj["remesh_resolution"] = json.Integer(src.settings.remesh_resolution)
	obj["source_hash"] = json.String(fmt.tprintf("%016x", src.source_hash))
	return asset_pipeline.asset_meta_set_value(path, HULL_META_KEY, obj)
}

// --- Jobs ------------------------------------------------------------------------

// Queues a decomposition of a mesh. `target` is the hull file to write: an
// existing one is recomputed in place and keeps its guid, "" writes a new
// file beside the model. A collider owner given as `requester` takes the new
// file once it is made (hull_file_made). False when the mesh's model cannot
// be read.
hull_compute :: proc(mesh: engine.PPtr, settings: Hull_Settings, target := "", requester := engine.Transform_Handle{}, was := engine.PPtr{}) -> bool {
	context.allocator = runtime.default_allocator()
	source_path, sok := engine.asset_db_get_path(uuid.Identifier(mesh.guid))
	if !sok do return false
	h, hok := hull_source_hash(mesh, settings)
	if !hok do return false
	path := target if target != "" else _new_target(source_path, mesh)
	_job_cancel_target(path, record = false)
	_outcome_clear(path)
	j := new(_Job)
	j^ = {
		source    = {mesh = mesh, settings = settings, source_hash = h},
		target    = strings.clone(path),
		requester = requester,
		was       = was,
		name      = strings.clone(filepath.base(path)),
	}
	append(&_jobs.queue, j)
	return true
}

// A free name beside the model: `<model>_hulls.glb`, with the part's name for
// a part and a number when taken.
@(private = "file")
_new_target :: proc(source_path: string, mesh: engine.PPtr) -> string {
	dir := filepath.dir(source_path)
	stem := filepath.stem(source_path)
	if mesh.local_id != 0 {
		for p in engine.mesh_parts(mesh.guid) do if p.id == mesh.local_id {
			stem = fmt.tprintf("%s_%s", stem, _file_safe(p.name))
		}
	}
	for n := 1; ; n += 1 {
		name := fmt.tprintf("%s_hulls.glb", stem) if n == 1 else fmt.tprintf("%s_hulls_%d.glb", stem, n)
		path, _ := filepath.join({dir, name}, context.temp_allocator)
		if os.exists(path) do continue
		queued := false
		for j in _jobs.queue do if j.target == path do queued = true
		for j in _jobs.running do if j.target == path do queued = true
		if !queued do return path
	}
}

@(private = "file")
_file_safe :: proc(name: string) -> string {
	out := strings.builder_make(context.temp_allocator)
	for r in name {
		ok := (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') || (r >= '0' && r <= '9') || r == '_' || r == '-'
		strings.write_rune(&out, r if ok else '_')
	}
	return strings.to_string(out)
}

// The job writing a hull file, or its last failure. ok=false when there is
// neither. `detail` is temp-allocated.
hull_job_of_target :: proc(target: string) -> (state: Hull_Job_State, detail: string, ok: bool) {
	for r in _jobs.running do if r.target == target do return .Running, _running_detail(r), true
	for j, i in _jobs.queue do if j.target == target do return .Queued, fmt.tprintf("queued, %d ahead", i), true
	for o in _jobs.outcomes do if o.target == target do return o.state, o.error if o.state == .Failed else "cancelled", true
	return {}, "", false
}

// The jobs and failures for a mesh, one line each with its target file,
// temp-allocated.
Hull_Job_Line :: struct {
	target: string,
	state:  Hull_Job_State,
	detail: string,
}

hull_jobs_of :: proc(mesh: engine.PPtr) -> []Hull_Job_Line {
	out := make([dynamic]Hull_Job_Line, context.temp_allocator)
	for r in _jobs.running do if r.source.mesh == mesh do append(&out, Hull_Job_Line{r.target, .Running, _running_detail(r)})
	for j, i in _jobs.queue do if j.source.mesh == mesh do append(&out, Hull_Job_Line{j.target, .Queued, fmt.tprintf("queued, %d ahead", i)})
	for o in _jobs.outcomes do if o.mesh == mesh do append(&out, Hull_Job_Line{o.target, o.state, o.error if o.state == .Failed else "cancelled"})
	return out[:]
}

// Cancels the job writing a hull file.
hull_job_cancel :: proc(target: string) {
	_job_cancel_target(target, record = true)
}

// Forgets a failed or cancelled job's outcome.
hull_job_dismiss :: proc(target: string) {
	_outcome_clear(target)
}

// The hull file made for a collider owner that asked for one from `mesh`
// while its `hulls` named `was`, once: the caller points the collider at it.
hull_file_made :: proc(requester: engine.Transform_Handle, mesh: engine.PPtr, was: engine.PPtr) -> (engine.Asset_GUID, bool) {
	for m, i in _jobs.made do if m.requester == requester && m.mesh == mesh {
		ordered_remove(&_jobs.made, i)
		if m.was != was do return {}, false
		return m.file, true
	}
	return {}, false
}

// Blocks until no job is queued or running. For tests and tools: the editor
// polls from its status bar instead.
hull_jobs_wait :: proc() {
	for len(_jobs.running) > 0 || len(_jobs.queue) > 0 {
		_poll()
		time.sleep(10 * time.Millisecond)
	}
}

// Kills the running jobs when the editor quits.
@(phase={key=engine.Phase.EditorShutdown, mode=Editor})
hull_jobs_shutdown :: proc() {
	for len(_jobs.running) > 0 do _job_cancel_running(len(_jobs.running) - 1, record = false)
}

// Back to an editor that has seen no hull file: the running jobs are killed,
// and the queue, the outcomes and the caches go. Tests call it between
// tests.
hull_jobs_reset :: proc() {
	context.allocator = runtime.default_allocator()
	hull_jobs_shutdown()
	for j in _jobs.queue do _job_free(j)
	clear(&_jobs.queue)
	for o in _jobs.outcomes {
		delete(o.target)
		delete(o.error)
	}
	clear(&_jobs.outcomes)
	clear(&_jobs.made)
	clear(&_index.files)
	_index.built = false
	clear(&_hashes)
}

@(private = "file")
_job_free :: proc(j: ^_Job) {
	context.allocator = runtime.default_allocator()
	if j.dir != "" do _remove_dir(j.dir)
	delete(j.dir)
	delete(j.target)
	delete(j.name)
	delete(j.stage)
	free(j)
}

@(private = "file")
_job_cancel_target :: proc(target: string, record: bool) {
	for r, i in _jobs.running do if r.target == target {
		_job_cancel_running(i, record)
		return
	}
	for j, i in _jobs.queue do if j.target == target {
		if record do _outcome_set(j, .Cancelled, "")
		ordered_remove(&_jobs.queue, i)
		_job_free(j)
		return
	}
}

@(private = "file")
_job_cancel_running :: proc(i: int, record: bool) {
	j := _jobs.running[i]
	ordered_remove(&_jobs.running, i)
	_ = os.process_kill(j.process)
	_, _ = os.process_wait(j.process)
	if record {
		_outcome_set(j, .Cancelled, "")
		log.infof("[Physics3D] the convex decomposition into %s is cancelled", j.name)
	}
	_job_free(j)
}

@(private = "file")
_outcome_set :: proc(j: ^_Job, state: Hull_Job_State, error: string) {
	context.allocator = runtime.default_allocator()
	_outcome_clear(j.target)
	append(&_jobs.outcomes, _Outcome{mesh = j.source.mesh, target = strings.clone(j.target), state = state, error = strings.clone(error)})
}

@(private = "file")
_outcome_clear :: proc(target: string) {
	context.allocator = runtime.default_allocator()
	for o, i in _jobs.outcomes do if o.target == target {
		delete(o.target)
		delete(o.error)
		ordered_remove(&_jobs.outcomes, i)
		return
	}
}

// Takes in the finished jobs, reads the running ones' stages and starts
// queued ones up to the settings' limit. Called every frame from the status
// bar.
@(private = "file")
_poll :: proc() {
	context.allocator = runtime.default_allocator()
	for i := len(_jobs.running) - 1; i >= 0; i -= 1 {
		j := _jobs.running[i]
		state, werr := os.process_wait(j.process, 0)
		if werr == nil && state.exited {
			ordered_remove(&_jobs.running, i)
			_job_finish(j, state.exit_code)
			_job_free(j)
		} else {
			_read_stage(j)
		}
	}
	limit := physics3d.decompositions_at_once()
	for len(_jobs.running) < limit && len(_jobs.queue) > 0 {
		j := _jobs.queue[0]
		ordered_remove(&_jobs.queue, 0)
		if _job_start(j) {
			append(&_jobs.running, j)
		} else {
			_job_free(j)
		}
	}
}

// Writes the mesh as OBJ into a work folder in the library and starts CoACD
// on it. False, with an outcome recorded, when it cannot start.
@(private = "file")
_job_start :: proc(j: ^_Job) -> bool {
	context.allocator = runtime.default_allocator()
	geom, ok := engine.mesh_geometry_of(j.source.mesh)
	if !ok {
		_outcome_set(j, .Failed, "the mesh cannot be loaded")
		return false
	}
	if !coacd_available() {
		_outcome_set(j, .Failed, "CoACD is not built, run mh setup --coacd")
		log.errorf("[Physics3D] the convex decomposition needs CoACD, which mh setup --coacd builds: %s is missing", coacd_exe)
		return false
	}

	// One folder per target: two models of one name in two folders get two.
	j.dir = fmt.aprintf("%s/hull_jobs/%s_%016x", engine.library_dir(), filepath.stem(j.name), xxhash.XXH3_64_default(transmute([]byte)j.target))
	_remove_dir(j.dir)
	engine._ensure_artifact_dir(strings.concatenate({j.dir, "/in.obj"}, context.temp_allocator))
	obj := strings.builder_make(context.temp_allocator)
	for p in geom.positions do fmt.sbprintf(&obj, "v %v %v %v\n", p.x, p.y, p.z)
	for t := 0; t + 2 < len(geom.indices); t += 3 {
		fmt.sbprintf(&obj, "f %d %d %d\n", geom.indices[t] + 1, geom.indices[t + 1] + 1, geom.indices[t + 2] + 1)
	}
	in_path := strings.concatenate({j.dir, "/in.obj"}, context.temp_allocator)
	if os.write_entire_file(in_path, transmute([]byte)strings.to_string(obj)) != nil {
		_outcome_set(j, .Failed, "cannot write the mesh for CoACD")
		return false
	}
	// Inheritable: CoACD writes its stdout and stderr to this handle. Windows
	// gives a child only inheritable handles, and without it CoACD's log stays
	// empty and the status bar shows no stage.
	log_file, lerr := os.open(strings.concatenate({j.dir, "/log.txt"}, context.temp_allocator), {.Write, .Create, .Trunc, .Inheritable})
	if lerr != nil {
		_outcome_set(j, .Failed, "cannot write CoACD's log")
		return false
	}
	defer os.close(log_file)
	exe, _ := filepath.abs(coacd_exe, context.temp_allocator)
	command := make([dynamic]string, context.temp_allocator)
	if strings.has_suffix(coacd_exe, ".ps1") {
		append(&command, "powershell.exe", "-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", exe)
	} else {
		append(&command, exe)
	}
	s := j.source.settings
	append(&command,
		"-i", "in.obj",
		"-o", "out.obj",
		"-ro", "remesh.obj",
		"-c", fmt.tprintf("%d", s.max_hulls),
		"-t", fmt.tprintf("%v", s.concavity),
		"-pr", fmt.tprintf("%d", s.remesh_resolution),
		"-d", "--max-ch-vertex", fmt.tprintf("%d", physics3d.HULL_MAX_VERTICES),
		"--seed", _SEED,
	)
	p, serr := os.process_start({
		command     = command[:],
		working_dir = j.dir,
		stdout      = log_file,
		stderr      = log_file,
	})
	if serr != nil {
		_outcome_set(j, .Failed, fmt.tprintf("cannot start CoACD: %v", serr))
		return false
	}
	j.process = p
	j.started = time.tick_now()
	j.stage = strings.clone("starting")
	log.infof("[Physics3D] decomposing into %s, at most %d hulls", j.name, s.max_hulls)
	return true
}

// Writes a finished job's hull file and its source, or records why it
// failed. A new file is registered by the next frame's refresh.
@(private = "file")
_job_finish :: proc(j: ^_Job, exit_code: int) {
	elapsed := time.tick_since(j.started)
	if exit_code != 0 {
		_outcome_set(j, .Failed, fmt.tprintf("CoACD exited with %d, see %s/log.txt", exit_code, j.dir))
		log.errorf("[Physics3D] the convex decomposition into %s failed: CoACD exited with %d", j.name, exit_code)
		// The log stays for reading.
		delete(j.dir)
		j.dir = ""
		return
	}
	points, ok := _read_obj_hulls(strings.concatenate({j.dir, "/out.obj"}, context.temp_allocator))
	if !ok || len(points) == 0 {
		_outcome_set(j, .Failed, "CoACD wrote no hulls")
		log.errorf("[Physics3D] the convex decomposition into %s wrote no hulls", j.name)
		return
	}
	data, count := hull_glb_encode(points)
	if count == 0 {
		_outcome_set(j, .Failed, "box3d built no hull from CoACD's output")
		return
	}
	is_new := !os.exists(j.target)
	if os.write_entire_file(j.target, data) != nil {
		_outcome_set(j, .Failed, "cannot write the hull file")
		log.errorf("[Physics3D] cannot write %s", j.target)
		return
	}
	asset_pipeline.asset_pipeline_ensure_import_meta(j.target)
	if !_meta_source_write(j.target, j.source) {
		_outcome_set(j, .Failed, "cannot write the hull file's .meta")
		return
	}
	// The refresh registers a new file and reimports a changed one. A new
	// one also imports then, so its meshes are listed at once.
	asset_pipeline.asset_db_refresh_later()
	if is_new do asset_pipeline.asset_pipeline_reimport_later(j.target)
	file, fok := _meta_guid(j.target)
	if !fok {
		_outcome_set(j, .Failed, "the hull file's .meta has no guid")
		return
	}
	if _index.built {
		context.allocator = runtime.default_allocator()
		_index.files[file] = j.source
	}
	if j.requester != {} {
		context.allocator = runtime.default_allocator()
		append(&_jobs.made, _Made{requester = j.requester, mesh = j.source.mesh, was = j.was, file = file})
	}
	if count < len(points) do log.warningf("[Physics3D] %s: %d of %d hulls are flat and left out", j.name, len(points) - count, len(points))
	log.infof("[Physics3D] %s has %d hulls, computed in %.0f s", j.name, count, time.duration_seconds(elapsed))
}

// The vertices of each "o" block of CoACD's OBJ output, temp-allocated.
@(private = "file")
_read_obj_hulls :: proc(path: string) -> ([][][3]f32, bool) {
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return nil, false
	out := make([dynamic][][3]f32, context.temp_allocator)
	cur: [dynamic][3]f32
	text := string(data)
	for line in strings.split_lines_iterator(&text) {
		if strings.has_prefix(line, "o ") {
			if cur != nil do append(&out, cur[:])
			cur = make([dynamic][3]f32, context.temp_allocator)
		} else if strings.has_prefix(line, "v ") {
			if cur == nil do cur = make([dynamic][3]f32, context.temp_allocator)
			fields := strings.fields(line[2:], context.temp_allocator)
			if len(fields) < 3 do return nil, false
			p: [3]f32
			for k in 0 ..< 3 {
				v, vok := strconv.parse_f32(fields[k])
				if !vok do return nil, false
				p[k] = v
			}
			append(&cur, p)
		}
	}
	if cur != nil do append(&out, cur[:])
	return out[:], true
}

// --- The hull file -------------------------------------------------------------

// A glTF binary with one mesh and node per hull: the hull box3d builds from
// the points (HULL_MAX_VERTICES at most), each face its own flat polygon, so
// the file shows exactly what collides. Temp-allocated. `count` is the hulls
// written: a flat hull builds no hull and is left out.
hull_glb_encode :: proc(hulls: [][][3]f32) -> (data: []byte, count: int) {
	bin: bytes.Buffer
	bytes.buffer_init_allocator(&bin, 0, 4096, context.temp_allocator)
	js := strings.builder_make(context.temp_allocator)
	nodes := strings.builder_make(context.temp_allocator)
	meshes := strings.builder_make(context.temp_allocator)
	views := strings.builder_make(context.temp_allocator)
	accessors := strings.builder_make(context.temp_allocator)
	view_count := 0

	put_view :: proc(bin: ^bytes.Buffer, views: ^strings.Builder, view_count: ^int, raw: []byte, target: int) -> int {
		offset := bytes.buffer_length(bin)
		bytes.buffer_write(bin, raw)
		if view_count^ > 0 do strings.write_string(views, ",")
		fmt.sbprintf(views, `{{"buffer":0,"byteOffset":%d,"byteLength":%d,"target":%d}}`, offset, len(raw), target)
		view_count^ += 1
		return view_count^ - 1
	}

	for points in hulls {
		hull := b3.CreateHull(raw_data(points), i32(len(points)), physics3d.HULL_MAX_VERTICES)
		if hull == nil do continue
		defer b3.DestroyHull(hull)
		base := uintptr(hull)
		verts := ([^][3]f32)(base + uintptr(hull.pointOffset))
		edges := ([^]b3.HullHalfEdge)(base + uintptr(hull.edgeOffset))
		faces := ([^]b3.HullFace)(base + uintptr(hull.faceOffset))
		planes := ([^]b3.Plane)(base + uintptr(hull.planeOffset))
		positions := make([dynamic][3]f32, context.temp_allocator)
		normals := make([dynamic][3]f32, context.temp_allocator)
		indices := make([dynamic]u32, context.temp_allocator)
		for f in 0 ..< int(hull.faceCount) {
			first := u32(len(positions))
			e := int(faces[f].edge)
			for {
				append(&positions, verts[edges[e].origin])
				append(&normals, planes[f].normal)
				e = int(edges[e].next)
				if e == int(faces[f].edge) do break
			}
			for k := first + 1; k + 1 < u32(len(positions)); k += 1 do append(&indices, first, k, k + 1)
		}
		lo, hi := positions[0], positions[0]
		for p in positions do lo, hi = {min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z)}, {max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z)}

		pv := put_view(&bin, &views, &view_count, slice.to_bytes(positions[:]), 34962)
		nv := put_view(&bin, &views, &view_count, slice.to_bytes(normals[:]), 34962)
		iv := put_view(&bin, &views, &view_count, slice.to_bytes(indices[:]), 34963)
		a := count * 3
		if count > 0 do strings.write_string(&accessors, ",")
		fmt.sbprintf(&accessors, `{{"bufferView":%d,"componentType":5126,"count":%d,"type":"VEC3","min":[%v,%v,%v],"max":[%v,%v,%v]}}`, pv, len(positions), lo.x, lo.y, lo.z, hi.x, hi.y, hi.z)
		fmt.sbprintf(&accessors, `,{{"bufferView":%d,"componentType":5126,"count":%d,"type":"VEC3"}}`, nv, len(normals))
		fmt.sbprintf(&accessors, `,{{"bufferView":%d,"componentType":5125,"count":%d,"type":"SCALAR"}}`, iv, len(indices))
		if count > 0 {
			strings.write_string(&nodes, ",")
			strings.write_string(&meshes, ",")
		}
		fmt.sbprintf(&nodes, `{{"mesh":%d,"name":"hull_%d"}}`, count, count)
		fmt.sbprintf(&meshes, `{{"name":"hull_%d","primitives":[{{"attributes":{{"POSITION":%d,"NORMAL":%d}},"indices":%d}}]}}`, count, a, a + 1, a + 2)
		count += 1
	}
	if count == 0 do return nil, 0

	scene_nodes := strings.builder_make(context.temp_allocator)
	for i in 0 ..< count do fmt.sbprintf(&scene_nodes, "%s%d", "," if i > 0 else "", i)
	fmt.sbprintf(&js, `{{"asset":{{"version":"2.0","generator":"MoonHug convex hulls"}},"scene":0,"scenes":[{{"nodes":[%s]}}],"nodes":[%s],"meshes":[%s],"buffers":[{{"byteLength":%d}}],"bufferViews":[%s],"accessors":[%s]}}`,
		strings.to_string(scene_nodes), strings.to_string(nodes), strings.to_string(meshes), bytes.buffer_length(&bin), strings.to_string(views), strings.to_string(accessors))
	for strings.builder_len(js) % 4 != 0 do strings.write_byte(&js, ' ')
	for bytes.buffer_length(&bin) % 4 != 0 do bytes.buffer_write_byte(&bin, 0)

	json_len := strings.builder_len(js)
	bin_len := bytes.buffer_length(&bin)
	out: bytes.Buffer
	bytes.buffer_init_allocator(&out, 0, 12 + 8 + json_len + 8 + bin_len, context.temp_allocator)
	put :: proc(buf: ^bytes.Buffer, v: u32) {
		b: [4]byte
		endian.put_u32(b[:], .Little, v)
		bytes.buffer_write(buf, b[:])
	}
	put(&out, 0x46546C67) // "glTF"
	put(&out, 2)
	put(&out, u32(12 + 8 + json_len + 8 + bin_len))
	put(&out, u32(json_len))
	put(&out, 0x4E4F534A) // "JSON"
	bytes.buffer_write_string(&out, strings.to_string(js))
	put(&out, u32(bin_len))
	put(&out, 0x004E4942) // "BIN"
	bytes.buffer_write(&out, bytes.buffer_to_bytes(&bin))
	return bytes.buffer_to_bytes(&out), count
}

// --- The mesh a file is computed from --------------------------------------------

// The model's glTF with its buffers loaded, for _mesh_hash. nil when it
// cannot be read. Free with cgltf.free.
@(private = "file")
_gltf_load :: proc(source: string) -> ^cgltf.data {
	opts := cgltf.options{}
	path := strings.clone_to_cstring(source, context.temp_allocator)
	data, res := cgltf.parse_file(opts, path)
	if res != .success do return nil
	if cgltf.load_buffers(opts, data, path) != .success {
		cgltf.free(data)
		return nil
	}
	return data
}

// A node's transform as the file stores it.
@(private = "file")
_Node_Transform :: struct {
	has_translation, has_rotation, has_scale, has_matrix: b32,
	translation: [3]f32,
	rotation:    [4]f32,
	scale:       [3]f32,
	matrix_:     [16]f32,
}

// A hash of a part's mesh as the model's file stores it: the positions and
// indices of its triangle primitives, and for part 0 (the whole model, every
// mesh node baked through its world transform) the transform of each mesh
// node and its parents. These are the file's values, read without float math,
// so every platform hashes the same numbers: the import bakes node transforms
// with float math whose last bits differ between platforms (the vendored
// cgltf is built by MSVC on Windows and by clang, which fuses multiply-adds,
// on Apple Silicon). Nothing else in the file counts: a material or a name
// changing keeps the hulls.
@(private = "file")
_mesh_hash :: proc(data: ^cgltf.data, ms: ^engine.MeshSettings, part: engine.Local_ID) -> (u64, bool) {
	state, _ := xxhash.XXH3_create_state(context.temp_allocator)
	if part == 0 {
		for &node in data.nodes {
			if node.mesh == nil do continue
			depth: u32
			for n := &node; n != nil; n = n.parent {
				t := _Node_Transform{n.has_translation, n.has_rotation, n.has_scale, n.has_matrix, n.translation, n.rotation, n.scale, n.matrix_}
				_hash_value(state, &t)
				depth += 1
			}
			_hash_value(state, &depth)
			_hash_mesh(state, node.mesh)
		}
		return u64(xxhash.XXH3_64_digest(state)), true
	}
	// Part i is glTF mesh i (engine.MeshSettings.parts).
	for p, mi in ms.parts {
		if p.id != part || mi >= len(data.meshes) do continue
		_hash_mesh(state, &data.meshes[mi])
		return u64(xxhash.XXH3_64_digest(state)), true
	}
	return 0, false
}

// The positions and indices of a mesh's triangle primitives, the ones the
// import reads (importer_mesh.odin, _mesh_append_mesh). accessor_read_float
// copies float components and converts a normalized integer with one
// division, which rounds the same on every platform.
@(private = "file")
_hash_mesh :: proc(state: ^xxhash.XXH3_state, mesh: ^cgltf.mesh) {
	positions := make([dynamic][3]f32, context.temp_allocator)
	indices := make([dynamic]u32, context.temp_allocator)
	for &prim in mesh.primitives {
		if prim.type != .triangles do continue
		pos: ^cgltf.accessor
		for &attr in prim.attributes do if attr.type == .position && pos == nil do pos = attr.data
		if pos == nil do continue
		clear(&positions)
		clear(&indices)
		for i in 0 ..< pos.count {
			p: [3]f32
			_ = cgltf.accessor_read_float(pos, i, &p[0], 3)
			append(&positions, p)
		}
		if prim.indices != nil {
			for i in 0 ..< prim.indices.count do append(&indices, u32(cgltf.accessor_read_index(prim.indices, i)))
		}
		counts := [2]u64{u64(len(positions)), u64(len(indices))}
		_hash_value(state, &counts)
		xxhash.XXH3_64_update(state, slice.to_bytes(positions[:]))
		xxhash.XXH3_64_update(state, slice.to_bytes(indices[:]))
	}
}

@(private = "file")
_hash_value :: proc(state: ^xxhash.XXH3_state, v: ^$T) {
	xxhash.XXH3_64_update(state, ([^]byte)(v)[:size_of(T)])
}

// --- Progress --------------------------------------------------------------------

// The running job's stage from the new lines of CoACD's log, read four
// times a second. CoACD knows no total, so this is a stage, not a fraction.
@(private = "file")
_read_stage :: proc(j: ^_Job) {
	now := time.tick_now()
	if time.tick_diff(j.last_read, now) < 250 * time.Millisecond do return
	j.last_read = now
	data, err := os.read_entire_file(strings.concatenate({j.dir, "/log.txt"}, context.temp_allocator), context.temp_allocator)
	if err != nil || len(data) <= j.log_read do return
	text := string(data[j.log_read:])
	// Whole lines only: the last one may still be written.
	last_nl := strings.last_index_byte(text, '\n')
	if last_nl < 0 do return
	j.log_read += last_nl + 1
	text = text[:last_nl]
	stage := ""
	for line in strings.split_lines_iterator(&text) {
		if strings.contains(line, "Manifold Check") {
			stage = "checking the mesh"
		} else if strings.contains(line, " - Preprocess") {
			stage = "remeshing"
		} else if i := strings.index(line, "iter "); i >= 0 && strings.contains(line, "waiting pool") {
			parts := strings.fields(line[i:], context.temp_allocator)
			// "iter N ---- waiting pool: K"
			if len(parts) >= 6 do stage = fmt.tprintf("cutting, round %s, %s pieces open", parts[1], parts[5])
		} else if strings.contains(line, "Merge Convex Hulls") {
			stage = "merging"
		} else if strings.contains(line, "Simplify Convex Hulls") {
			stage = "simplifying"
		}
	}
	if stage != "" {
		context.allocator = runtime.default_allocator()
		delete(j.stage)
		j.stage = strings.clone(stage)
	}
}

@(private = "file")
_running_detail :: proc(j: ^_Job) -> string {
	return fmt.tprintf("%s, %.0f s", j.stage, time.duration_seconds(time.tick_since(j.started)))
}

// The status bar's lines: polls the jobs, then one line per running job,
// whose Cancel cancels that job.
@(private = "file")
_task_source :: proc() -> []tasks.Status {
	_poll()
	if len(_jobs.running) == 0 do return nil
	out := make([]tasks.Status, len(_jobs.running), context.temp_allocator)
	for j, i in _jobs.running {
		detail := fmt.tprintf("%s, %d hulls, %s", j.name, j.source.settings.max_hulls, _running_detail(j))
		if i == 0 && len(_jobs.queue) > 0 do detail = fmt.tprintf("%s (%d queued)", detail, len(_jobs.queue))
		out[i] = {
			title    = "Convex decomposition",
			detail   = detail,
			fraction = -1,
			cancel   = proc(data: rawptr) {
				for r, k in _jobs.running do if rawptr(r) == data {
					_job_cancel_running(k, record = true)
					return
				}
			},
			data     = j,
		}
	}
	return out
}

@(private = "file")
_remove_dir :: proc(dir: string) {
	handle, err := os.open(dir)
	if err != nil do return
	files, _ := os.read_dir(handle, -1, context.temp_allocator)
	os.close(handle)
	for f in files {
		path, _ := filepath.join({dir, f.name}, context.temp_allocator)
		os.remove(path)
	}
	os.remove(dir)
}
