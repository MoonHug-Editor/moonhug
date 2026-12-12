package profile

// The one runner of build profiles (docs/core/Plugins.md, "Run
// configurations"): `profile --profile=<project relative path> [flags]`.
// mh play and the editor's Play button compile this file with -file, the way
// they compile a run config program, and pass the flags they pass one.

import "core:fmt"
import "core:os"
import rc "moonhug:editor/runconfig"

main :: proc() {
	path := rc.profile_arg()
	if path == "" {
		fmt.eprintf("run config: no build profile, pass --profile=<project relative path>\n")
		os.exit(1)
	}
	rc.play_profile(path)
}
