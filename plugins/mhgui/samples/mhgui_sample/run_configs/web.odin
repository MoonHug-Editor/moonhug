package run

import rc "moonhug:editor/runconfig"

// The boot scene by its asset guid, so a rename or a move keeps the config valid.
SCENE :: "f2995ecf-519b-4ac2-9538-dfdaf5d97f4b" // ui_demo.scene

// The sample as a browser page: `mh play mhgui_sample:web`.
main :: proc() {
	rc.play_web({out = "builds/mhgui_sample_web"}, SCENE)
}
