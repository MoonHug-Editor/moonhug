package run

import rc "moonhug:editor/runconfig"

// The boot scene by its asset guid, so a rename or a move keeps the config valid.
SCENE :: "a36da951-1e7f-44b2-9158-5fad94af307f" // demo_loading.scene

main :: proc() {
	rc.play({package_path = "moonhug/packages/app", out = "builds/loading_sample"}, SCENE)
}
