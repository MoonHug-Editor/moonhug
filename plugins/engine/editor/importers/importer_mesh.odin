package importers

// glTF mesh importer (plugins/engine/docs/SDL3Renderer.md #5, plugins/engine/docs/Meshes.md). One import
// writes:
// - the WHOLE-MODEL artifact (<key>.bin): every node's world transform baked
//   into one vertex blob — what a reference with no local id draws;
// - one PART artifact per glTF mesh (<key>_s<part id>.bin): vertices left in
//   node-local space, so a transform hierarchy (a dropped model, animation)
//   positions them at draw time. A mesh with no triangles gets an empty one,
//   since every listed sub-asset has a file (the export fails on a referenced
//   id without one);
// - one CLIP artifact per glTF animation (<key>_s<clip id>.bin);
// - the SKELETON artifact of a model with a skin (<key>_s<skeleton id>.bin):
//   its bones, the list engine.gltf_skeleton gives.
// A file with clips and no mesh, a clip library for a skeleton in another
// model, imports with an empty whole-model artifact and its clips.
// Indices are grouped BY MATERIAL into submeshes (Unity model: primitives
// sharing a glTF material merge into one submesh, ordered by first
// appearance — across the file for the whole model, within the mesh for a
// part). MeshRenderer.materials assigns one Material asset per submesh.
// Prefer .glb: a .gltf + external .bin pair works, but the .bin gets its own
// (harmless) guid/meta from the AssetDB walk.
//
// The artifact FORMAT (header, submesh record, magic, parse) lives in the
// engine (asset_importer_mesh.odin) — runtime mesh loading reads it.

import cgltf "vendor:cgltf"
import "core:fmt"
import "core:math/linalg"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "moonhug:packages/engine"
import gfx "moonhug:libs/gfx"
import "moonhug:libs/log"
import "moonhug:libs/serialization"

