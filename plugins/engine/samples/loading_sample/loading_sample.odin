package loading_sample

// Sample content for loading and freeing assets
// (plugins/engine/docs/LoadingAssets.md): assets/demo_loading.scene loads level
// A, Space switches between two levels and E and K spawn and destroy an
// enemy prefab, each with a material and a texture of its own (loading_demo.odin).
// assets/build/run.buildprofile plays it through the app runner.

// Load-bearing: prebuild discovers packages by scanned DECLARATIONS.
LOADING_SAMPLE :: true
