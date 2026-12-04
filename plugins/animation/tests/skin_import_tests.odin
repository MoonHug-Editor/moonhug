package animation_tests

// A skinned model through the import, checked against the glTF rules
// themselves: every vertex of every skinned mesh must land where the file
// says, at rest and while each of its clips plays. The file side is worked
// out here from the nodes and the bind matrices as glTF defines skinning.
// The engine side is the imported part (its vertices, joint names and bind
// matrices), the skeleton the import gives (engine.gltf_skeleton) and the
// clip the bake gives (animation_clip_from_gltf), posed on a Skeleton on a
// moved and turned root object.
//
// The files: the Khronos glTF-Asset-Generator's Animation_Skin set
// (moonhug/tests/fixtures/meshes/khronos_skin, MIT), which holds the awkward
// layouts on purpose, and three made for the layouts exporters wrap around a
// rig (see each test).

import cgltf "vendor:cgltf"
import "core:fmt"
import "core:math/linalg"
import "core:os"
import "core:slice"
import "core:testing"
import gfx "moonhug:libs/gfx"
import "moonhug:packages/engine"
import "moonhug:packages/engine/editor/importers"
import anim "moonhug:packages/animation"
import common "moonhug:tests/common"

@(private = "file") _FIXTURES :: "moonhug/tests/fixtures/meshes/"
@(private = "file") _TMP :: "moonhug/tests/fixtures/_skin_import_tmp"

// --- the file side: glTF's own rules -----------------------------------------

// A sampler's value at `time`: linear between keys, a rotation the short way.
@(private = "file")
_file_sample :: proc(t: ^testing.T, sampler: ^cgltf.animation_sampler, time: f32, comp: uint, rotation: bool) -> (v: [4]f32) {
	testing.expect(t, sampler.interpolation == .linear, "these files use linear samplers")
	count := sampler.input.count
	at :: proc(sampler: ^cgltf.animation_sampler, k: uint) -> (time: f32) {
		_ = cgltf.accessor_read_float(sampler.input, k, &time, 1)
		return
	}
	value :: proc(sampler: ^cgltf.animation_sampler, k: uint, comp: uint) -> (v: [4]f32) {
		_ = cgltf.accessor_read_float(sampler.output, k, &v[0], comp)
		return
	}
	if time <= at(sampler, 0) do return value(sampler, 0, comp)
	if time >= at(sampler, count - 1) do return value(sampler, count - 1, comp)
	k: uint = 0
	for k + 2 < count && at(sampler, k + 1) <= time do k += 1
	a, b := value(sampler, k, comp), value(sampler, k + 1, comp)
	u := (time - at(sampler, k)) / (at(sampler, k + 1) - at(sampler, k))
	if !rotation do return a + (b - a) * u
	qa := quaternion(x = a.x, y = a.y, z = a.z, w = a.w)
	qb := quaternion(x = b.x, y = b.y, z = b.z, w = b.w)
	if linalg.dot(a, b) < 0 do qb = quaternion(x = -b.x, y = -b.y, z = -b.z, w = -b.w)
	q := linalg.quaternion_slerp(qa, qb, u)
	return {imag(q), jmag(q), kmag(q), real(q)}
}

// A node's own matrix while animation `an` is at `time` (nil for rest).
@(private = "file")
_file_local :: proc(t: ^testing.T, an: ^cgltf.animation, node: ^cgltf.node, time: f32) -> matrix[4, 4]f32 {
	animated := false
	if an != nil do for &ch in an.channels do if ch.target_node == node do animated = true
	if !animated do return engine.gltf_node_local_matrix(node)
	pos, rot, scl := [3]f32{}, [4]f32{0, 0, 0, 1}, [3]f32{1, 1, 1}
	if node.has_translation do pos = node.translation
	if node.has_rotation do rot = node.rotation
	if node.has_scale do scl = node.scale
	for &ch in an.channels {
		if ch.target_node != node do continue
		#partial switch ch.target_path {
		case .translation: pos = _file_sample(t, ch.sampler, time, 3, false).xyz
		case .rotation:    rot = _file_sample(t, ch.sampler, time, 4, true)
		case .scale:       scl = _file_sample(t, ch.sampler, time, 3, false).xyz
		}
	}
	return engine.trs_matrix(pos, rot, scl)
}

