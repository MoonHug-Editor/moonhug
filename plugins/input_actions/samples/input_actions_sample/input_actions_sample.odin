package input_actions_sample

// Sample content for the input_actions plugin (plugins/input_actions/docs/_index.md):
// assets/demo_input.scene is a capsule that moves and jumps by actions
// (input_demo.odin), with prompts that follow the device in use, a controls
// screen that rebinds (input_demo_controls.odin), an on-screen stick and
// button for a touch screen, and a second capsule a second player joins with
// another device (input_demo_join.odin). assets/InputDemo.asset holds the actions,
// Tools~/gen_demo_scene.py writes the scene, and assets/build/run.buildprofile
// plays the scene through the app runner.

// Load-bearing: prebuild discovers packages by scanned DECLARATIONS.
INPUT_ACTIONS_SAMPLE :: true
