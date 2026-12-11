package run

import rc "moonhug:editor/runconfig"

// The sample as a browser page: `mh play physics3d_sample:web`.
SCENE :: "09aa3e56-5ba6-4a03-92c6-daecd52ca205" // physics3d_sample.scene

main :: proc() {
	rc.play_web({out = "builds/physics3d_sample_web"}, SCENE)
}
