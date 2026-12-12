package run

import rc "moonhug:editor/runconfig"

// The boot scene by its asset guid, so a rename or a move keeps the config valid.
SCENE :: "3eb32d59-e532-46ec-b195-a1c15cd2f971" // timeline_demo.scene

// The sample as a browser page: `mh play timeline_sample:web`.
main :: proc() {
	rc.play_web({out = "builds/timeline_sample_web"}, SCENE)
}
