package build_runner

// The one runner of build profiles (docs/core/Plugins.md, "Build
// profiles"): `profile --profile=<project relative path> [flags]`. mh play
// and the editor compile this file with -file and pass it their flags.

import "core:fmt"
import "core:os"
import "moonhug:editor/builder"

main :: proc() {
	path := builder.profile_arg()
	if path == "" {
		fmt.eprintf("build: no build profile, pass --profile=<project relative path>\n")
		os.exit(1)
	}
	builder.play_profile(path)
}