@(private = "file")
_file_world :: proc(t: ^testing.T, an: ^cgltf.animation, node: ^cgltf.node, time: f32) -> matrix[4, 4]f32 {
	m := _file_local(t, an, node, time)
	for at := node.parent; at != nil; at = at.parent do m = _file_local(t, an, at, time) * m
	return m
}

@(private = "file")
_File_Vertex :: struct {
	position: [3]f32,
	joints:   [4]u32,
	weights:  [4]f32,
}

// A mesh's vertices in the order the import keeps them: its triangle
// primitives one after another.
@(private = "file")
_file_vertices :: proc(mesh: ^cgltf.mesh) -> []_File_Vertex {
	out := make([dynamic]_File_Vertex, context.temp_allocator)
	for &prim in mesh.primitives {
		if prim.type != .triangles do continue
		pos, joints, weights: ^cgltf.accessor
		for &attr in prim.attributes {
			#partial switch attr.type {
			case .position: if pos == nil do pos = attr.data
			case .joints:   if joints == nil && attr.index == 0 do joints = attr.data
			case .weights:  if weights == nil && attr.index == 0 do weights = attr.data
			}
		}
		if pos == nil do continue
		for vi in 0 ..< uint(pos.count) {
			v: _File_Vertex
			_ = cgltf.accessor_read_float(pos, vi, &v.position[0], 3)
			if joints != nil && weights != nil {
				_ = cgltf.accessor_read_uint(joints, vi, &v.joints[0], 4)
				_ = cgltf.accessor_read_float(weights, vi, &v.weights[0], 4)
			}
			if v.weights[0] + v.weights[1] + v.weights[2] + v.weights[3] <= 0 do v.weights[0] = 1
			append(&out, v)
		}
	}
	return out[:]
}

// Where glTF puts a skinned vertex: each joint's world matrix times its
// inverse bind matrix, weighted. The mesh node's own transform plays no part.
@(private = "file")
_file_skinned :: proc(t: ^testing.T, an: ^cgltf.animation, skin: ^cgltf.skin, v: _File_Vertex, time: f32) -> (p: [3]f32) {
	for k in 0 ..< 4 {
		if v.weights[k] == 0 do continue
		j := v.joints[k]
		ibm := linalg.MATRIX4F32_IDENTITY
		if skin.inverse_bind_matrices != nil {
			flat: [16]f32
			_ = cgltf.accessor_read_float(skin.inverse_bind_matrices, uint(j), &flat[0], 16)
			ibm = transmute(matrix[4, 4]f32)flat
		}
		at := _file_world(t, an, skin.joints[j], time) * ibm * [4]f32{v.position.x, v.position.y, v.position.z, 1}
		p += at.xyz * v.weights[k]
	}
	return
}

// --- the engine side -----------------------------------------------------------

@(private = "file")
_Part :: struct {
	vertices: []gfx.Vertex,
	skin:     []engine.Mesh_Skin_Vertex,
	binds:    []matrix[4, 4]f32,
	names:    []string,
}

@(private = "file")
_part_read :: proc(t: ^testing.T, path: string) -> (part: _Part, ok: bool) {
	blob, err := os.read_entire_file(path, context.temp_allocator)
	testing.expectf(t, err == nil, "part file %s", path)
	if err != nil do return
	header, vertices, _, _, parsed := engine._mesh_artifact_parse(blob)
	testing.expect(t, parsed, "the part parses")
	if !parsed do return
	part.vertices = vertices
	if header.joint_count > 0 {
		names: []u8
		part.skin, part.binds, names = engine._mesh_artifact_parse_skin(blob, header) or_return
		part.names = engine.mesh_joint_names(names, len(part.binds), context.temp_allocator)
	}
	return part, true
}

