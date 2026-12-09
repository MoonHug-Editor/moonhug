package run

import rc "moonhug:editor/runconfig"

// Boots the Player setting's boot scene.
main :: proc() {
	rc.play({out = "builds/game"})
}
