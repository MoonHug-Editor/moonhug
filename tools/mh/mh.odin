package mh

// mh — the repo's build and run entry point.
//
//   odin run tools/mh -- <command>      works anywhere Odin does, no setup
//   make <command>                      the same thing, shorter, if you have make
//
// A tool, not a script: shell scripts need a .sh and a .bat to cover every
// platform, and the two drift. Odin is already a hard dependency of this repo,
// so one program covers all of them — the same reasoning run configs already
// use (moonhug/editor/runconfig).
//
// The Makefile only FORWARDS to these commands. It holds no build knowledge,
// so there is one definition of how this repo builds and it lives here.
//
// This tool imports nothing from the moonhug collection on purpose: it must
// compile before the repo does, and needs no -collection flag to run.

import "core:fmt"
import "core:os"
import "core:sys/posix"
import "core:strings"

VERSION :: "1.0.0"

Command :: struct {
	name:    string,
	summary: string,
	run:     proc(args: []string) -> int,
	// Commands that touch the repo run from its root, so relative paths mean
	// the same thing from any directory. help and setup do not: help needs no
	// repo at all, and setup only builds libraries in the Odin installation.
	in_repo: bool,
}

COMMANDS := []Command {
	{"setup", "build the vendored Odin libraries this repo links against", cmd_setup, false},
	{"run", "build and launch the editor (--opt=speed builds it optimized, --no-plugins runs the editor with no plugin in its scratch project)", cmd_run, true},
	{"debug", "build with -debug and launch the editor (--no-plugins as for run)", cmd_debug, true},
	{"build", "build the editor without launching it (--opt=speed builds it optimized, --no-plugins builds the editor with no plugin)", cmd_build, true},
	{"check-noplugins", "check that the editor shell builds with every plugin set aside: one row per stage, PASS or FAIL with the first errors", cmd_check_noplugins, true},
	{"play", "run a package's run configuration: mh play [pkg[:config]] [--dev|--run-only|--build-only] [--opt=speed]", cmd_play, true},
	{"web-libs", "build the libraries a browser build links (SDL, SDL_mixer, Box2D) with Emscripten, once per machine (--force rebuilds)", cmd_web_libs, true},
	{"check-web", "type-check the game for the browser target, as a browser build compiles it", cmd_check_web, true},
	{"test", "run the test suite (--name=pkg.test runs one)", cmd_test, true},
	{"test-asan", "run the test suite under AddressSanitizer, four times slower (--name=pkg.test runs one)", cmd_test_asan, true},
	{"test-scenarios", "run the editor scenarios: tests that drive the real editor (--name=<test> runs one, --jobs=<n> runs n at once (4), --show shows its window, --soak runs the soak alone)", cmd_test_scenarios, true},
	{"prebuild", "run the code generators only", cmd_prebuild, true},
	{"deps", "gather plugin dependencies into mh_plugin.json (names: only those)", cmd_deps, true},
	{"shaders", "recompile the built-in GLSL shaders", cmd_shaders, true},
	{"mcp", "build and run the MCP stdio shim", cmd_mcp, true},
	{"docs", "build the documentation site into builds/docs (--open opens it)", cmd_docs, true},
	{"clean", "remove the engine's and the project's builds/ (--all also removes the library cache)", cmd_clean, true},
	{"projects-new", "make a project that pins this engine's version: mh projects-new <folder> [--template=<name>] [--engine=<checkout>] [--version=<tag or commit>] (--engine uses a checkout, not an install of the version, --version names another version than this engine's)", cmd_projects_new, false},
	{"projects-add", "list an existing project folder: mh projects-add <folder>", cmd_projects_add, false},
	{"projects-remove", "take a project off the list, the folder stays: mh projects-remove <name or folder>", cmd_projects_remove, false},
	{"projects", "list the projects: name, state, folder, engine version", cmd_projects, false},
	{"projects-config", "change a project's settings: mh projects-config <name or folder> [--command=<line>] [--terminal=on|off] [--engine=<checkout>|pinned] [--version=<tag or commit>] (the command mh-hub runs, and its engine: a checkout for engine work, pinned for its own install of the version it names)", cmd_projects_config, false},
	{"engines", "list the engines installed for projects and the cached external dependencies (--prune removes unused engines, --prune-external unused dependencies, --remove=<install> and --remove-external=<name> one, --json for mh-hub)", cmd_engines, false},
	{"projects-open", "build and start a project's editor with its own engine: mh projects-open [name or folder]", cmd_projects_open, false},
	{"hub", "build mh-hub when its sources changed and start it", cmd_hub, false},
	{"hub-install", "add a MoonHug Hub app that runs mh hub in this checkout (~/Applications on macOS)", cmd_hub_install, false},
	{"hub-remove", "take the MoonHug Hub app away", cmd_hub_remove, false},
	{"help", "list these commands", cmd_help, false},
}

