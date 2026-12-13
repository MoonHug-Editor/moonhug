package mh

// Running other programs, finding things on disk. The pieces every command
// needs and neither Odin's core nor a shell gives us portably.

import "../../moonhug/prebuild/gen_core"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:time"

// Appended to every binary this tool produces, so one spelling names one file
// on every platform. Windows `odin build` also refuses an extension-less -out.
EXE :: ".exe" when ODIN_OS == .Windows else ""

// Flags every package in this repo needs. One definition — commands never
// repeat them.
COLLECTION :: "-collection:moonhug=moonhug"
IGNORE_ATTRS :: "-ignore-unknown-attributes"

// The prebuild's list of every declared attribute (attributes_gen), the file
// builder.attributes_flag reads too.
CUSTOM_ATTRIBUTES_FILE :: "builds/custom_attributes.txt"

// -custom-attribute with the prebuild's list: the compiler accepts the
// engine's attributes and reports any other unknown one. Before the first
// prebuild there is no list, and every unknown attribute is ignored.
attributes_flag :: proc() -> string {
	data, err := os.read_entire_file(CUSTOM_ATTRIBUTES_FILE, context.temp_allocator)
	if err != nil || len(data) == 0 do return IGNORE_ATTRS
	return fmt.tprintf("-custom-attribute:%s", string(data))
}

// Unused imports and variables are compile errors here. They accumulate
// silently otherwise — a moved call leaves its import behind and nothing ever
// says so.
//
// Only this check, not full -vet: -vet-shadowing fires on `if x, ok := v.(T)`
// chains, where each branch reopens `ok` in its own scope, which is the
// idiomatic spelling and appears throughout the inspector and scene code.
// -vet-cast is also out — it reports the transmute in window_animation.odin as
// unneeded, but Asset_GUID is a distinct [16]u8 and Odin has no cast for that.
VET :: "-vet-unused"

// The imgui bindings link their library and libc++ from several packages, and
// the macOS linker notes each duplicate. Harmless, and it would hide a real
// warning, so the note is turned off for the builds that link imgui.
when ODIN_OS == .Darwin {
	LINK_QUIET :: "-extra-linker-flags:-Wl,-no_warn_duplicate_libraries"
} else {
	LINK_QUIET :: ""
}

// Appends the flags every editor, test and scenario build passes.
// `link` adds linker flags of the build's own: Odin takes
// -extra-linker-flags once, so they join LINK_QUIET's.
append_repo_flags :: proc(cmd: ^[dynamic]string, link := "") {
	append(cmd, attributes_flag(), COLLECTION, VET)
	switch {
	case LINK_QUIET != "" && link != "": append(cmd, fmt.tprintf("%s %s", LINK_QUIET, link))
	case LINK_QUIET != "":               append(cmd, LINK_QUIET)
	case link != "":                     append(cmd, fmt.tprintf("-extra-linker-flags:%s", link))
	}
}

// run executes a command to completion with this process's stdio, so compiler
// diagnostics and program output reach the terminal unbuffered and in order.
// Returns its exit code, or -1 when it could not start.
// Where run sends a command's output: the terminal, or the log file of a
// command that prints only its own summary (mh check-noplugins).
run_log: ^os.File

// The command as the system starts it. On Windows a program named by a
// repo-relative path ("builds/tools/prebuild.exe") becomes "./builds/...":
// Windows finds the plain form only through its search of the current
// directory, which NoDefaultCurrentDirectoryInExePath turns off (some shells
// and agents set it), and then nothing mh built would start. A bare name
// (odin, cmake) is still looked up on PATH.
@(private = "file")
_startable :: proc(command: []string) -> []string {
	when ODIN_OS == .Windows {
		program := command[0]
		if strings.contains_rune(program, '/') && !strings.has_prefix(program, ".") && !filepath.is_abs(program) {
			out := make([]string, len(command), context.temp_allocator)
			copy(out, command)
			out[0] = strings.concatenate({"./", program}, context.temp_allocator)
			return out
		}
	}
	return command
}

run :: proc(command: ..string) -> int {
	out := run_log if run_log != nil else os.stdout
	errs := run_log if run_log != nil else os.stderr
	p, err := os.process_start({command = _startable(command), stdout = out, stderr = errs, stdin = os.stdin})
	if err != nil {
		fmt.eprintfln("mh: cannot start %s: %v", command[0], err)
		return -1
	}
	state, werr := os.process_wait(p)
	if werr != nil {
		fmt.eprintfln("mh: wait failed for %s: %v", command[0], werr)
		return -1
	}
	return state.exit_code
}

// run_capture is `run` with both streams captured instead of shown, for a
// tool whose output is the product (odin doc). Captured stderr is printed
// when the command fails, so a failure is still readable. `out` is on the
// context allocator and the caller deletes it.
run_capture :: proc(command: ..string) -> (out: string, code: int) {
	state, stdout, stderr, err := os.process_exec({command = _startable(command)}, context.allocator)
	defer delete(stderr)
	if err != nil {
		fmt.eprintfln("mh: cannot run %s: %v", command[0], err)
		return "", -1
	}
	if state.exit_code != 0 && len(stderr) > 0 do fmt.eprint(string(stderr))
	return string(stdout), state.exit_code
}

