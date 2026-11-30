package run

import rc "moonhug:editor/runconfig"

// The boot scene by its asset guid, so a rename or a move keeps the config valid.
SCENE :: "ecc827d0-508a-464d-b69c-c4ccab10d7a9" // demo_save.scene

main :: proc() {
	rc.play({package_path = "moonhug/packages/app", out = "builds/save_sample"}, SCENE)
}