_import_mesh :: proc(source_path: string, artifact_path: string, settings: rawptr) -> bool {
    mesh_settings := settings != nil ? (cast(^engine.MeshSettings)settings)^ : engine.default_mesh_settings()
    scale := mesh_settings.scale > 0 ? mesh_settings.scale : 1

    path_c := strings.clone_to_cstring(source_path, context.temp_allocator)
    opts := cgltf.options{}
    data, parse_res := cgltf.parse_file(opts, path_c)
    if parse_res != .success {
        fmt.printf("[Pipeline] Failed to parse glTF: %s (%v)\n", source_path, parse_res)
        return false
    }
    defer cgltf.free(data)

    if load_res := cgltf.load_buffers(opts, data, path_c); load_res != .success {
        if load_res == .file_not_found {
            log.errorf("[Pipeline] glTF buffer file missing for %s — a .gltf references an external .bin that must sit next to it (or use .glb)", source_path)
        } else {
            log.errorf("[Pipeline] Failed to load glTF buffers: %s (%v)", source_path, load_res)
        }
        return false
    }

    // Which nodes are bones, and what the nodes above them fold to. Bind
    // matrices, the skeleton sub-asset and the clips all read it.
    skel, skel_message, skel_ok := engine.gltf_skeleton(data, scale, mesh_settings.strip_namespaces)
    if !skel_ok {
        log.errorf("[Pipeline] %s: %s", source_path, skel_message)
        return false
    }

    // Whole model: every mesh node baked through its world transform, buckets
    // ordered by material first-appearance across the file.
    whole := _mesh_build_make()
    for &node in data.nodes {
        if node.mesh == nil do continue

        world_flat: [16]f32
        cgltf.node_transform_world(&node, &world_flat[0])
        world := transmute(matrix[4, 4]f32)world_flat // cgltf is column-major, same as Odin

        // One skin per artifact. A file with several skinned characters is a
        // scene, not a mesh: split it and each character gets its own.
        if node.skin != nil do _mesh_take_skin(&whole, data, &skel, node.skin)
        if !_mesh_append_mesh(&whole, node.mesh, world, scale, source_path, node.skin) do return false
    }

    total_indices := 0
    for &b in whole.buckets {
        total_indices += len(b.indices)
    }
    // A file with clips and no geometry is a clip library: its whole-model
    // artifact is empty. With neither there is nothing to import.
    if (len(whole.vertices) == 0 || total_indices == 0) && len(data.animations) == 0 {
        fmt.printf("[Pipeline] glTF has no triangle geometry: %s\n", source_path)
        return false
    }

    engine._ensure_artifact_dir(artifact_path)
    if !_mesh_write_artifact(artifact_path, &whole) do return false
    fmt.printf("[Pipeline] Imported mesh: %s -> %s (%d verts, %d submeshes)\n",
        source_path, artifact_path, len(whole.vertices), len(whole.buckets))

    // The id tables come first: every part and clip file is named by its id
    // (engine.artifact_sub_path). A bare import (no settings) mints the same
    // ids a first import does.
    bare := engine.default_mesh_settings()
    ms := settings != nil ? cast(^engine.MeshSettings)settings : &bare
    _mesh_refresh_ids(ms, data)

    // Parts: one artifact per glTF mesh in NODE-LOCAL space (identity
    // transform) — a MeshFilter part reference draws it under its own
    // transform. Meshes several nodes share import once.
    for &mesh, mi in data.meshes {
        part := _mesh_build_make()
        // The skin belongs to the NODE, not the mesh, so find a node using
        // this mesh to learn whether it is skinned.
        part_skin: ^cgltf.skin
        for &node in data.nodes {
            if node.mesh == &mesh && node.skin != nil {
                part_skin = node.skin
                break
            }
        }
        if part_skin != nil do _mesh_take_skin(&part, data, &skel, part_skin)
        if !_mesh_append_mesh(&part, &mesh, linalg.MATRIX4F32_IDENTITY, scale, source_path, part_skin) do return false
        part_path := engine.artifact_sub_path(artifact_path, ms.parts[mi].id, context.temp_allocator)
        if !_mesh_write_artifact(part_path, &part) do return false
    }

    // One artifact per glTF animation, through the animation package's baker
    // (importer_registry.odin). A model with clips and no baker still lists
    // them, so their ids exist and references keep resolving. The real clips
    // lead the table in file order, so entry `ai` is animation `ai`.
    if gltf_clip_baker != nil {
        for &an, ai in data.animations {
            out := engine.artifact_sub_path(artifact_path, ms.clips[ai].id, context.temp_allocator)
            if !gltf_clip_baker(data, &an, &skel, ms.clips[ai].settings, out) {
                fmt.printf("[Pipeline] Failed to bake clip %d of %s\n", ai, source_path)
                return false
            }
        }
    }

    // The images the file holds inside it, each as a texture sub-asset: the
    // image's bytes as a texture file's artifact holds them, scaled down to
    // its `max_size` as a texture file's import scales it.
    embedded := 0
    for &img in data.images {
        if !engine.gltf_image_is_inside(&img) do continue
        tex := &ms.textures[embedded]
        embedded += 1
        bytes, _, has := engine.gltf_image_inside(&img)
        if !has do continue
        scaled_bytes: [dynamic]u8
        defer delete(scaled_bytes)
        scaled, scale_ok := _texture_scale_down(bytes, tex.settings.max_size, tex.settings.srgb, &scaled_bytes)
        if !scale_ok {
            fmt.printf("[Pipeline] Failed to scale image %s down to %d: %s\n", tex.name, tex.settings.max_size, source_path)
            return false
        }
        if scaled do bytes = scaled_bytes[:]
        out := engine.artifact_sub_path(artifact_path, tex.id, context.temp_allocator)
        if write_err := os.write_entire_file(out, bytes); write_err != nil {
            fmt.printf("[Pipeline] Failed to write texture artifact: %s\n", out)
            return false
        }
    }

    // Each glTF material as a material sub-asset (engine.gltf_material). A
    // map on an image the file
    // holds names that texture with no guid: the model's own, as a scene
    // file's records name each other. A map on an image the file names by
    // path uses that file beside the model.
    Look_Refs :: struct {
        data: ^cgltf.data,
        ms:   ^engine.MeshSettings,
        dir:  string,
    }
    refs := Look_Refs{data, ms, filepath.dir(source_path)}
    for &m, mi in data.materials {
        mat := engine.gltf_material(&m, proc(view: cgltf.texture_view, user: rawptr) -> engine.PPtr {
            r := cast(^Look_Refs)user
            if view.texture == nil || view.texture.image_ == nil || view.texcoord > 1 do return {}
            img := view.texture.image_
            if !engine.gltf_image_is_inside(img) {
                path, _ := filepath.join({r.dir, string(img.uri)}, context.temp_allocator)
                guid, ok := engine.asset_db_get_guid(path)
                return ok ? engine.PPtr{guid = engine.Asset_GUID(guid)} : {}
            }
            // The image's place among those the file holds inside it.
            at := 0
            for &other in r.data.images {
                if !engine.gltf_image_is_inside(&other) do continue
                if &other == img do return engine.PPtr{local_id = r.ms.textures[at].id}
                at += 1
            }
            return {}
        }, &refs)
        out := engine.artifact_sub_path(artifact_path, ms.materials[mi].id, context.temp_allocator)
        text, text_ok := serialization.save_to_text(mat)
        if !text_ok || os.write_entire_file(out, transmute([]byte)text) != nil {
            fmt.printf("[Pipeline] Failed to write material artifact: %s\n", out)
            return false
        }
    }

    // The bones of a model with a skin, as a sub-asset of their own.
    if ms.skeleton != 0 {
        out := engine.artifact_sub_path(artifact_path, ms.skeleton, context.temp_allocator)
        if write_err := os.write_entire_file(out, engine.skeleton_artifact_bytes(skel.bones)); write_err != nil {
            fmt.printf("[Pipeline] Failed to write skeleton artifact: %s\n", out)
            return false
        }
    }
    return true
}

