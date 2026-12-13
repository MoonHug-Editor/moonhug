package main_wrapper

// The program a build profile builds when the package it sits in declares no
// `main` (a sample, a plugin's demo): the standalone player and nothing else.
// Prebuild writes its loop, registration and update dispatch beside this file
// for the build's plugin set, as it does for a game package. It sits outside
// moonhug/packages, so it is no Sim Host and no game of the project.
main :: proc() {
	__standalone_run()
}
