package run

import rc "moonhug:editor/runconfig"

// The sample as a browser page: `mh play save_sample:web`. The save is kept
// in the browser's storage.
SCENE :: "ecc827d0-508a-464d-b69c-c4ccab10d7a9" // demo_save.scene

main :: proc() {
	rc.play_web({out = "builds/save_sample_web"}, SCENE)
}
