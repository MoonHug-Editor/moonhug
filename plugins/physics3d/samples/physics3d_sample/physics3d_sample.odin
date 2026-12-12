package physics3d_sample

// Sample content for the physics3d package (docs/core/Plugins.md):
// assets/physics3d_sample.scene is a ball going around a machine, one
// station per 3D physics feature, with exhibits on the floor in front
// (machine.odin has the scripts). assets/build/run.buildprofile plays it
// through the app runner (F3 in the app toggles collider wireframes).

// Load-bearing: prebuild discovers packages by scanned DECLARATIONS — a file
// with only a package clause is invisible to it.
PHYSICS3D_SAMPLE :: true