// Where the engine puts a vertex of a part posed by `s`.
@(private = "file")
_engine_skinned :: proc(s: ^engine.Skeleton, part: ^_Part, bone_of_joint: []i32, vi: int) -> (p: [3]f32) {
    rw := engine.transform_world(s.owner)
    root := engine.trs_matrix(rw.position, rw.rotation, rw.scale)

    model := engine.skeleton_model(s)

    v := part.vertices[vi].position

    for k in 0 ..< 4 {
        w := part.skin[vi].weights[k]
        if w == 0 do continue

        j := part.skin[vi].joints[k]
        bone_index := bone_of_joint[j]

        m := model[bone_index]
        bone_matrix := engine.trs_matrix(m.position, m.rotation, m.scale)

        bind_matrix := part.binds[j]

        vertex := [4]f32{v.x, v.y, v.z, 1}

        bound_vertex := bind_matrix * vertex

        bone_vertex := bone_matrix * bound_vertex

        at := root * bone_vertex

        p += at.xyz * w
    }

    return
}

// Imports `file` at import scale `scale` and checks every skinned vertex at
// rest and through each clip. `slack` is how far a vertex may be off, in the
// file's units times the scale.
@(private = "file")
_check_model :: proc(t: ^testing.T, file: string, scale: f32, slack: f32) {
    path := fmt.tprintf("%s%s", _FIXTURES, file)
	artifact := fmt.tprintf("%s/model.bin", _TMP)
	defer common.remove_tree(_TMP)

	ms := engine.MeshSettings{scale = scale}

	c_path := fmt.ctprintf("%s", path)
	if !testing.expectf(t, importers._import_mesh(path, artifact, &ms), "%s imports", file) do return

	data, res := cgltf.parse_file({}, c_path)
	if !testing.expect(t, res == .success) do return
	defer cgltf.free(data)
	if !testing.expect(t, cgltf.load_buffers({}, data, c_path) == .success) do return

	skel, message, skel_ok := engine.gltf_skeleton(data, scale)
	if !testing.expectf(t, skel_ok, "%s: %s", file, message) do return
	for b, i in skel.bones do for other in skel.bones[:i] {
		testing.expectf(t, other.name != b.name, "%s: bone name %q is used twice", file, b.name)
	}

	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	// The model's root object, moved and turned, so nothing passes by taking
	// the skeleton's own space for the world.
	root := engine.transform_new("Model")
	rt := engine.pool_get(&tc.world.transforms, engine.Handle(root))
	rt.position = {5, -1, 2}
	rt.rotation = engine.quat_from_euler_xyz(0, 30, 10)
	root_matrix := engine.trs_matrix(rt.position, rt.rotation, rt.scale)
	_, raw := engine.transform_add_comp(root, .Skeleton)
	s := cast(^engine.Skeleton)raw
	engine.skeleton_set_bones(s, skel.bones)

	// Each skinned mesh with the skin of the first node that draws it, as the
	// import takes it.
	Skinned :: struct {
		part:          _Part,
		skin:          ^cgltf.skin,
		file_vertices: []_File_Vertex,
		bone_of_joint: []i32,
	}
	meshes := make([dynamic]Skinned, context.temp_allocator)
	for &mesh, mi in data.meshes {
		skin: ^cgltf.skin
		for &node in data.nodes do if node.mesh == &mesh && node.skin != nil {
			skin = node.skin
			break
		}
		if skin == nil do continue
        part, ok := _part_read(t, engine.artifact_sub_path(artifact, ms.parts[mi].id, context.temp_allocator))
		if !ok do return
		entry := Skinned{part = part, skin = skin, file_vertices = _file_vertices(&mesh)}
		if !testing.expectf(t, len(part.vertices) == len(entry.file_vertices) && len(part.binds) == len(skin.joints), "%s mesh %d: the part has the file's vertices and joints", file, mi) do return
		entry.bone_of_joint = make([]i32, len(part.names), context.temp_allocator)
		for name, j in part.names {
			bone, found := engine.skeleton_find(s, name)
			testing.expectf(t, found, "%s mesh %d: joint %d (%q) is a bone of the skeleton", file, mi, j, name)
			if !found do return
			entry.bone_of_joint[j] = bone
		}
		append(&meshes, entry)
	}

	compare :: proc(t: ^testing.T, file: string, what: string, time: f32, an: ^cgltf.animation, meshes: []Skinned, s: ^engine.Skeleton, root_matrix: matrix[4, 4]f32, scale, slack: f32) {
		worst: f32
		for &m in meshes {
            for fv, vi in m.file_vertices {
                f := _file_skinned(t, an, m.skin, fv, time) * scale

                want := (root_matrix * [4]f32{f.x, f.y, f.z, 1}).xyz

                got := _engine_skinned(s, &m.part, m.bone_of_joint, vi)

                worst = max(worst, linalg.length(want - got))
            }
        }
		testing.expectf(t, worst <= slack * scale, "%s, %s at %.3f s, scale %v: a vertex is %v from where the file puts it", file, what, time, scale, worst)
	}

    compare(t, file, "rest", 0, nil, meshes[:], s, root_matrix, scale, slack)

	for &an in data.animations {
		clip, ok := anim.animation_clip_from_gltf(data, &an, &skel)
		if !testing.expectf(t, ok, "%s: clip %q converts", file, an.name) do continue
		// Every key time of the file, and half way to the next.
		times := make([dynamic]f32, context.temp_allocator)
		for &ch in an.channels do for k in 0 ..< ch.sampler.input.count {
			time: f32
			_ = cgltf.accessor_read_float(ch.sampler.input, k, &time, 1)
			append(&times, time)
			if k + 1 < ch.sampler.input.count {
				next: f32
				_ = cgltf.accessor_read_float(ch.sampler.input, k + 1, &next, 1)
				append(&times, (time + next) / 2)
			}
		}
		for time in times {
			engine.skeleton_pose_rest(s)
			anim.animation_clip_apply(&clip, root, time)
			compare(t, file, fmt.tprintf("clip %q", an.name), time, &an, meshes[:], s, root_matrix, scale, slack)
		}
	}
}

