package run

import rc "moonhug:editor/runconfig"

// The boot scene by its asset guid, so a rename or a move keeps the config valid.
SCENE :: "3d000000-5ce0-4e00-8000-000000000001" // Main.scene

main :: proc() {
	rc.play({out = "builds/game"}, SCENE)
}
