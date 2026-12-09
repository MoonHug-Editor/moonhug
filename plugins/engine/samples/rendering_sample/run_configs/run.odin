package run

import rc "moonhug:editor/runconfig"

// The boot scene by its asset guid, so a rename or a move keeps the config valid.
SCENE :: "cd7a406e-fcb2-41b5-84f1-7995468c2b4b" // rendering_demo.scene

main :: proc() {
	rc.play({out = "builds/rendering_sample"}, SCENE)
}
