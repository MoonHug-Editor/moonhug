package run

import rc "moonhug:editor/runconfig"

// The sample as a browser page: `mh play physics2d_sample:web`.
SCENE :: "5addeff6-c57f-4ee7-ad67-1a35dfc96b8b" // physics2d_sample.scene

main :: proc() {
	rc.play_web({out = "builds/physics2d_sample_web"}, SCENE)
}
