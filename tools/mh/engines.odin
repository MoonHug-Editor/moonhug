package mh

// Engines (docs/core/Projects.md, "The engine of a project"). A project holds
// no engine. ProjectSettings/engine.json names a version, a release tag or a
// commit, and the project works through `engine`, a link git ignores.
//
// The machine keeps one clone of the engine repo, the store, and one git
// worktree of it per project at the project's version: the history is stored
// once, and every project has its own engine files, generated code and
// builds. For engine work the link points at a checkout instead
// (mh projects-engine).

import "core:encoding/json"
import "core:fmt"
import "core:hash"
import "core:os"
import "core:path/filepath"
import "core:strings"

// In the project, tracked.
ENGINE_FILE :: "ProjectSettings/engine.json"

Engine_Pin :: struct {
	version: string, // a release tag (v1.2.3) or a commit
	url:     string, // the engine repo the version comes from
}

// The store: MH_ENGINES, else ~/.moonhug/engines. Not the per-machine
// settings folder, whose path has a space on macOS that build scripts of
// vendored libraries do not all survive. Temp.
engines_dir :: proc() -> string {
	if dir, found := os.lookup_env("MH_ENGINES", context.temp_allocator); found && dir != "" do return dir
	home := os.get_env("HOME", context.temp_allocator)
	if home == "" do home = os.get_env("USERPROFILE", context.temp_allocator)
	return strings.concatenate({home, "/.moonhug/engines"}, context.temp_allocator)
}

// The store's clone, a bare repo: no files of its own, only worktrees. Temp.
engines_repo :: proc() -> string {
	return strings.concatenate({engines_dir(), "/moonhug.git"}, context.temp_allocator)
}

engines_worktrees :: proc() -> string {
	return strings.concatenate({engines_dir(), "/worktrees"}, context.temp_allocator)
}

engine_pin_load :: proc(project: string) -> (pin: Engine_Pin, ok: bool) {
	path := strings.concatenate({project, "/", ENGINE_FILE}, context.temp_allocator)
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return {}, false
	if uerr := json.unmarshal(data, &pin, allocator = context.temp_allocator); uerr != nil {
		fmt.eprintfln("mh: %s does not parse: %v", path, uerr)
		return {}, false
	}
	return pin, pin.version != ""
}

engine_pin_save :: proc(project: string, pin: Engine_Pin) -> bool {
	path := strings.concatenate({project, "/", ENGINE_FILE}, context.temp_allocator)
	data, merr := json.marshal(pin, {pretty = true}, context.temp_allocator)
	if merr != nil do return false
	return write_text(path, strings.concatenate({string(data), "\n"}, context.temp_allocator))
}

// What a project made from the engine at `dir` pins: the version tag on its
// commit, else the commit, and its origin remote, in the form anyone can
// read. Temp.
engine_pin_of :: proc(dir: string) -> (pin: Engine_Pin, ok: bool) {
	head, code := run_capture("git", "-C", dir, "rev-parse", "HEAD")
	if code != 0 do return {}, false
	pin.version = strings.trim_space(head)
	if tag := version_tag(dir); tag != "" do pin.version = tag
	if url, ucode := run_capture("git", "-C", dir, "remote", "get-url", "origin"); ucode == 0 do pin.url = public_url(strings.trim_space(url))
	return pin, true
}

// A GitHub remote in its https form, which needs no SSH key to read:
// git@github.com:owner/repo.git and ssh://git@github.com/owner/repo.git
// become https://github.com/owner/repo.git. Any other url stays. Temp.
public_url :: proc(url: string) -> string {
	for prefix in ([2]string{"git@github.com:", "ssh://git@github.com/"}) {
		if strings.has_prefix(url, prefix) do return strings.concatenate({"https://github.com/", url[len(prefix):]}, context.temp_allocator)
	}
	return url
}

// A version as lists show it: a tag as it is, a commit cut to 8 characters.
version_short :: proc(version: string) -> string {
	if len(version) != 40 do return version
	for ch in version do if !(ch >= '0' && ch <= '9') && !(ch >= 'a' && ch <= 'f') do return version
	return version[:8]
}

// The commit of `version` in the store, "" when the store does not have it.
@(private = "file")
_store_commit :: proc(version: string) -> string {
	state, stdout, _, err := os.process_exec({command = {"git", "-C", engines_repo(), "rev-parse", "--verify", "-q", fmt.tprintf("%s^{{commit}}", version)}}, context.temp_allocator)
	if err != nil || state.exit_code != 0 do return ""
	return strings.trim_space(string(stdout))
}

