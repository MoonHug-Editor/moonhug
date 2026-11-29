---
title: "Meshes"
description: "How 3D meshes are imported from glTF and rendered through the MeshFilter and MeshRenderer components"
weight: 100
tags: ["meshes", "rendering", "assets", "engine"]
path: engine/concepts/rendering
---

3D meshes imported from glTF and rendered via MeshFilter + MeshRenderer.
Part of the [SDL3 Renderer](SDL3Renderer.md) work — pipeline details and
history live there.

## Authoring

- Put a `.glb` under `assets/` (a `.gltf` + external `.bin` pair also works,
  but the `.bin` gets its own harmless guid/meta from the AssetDB walk —
  prefer `.glb`).
- The asset pipeline imports it automatically (importer "mesh"); the project
  inspector shows `MeshSettings{scale}` — a uniform import scale.
- Add **MeshFilter** (pick the mesh — the Object Picker lists only
  glb/gltf via the field's `ext:` tag) and **MeshRenderer** (a `materials`
  list of [Material](Materials.md) assets, one per submesh; missing/empty
  entries render white, lit) to a transform.
- MeshRenderer's `cast_shadows` (On, Off, Double_Sided, Shadows_Only) and `reflections` (Visible, Hidden) pick the passes it draws in ([Layers](Layers.md#pass-flags)).

MeshFilter references the mesh DATA, MeshRenderer decides how
it draws (via its Materials — submesh i uses `materials[i]`).

## Import behavior

One import writes the whole-model artifact plus one **part** artifact per
glTF mesh:

- **Whole model** (`MeshFilter.part == 0`, the default): all triangle
  primitives BAKED (node world transforms applied) into one vertex blob.
- **Parts** (`MeshFilter.part == N` = glTF mesh N−1): that mesh's primitives
  in NODE-LOCAL space — the transform hierarchy positions them at draw time,
  so animated node transforms move real geometry. A model dropped into a
  scene has its mesh nodes on their parts.

Each part and clip has an id, its sub-asset id, kept in the model's import settings:

- ids match by name across reimports, each old entry at most once, so meshes or animations that share a name keep their own ids in file order
- a first import gives part i the id i + 1, every later new part or clip takes `MeshSettings.next_id`, which only grows: an id a removed part or clip held is never given to another one, so a reference to it stays broken instead of naming a newcomer
- a meta written before `next_id` starts it above every part and clip id it lists
- a mesh with no triangles (points or lines only) still gets its part file, with zero vertices, indices and submeshes. It loads and draws nothing
- a model with a skin has one more sub-asset, its skeleton: the bones as a list of names, parents and rest poses, in its own file. Its id is `MeshSettings.skeleton`, taken from `next_id` at the first import that finds a skin and kept after that. A [Skeleton](components/Skeleton.md) component names it, and the Project window lists it under the model as `Skeleton`. The file holds no mesh data and loads with no GPU device

In both, indices are grouped **by glTF material** into submeshes (primitives
sharing a material merge into one submesh, ordered by first appearance;
across the file for the whole model, within the mesh for a
part):

- missing normals → flat `{0,0,1}` (fine for the unlit shader)
- missing uvs → zero
- uvs are taken as-authored and mesh draws sample with REPEAT wrap (the glTF
  default) — models with UVs outside [0,1] (offset islands, tiling) render
  correctly; sprites/batch quads still sample CLAMP
- negative-scale nodes → triangle winding flipped (front faces survive a
  future backface-culling switch)
- vertex format = `gfx.Vertex` (position, normal, uv, color, tangent) — normals feed
  the built-in lit shader, tangents decode normal maps
- tangents: the file's `TANGENT` attribute when present (xyz direction, w the bitangent sign, transformed like a direction and flipped by a mirroring node), else generated per triangle from positions and uvs and made orthogonal to the normal (`importers.mesh_generate_tangents`), close to the MikkTSpace tangents glTF asks for. A primitive without uvs gets none, and shaders fall back to a frame from screen-space derivatives
- glTF materials also define the submesh split (see "Materials and images" below)

`multimat_cube.glb` (assets/meshes) is a generated two-material test model:
4 side faces = submesh 0, top+bottom = submesh 1.

## Materials and images

A model's import makes each glTF material a [Material](Materials.md) sub-asset of the model (`engine.gltf_material`), and each image the file holds inside it (in a buffer, or as a data URI) a texture sub-asset. The Project window lists them under the model after its skeleton, an unnamed material as `material_<index>` and an unnamed image as `image_<index>`.

- a material's map on an image the file holds names the model's image sub-asset. A map on an image the file names by path names that file beside the model, as an asset of its own
- their ids come from `next_id` and match by name across reimports, as parts do (`MeshSettings.materials`, `MeshSettings.textures`)
- the objects a drop builds take the model's materials in their renderers' slots, one per submesh
- they are read-only. To change one, Duplicate it into a `.mat` file (an image into a `.png` or `.jpg`) and point the slot at the copy. A prefab made of the dropped model keeps the changed slots for every instance
- an image of the model has texture settings of its own, the ones a texture file has (`MeshSettings.textures[i].settings`). Selecting the image in the Project window shows them under the model's import settings, and Apply reimports: max size scales the image down at that import, filter, wrap and mipmaps apply when it loads. A new image starts at the defaults, and a reimport keeps what was set
- `textured_quads.gltf` (tests/fixtures/meshes) is the test model: two materials, an image in a buffer view, one as a data URI, one by path