// The Khronos skin set: a plain skin, a transform on the mesh node that must
// not count, no bind matrices, a mesh hung on a joint, two meshes on one
// skin, a joint that is a root beside the other, two skins that share a
// joint, joints with rotations of their own, a plain node between joints,
// and one mesh under two skins.
@(test)
test_skinned_models_khronos_set :: proc(t: ^testing.T) {
	for i in 0 ..= 11 {
		_check_model(t, fmt.tprintf("khronos_skin/Animation_Skin_%02d.gltf", i), 1, 2e-4)
	}
	_check_model(t, "khronos_skin/Animation_Skin_09.gltf", 2.5, 2e-4)
}

// An armature node turned a quarter and scaled to a hundredth above bones in
// centimetres, the mesh under the armature: what a character made for another
// tool looks like after a trip through a modelling tool. The second clip
// moves and turns the armature node itself, so the top bone's rows are
// sampled: between two samples it may be a few thousandths off.
@(test)
test_skinned_model_under_a_scaled_armature :: proc(t: ^testing.T) {
	_check_model(t, "wrapped_arm_scaled.gltf", 1, 6e-3)
	_check_model(t, "wrapped_arm_scaled.gltf", 3, 6e-3)
}

// Wrapper nodes stored as matrices above the bones, a bone stored as a
// matrix, a plain node between the joints and bind matrices in world space:
// a download from a model site.
@(test)
test_skinned_model_under_matrix_wrappers :: proc(t: ^testing.T) {
	_check_model(t, "wrapped_arm_matrix.gltf", 1, 2e-4)
	_check_model(t, "wrapped_arm_matrix.gltf", 0.5, 2e-4)
	_check_model(t, "skinned_arm.gltf", 1, 2e-4)
}

