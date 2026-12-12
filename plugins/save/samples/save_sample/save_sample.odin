package save_sample

// Sample content for the save plugin (plugins/save/docs/_index.md):
// assets/demo_save.scene is a capsule on a grid of cells, each actor carrying
// the script that saves and loads its own state (save_demo.odin), and
// assets/build/run.buildprofile plays it through the app runner.

// Load-bearing: prebuild discovers packages by scanned DECLARATIONS.
SAVE_SAMPLE :: true