// Maintain the part and clip id tables in the settings (the driver persists
// the refinement to the meta): file order, ids preserved by NAME across
// reimports so DCC reorders never retarget a reference. Each old entry
// matches at most once, so meshes or animations sharing a name keep their
// ids in file order and a newcomer by the same name gets an id of its own.
// The first import of a model mints a part's id as index + 1, every later id
// comes from ms.next_id, which only grows, so a removed part's or clip's id
// is never reused. The settings instance lives on the import call's temp
// allocator (_read_import_meta): the refined tables do too, and the driver
// marshals them to the meta right after the run.
@(private = "file")
_mesh_refresh_ids :: proc(ms: ^engine.MeshSettings, data: ^cgltf.data) {
    old := ms.parts
    old_clips := ms.clips
    ms.parts = make([dynamic]engine.Mesh_Part, context.temp_allocator)
    ms.clips = make([dynamic]engine.Mesh_Clip, context.temp_allocator)
    first_import := len(old) == 0 && len(old_clips) == 0 && ms.next_id == 0
    // Parts, clips, hull sets and the skeleton share one id space (a sub-asset id must be
    // unique within its model, and it names the sub-asset's file). A meta
    // from before next_id starts it above every part and clip id it lists.
    // Hull set ids are random (engine.mesh_new_sub_id), so new ids skip them
    // instead of climbing above them.
    for p in old do ms.next_id = max(ms.next_id, p.id + 1)
    for c in old_clips do ms.next_id = max(ms.next_id, c.id + 1)
    ms.next_id = max(ms.next_id, ms.skeleton + 1)
    for m in ms.materials do ms.next_id = max(ms.next_id, m.id + 1)
    for t in ms.textures do ms.next_id = max(ms.next_id, t.id + 1)
    ms.next_id = max(ms.next_id, 1)
    next :: proc(ms: ^engine.MeshSettings) -> engine.Local_ID {
        for {
            id := ms.next_id
            ms.next_id += 1
            taken := false
            for h in ms.hull_sets do if h.id == id do taken = true
            if !taken do return id
        }
    }
    matched_parts := make([]bool, len(old), context.temp_allocator)
    for &mesh, mi in data.meshes {
        name := mesh.name != nil ? string(mesh.name) : fmt.tprintf("mesh_%d", mi)
        id := engine.Local_ID(0)
        for p, pi in old do if !matched_parts[pi] && p.name == name {
            id = p.id
            matched_parts[pi] = true
            break
        }
        if id == 0 {
            if first_import {
                id = engine.Local_ID(mi + 1)
                ms.next_id = max(ms.next_id, id + 1)
            } else {
                id = next(ms)
            }
        }
        append(&ms.parts, engine.Mesh_Part{id = id, name = strings.clone(name, context.temp_allocator)})
    }
    // Clips keep id AND settings by name: the id is what scenes reference,
    // and it must survive every reimport. Real clips first, in file order (the
    // bake reads entry i for animation i), orphans after.
    matched := make([]bool, len(old_clips), context.temp_allocator)
    for &an, ai in data.animations {
        name := an.name != nil ? string(an.name) : fmt.tprintf("anim_%d", ai)
        entry := engine.Mesh_Clip{name = strings.clone(name, context.temp_allocator)}
        for c, ci in old_clips do if !matched[ci] && c.name == name {
            entry.id, entry.settings = c.id, c.settings
            matched[ci] = true
            break
        }
        if entry.id == 0 do entry.id = next(ms)
        append(&ms.clips, entry)
    }
    // Materials and the images the file holds inside it keep their ids by
    // name, as parts do.
    keep :: proc(old: []engine.Mesh_Part, name: string, matched: []bool) -> engine.Local_ID {
        for p, i in old do if !matched[i] && p.name == name {
            matched[i] = true
            return p.id
        }
        return 0
    }
    {
        old_materials := ms.materials
        ms.materials = make([dynamic]engine.Mesh_Part, context.temp_allocator)
        matched_m := make([]bool, len(old_materials), context.temp_allocator)
        for &m, mi in data.materials {
            name := m.name != nil && len(string(m.name)) > 0 ? string(m.name) : fmt.tprintf("material_%d", mi)
            id := keep(old_materials[:], name, matched_m)
            if id == 0 do id = next(ms)
            append(&ms.materials, engine.Mesh_Part{id = id, name = strings.clone(name, context.temp_allocator)})
        }
        // An image keeps its settings with its id.
        old_textures := ms.textures
        ms.textures = make([dynamic]engine.Mesh_Texture, context.temp_allocator)
        old_named := make([]engine.Mesh_Part, len(old_textures), context.temp_allocator)
        for t, i in old_textures do old_named[i] = {t.id, t.name}
        matched_t := make([]bool, len(old_textures), context.temp_allocator)
        for &img, ii in data.images {
            if !engine.gltf_image_is_inside(&img) do continue
            name := img.name != nil && len(string(img.name)) > 0 ? string(img.name) : fmt.tprintf("image_%d", ii)
            _, ext, _ := engine.gltf_image_inside(&img)
            id := keep(old_named, name, matched_t)
            settings := engine.default_texture_settings()
            if id == 0 {
                id = next(ms)
            } else {
                for t in old_textures do if t.id == id do settings = t.settings
            }
            append(&ms.textures, engine.Mesh_Texture{id = id, name = strings.clone(name, context.temp_allocator), ext = ext, settings = settings})
        }
    }
    // The skeleton keeps its id while the model has a skin. A model that
    // lost its skin loses the sub-asset, and a skin added later gets a new id.
    if len(data.skins) == 0 {
        ms.skeleton = 0
    } else if ms.skeleton == 0 {
        ms.skeleton = next(ms)
    }
    // A clip the model lost keeps its entry as an orphan, so references to it
    // still name something and it can be remapped to a renamed clip.
    for c, ci in old_clips {
        if matched[ci] do continue
        o := c
        o.orphan = true
        append(&ms.clips, o)
    }
}