@(private = "file")
_open :: proc(t: ^testing.T, file: string) -> (data: ^cgltf.data, ok: bool) {
	path := fmt.ctprintf("%s%s", _FIXTURES, file)
	res: cgltf.result
	data, res = cgltf.parse_file({}, path)
	if !testing.expectf(t, res == .success, "%s parses", file) do return nil, false
	if !testing.expect(t, cgltf.load_buffers({}, data, path) == .success) {
		cgltf.free(data)
		return nil, false
	}
	return data, true
}

@(private = "file")
_near :: proc(a, b: [3]f32, eps: f32 = 1e-3) -> bool {
	return linalg.length(a - b) < eps
}

// The scene a model with an armature builds: the Skeleton on the model's
// root, no object for the armature node or for a bone, the skinned mesh
// under the root, and the node that hung under a bone as an object that
// follows it, at rest and while a clip plays.
@(test)
test_scene_from_a_wrapped_model :: proc(t: ^testing.T) {
	data, ok := _open(t, "wrapped_arm_scaled.gltf")
	if !ok do return
	defer cgltf.free(data)

	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	root := engine.transform_new("Character")
	engine.scene_gltf_populate(data, root, {})

	s := engine.skeleton_of(root)
	if !testing.expect(t, s != nil, "the Skeleton is on the model's root object") do return
	bones := engine.skeleton_bones(s)
	testing.expect(t, len(bones) == 2 && bones[0].name == "root" && bones[0].parent == -1 && bones[1].name == "tip", "the bones are the two joints, the armature is none")
	testing.expect(t, _near(bones[0].scale, {1, 1, 1}) && _near(bones[1].scale, {1, 1, 1}), "the armature's scale is on no bone")
	testing.expect(t, _near(bones[1].position, {0, 2, 0}), "the tip is 2 from the root: 200 under a scale of a hundredth")
	_, armature := engine.transform_find(root, "Armature")
	testing.expect(t, !armature, "the armature node is no object")
	_, body := engine.transform_find(root, "Body")
	testing.expect(t, body, "the skinned mesh is an object under the root")
	prop, pok := engine.transform_find(root, "Prop")
	if !testing.expect(t, pok, "the node under a bone is an object under the root") do return

	// Prop is where the file's node is, with the file's size, at rest and
	// through the clip that moves the bones.
	prop_node := &data.nodes[4]
	skel, _, _ := engine.gltf_skeleton(data)
	clip, cok := anim.animation_clip_from_gltf(data, &data.animations[0], &skel)
	testing.expect(t, cok)
	for time in ([]f32{-1, 0, 0.5, 1, 1.7, 2}) {
		an: ^cgltf.animation
		engine.skeleton_pose_rest(s)
		if time >= 0 {
			an = &data.animations[0]
			anim.animation_clip_apply(&clip, root, time)
		}
		engine.bone_attachments_update()
		want := _file_world(t, an, prop_node, max(time, 0))
		got := engine.transform_world(prop)
		got_matrix := engine.trs_matrix(got.position, got.rotation, got.scale)
		for p in ([][4]f32{{0, 0, 0, 1}, {20, 0, 0, 1}, {0, 20, 0, 1}, {0, 0, 20, 1}}) {
			testing.expectf(t, _near((want * p).xyz, (got_matrix * p).xyz), "Prop at %v s: %v, the file has %v", time, (got_matrix * p).xyz, (want * p).xyz)
		}
	}
}

