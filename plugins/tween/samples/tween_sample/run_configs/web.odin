package run

import rc "moonhug:editor/runconfig"

// The boot scene by its asset guid, so a rename or a move keeps the config valid.
SCENE :: "00b9e2aa-40e2-42f7-a99e-22170d09e99c" // tween_demo.scene

// The sample as a browser page: `mh play tween_sample:web`.
main :: proc() {
	rc.play_web({out = "builds/tween_sample_web"}, SCENE)
}