// Makes the store when missing and brings `pin.version` into it: from `local`,
// an engine checkout on this machine that may hold commits not pushed yet,
// then from the pin's url. Returns the version's commit.
engine_fetch :: proc(pin: Engine_Pin, local: string) -> (commit: string, ok: bool) {
	repo := engines_repo()
	if !os.is_dir(repo) {
		source := local if local != "" else pin.url
		if source == "" {
			fmt.eprintfln("mh: %s names no url to get the engine from", ENGINE_FILE)
			return "", false
		}
		_ = os.make_directory_all(engines_dir())
		fmt.printfln("mh: cloning the engine into %s", repo)
		if run("git", "clone", "--bare", "-q", source, repo) != 0 do return "", false
		if pin.url != "" do _ = run("git", "-C", repo, "remote", "set-url", "origin", pin.url)
	}
	if c := _store_commit(pin.version); c != "" do return c, true
	if local != "" {
		// Branches and tags, then a detached HEAD, which no branch names.
		_ = run("git", "-C", repo, "fetch", "-q", local, "+refs/heads/*:refs/remotes/local/*", "+refs/tags/*:refs/tags/*")
		_ = run("git", "-C", repo, "fetch", "-q", local, "HEAD")
		if c := _store_commit(pin.version); c != "" do return c, true
	}
	if pin.url != "" {
		fmt.printfln("mh: fetching the engine from %s", pin.url)
		_ = run("git", "-C", repo, "fetch", "-q", pin.url, "+refs/heads/*:refs/remotes/origin/*", "+refs/tags/*:refs/tags/*")
		if c := _store_commit(pin.version); c != "" do return c, true
	}
	fmt.eprintfln("mh: the engine version %s is not in %s: push it, or name another in %s", pin.version, pin.url if pin.url != "" else "the store", ENGINE_FILE)
	return "", false
}

// True when `path` is one of the store's worktrees.
is_store_worktree :: proc(path: string) -> bool {
	context.allocator = context.temp_allocator
	root, _ := filepath.clean(engines_worktrees())
	clean, _ := filepath.clean(path)
	return strings.has_prefix(clean, strings.concatenate({root, "/"}))
}

// The project's worktree in the store: the one its `engine` link points at,
// else the one recorded for it (the link names a checkout, or the project's
// Makefile made it under its own name), else <folder name>-<hash of the
// project's path>. Temp.
engine_worktree_dir :: proc(project: string) -> string {
	link := strings.concatenate({project, "/engine"}, context.temp_allocator)
	if target, err := os.read_link(link, context.temp_allocator); err == nil && is_store_worktree(target) do return target
	for w in store_worktrees() do if w.project == project do return w.path
	context.allocator = context.temp_allocator
	return fmt.tprintf("%s/%s-%08x", engines_worktrees(), filepath.base(project), hash.fnv32a(transmute([]u8)project))
}

// Brings the project's worktree to its pinned version, making it when
// missing, and returns its folder. `local` is an engine checkout on this
// machine: a source of commits and of the built imgui library.
engine_install :: proc(project, local: string) -> (worktree: string, ok: bool) {
	pin, pok := engine_pin_load(project)
	if !pok {
		fmt.eprintfln("mh: %s names no engine version (%s)", project, ENGINE_FILE)
		return "", false
	}
	commit := engine_fetch(pin, local) or_return
	repo := engines_repo()
	worktree = engine_worktree_dir(project)
	if os.is_dir(strings.concatenate({worktree, "/tools/mh"}, context.temp_allocator)) {
		head, _ := run_capture("git", "-C", worktree, "rev-parse", "HEAD")
		if strings.trim_space(head) != commit {
			if run("git", "-C", worktree, "checkout", "-q", "--detach", commit) != 0 {
				fmt.eprintfln("mh: the engine at %s has changes, so it stays at its version", worktree)
				return "", false
			}
			fmt.printfln("mh: the engine of %s is now at %s", project, version_short(pin.version))
		}
	} else {
		_ = os.make_directory_all(engines_worktrees())
		// A worktree whose folder was deleted by hand is still on git's list.
		_ = run("git", "-C", repo, "worktree", "prune")
		fmt.printfln("mh: installing the engine %s for %s", version_short(pin.version), project)
		if run("git", "-C", repo, "worktree", "add", "-q", "--detach", worktree, commit) != 0 do return "", false
	}
	engine_record(worktree, project)
	// The submodule the editor build needs, and what it builds, both from
	// the store (external.odin). The others are fetched by what uses them.
	if !external_submodule(worktree, IMGUI_PATH, local) {
		fmt.eprintfln("mh: cannot fetch the engine's submodule %s into %s", IMGUI_PATH, worktree)
		return "", false
	}
	if local != "" do external_sync(local)
	external_sync(worktree)
	when ODIN_OS != .Windows {
		if !has_imgui_library(worktree) do fmt.printfln("mh: no imgui library is built on this machine yet, make setup in %s builds it", project)
	}
	return worktree, true
}

