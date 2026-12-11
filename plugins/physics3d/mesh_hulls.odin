package physics3d

// Hull files: ordinary models whose every mesh is one convex hull, for
// MeshColliders a Rigidbody carries. A convex MeshCollider names one in
// `hulls` and builds one hull shape per mesh, in the space of the collider's
// own mesh. `hulls` may also name one part of any model, which is one hull:
// a low-poly collision mesh beside the visible one. The editor makes hull
// files with CoACD from a model's mesh (editor/hull_jobs.odin) and writes
// them as `.glb` beside the model, where they are committed like any model.
// A hand-made model works the same way. A game reads them as any model: it
// needs no CoACD and no extra file.

import "moonhug:packages/engine"

// The local id a `hulls` reference has when it names a whole hull file. An
// id above 0 names one part. The export ships every part of an asset a PPtr
// names with this id (moonhug/libs/catalog), since no reference names the
// parts one by one.
HULL_FILE :: engine.Local_ID(-1)

// The hulls `hulls` names: for a model, the positions of each of its
// meshes, for a part, its positions alone. Owned by the engine's geometry
// cache (engine.mesh_geometry), the outer slice temp-allocated. ok=false when
// the model or one of its meshes cannot be loaded, or when it has no mesh.
mesh_hulls :: proc(ref: engine.PPtr) -> (hulls: [][][3]f32, ok: bool) {
	if ref.local_id > 0 {
		geom := engine.mesh_geometry_of(ref) or_return
		out := make([][][3]f32, 1, context.temp_allocator)
		out[0] = geom.positions
		return out, true
	}
	if ref.local_id != HULL_FILE do return nil, false
	guid := ref.guid
	parts := engine.mesh_parts(guid)
	if len(parts) == 0 do return nil, false
	out := make([][][3]f32, len(parts), context.temp_allocator)
	for _, i in parts {
		geom := engine.mesh_geometry(guid, i32(i) + 1) or_return
		out[i] = geom.positions
	}
	return out, true
}
