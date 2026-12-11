package run

import rc "moonhug:editor/runconfig"

// The rendering demo as a browser page: `mh play rendering_sample:web`.
SCENE :: "cd7a406e-fcb2-41b5-84f1-7995468c2b4b" // rendering_demo.scene

main :: proc() {
	rc.play_web({out = "builds/rendering_sample_web"}, SCENE)
}