// Writes down which project an install is for, beside its folder, for
// mh engines. Nothing happens for an engine outside the store, or a record
// that says so already. A record that named another folder, now gone, is a
// project that moved, and its entry in the project list gets the new folder.
engine_record :: proc(engine, project: string) {
	if !is_store_worktree(engine) do return
	clean, _ := filepath.clean(engine, context.temp_allocator)
	file := strings.concatenate({clean, ".project"}, context.temp_allocator)
	before := ""
	if data, err := os.read_entire_file(file, context.temp_allocator); err == nil do before = strings.trim_space(string(data))
	if before == project do return
	_ = write_text(file, project)
	// The project moved: its entry in the list moves too.
	if before == "" || is_project(before) || !projects_lock() do return
	defer projects_unlock()
	list := projects_load()
	for &p in list.projects {
		if p.path != before do continue
		p.path = project
		if projects_save(list) do fmt.printfln("mh: the project moved from %s, its entry in the list follows", before)
		return
	}
}

// Points a project's `engine` link at `target`. Only a link is replaced: a
// real folder there is an engine someone put in by hand.
set_engine_link :: proc(project, target: string) -> bool {
	link := strings.concatenate({project, "/engine"}, context.temp_allocator)
	if info, err := os.lstat(link, context.temp_allocator); err == nil {
		if info.type != .Symlink {
			fmt.eprintfln("mh: %s is a real folder, not a link, so it stays", link)
			return false
		}
		if current, rerr := os.read_link(link, context.temp_allocator); rerr == nil && current == target do return true
		if derr := os.remove(link); derr != nil {
			fmt.eprintfln("mh: cannot replace the link %s: %v", link, derr)
			return false
		}
	}
	if err := os.symlink(target, link); err != nil {
		fmt.eprintfln("mh: cannot link %s to %s: %v", link, target, err)
		return false
	}
	return true
}

// The checkout a project's `engine` link points at, "" when it points at the
// project's worktree in the store, or `engine` is no link. Temp.
engine_checkout :: proc(project: string) -> string {
	link := strings.concatenate({project, "/engine"}, context.temp_allocator)
	target, err := os.read_link(link, context.temp_allocator)
	if err != nil || is_store_worktree(target) do return ""
	return target
}

// Installs the pinned engine and links it, for a project with no `engine`.
ensure_engine :: proc(project: string) -> bool {
	if _, err := os.lstat(strings.concatenate({project, "/engine"}, context.temp_allocator), context.temp_allocator); err == nil do return true
	worktree, ok := engine_install(project, engine_root())
	return ok && set_engine_link(project, worktree)
}