main :: proc() {
	raise_file_limit()
	refresh_odin_stamp()
	// EMSDK=../emsdk is relative to where mh was called. Emscripten runs its
	// own tools from other folders, so every child gets the full path.
	if sdk, found := os.lookup_env("EMSDK", context.temp_allocator); found && sdk != "" {
		if full, ok := abs_path(sdk); ok do os.set_env("EMSDK", full)
	}
	args := os.args[1:]
	if len(args) == 0 {
		os.exit(cmd_help(nil))
	}
	name := args[0]
	for c in COMMANDS {
		if c.name == name {
			if c.in_repo && !chdir_repo_root() do os.exit(1)
			os.exit(c.run(args[1:]))
		}
	}
	fmt.eprintfln("mh: unknown command %q", name)
	cmd_help(nil)
	os.exit(1)
}

cmd_help :: proc(args: []string) -> int {
	fmt.println("mh — MoonHug build tool")
	fmt.println()
	fmt.println("  odin run tools/mh -- <command>     (no dependencies)")
	fmt.println("  make <command>                     (same, if you have make)")
	fmt.println()
	for c in COMMANDS {
		fmt.printfln("  %-16s %s", c.name, c.summary)
	}
	fmt.println()
	fmt.println("First time in a fresh clone: run setup, then run.")
	return 0
}

// --- flags -----------------------------------------------------------------

// has_flag reports whether "--name" was passed.
has_flag :: proc(args: []string, name: string) -> bool {
	for a in args do if a == name do return true
	return false
}

// flag_value reads "--name=value", returning "" when absent.
flag_value :: proc(args: []string, name: string) -> string {
	prefix := strings.concatenate({name, "="}, context.temp_allocator)
	for a in args {
		if strings.has_prefix(a, prefix) do return a[len(prefix):]
	}
	return ""
}

// The compiler opens an object file per package and more while it links, and
// the editor's Reload Editor starts mh from a process with macOS's default soft
// limit of 256 open files, which the child inherits: "LLVM Error: Too many
// open files", or a `#load` that cannot open a file that is there. The soft
// limit goes up to the hard one, capped at what the kernel allows a process.
raise_file_limit :: proc() {
	when ODIN_OS == .Darwin || ODIN_OS == .Linux {
		limit: posix.rlimit
		if posix.getrlimit(.NOFILE, &limit) != .OK do return
		want := posix.rlim_t(65536)
		if limit.rlim_max < want do want = limit.rlim_max
		if limit.rlim_cur >= want do return
		limit.rlim_cur = want
		if posix.setrlimit(.NOFILE, &limit) != .OK {
			// macOS refuses a soft limit above kern.maxfilesperproc even when
			// the hard limit says unlimited: OPEN_MAX is what it always takes.
			limit.rlim_cur = 10240
			_ = posix.setrlimit(.NOFILE, &limit)
		}
	}
}