// A clip library, a file with clips and no mesh, gives the rows the same
// rig's own file gives: bones by name, keys under the model's root.
@(test)
test_clip_library_rows_match_the_models :: proc(t: ^testing.T) {
	model, mok := _open(t, "wrapped_arm_scaled.gltf")
	if !mok do return
	defer cgltf.free(model)
	library, lok := _open(t, "clip_library.gltf")
	if !lok do return
	defer cgltf.free(library)

	ms := engine.MeshSettings{scale = 1}
	defer common.remove_tree(_TMP)
	testing.expect(t, importers._import_mesh(_FIXTURES + "clip_library.gltf", _TMP + "/library.bin", &ms), "a file with clips and no mesh imports")
	testing.expect_value(t, ms.skeleton, engine.Local_ID(0)) // it has clips for a skeleton, and no skeleton of its own
	testing.expect_value(t, len(ms.clips), 1)

	theirs, tok := anim.animation_clip_from_gltf(model, &model.animations[0])
	ours, ook := anim.animation_clip_from_gltf(library, &library.animations[0])
	if !testing.expect(t, tok && ook && len(theirs.channels) == len(ours.channels), "both clips convert to the same number of rows") do return
	for &a in theirs.channels {
		found := false
		for &b in ours.channels {
			if a.target != b.target || a.path != b.path do continue
			found = true
			av, bv := anim.animation_channel_floats(&a)[:], anim.animation_channel_floats(&b)[:]
			testing.expectf(t, len(av) == len(bv), "%s %v: the same keys", a.target, a.path)
			for v, i in av do if i < len(bv) {
				testing.expectf(t, linalg.length(v - bv[i]) < 1e-4, "%s %v key %d: %v, the model's own clip has %v", a.target, a.path, i, bv[i], v)
			}
		}
		testing.expectf(t, found, "the library has a row %q %v", a.target, a.path)
		testing.expectf(t, a.target == "¤root" || a.target == "¤tip", "a row is a bone's name after the mark: %q", a.target)
	}
}

// What the skeleton does with files it cannot take as they are: two bones of
// one name get names of their own, a node above the bones that has something
// else under it stays an object, and a scale above the bones that differs by
// axis is refused with a message naming the bone.
@(test)
test_skeleton_names_wrappers_and_refusals :: proc(t: ^testing.T) {
	tc := new(common.TestCtx)
	defer free(tc)
	common.setup(tc)
	context.user_ptr = &tc.uc
	defer common.teardown(tc)

	{
		data, ok := _open(t, "wrapped_arm_scaled.gltf")
		if !ok do return
		defer cgltf.free(data)
		// Both joints named alike. The file's own name goes back before the
		// data is freed, which frees each name once.
		own := data.nodes[3].name
		data.nodes[3].name = data.nodes[2].name
		defer data.nodes[3].name = own
		skel, _, sok := engine.gltf_skeleton(data)
		testing.expect(t, sok && len(skel.bones) == 2 && skel.bones[0].name == "root" && skel.bones[1].name == "root_2", "the second bone of a name gets a number")
		clip, cok := anim.animation_clip_from_gltf(data, &data.animations[0], &skel)
		testing.expect(t, cok)
		tip_rows := 0
		for &ch in clip.channels do if ch.target == "¤root_2" do tip_rows += 1
		testing.expect(t, tip_rows == 1, "the clip names the bone by the name the skeleton gave it")
	}
	{
		data, ok := _open(t, "wrapped_arm_scaled.gltf")
		if !ok do return
		defer cgltf.free(data)
		// The mesh under the armature is a plain mesh now: the armature has
		// something to hold, so it is an object. The bones still fold to the
		// root.
		data.nodes[1].skin = nil
		root := engine.transform_new("Kept")
		engine.scene_gltf_populate(data, root, {})
		armature, kept := engine.transform_find(root, "Armature")
		testing.expect(t, kept, "a node above the bones with a plain mesh under it stays an object")
		_, body := engine.transform_find(root, "Armature/Body")
		testing.expect(t, body, "and holds that mesh")
		testing.expect(t, engine.skeleton_of(root) != nil && engine.skeleton_of(armature) == nil, "the Skeleton is still on the root")
	}
	{
		data, ok := _open(t, "wrapped_arm_scaled.gltf")
		if !ok do return
		defer cgltf.free(data)
		data.nodes[0].scale = {0.01, 0.02, 0.01}
		_, message, sok := engine.gltf_skeleton(data)
		testing.expect(t, !sok && message != "", "a scale above the bones that differs by axis is refused")
	}
}

