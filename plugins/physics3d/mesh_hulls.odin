package physics3d

// The convex decompositions of a model, for MeshColliders a Rigidbody
// carries. A model lists them in its import settings (engine.Mesh_Hull_Set:
// which mesh, how many hulls, how concave), the editor computes each one
// after the import (editor/hull_jobs.odin) and saves it beside the model's
// artifact as the set's sub-asset file (engine.artifact_sub_path with the
// set id), and in the model's .meta, which is committed: a fresh clone or a
// reimport restores every set whose mesh and settings did not change from
// the meta, and computes only the rest (mesh_hulls_source_hash says what
// counts as a change). A MeshCollider names its set as
// PPtr{model guid, set id}, so the catalog export ships the file of each set
// a scene uses. A game only reads the files.

import "base:runtime"
import "core:bytes"
import "core:encoding/endian"
import "core:hash/xxhash"
import "core:os"
import "core:strings"
import "moonhug:packages/engine"

// Bumped when the file layout or the decomposition's fixed parameters
// change: it is part of each file's source hash, so older files stop
// matching and are computed again.
MESH_HULLS_VERSION :: 2

@(private = "file") _MAGIC :: u32(0x4843484D) // "MHCH"

Mesh_Hulls_State :: enum {
	Ready,
	// No file yet, and the editor is computing it or has it queued.
	Pending,
	// No file, and nothing computes one: the set is gone from the model,
	// its decomposition failed or was cancelled, or a game misses the file.
	Missing,
}

// Whether the editor is computing or has queued a set of this model.
// Installed by the editor, nil in a game.
mesh_hulls_pending: proc(guid: engine.Asset_GUID, set: engine.Local_ID) -> bool

// Loaded hull sets by file path, kept until any reimport or until their
// model is unloaded.
@(private = "file")
_Hull_Entry :: struct {
	guid:  engine.Asset_GUID, // the model
	set:   engine.Local_ID,
	hulls: [][][3]f32,
}

@(private = "file") _hull_sets: map[string]_Hull_Entry

// The hulls of a model's set, owned by the cache. Every .Missing result has
// been reported through [Artifact] (once per set until the model reimports),
// so a caller adds no message of its own.
mesh_hulls :: proc(guid: engine.Asset_GUID, set: engine.Local_ID) -> ([][][3]f32, Mesh_Hulls_State) {
	path, pok := mesh_hulls_path(guid, set)
	if !pok {
		engine.artifact_fail(guid, set, "the model has no imported artifact, so its convex decomposition has no file")
		return nil, .Missing
	}
	if e, cached := _hull_sets[path]; cached do return e.hulls, .Ready

	context.allocator = runtime.default_allocator()
	if _hull_sets == nil do _hull_sets = make(map[string]_Hull_Entry)
	// A set the editor is computing may have no file yet, which is no failure.
	if mesh_hulls_pending != nil && mesh_hulls_pending(guid, set) {
		if _, hulls, ok := mesh_hulls_read(path, context.allocator); ok {
			_hull_sets[strings.clone(path)] = {guid, set, hulls}
			_hull_set_added(guid, set, hulls)
			return hulls, .Ready
		}
		return nil, .Pending
	}
	// The editor makes the file after the import, the import never does: a
	// missing one is reported (once, see engine.artifact_file), not imported.
	data, data_ok := engine.artifact_read(guid, set, import_missing = false)
	if !data_ok do return nil, .Missing
	if _, hulls, ok := mesh_hulls_decode(data, context.allocator); ok {
		_hull_sets[strings.clone(path)] = {guid, set, hulls}
		_hull_set_added(guid, set, hulls)
		return hulls, .Ready
	}
	engine.artifact_fail(guid, set, "the file does not decode as convex hulls")
	return nil, .Missing
}

// A scene load loads the hull sets its mesh colliders name: a model's
// sub-asset, by its set id. The model's other sub-assets are the engine's and
// the animation plugin's to load.
@(asset_load={ext="glb,gltf"})
asset_load_hull_set :: proc(ref: engine.PPtr) {
	if ref.local_id == 0 do return
	for set in engine.mesh_hull_sets(ref.guid) {
		if set.id != ref.local_id do continue
		mesh_hulls(ref.guid, ref.local_id)
		return
	}
}

// The set's sub-asset file beside the model's artifact. Temp-allocated.
// ok=false when the model has no artifact.
mesh_hulls_path :: proc(guid: engine.Asset_GUID, set: engine.Local_ID) -> (string, bool) {
	artifact, ok := engine.asset_pipeline_artifact_path(guid)
	if !ok do return "", false
	return mesh_hulls_path_of(artifact, set), true
}

// The same, beside a given artifact path.
mesh_hulls_path_of :: proc(artifact: string, set: engine.Local_ID) -> string {
	return engine.artifact_sub_path(artifact, set, context.temp_allocator)
}

// What a set's hulls are computed from: the mesh (`mesh_hash`, which the
// editor takes from the model's file), the import scale, the set's part and
// settings (not its id) and MESH_HULLS_VERSION. A change to any of them
// computes the set again, and equal hashes mean equal hulls.
//
// The mesh as the file stores it, not the import's positions: the import
// bakes node transforms with float math whose last bits differ between
// platforms (the vendored cgltf is built by MSVC on Windows and by clang,
// which fuses multiply-adds, on Apple Silicon), so a hash of its positions
// never matched the .meta another platform wrote.
mesh_hulls_source_hash :: proc(mesh_hash: u64, scale: f32, set: engine.Mesh_Hull_Set) -> u64 {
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
		part              = i64(set.part),
		version           = MESH_HULLS_VERSION,
		max_hulls         = set.max_hulls,
		concavity         = set.concavity,
		remesh_resolution = set.remesh_resolution,
		scale             = scale,
	}
	return u64(xxhash.XXH3_64_default(([^]byte)(&inputs)[:size_of(inputs)]))
}

