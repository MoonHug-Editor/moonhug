package run

import rc "moonhug:editor/runconfig"

// The demo with no keys, to check a build (loading_demo.odin, Autoplay): the
// levels switch by themselves, the log says what each leaves loaded, and the
// game quits after a few.
SCENE :: "d6511751-a293-49ff-9843-03b1816e4033" // demo_loading_autoplay.scene

main :: proc() {
	rc.play({package_path = "moonhug/packages/app", out = "builds/loading_sample_autoplay"}, SCENE)
}