// A row an exporter sampled on every frame without it ever changing is not
// kept that way: at the rest pose it is left out (kept with keep_rest_rows),
// anywhere else it is one key. A clip of only such rows keeps its length.
@(test)
test_clip_rows_that_never_change :: proc(t: ^testing.T) {
	data, ok := _open(t, "wrapped_arm_scaled.gltf")
	if !ok do return
	defer cgltf.free(data)
	skel, _, _ := engine.gltf_skeleton(data)

	// "Bend": the tip turns, the root slides and turns. Make the root's two
	// rows constant by pointing every key at the first: the slide at rest,
	// the turn at rest too.
	an := &data.animations[0]
	rows :: proc(clip: ^anim.AnimationClip, target: string, path: anim.Animation_Path) -> (count, keys: int) {
		for &ch in clip.channels do if ch.target == target && ch.path == path {
			count += 1
			keys = len(ch.times)
		}
		return
	}
	before, bok := anim.animation_clip_from_gltf(data, an, &skel)
	testing.expect(t, bok)
	n, _ := rows(&before, "¤root", .Position)
	testing.expect_value(t, n, 1) // it moves: kept

	// The file's own buffers are edited in place: the root's position output
	// gets its first key (the rest position) in every key.
	for &ch in an.channels {
		if ch.target_node != &data.nodes[2] do continue
		out := ch.sampler.output
		base := ([^]f32)(rawptr(uintptr(out.buffer_view.buffer.data) + uintptr(out.buffer_view.offset) + uintptr(out.offset)))
		comps := ch.target_path == .rotation ? 4 : 3
		for k in 1 ..< int(out.count) do for c in 0 ..< comps do base[k * comps + c] = base[c]
	}
	clip, cok := anim.animation_clip_from_gltf(data, an, &skel)
	testing.expect(t, cok)
	n, _ = rows(&clip, "¤root", .Position)
	testing.expect_value(t, n, 0) // at rest for the whole clip: no row
	n, _ = rows(&clip, "¤root", .Rotation)
	testing.expect_value(t, n, 0)
	n, _ = rows(&clip, "¤tip", .Rotation)
	testing.expect_value(t, n, 1) // it turns: untouched
	testing.expect(t, clip.length == before.length, "the clip keeps its length")

	kept, kok := anim.animation_clip_from_gltf(data, an, &skel, keep_rest_rows = true)
	testing.expect(t, kok)
	keys: int
	n, keys = rows(&kept, "¤root", .Position)
	testing.expect(t, n == 1 && keys == 1, "keep_rest_rows keeps the row, as one key")
}