@(private = "file")
_mesh_build_make :: proc() -> _Mesh_Build {
    return {
        vertices      = make([dynamic]gfx.Vertex, context.temp_allocator),
        buckets       = make([dynamic]_Submesh_Bucket, context.temp_allocator),
        skin          = nil, // stays nil until a skin is taken
        joint_names   = make([dynamic]string, context.temp_allocator),
        inverse_binds = make([dynamic]matrix[4, 4]f32, context.temp_allocator),
    }
}

// Record a skin's joints on the build: the name of the bone each joint is
// in the model's skeleton, which is how a joint finds its bone at bind time,
// and the inverse bind matrices.
//
// An inverse bind matrix takes a vertex into the joint's space at bind time.
// Two things the skeleton does to the bones are done to it as well, so the
// two still cancel:
// - a uniform scale above the bones went into bone positions, so it goes on
//   the matrix's rows
// - the import scale went into bone positions and vertices, so it goes on
//   the matrix's translation. Missing it puts every joint at the wrong
//   offset and the mesh turns inside out.
@(private = "file")
_mesh_take_skin :: proc(build: ^_Mesh_Build, data: ^cgltf.data, skel: ^engine.Gltf_Skeleton, skin: ^cgltf.skin) {
    if build.skin != nil do return // first skin wins
    build.skin = make([dynamic]engine.Mesh_Skin_Vertex, context.temp_allocator)
    for joint, ji in skin.joints {
        append(&build.joint_names, engine.gltf_bone_name(skel, data, joint))

        m := linalg.MATRIX4F32_IDENTITY
        if skin.inverse_bind_matrices != nil {
            flat: [16]f32
            _ = cgltf.accessor_read_float(skin.inverse_bind_matrices, uint(ji), &flat[0], 16)
            m = transmute(matrix[4, 4]f32)flat
        }
        spread := skel.spread[cgltf.node_index(data, joint)]
        for row in 0 ..< 3 do for col in 0 ..< 4 do m[row, col] *= spread
        m[0, 3] *= skel.scale
        m[1, 3] *= skel.scale
        m[2, 3] *= skel.scale
        append(&build.inverse_binds, m)
    }
}