// run_env is `run` with an explicit environment, for launching the editor
// with the variables it reads back (MH_LAUNCH, see launch_editor).
run_env :: proc(env: []string, command: ..string) -> int {
	p, err := os.process_start({command = _startable(command), env = env, stdout = os.stdout, stderr = os.stderr, stdin = os.stdin})
	if err != nil {
		fmt.eprintfln("mh: cannot start %s: %v", command[0], err)
		return -1
	}
	state, werr := os.process_wait(p)
	if werr != nil {
		fmt.eprintfln("mh: wait failed for %s: %v", command[0], werr)
		return -1
	}
	return state.exit_code
}

// run_in is `run` with a working directory, for the vendored library builds
// that only work from their own source folder.
run_in :: proc(dir: string, command: ..string) -> int {
	p, err := os.process_start({command = command, working_dir = dir, stdout = os.stdout, stderr = os.stderr, stdin = os.stdin})
	if err != nil {
		fmt.eprintfln("mh: cannot start %s in %s: %v", command[0], dir, err)
		return -1
	}
	state, werr := os.process_wait(p)
	if werr != nil {
		fmt.eprintfln("mh: wait failed for %s: %v", command[0], werr)
		return -1
	}
	return state.exit_code
}

// step runs a command and reports failure with the stage that failed, so a
// broken chain names its own broken link.
step :: proc(what: string, command: ..string) -> bool {
	if code := run(..command); code != 0 {
		fmt.fprintfln(run_log if run_log != nil else os.stderr, "mh: %s failed (exit %d)", what, code)
		return false
	}
	return true
}

// have reports whether an executable is on PATH. Replaces the shell's
// `command -v`, which has no Windows equivalent — this is why the optional
// shader step could only ever be guarded from sh.
have :: proc(tool: string) -> bool {
	path, found := os.lookup_env("PATH", context.temp_allocator)
	if !found do return false
	sep := ";" when ODIN_OS == .Windows else ":"
	name := strings.concatenate({tool, EXE}, context.temp_allocator)
	for dir in strings.split(path, sep, context.temp_allocator) {
		if dir == "" do continue
		p, err := filepath.join({dir, name}, context.temp_allocator)
		if err == nil && os.exists(p) do return true
	}
	return false
}

// newer_than reports whether `out` exists and was written after `src`. False
// when either cannot be read, so an unreadable file rebuilds rather than
// silently keeping stale output.
newer_than :: proc(out, src: string) -> bool {
	out_t, oerr := os.modification_time_by_path(out)
	if oerr != nil do return false
	src_t, serr := os.modification_time_by_path(src)
	if serr != nil do return false
	return time.diff(src_t, out_t) > 0
}

// The Odin installation's vendor/ tree, for the libraries setup builds.
// ODIN_ROOT is filled in by the compiler, so this needs no `odin root` call.
odin_vendor :: proc(rest: ..string) -> string {
	parts := make([dynamic]string, context.temp_allocator)
	append(&parts, ODIN_ROOT, "vendor")
	append(&parts, ..rest)
	joined, _ := filepath.join(parts[:], context.temp_allocator)
	return joined
}

// The engine: the checkout this mh was built from, two folders above its
// source. Every build path here is relative to it, so commands run from it
// whatever directory invoked them, a project folder included.
ENGINE_SOURCE :: #directory

engine_root :: proc() -> string {
	context.allocator = context.temp_allocator
	clean, _ := filepath.clean(ENGINE_SOURCE, context.temp_allocator)
	return filepath.dir(filepath.dir(clean))
}

// The project the commands work on, absolute: holds packages/, assets/,
// ProjectSettings/, UserSettings/ and library/. Set by chdir_repo_root.
PROJECT := ""

