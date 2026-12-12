package run

import rc "moonhug:editor/runconfig"

// The boot scene by its asset guid, so a rename or a move keeps the config valid.
SCENE :: "5d2e9c81-7a46-4f03-b1c8-92e05a4d7f36" // particles_samples.scene

// The sample as a browser page: `mh play particles_sample:web`.
main :: proc() {
	rc.play_web({out = "builds/particles_sample_web"}, SCENE)
}