// One material-keyed index bucket (nil = "no material") of a build in flight.
_Submesh_Bucket :: struct {
    material: ^cgltf.material,
    indices:  [dynamic]u32,
}

_Mesh_Build :: struct {
    vertices: [dynamic]gfx.Vertex,
    buckets:  [dynamic]_Submesh_Bucket,

    // Skin, filled only when a primitive carries JOINTS_0/WEIGHTS_0. `skin`
    // stays parallel to `vertices` — a build that mixes skinned and static
    // primitives pads the static ones with a zero binding rather than going
    // ragged.
    skin:          [dynamic]engine.Mesh_Skin_Vertex,
    joint_names:   [dynamic]string,
    inverse_binds: [dynamic]matrix[4, 4]f32,
}

// Append every triangle primitive of one glTF mesh through `world`, bucketing
// indices by material (first appearance within this build). Returns false
// only on hard import errors (Draco).
_mesh_append_mesh :: proc(build: ^_Mesh_Build, mesh: ^cgltf.mesh, world: matrix[4, 4]f32, scale: f32, source_path: string, skin: ^cgltf.skin = nil) -> bool {
    // Rotation/scale part for normals (unlit shader — plain rotation is
    // fine; inverse-transpose only matters once lighting lands).
    normal_mat := matrix[3, 3]f32{
        world[0, 0], world[0, 1], world[0, 2],
        world[1, 0], world[1, 1], world[1, 2],
        world[2, 0], world[2, 1], world[2, 2],
    }
    // Negative-scale nodes mirror the geometry: flip triangle winding so
    // front faces stay front once backface culling is enabled.
    flip_winding := linalg.determinant(normal_mat) < 0

    for &prim in mesh.primitives {
        if prim.type != .triangles do continue
        if prim.has_draco_mesh_compression {
            log.errorf("[Pipeline] %s uses Draco compression (unsupported) — re-export without compression", source_path)
            return false
        }

        pos_acc, norm_acc, tan_acc, uv_acc, uv2_acc, joint_acc, weight_acc: ^cgltf.accessor
        for &attr in prim.attributes {
            #partial switch attr.type {
            case .position:
                if pos_acc == nil do pos_acc = attr.data
            case .normal:
                if norm_acc == nil do norm_acc = attr.data
            case .tangent:
                if tan_acc == nil do tan_acc = attr.data
            case .texcoord:
                if uv_acc == nil && attr.index == 0 do uv_acc = attr.data
                if uv2_acc == nil && attr.index == 1 do uv2_acc = attr.data
            case .joints:
                if joint_acc == nil && attr.index == 0 do joint_acc = attr.data
            case .weights:
                if weight_acc == nil && attr.index == 0 do weight_acc = attr.data
            }
        }
        if pos_acc == nil do continue
        // A skin needs both halves. One without the other is a broken export,
        // and treating it as skinned would collapse the mesh to the origin.
        skinned := skin != nil && joint_acc != nil && weight_acc != nil

        bucket: ^_Submesh_Bucket
        for &b in build.buckets {
            if b.material == prim.material {
                bucket = &b
                break
            }
        }
        if bucket == nil {
            append(&build.buckets, _Submesh_Bucket{
                material = prim.material,
                indices  = make([dynamic]u32, context.temp_allocator),
            })
            bucket = &build.buckets[len(build.buckets) - 1]
        }

        base_vertex := u32(len(build.vertices))
        vcount := uint(pos_acc.count)

        for vi in 0 ..< vcount {
            v: gfx.Vertex
            v.color = {255, 255, 255, 255}

            p: [3]f32
            _ = cgltf.accessor_read_float(pos_acc, vi, &p[0], 3)
            if skinned {
                // Skinned vertices stay in BIND space: the skin matrices put
                // them in world space at draw time, and glTF ignores the mesh
                // node's own transform for a skinned mesh. Baking `world` in
                // would apply it twice.
                v.position = p * scale
            } else {
                p4 := world * [4]f32{p.x, p.y, p.z, 1}
                v.position = p4.xyz * scale
            }

            if norm_acc != nil && vi < uint(norm_acc.count) {
                n: [3]f32
                _ = cgltf.accessor_read_float(norm_acc, vi, &n[0], 3)
                v.normal = skinned ? linalg.normalize0(n) : linalg.normalize0(normal_mat * n)
            } else {
                v.normal = {0, 0, 1} // flat fallback; fine for unlit
            }
            if uv_acc != nil && vi < uint(uv_acc.count) {
                _ = cgltf.accessor_read_float(uv_acc, vi, &v.uv[0], 2)
            }
            if uv2_acc != nil && vi < uint(uv2_acc.count) {
                _ = cgltf.accessor_read_float(uv2_acc, vi, &v.uv2[0], 2)
            }
            // The file's tangents when it has them (glTF: xyz direction, w the
            // bitangent sign), transformed like a direction. A mirroring node
            // flips the bitangent. Missing ones are generated below.
            if tan_acc != nil && vi < uint(tan_acc.count) {
                t: [4]f32
                _ = cgltf.accessor_read_float(tan_acc, vi, &t[0], 4)
                dir := skinned ? t.xyz : (world * [4]f32{t.x, t.y, t.z, 0}).xyz
                dir = linalg.normalize0(dir)
                w := t.w < 0 ? f32(-1) : f32(1)
                if !skinned && flip_winding do w = -w
                v.tangent = {dir.x, dir.y, dir.z, w}
            }
            append(&build.vertices, v)

            // Keep `skin` parallel to `vertices` whenever this build has any
            // skinned primitive at all.
            if skin == nil do continue
            sv: engine.Mesh_Skin_Vertex
            if skinned {
                // Joint indices are integers, read as integers. Blender writes
                // them as UNSIGNED_BYTE and other exporters as UNSIGNED_SHORT,
                // which accessor_read_uint widens for both.
                j: [4]u32
                _ = cgltf.accessor_read_uint(joint_acc, vi, &j[0], 4)
                _ = cgltf.accessor_read_float(weight_acc, vi, &sv.weights[0], 4)
                for k in 0 ..< 4 do sv.joints[k] = u16(j[k])
                // A zero-weight vertex would vanish at the origin. Pin it to
                // its first joint instead, which is what a rigid vertex means.
                if sv.weights[0] + sv.weights[1] + sv.weights[2] + sv.weights[3] <= 0 {
                    sv.weights[0] = 1
                }
            }
            for len(build.skin) < len(build.vertices) - 1 {
                append(&build.skin, engine.Mesh_Skin_Vertex{weights = {1, 0, 0, 0}})
            }
            append(&build.skin, sv)
        }

        first_index := len(bucket.indices)
        if prim.indices != nil {
            icount := uint(prim.indices.count)
            prim_indices := make([]u32, icount, context.temp_allocator)
            _ = cgltf.accessor_unpack_indices(prim.indices, raw_data(prim_indices), size_of(u32), icount)
            for idx in prim_indices {
                append(&bucket.indices, base_vertex + idx)
            }
        } else {
            for vi in 0 ..< u32(vcount) {
                append(&bucket.indices, base_vertex + vi)
            }
        }
        if flip_winding {
            for tri := first_index; tri + 2 < len(bucket.indices); tri += 3 {
                bucket.indices[tri + 1], bucket.indices[tri + 2] = bucket.indices[tri + 2], bucket.indices[tri + 1]
            }
        }
        if tan_acc == nil && uv_acc != nil {
            mesh_generate_tangents(build.vertices[base_vertex:], bucket.indices[first_index:], base_vertex)
        }
    }
    return true
}

