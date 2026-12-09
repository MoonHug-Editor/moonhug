package run

import rc "moonhug:editor/runconfig"

main :: proc() {
	rc.play({out = "builds/game"})
}
