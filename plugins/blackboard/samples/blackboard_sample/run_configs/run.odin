package run

import rc "moonhug:editor/runconfig"

// The boot scene by its asset guid, so a rename or a move keeps the config valid.
SCENE :: "7f15bb0e-e2fa-4251-9df2-b324fbfbf722" // demo_slots.scene

main :: proc() {
	rc.play({out = "builds/blackboard_sample"}, SCENE)
}
