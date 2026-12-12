package run

import rc "moonhug:editor/runconfig"

// The boot scene by its asset guid, so a rename or a move keeps the config valid.
SCENE :: "18446b78-a423-4f06-92d3-6724e1ba7169" // demo_input.scene

// The sample as a browser page: `mh play input_actions_sample:web`.
main :: proc() {
	rc.play_web({out = "builds/input_actions_sample_web"}, SCENE)
}
