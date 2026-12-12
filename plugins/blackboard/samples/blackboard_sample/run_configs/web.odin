package run

import rc "moonhug:editor/runconfig"

// The boot scene by its asset guid, so a rename or a move keeps the config valid.
SCENE :: "7f15bb0e-e2fa-4251-9df2-b324fbfbf722" // demo_slots.scene

// The sample as a browser page: `mh play blackboard_sample:web`.
main :: proc() {
	rc.play_web({out = "builds/blackboard_sample_web"}, SCENE)
}