// Key reduction removes the keys a straight line or an arc stands for and
// keeps the rest within the error.
@(test)
test_clip_key_reduction :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	context.allocator = context.temp_allocator
	clip := anim.AnimationClip{length = 3}
	clip.channels = make([dynamic]anim.Animation_Channel)
	// A position on a line for 31 keys, then a corner, then a line again.
	pos := anim.Animation_Channel{target = "a", path = .Position}
	pos_values := make([dynamic][4]f32)
	// A rotation turning steadily about z: every key is on the arc.
	rot := anim.Animation_Channel{target = "a", path = .Rotation}
	rot_values := make([dynamic][4]f32)
	// A stepped row is left alone.
	held := anim.Animation_Channel{target = "a", path = .Scale, step = true}
	held_values := make([dynamic][4]f32)
	for i in 0 ..= 60 {
		time := f32(i) / 20
		x := f32(i) if i <= 30 else f32(60 - i)
		append(&pos.times, time)
		append(&pos_values, [4]f32{x, 0.0002 * f32(i % 2), 0, 0}) // a jitter under the error
		append(&rot.times, time)
		append(&rot_values, engine.quat_from_euler_xyz(0, 0, f32(i) * 2))
		append(&held.times, time)
		append(&held_values, [4]f32{1, 1, 1, 0})
	}
	pos.values, rot.values, held.values = pos_values, rot_values, held_values
	append(&clip.channels, pos, rot, held)
	original := [2][dynamic][4]f32{slice.clone_to_dynamic(pos_values[:]), slice.clone_to_dynamic(rot_values[:])}
	times := slice.clone(pos.times[:])

	anim.animation_clip_reduce_keys(&clip, 0.001, 0.5, 0.001)
	testing.expect_value(t, len(clip.channels[0].times), 3) // the two ends and the corner
	testing.expect_value(t, clip.channels[0].times[1], f32(1.5))
	testing.expect_value(t, len(clip.channels[1].times), 2) // one arc
	testing.expect_value(t, len(clip.channels[2].times), 61) // stepped: untouched

	// Every key that went is still where the reduced row puts it, within the error.
	for time, i in times {
		p := anim._animation_channel_sample(&clip.channels[0], time)
		testing.expectf(t, anim.animation_values_near(.Position, p, original[0][i], 0.0011), "position at %v: %v, was %v", time, p, original[0][i])
		r := anim._animation_channel_sample(&clip.channels[1], time)
		testing.expectf(t, anim.animation_values_near(.Rotation, r, original[1][i], 0.51), "rotation at %v", time)
	}
}

// A namespace before the bones' names (`mixamorig:Hips`) is stripped by
// the model's strip_namespaces: Auto when the bones share one, never with
// Off, always with On. The mesh's joints and the clips use the same names.
@(test)
test_skeleton_namespaces :: proc(t: ^testing.T) {
	data, ok := _open(t, "wrapped_arm_scaled.gltf")
	if !ok do return
	defer cgltf.free(data)
	// The file's own names go back before the data is freed, which frees
	// each name once.
	own := [2]cstring{data.nodes[2].name, data.nodes[3].name}
	defer data.nodes[2].name, data.nodes[3].name = own[0], own[1]

	names :: proc(data: ^cgltf.data, strip: engine.Strip_Namespaces) -> [2]string {
		skel, _, _ := engine.gltf_skeleton(data, 1, strip)
		return {skel.bones[0].name, skel.bones[1].name}
	}
	data.nodes[2].name, data.nodes[3].name = "mixamorig:root", "mixamorig:tip"
	testing.expect_value(t, names(data, .Auto), [2]string{"root", "tip"})
	testing.expect_value(t, names(data, .Off), [2]string{"mixamorig:root", "mixamorig:tip"})
	testing.expect_value(t, names(data, .On), [2]string{"root", "tip"})

	// Two namespaces: each names a rig, so Auto keeps them.
	data.nodes[2].name, data.nodes[3].name = "hero:root", "enemy:root"
	testing.expect_value(t, names(data, .Auto), [2]string{"hero:root", "enemy:root"})
	testing.expect_value(t, names(data, .On), [2]string{"root", "root_2"})

	// A clip's rows use the stripped names, the mark before each.
	data.nodes[2].name, data.nodes[3].name = "mixamorig:root", "mixamorig:tip"
	skel, _, _ := engine.gltf_skeleton(data, 1, .Auto)
	clip, cok := anim.animation_clip_from_gltf(data, &data.animations[0], &skel)
	testing.expect(t, cok)
	for &ch in clip.channels {
		testing.expectf(t, ch.target == "¤root" || ch.target == "¤tip", "a row names the stripped bone: %q", ch.target)
	}
}