## Skinned models

A model with a skin imports its bones as a skeleton, the rig alone, and the scene built from it has a [Skeleton](components/Skeleton.md) on the model's root object:

```
File                       Scene
Armature                   Character     Skeleton
├── Body      skinned      ├── Body      MeshFilter, SkinnedMeshRenderer
└── root      joint        └── Sword     MeshFilter, MeshRenderer, BoneAttachment bone hand_r
    └── hand_r  joint
        └── Sword  mesh
```

- **A bone** is a joint of a skin, or a node between a joint and a joint above it. Every skin of the file goes into the one skeleton.
- **A node above the bones** is no bone. Its position, rotation and scale are folded into the top bone under it: into that bone's rest pose, and into its keys in every clip. A clip that animates such a node has the top bone's position and rotation sampled with that motion in them, 30 times a second and at every key.
- **A uniform scale above the bones**, the 0.01 on the armature of a rig made in centimetres, stays on no bone. It goes into the positions of the bones under it and into the bind matrices, so a bone keeps the scale its own node has.
- **A scale above the bones that differs by axis, or a mirror,** cannot be folded. The import fails with a message that names the bone: apply the scale in the modelling tool.
- **A node above the bones is an object** only when something other than skinned meshes is under it. The bones do not hang under it either way.
- **A node under a bone that is no bone** is an object under the model's root with a [BoneAttachment](components/BoneAttachment.md). A bone that draws a mesh itself gets such an object too, named `<bone> Mesh`.
- **A namespace before the bones' names**, `mixamorig:` in `mixamorig:Hips`, is stripped or kept by the model's `strip_namespaces` setting. Auto, the default, strips it when the bones have one namespace or none, as a rig from Mixamo has, so two downloads with `mixamorig:` and `mixamorig1:` give the same names. With several namespaces, such as `hero:` and `enemy:` in a file with two rigs, Auto keeps them, since each tells whose bone it is. Off keeps them always, On strips them always.
- **Bone names are unique** in the skeleton: a second bone of a name gets `_2`, and a node with no name is `node_<its index>`. A mesh's joints and a clip's rows use these names.
- **The import scale** applies to bone positions, to clip position keys and to object positions, as it does to vertices.
- **A node stored as a matrix** is read as the position, rotation and scale the matrix holds.
- **A file with clips and no mesh** is a clip library. The nodes its clips animate are taken as bones, and its clips play on the skeleton of another model with those bone names.

The import is tested against the Khronos glTF-Asset-Generator's skin set and against files with a scaled armature and with matrix wrapper nodes: every skinned vertex is checked against where the file puts it, at rest and through each clip.

Limits:

- A mesh drawn under two different skins is bound to the first.
- Two characters in one file become one skeleton with two trees, and a bone name both have gets `_2` in the second.
- In a clip library, a node above the bones that the clips animate is taken as a bone, since the file has no skin to say otherwise. Its row finds no bone on a character and is left out.
- Morph targets and Draco-compressed files are not imported.

## Artifact format

`library/artifacts/<xx>/<key>.bin` (whole model, content-addressed — see the README's library section) and a sibling `<key>_s<part id>.bin` per part (the part's sub-asset file, see [Sub-asset files](../../../docs/core/AssetPipeline.md#sub-asset-files)), little-endian, same layout (see `asset_importer_mesh.odin`):

```
"MHMESH2\0" | vertex_count u32 | index_count u32 | submesh_count u32 |
aabb_min [3]f32 | aabb_max [3]f32 |
vertices [vertex_count]gfx.Vertex | indices [index_count]u32 |
submeshes [submesh_count]{first_index u32, index_count u32}
```

v2 added the submesh table; stale v1 artifacts fail the magic check and
`mesh_load` reimports from source automatically.

The AABB is computed at import and kept CPU-side by the mesh cache — it's
what makes Scene window picking and the selection outline cheap (no runtime
vertex data on the CPU).

## Runtime

`mesh_load(guid, part)` (plugins/engine/mesh.odin) mirrors the texture cache: artifact → GPU buffers + submesh table, cached by (guid, part). A missing whole-model artifact or a stale file (fresh clone, cleaned `library/`, format bump) triggers a reimport from the source glTF. A part file missing beside a present whole-model artifact is reported once and not reimported (see [Reading artifacts](../../../docs/core/AssetPipeline.md#reading-artifacts)). An empty part returns false without a report. Headless contexts (tests) get a graceful `false` — no GPU device
required to load scenes that contain mesh components. Rendering draws each
submesh as an index-range `gfx.draw_mesh` with its own material state.
