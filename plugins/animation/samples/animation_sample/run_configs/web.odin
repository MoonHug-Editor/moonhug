package run

import rc "moonhug:editor/runconfig"

// The sample as a browser page: `mh play animation_sample:web`.
SCENE :: "ebe94cf6-07c5-4733-a3f2-0e61dff07161" // animation_demo.scene

main :: proc() {
	rc.play_web({out = "builds/animation_sample_web"}, SCENE)
}