// mh projects-engine <name or folder> [<checkout> | --pinned] [--version=<tag or commit>]
// With no option it says what the project pins and what it uses. --pinned
// installs the pinned version and uses it. --version changes the pin first.
// <checkout> uses an engine checkout, for engine work.
cmd_projects_engine :: proc(args: []string) -> int {
	if len(args) == 0 || strings.has_prefix(args[0], "--") {
		fmt.eprintln("mh: mh projects-engine <project name or folder> [<engine checkout> | --pinned] [--version=<tag or commit>]")
		return 1
	}
	list := projects_load()
	project: string
	if i := projects_find(list, args[0]); i >= 0 {
		project = list.projects[i].path
	} else {
		project, _ = abs_path(args[0], context.temp_allocator)
	}
	if !is_project(project) {
		fmt.eprintfln("mh: %s is not a project", project)
		return 1
	}
	checkout := ""
	pinned := false
	for a in args[1:] {
		switch {
		case a == "--pinned":
			pinned = true
		case strings.has_prefix(a, "--version="):
			pin, _ := engine_pin_load(project)
			pin.version = a[len("--version="):]
			if pin.url == "" {
				if own, ok := engine_pin_of(engine_root()); ok do pin.url = own.url
			}
			if !engine_pin_save(project, pin) do return 1
			pinned = true
		case strings.has_prefix(a, "--"):
			fmt.eprintfln("mh: mh projects-engine takes <checkout>, --pinned and --version=<tag or commit>, not %s", a)
			return 1
		case:
			checkout, _ = abs_path(a, context.temp_allocator)
		}
	}
	if checkout != "" && pinned {
		fmt.eprintln("mh: name a checkout, or --pinned or --version, not both")
		return 1
	}
	pin, has_pin := engine_pin_load(project)
	if checkout == "" && !pinned {
		fmt.printfln("mh: %s pins the engine %s", project, pin.version if has_pin else "at no version")
		if current := engine_checkout(project); current != "" {
			fmt.printfln("mh: it uses the engine checkout at %s", current)
		} else if target, err := os.read_link(strings.concatenate({project, "/engine"}, context.temp_allocator), context.temp_allocator); err == nil {
			fmt.printfln("mh: it uses its own engine at %s", target)
		} else {
			fmt.println("mh: it has no engine yet, mh projects-engine <project> --pinned installs it")
		}
		return 0
	}
	if checkout != "" {
		if !os.is_dir(strings.concatenate({checkout, "/tools/mh"}, context.temp_allocator)) {
			fmt.eprintfln("mh: %s is not an engine checkout (no tools/mh)", checkout)
			return 1
		}
	} else {
		worktree, ok := engine_install(project, engine_root())
		if !ok do return 1
		checkout = worktree
	}
	if !set_engine_link(project, checkout) do return 1
	if !link_engine_to_project(checkout, project) do return 1
	if pinned {
		fmt.printfln("mh: %s uses its pinned engine, %s", project, version_short(pin.version if has_pin else ""))
	} else {
		fmt.printfln("mh: %s uses the engine checkout at %s", project, checkout)
	}
	return 0
}

Store_Worktree :: struct {
	path:    string,
	project: string, // the project it was installed for, "" when not recorded
}

// The worktrees in the store, each with its project record. Temp.
store_worktrees :: proc() -> []Store_Worktree {
	out := make([dynamic]Store_Worktree, context.temp_allocator)
	entries, err := os.read_all_directory_by_path(engines_worktrees(), context.temp_allocator)
	if err != nil do return out[:]
	for e in entries {
		if e.type != .Directory do continue
		path := strings.concatenate({engines_worktrees(), "/", e.name}, context.temp_allocator)
		w := Store_Worktree{path = path}
		if data, rerr := os.read_entire_file(strings.concatenate({path, ".project"}, context.temp_allocator), context.temp_allocator); rerr == nil {
			w.project = strings.trim_space(string(data))
		}
		append(&out, w)
	}
	return out[:]
}

// mh engines [--prune] [--prune-external]: the store's worktrees, each with
// its version and its project, then the cached external dependencies. In use
// means the project's `engine` link points at the worktree, or the project
// uses a checkout for now and comes back to it. --prune removes the rest:
// the project is gone, or has another engine. It leaves the dependencies,
// which cost a download or a long build to get back: --prune-external
// removes the built ones no engine on this machine uses.
cmd_engines :: proc(args: []string) -> int {
	prune := has_flag(args, "--prune")
	worktrees := store_worktrees()
	if len(worktrees) == 0 do fmt.printfln("mh: no engines installed in %s", engines_dir())
	for w in worktrees {
		version := "?"
		if head, code := run_capture("git", "-C", w.path, "rev-parse", "--short=8", "HEAD"); code == 0 {
			version = strings.trim_space(head)
			if tag := version_tag(w.path); tag != "" do version = tag
		}
		used := false
		if w.project != "" && is_project(w.project) {
			target, err := os.read_link(strings.concatenate({w.project, "/engine"}, context.temp_allocator), context.temp_allocator)
			used = err == nil && (target == w.path || !is_store_worktree(target))
		}
		fmt.printfln("  %-10s %-8s %s  for %s", version, "in use" if used else "unused", w.path, w.project if w.project != "" else "no recorded project")
		if prune && !used {
			if run("git", "-C", engines_repo(), "worktree", "remove", "--force", w.path) != 0 do return 1
			_ = os.remove(strings.concatenate({w.path, ".project"}, context.temp_allocator))
			fmt.printfln("mh: removed %s", w.path)
		}
	}
	return externals_list(has_flag(args, "--prune-external"))
}
