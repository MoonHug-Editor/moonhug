package physics3d

// Hull files: ordinary models whose every mesh is one convex hull, for
// MeshColliders a Rigidbody carries. A convex MeshCollider names one in
// `hulls` and builds one hull shape per mesh, in the space of the collider's
// own mesh. The editor makes them with CoACD from a model's mesh
// (editor/hull_jobs.odin) and writes them as `.glb` beside the model, where
// they are committed like any model. A hand-made model works the same way.
// A game reads them as any model: it needs no CoACD and no extra file.

import "moonhug:packages/engine"

// The hulls of a hull model: the positions of each of its meshes, owned by
// the engine's geometry cache (engine.mesh_geometry). The outer slice is
// temp-allocated. ok=false when the model or one of its meshes cannot be
// loaded, or when it has no mesh.
mesh_hulls :: proc(guid: engine.Asset_GUID) -> (hulls: [][][3]f32, ok: bool) {
	parts := engine.mesh_parts(guid)
	if len(parts) == 0 do return nil, false
	out := make([][][3]f32, len(parts), context.temp_allocator)
	for _, i in parts {
		geom := engine.mesh_geometry(guid, i32(i) + 1) or_return
		out[i] = geom.positions
	}
	return out, true
}
