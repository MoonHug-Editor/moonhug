package build_steps

// The build step of the version_stamp plugin. A build profile runs it as
// "version_stamp/version_stamp" (docs/core/Plugins.md, "Build steps").

import "core:fmt"
import "moonhug:editor/builder"

// Shows the engine's version in a corner of the game. Before the build it
// passes the version to the compiler as the constant MH_ENGINE_VERSION and
// adds this plugin to the build: the plugin's code makes a canvas with the
// text at play (version_stamp.odin). A build without the step holds neither.
@(build_step)
version_stamp :: proc(b: ^builder.Build) {
	version := builder.engine_version()
	switch b.moment {
	case .Before:
		if version == "" do return
		builder.step_add_flag(b, fmt.tprintf("-define:MH_ENGINE_VERSION=%s", version))
		builder.step_add_plugin(b, "version_stamp")
	case .After:
		fmt.printf("version_stamp: MoonHug %s in %s\n", version, b.result.out)
	}
}