// Frees a hull list allocated on `allocator`.
mesh_hulls_free :: proc(hulls: [][][3]f32, allocator := context.allocator) {
	for h in hulls do delete(h, allocator)
	delete(hulls, allocator)
}

// Every cached set goes on any reimport: the reimported model has a new key,
// so its old file names no longer resolve, and the other models' sets reload
// cheaply.
@(asset_on_changed)
asset_on_changed_hull_sets :: proc(guid: engine.Asset_GUID, path: string, change: engine.Asset_Change) {
	if change != .Reimported do return
	context.allocator = runtime.default_allocator()
	for path, e in _hull_sets {
		delete(path)
		mesh_hulls_free(e.hulls)
	}
	clear(&_hull_sets)
	engine.asset_cache_cleared("hull set")
}

// Drops the hull sets of a model: its file left memory. A reference with a
// set id drops that set alone.
@(asset_unload={ext="glb,gltf"})
asset_unload_hull_set :: proc(ref: engine.PPtr) {
	context.allocator = runtime.default_allocator()
	gone := make([dynamic]string, context.temp_allocator)
	for path, e in _hull_sets {
		if e.guid != ref.guid do continue
		if ref.local_id != 0 && e.set != ref.local_id do continue
		append(&gone, path)
	}
	for path in gone {
		e := _hull_sets[path]
		delete_key(&_hull_sets, path)
		engine.asset_cache_removed("hull set", e.guid, part = i64(e.set))
		mesh_hulls_free(e.hulls)
		delete(path)
	}
}

// A set in the cache, in the asset manager's table under its model.
@(private = "file")
_hull_set_added :: proc(guid: engine.Asset_GUID, set: engine.Local_ID, hulls: [][][3]f32) {
	bytes := 0
	for h in hulls do bytes += len(h) * size_of([3]f32)
	engine.asset_cache_added("hull set", guid, bytes, part = i64(set))
}

// Layout, little endian: magic, version, the source hash (two u32, low
// first), hull count, then per hull its point count and the points as three
// f32 each. The editor keeps the same bytes in the model's .meta.
// Temp-allocated.
mesh_hulls_encode :: proc(source_hash: u64, hulls: [][][3]f32) -> []byte {
	buf: bytes.Buffer
	bytes.buffer_init_allocator(&buf, 0, 1024, context.temp_allocator)
	put :: proc(buf: ^bytes.Buffer, v: u32) {
		b: [4]byte
		endian.put_u32(b[:], .Little, v)
		bytes.buffer_write(buf, b[:])
	}
	put(&buf, _MAGIC)
	put(&buf, MESH_HULLS_VERSION)
	put(&buf, u32(source_hash))
	put(&buf, u32(source_hash >> 32))
	put(&buf, u32(len(hulls)))
	for h in hulls {
		put(&buf, u32(len(h)))
		for p in h do for c in p do put(&buf, transmute(u32)c)
	}
	return bytes.buffer_to_bytes(&buf)
}

// Writes encoded hulls to a file. False when it cannot be written.
mesh_hulls_write :: proc(path: string, data: []byte) -> bool {
	engine._ensure_artifact_dir(path)
	return os.write_entire_file(path, data) == nil
}

mesh_hulls_read :: proc(path: string, allocator := context.allocator) -> (source_hash: u64, hulls: [][][3]f32, ok: bool) {
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return 0, nil, false
	return mesh_hulls_decode(data, allocator)
}

// Encoded hulls back to their source hash and hulls, the hulls on
// `allocator`. ok=false for foreign or truncated bytes.
mesh_hulls_decode :: proc(data: []byte, allocator := context.allocator) -> (source_hash: u64, hulls: [][][3]f32, ok: bool) {
	source_hash = mesh_hulls_data_hash(data) or_return
	at := 16
	get :: proc(data: []byte, at: ^int) -> (u32, bool) {
		if at^ + 4 > len(data) do return 0, false
		v, _ := endian.get_u32(data[at^:], .Little)
		at^ += 4
		return v, true
	}
	count := get(data, &at) or_return
	if int(count) > len(data) / 4 do return 0, nil, false
	out := make([dynamic][][3]f32, 0, count, allocator)
	for _ in 0 ..< count {
		n, nok := get(data, &at)
		if !nok || at + int(n) * 12 > len(data) {
			mesh_hulls_free(out[:], allocator)
			return 0, nil, false
		}
		h := make([][3]f32, n, allocator)
		for &p in h do for &c in p {
			v, _ := get(data, &at)
			c = transmute(f32)v
		}
		append(&out, h)
	}
	return source_hash, out[:], true
}

// The source hash at the head of encoded hulls.
mesh_hulls_data_hash :: proc(data: []byte) -> (u64, bool) {
	if len(data) < 16 do return 0, false
	magic, _ := endian.get_u32(data[0:], .Little)
	version, _ := endian.get_u32(data[4:], .Little)
	if magic != _MAGIC || version != MESH_HULLS_VERSION do return 0, false
	lo, _ := endian.get_u32(data[8:], .Little)
	hi, _ := endian.get_u32(data[12:], .Little)
	return u64(lo) | u64(hi) << 32, true
}

// The source hash recorded in a hull file, without reading its hulls.
mesh_hulls_file_hash :: proc(path: string) -> (u64, bool) {
	f, err := os.open(path)
	if err != nil do return 0, false
	defer os.close(f)
	head: [16]byte
	n, rerr := os.read(f, head[:])
	if rerr != nil || n < 16 do return 0, false
	return mesh_hulls_data_hash(head[:])
}