// The project, by the first rule that names one (docs/core/Projects.md):
// MH_PROJECT, then the project folder the command runs in (`start`, the
// working directory when empty), then the project folder the engine sits in,
// then the project the engine's moonhug/packages link points into, then a
// project inside the engine (the demo), then the engine's own moonhug/ folder
// when moonhug/packages is a real folder.
find_project :: proc(engine: string, start := "") -> (project: string, ok: bool) {
	context.allocator = context.temp_allocator
	if env, found := os.lookup_env("MH_PROJECT", context.temp_allocator); found && env != "" {
		abs, _ := filepath.abs(env, context.temp_allocator)
		return abs, true
	}
	from := start
	if from == "" do from, _ = os.get_working_directory(context.temp_allocator)
	// A project whose engine link points at a checkout elsewhere is above the
	// working directory only. One with its engine inside is above the engine too.
	// Inside the engine only a project whose engine is that engine counts, so a
	// template folder is never taken for one.
	for first in ([]string{from, engine}) {
		if first == "" do continue
		dir := first
		for {
			inside := dir == engine || strings.has_prefix(dir, strings.concatenate({engine, "/"}))
			if is_project(dir) && (!inside || is_inner_project(dir, engine)) do return dir, true
			parent := filepath.dir(dir)
			if parent == dir do break
			dir = parent
		}
	}
	link, _ := filepath.join({engine, PACKAGES_DIR}, context.temp_allocator)
	if target, err := os.read_link(link, context.temp_allocator); err == nil {
		if !filepath.is_abs(target) do target, _ = filepath.join({filepath.dir(link), target}, context.temp_allocator)
		clean, _ := filepath.clean(target, context.temp_allocator)
		return filepath.dir(clean), true
	}
	if entries, err := os.read_all_directory_by_path(engine, context.temp_allocator); err == nil {
		for e in entries {
			if e.type == .Directory && is_inner_project(e.fullpath, engine) do return e.fullpath, true
		}
	}
	own, _ := filepath.join({engine, "moonhug"}, context.temp_allocator)
	if is_project(own) do return own, true
	return "", false
}

// A project inside an engine checkout whose `engine` link points at that
// checkout, as the demo's committed `engine -> ..` does. Its engine is always
// the checkout around it.
is_inner_project :: proc(dir, engine: string) -> bool {
	if !is_project(dir) do return false
	link := filepath.join({dir, "engine"}, context.temp_allocator) or_else ""
	target, err := os.read_link(link, context.temp_allocator)
	if err != nil do return false
	if !filepath.is_abs(target) do target = filepath.join({dir, target}, context.temp_allocator) or_else target
	a, _ := filepath.clean(target, context.temp_allocator)
	b, _ := filepath.clean(engine, context.temp_allocator)
	return a == b
}

// A project folder holds packages/ and ProjectSettings/.
is_project :: proc(dir: string) -> bool {
	return os.is_dir(filepath.join({dir, "packages"}, context.temp_allocator) or_else "") && os.is_dir(filepath.join({dir, "ProjectSettings"}, context.temp_allocator) or_else "")
}

// Points the engine's moonhug/packages at the project's packages/, the one
// link through which the engine compiles a project's plugins. A real folder
// there is the engine's own project and is left alone.
link_engine_to_project :: proc(engine, project: string) -> bool {
	link := filepath.join({engine, PACKAGES_DIR}, context.temp_allocator) or_else ""
	packages := filepath.join({project, "packages"}, context.temp_allocator) or_else ""
	if packages == link do return true
	// Relative from the link's real folder. The engine is reached through
	// the project's engine link, so both sides are resolved first.
	link_dir: string
	{
		context.allocator = context.temp_allocator
		link_dir = gen_core.RealPath(filepath.dir(link))
	}
	want, rerr := filepath.rel(link_dir, gen_core.RealPath(packages), context.temp_allocator)
	if rerr != nil {
		fmt.eprintfln("mh: no relative path from %s to %s", link_dir, packages)
		return false
	}
	if info, err := os.lstat(link, context.temp_allocator); err == nil {
		if info.type != .Symlink {
			fmt.eprintfln("mh: %s is a real folder, so the engine cannot build the project at %s", link, project)
			return false
		}
		if current, lerr := os.read_link(link, context.temp_allocator); lerr == nil && current == want do return true
		if derr := os.remove(link); derr != nil {
			fmt.eprintfln("mh: cannot replace the link %s: %v", link, derr)
			return false
		}
	}
	if err := os.symlink(want, link); err != nil {
		fmt.eprintfln("mh: cannot link %s to %s: %v", link, want, err)
		return false
	}
	fmt.printfln("mh: the engine now builds the project at %s", project)
	return true
}

// Enters the engine and finds the project. Children (the editor, tests,
// scenarios, game builds) get the project as MH_PROJECT.
chdir_repo_root :: proc() -> bool {
	root := engine_root()
	// Read before the engine is entered: the folder the command runs in can be
	// the project.
	invoked_in, _ := os.get_working_directory(context.temp_allocator)
	if err := os.set_working_directory(root); err != nil {
		fmt.eprintfln("mh: cannot enter the engine at %s: %v", root, err)
		return false
	}
	project, ok := find_project(root, invoked_in)
	if !ok {
		fmt.eprintln("mh: no project: run mh in a project folder, set MH_PROJECT, or make one with mh projects-new")
		return false
	}
	if !link_engine_to_project(root, project) do return false
	// A project that moved: its install's record follows it, as the link above did.
	engine_record(root, project)
	external_sync(root)
	PROJECT = strings.clone(project, context.allocator)
	os.set_env("MH_PROJECT", PROJECT)
	return true
}

// A path in the project. Temp.
project_path :: proc(rel: string) -> string {
	return filepath.join({PROJECT, rel}, context.temp_allocator) or_else rel
}
