package run

import rc "moonhug:editor/runconfig"

// The boot scene by its asset guid, so a rename or a move keeps the config valid.
SCENE :: "a36da951-1e7f-44b2-9158-5fad94af307f" // demo_loading.scene

// The sample as a browser page: `mh play loading_sample:web`.
main :: proc() {
	rc.play_web({out = "builds/loading_sample_web"}, SCENE)
}
