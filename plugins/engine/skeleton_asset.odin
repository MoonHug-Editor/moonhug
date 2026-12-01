package engine

// A model's skeleton: the bones of a skinned model, a sub-asset of the model.
//
// The mesh importer writes it beside the model's parts and clips
// (artifact_sub_path with MeshSettings.skeleton), and a Skeleton component
// names it as PPtr{model guid, skeleton id}. Every instance of the model
// reads the one list, and a reimport gives all of them the new bones.
//
// The file is the bones in list order, a parent before its children:
//   header, then a Skeleton_Bone_Record per bone, then the names, each ended
//   by a zero byte.
// It holds no mesh data and loads with no GPU device.

import "base:runtime"
import "core:mem"
import "core:strings"

SKELETON_ARTIFACT_MAGIC :: "MHSK"
SKELETON_ARTIFACT_VERSION :: 1

Skeleton_Artifact_Header :: struct {
	magic:      [4]u8,
	version:    u32,
	bone_count: u32,
	name_bytes: u32,
}

Skeleton_Bone_Record :: struct {
	parent:   i32,
	position: [3]f32,
	rotation: [4]f32,
	scale:    [3]f32,
}

// A bone list and the place of each name in it. The first bone of a name
// answers for it. `serial` is a number no other list has had, so a holder
// can tell a list read again from the one it knew.
Skeleton_Data :: struct {
	bones:   []Skeleton_Bone,
	by_name: map[string]i32,
	serial:  u64,
}

@(private = "file") _skeleton_assets: map[PPtr]^Skeleton_Data
@(private = "file") _skeleton_serial: u64

// Counts the changes of the cache below: a Skeleton component looks its
// asset up again when the number is not the one it saw.
_skeleton_epoch: u32 = 1

// Fills `by_name` from `bones` and gives the list its serial.
skeleton_data_index :: proc(d: ^Skeleton_Data) {
	if d.by_name == nil do d.by_name = make(map[string]i32)
	clear(&d.by_name)
	#reverse for b, i in d.bones do d.by_name[b.name] = i32(i)
	_skeleton_serial += 1
	d.serial = _skeleton_serial
}

// Frees a list's bones and names, on the allocator in context.
skeleton_data_destroy :: proc(d: ^Skeleton_Data) {
	for b in d.bones do delete(b.name)
	delete(d.bones)
	delete(d.by_name)
	d^ = {}
}

// The file's bytes for a bone list, on `allocator`.
skeleton_artifact_bytes :: proc(bones: []Skeleton_Bone, allocator := context.temp_allocator) -> []u8 {
	name_bytes := 0
	for b in bones do name_bytes += len(b.name) + 1
	header := Skeleton_Artifact_Header{version = SKELETON_ARTIFACT_VERSION, bone_count = u32(len(bones)), name_bytes = u32(name_bytes)}
	copy(header.magic[:], SKELETON_ARTIFACT_MAGIC)
	blob := make([dynamic]u8, 0, size_of(header) + len(bones) * size_of(Skeleton_Bone_Record) + name_bytes, allocator)
	append(&blob, ..mem.ptr_to_bytes(&header))
	for b in bones {
		rec := Skeleton_Bone_Record{b.parent, b.position, b.rotation, b.scale}
		append(&blob, ..mem.ptr_to_bytes(&rec))
	}
	for b in bones {
		append(&blob, ..transmute([]u8)b.name)
		append(&blob, 0)
	}
	return blob[:]
}

// Reads a file's bytes into `out`, on the allocator in context. False for
// bytes that are not a skeleton, or one whose bones are out of order.
skeleton_artifact_parse :: proc(data: []byte, out: ^Skeleton_Data) -> bool {
	if len(data) < size_of(Skeleton_Artifact_Header) do return false
	header := (cast(^Skeleton_Artifact_Header)raw_data(data))^
	if string(header.magic[:]) != SKELETON_ARTIFACT_MAGIC || header.version != SKELETON_ARTIFACT_VERSION do return false
	count := int(header.bone_count)
	records_at := size_of(Skeleton_Artifact_Header)
	names_at := records_at + count * size_of(Skeleton_Bone_Record)
	if len(data) != names_at + int(header.name_bytes) do return false
	names := data[names_at:]
	// Checked before anything is allocated: one name per bone, and a parent
	// before its children.
	ends := 0
	for c in names do if c == 0 do ends += 1
	if ends != count do return false
	for i in 0 ..< count {
		rec: Skeleton_Bone_Record
		mem.copy(&rec, &data[records_at + i * size_of(Skeleton_Bone_Record)], size_of(Skeleton_Bone_Record))
		if rec.parent >= i32(i) || rec.parent < -1 do return false
	}
	out.bones = make([]Skeleton_Bone, count)
	at := 0
	for i in 0 ..< count {
		rec: Skeleton_Bone_Record
		mem.copy(&rec, &data[records_at + i * size_of(Skeleton_Bone_Record)], size_of(Skeleton_Bone_Record))
		end := at
		for names[end] != 0 do end += 1
		out.bones[i] = {name = strings.clone(string(names[at:end])), parent = rec.parent, position = rec.position, rotation = rec.rotation, scale = rec.scale}
		at = end + 1
	}
	skeleton_data_index(out)
	return true
}

// The bones a reference names, read once and kept until the model reimports.
// Nil for no reference and for a file that is missing or does not load,
// which the artifact reader reports once.
skeleton_asset :: proc(ref: PPtr) -> ^Skeleton_Data {
	if ref.guid == {} || ref.local_id == 0 do return nil
	if d, ok := _skeleton_assets[ref]; ok do return d
	// A cache across frames: never the caller's allocator.
	context.allocator = runtime.default_allocator()
	if _skeleton_assets == nil do _skeleton_assets = make(map[PPtr]^Skeleton_Data)
	d := new(Skeleton_Data)
	if !artifact_load(ref.guid, ref.local_id, "skeleton", d, skeleton_artifact_parse) {
		free(d)
		d = nil
	}
	// A failed read is kept too, so it is not tried again every frame.
	_skeleton_assets[ref] = d
	if d != nil do asset_cache_added("skeleton", ref.guid, part = i64(ref.local_id))
	return d
}

// Drops the skeletons of a model, for a reimport. `guid` empty drops all.
skeleton_assets_unload :: proc(guid: Asset_GUID = {}) {
	context.allocator = runtime.default_allocator()
	gone := make([dynamic]PPtr, context.temp_allocator)
	for ref in _skeleton_assets do if guid == {} || ref.guid == guid do append(&gone, ref)
	for ref in gone {
		if d := _skeleton_assets[ref]; d != nil {
			skeleton_data_destroy(d)
			free(d)
		}
		delete_key(&_skeleton_assets, ref)
		asset_cache_removed("skeleton", ref.guid, part = i64(ref.local_id))
	}
	if guid == {} {
		delete(_skeleton_assets)
		_skeleton_assets = nil
	}
	_skeleton_epoch += 1
	skeleton_pose_writes += 1
}