// Per-vertex tangents for a primitive whose file has none: each triangle's
// tangent from its positions and uvs, summed per vertex, made orthogonal to
// the normal, with w the bitangent sign. A close approximation of the
// MikkTSpace tangents glTF asks for, which agrees with them on smooth and
// regularly mapped meshes. `indices` name vertices with `base` added.
mesh_generate_tangents :: proc(vertices: []gfx.Vertex, indices: []u32, base: u32) {
    tan := make([][3]f32, len(vertices), context.temp_allocator)
    bit := make([][3]f32, len(vertices), context.temp_allocator)
    for tri := 0; tri + 2 < len(indices); tri += 3 {
        i0, i1, i2 := indices[tri] - base, indices[tri + 1] - base, indices[tri + 2] - base
        if int(i0) >= len(vertices) || int(i1) >= len(vertices) || int(i2) >= len(vertices) do continue
        v0, v1, v2 := vertices[i0], vertices[i1], vertices[i2]
        e1 := v1.position - v0.position
        e2 := v2.position - v0.position
        du1, dv1 := v1.uv.x - v0.uv.x, v1.uv.y - v0.uv.y
        du2, dv2 := v2.uv.x - v0.uv.x, v2.uv.y - v0.uv.y
        det := du1 * dv2 - du2 * dv1
        if abs(det) < 1e-20 do continue
        r := 1 / det
        t := (e1 * dv2 - e2 * dv1) * r
        b := (e2 * du1 - e1 * du2) * r
        for i in ([3]u32{i0, i1, i2}) {
            tan[i] += t
            bit[i] += b
        }
    }
    for &v, i in vertices {
        n := v.normal
        // Gram-Schmidt: the tangent's part along the normal removed.
        t := tan[i] - n * linalg.dot(n, tan[i])
        tl := linalg.length(t)
        if tl < 1e-12 {
            v.tangent = {}
            continue
        }
        t /= tl
        w: f32 = linalg.dot(linalg.cross(n, t), bit[i]) < 0 ? -1 : 1
        v.tangent = {t.x, t.y, t.z, w}
    }
}

// Concatenate a build's buckets into the artifact blob and write it. A build
// with no triangles writes a header with zero counts: a part that draws
// nothing still has its file.
_mesh_write_artifact :: proc(path: string, build: ^_Mesh_Build) -> bool {
    vertices := &build.vertices
    total_indices := 0
    for &b in build.buckets {
        total_indices += len(b.indices)
    }
    indices := make([dynamic]u32, 0, total_indices, context.temp_allocator)
    submeshes := make([dynamic]engine.Mesh_Submesh, 0, len(build.buckets), context.temp_allocator)
    for &b in build.buckets {
        if len(b.indices) == 0 do continue
        append(&submeshes, engine.Mesh_Submesh{
            first_index = u32(len(indices)),
            index_count = u32(len(b.indices)),
        })
        append(&indices, ..b.indices[:])
    }
    if len(indices) == 0 do clear(vertices)

    // A skin that never reached every vertex would desync the parallel array,
    // so pad it before the counts are written.
    skinned := len(build.joint_names) > 0 && build.skin != nil && len(vertices) > 0
    if skinned {
        for len(build.skin) < len(vertices) {
            append(&build.skin, engine.Mesh_Skin_Vertex{weights = {1, 0, 0, 0}})
        }
    }
    name_blob := make([dynamic]u8, 0, 256, context.temp_allocator)
    if skinned {
        for n in build.joint_names {
            append(&name_blob, ..transmute([]u8)n)
            append(&name_blob, 0)
        }
    }

    header := engine.Mesh_Artifact_Header{
        vertex_count  = u32(len(vertices)),
        index_count   = u32(len(indices)),
        submesh_count = u32(len(submeshes)),

        joint_count      = skinned ? u32(len(build.joint_names)) : 0,
        joint_name_bytes = skinned ? u32(len(name_blob)) : 0,
    }
    copy(header.magic[:], engine.MESH_ARTIFACT_MAGIC)
    if len(vertices) > 0 do header.aabb_min, header.aabb_max = vertices[0].position, vertices[0].position
    for &v in vertices {
        header.aabb_min = linalg.min(header.aabb_min, v.position)
        header.aabb_max = linalg.max(header.aabb_max, v.position)
    }

    blob := make([dynamic]u8, 0, size_of(header) + len(vertices) * size_of(gfx.Vertex) + len(indices) * size_of(u32) + len(submeshes) * size_of(engine.Mesh_Submesh), context.temp_allocator)
    header_bytes := (^[size_of(engine.Mesh_Artifact_Header)]u8)(&header)
    append(&blob, ..header_bytes[:])
    vert_bytes := ([^]u8)(raw_data(vertices^))[:len(vertices) * size_of(gfx.Vertex)]
    append(&blob, ..vert_bytes)
    index_bytes := ([^]u8)(raw_data(indices))[:len(indices) * size_of(u32)]
    append(&blob, ..index_bytes)
    submesh_bytes := ([^]u8)(raw_data(submeshes))[:len(submeshes) * size_of(engine.Mesh_Submesh)]
    append(&blob, ..submesh_bytes)
    if skinned {
        skin_bytes := ([^]u8)(raw_data(build.skin))[:len(build.skin) * size_of(engine.Mesh_Skin_Vertex)]
        append(&blob, ..skin_bytes)
        ib_bytes := ([^]u8)(raw_data(build.inverse_binds))[:len(build.inverse_binds) * size_of(matrix[4, 4]f32)]
        append(&blob, ..ib_bytes)
        append(&blob, ..name_blob[:])
    }

    if write_err := os.write_entire_file(path, blob[:]); write_err != nil {
        fmt.printf("[Pipeline] Failed to write mesh artifact: %s\n", path)
        return false
    }
    return true
}
