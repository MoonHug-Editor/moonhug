package mh

// Engines (docs/core/Projects.md, "The engine of a project"). A project holds
// no engine. ProjectSettings/engine.json names a version, a release tag or a
// commit, and the project works through `engine`, a link git ignores.
//
// The machine keeps one clone of the engine repo, the store, and one git
// worktree of it per project at the project's version: the history is stored
// once, and every project has its own engine files, generated code and
// builds. For engine work the link points at a checkout instead
// (mh projects-config --engine).

import "core:encoding/json"
import "core:fmt"
import "core:hash"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strconv"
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

// Uncommitted changes in a store worktree (`git status --porcelain` lines).
// Empty when the worktree does not exist yet or is clean. Temp.
engine_worktree_changes :: proc(worktree: string) -> []string {
	if !os.is_dir(strings.concatenate({worktree, "/tools/mh"}, context.temp_allocator)) do return nil
	txt, code := run_capture("git", "-C", worktree, "status", "--porcelain", "--ignore-submodules=untracked")
	if code != 0 do return nil
	out := make([dynamic]string, context.temp_allocator)
	s := txt
	for line in strings.split_lines_iterator(&s) {
		trimmed := strings.trim_right(line, "\r\n")
		if trimmed == "" do continue
		append(&out, trimmed)
	}
	return out[:]
}

// Brings the project's worktree to its pinned version (or `pin_override` when
// set), making it when missing, and returns its folder. `local` is an engine
// checkout on this machine: a source of commits and of the built imgui library.
// With `discard`, resets and cleans uncommitted changes in the store worktree
// before checking out the target commit.
engine_install :: proc(project, local: string, pin_override := Engine_Pin{}, discard := false) -> (worktree: string, ok: bool) {
	pin := pin_override
	if pin.version == "" {
		pok: bool
		pin, pok = engine_pin_load(project)
		if !pok {
			fmt.eprintfln("mh: %s names no engine version (%s)", project, ENGINE_FILE)
			return "", false
		}
	}
	commit := engine_fetch(pin, local) or_return
	repo := engines_repo()
	worktree = engine_worktree_dir(project)
	if os.is_dir(strings.concatenate({worktree, "/tools/mh"}, context.temp_allocator)) {
		head, _ := run_capture("git", "-C", worktree, "rev-parse", "HEAD")
		if discard && is_store_worktree(worktree) {
			_ = run("git", "-C", worktree, "reset", "--hard", "-q")
			_ = run("git", "-C", worktree, "clean", "-fd", "-q")
		}
		if strings.trim_space(head) != commit {
			if run("git", "-C", worktree, "checkout", "-q", "--detach", commit) != 0 {
				fmt.eprintfln("mh: the engine at %s has changes, so it stays at its version", worktree)
				for line in engine_worktree_changes(worktree) do fmt.eprintfln("  %s", line)
				fmt.eprintln("mh: pass --discard to discard those changes and update")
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
	if !filepath.is_abs(target) {
		target = filepath.join({project, target}, context.temp_allocator) or_else target
		target, _ = filepath.clean(target, context.temp_allocator)
	}
	return target
}

// Installs the pinned engine and links it, for a project with no `engine`.
ensure_engine :: proc(project: string) -> bool {
	if _, err := os.lstat(strings.concatenate({project, "/engine"}, context.temp_allocator), context.temp_allocator); err == nil do return true
	worktree, ok := engine_install(project, engine_root())
	return ok && set_engine_link(project, worktree)
}

// What the project names and what it uses, as mh projects-config prints it.
project_engine_say :: proc(project: string) {
	pin, has_pin := engine_pin_load(project)
	fmt.printfln("mh: %s names the engine %s", project, pin.version if has_pin else "at no version")
	if current := engine_checkout(project); current != "" {
		fmt.printfln("mh: it uses the engine checkout at %s", current)
	} else if target, err := os.read_link(strings.concatenate({project, "/engine"}, context.temp_allocator), context.temp_allocator); err == nil {
		fmt.printfln("mh: it uses its own engine at %s", target)
	} else {
		fmt.println("mh: it has no engine yet, mh projects-config <project> --engine=pinned installs it")
	}
}

// A project's engine, for mh projects-config. `checkout` is an engine
// checkout's folder, for engine work, or "pinned": the project's own install
// of the version it names, installed when missing. `version` changes the
// named version only once the install succeeds, so a failed update never
// leaves ProjectSettings/engine.json out of sync with the engine worktree.
project_engine_set :: proc(project, checkout, version: string, discard := false) -> bool {
	if current := engine_checkout(project); current != "" && is_inner_project(project, current) {
		fmt.eprintfln("mh: %s sits inside the engine checkout %s and always uses it, its engine does not change", project, current)
		return false
	}
	checkout := checkout
	pinned := checkout == "pinned" || checkout == ""
	new_pin: Engine_Pin
	if version != "" {
		new_pin, _ = engine_pin_load(project)
		new_pin.version = version
		if new_pin.url == "" {
			if own, ok := engine_pin_of(engine_root()); ok do new_pin.url = own.url
		}
	}
	if !pinned {
		checkout, _ = abs_path(checkout, context.temp_allocator)
		if !os.is_dir(strings.concatenate({checkout, "/tools/mh"}, context.temp_allocator)) {
			fmt.eprintfln("mh: %s is not an engine checkout (no tools/mh)", checkout)
			return false
		}
	} else {
		worktree, ok := engine_install(project, engine_root(), new_pin, discard)
		if !ok do return false
		checkout = worktree
	}
	if !set_engine_link(project, checkout) do return false
	if !link_engine_to_project(checkout, project) do return false
	if version != "" {
		if !engine_pin_save(project, new_pin) do return false
	}
	if pinned {
		pin, has_pin := engine_pin_load(project)
		fmt.printfln("mh: %s uses its pinned engine, %s", project, version_short(pin.version if has_pin else ""))
	} else {
		fmt.printfln("mh: %s uses the engine checkout at %s", project, checkout)
	}
	return true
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

// One engine installed for a project.
Engine_Install :: struct {
	name:    string, // its folder's name in the store
	path:    string,
	version: string, // the tag at its commit, else its short commit
	project: string, // the project it is for, "" when not recorded
	in_use:  bool,
	linked:  bool, // the project's `engine` link points at it now
	size:    i64,
}

// An engine checkout that listed projects use.
Engine_Checkout :: struct {
	path:     string,
	version:  string,
	projects: []string, // their names in the list
	project_paths: []string, // their folders, in the same order
}

// What mh engines shows, and what mh-hub reads as --json.
Engines_Report :: struct {
	store:     string,
	size:      i64, // of the whole store
	installs:  []Engine_Install,
	checkouts: []Engine_Checkout,
	external:  []External_Entry,
}

// An engine's version as lists show it: the tag at its commit, else its
// short commit, "?" when it has no commit to read.
engine_version :: proc(dir: string) -> string {
	head, code := run_capture("git", "-C", dir, "rev-parse", "--short=8", "HEAD")
	if code != 0 do return "?"
	if tag := version_tag(dir); tag != "" do return tag
	return strings.trim_space(head)
}

// In use means the project's `engine` link points at the install, or the
// project uses a checkout for now and comes back to it. Temp.
engines_report :: proc() -> Engines_Report {
	r := Engines_Report{store = engines_dir()}
	installs := make([dynamic]Engine_Install, context.temp_allocator)
	for w in store_worktrees() {
		i := Engine_Install{name = filepath.base(w.path), path = w.path, version = engine_version(w.path), project = w.project, size = dir_size(w.path)}
		if w.project != "" && is_project(w.project) {
			target, err := os.read_link(strings.concatenate({w.project, "/engine"}, context.temp_allocator), context.temp_allocator)
			i.linked = err == nil && target == w.path
			i.in_use = err == nil && (i.linked || !is_store_worktree(target))
		}
		append(&installs, i)
	}
	r.installs = installs[:]
	checkouts := make([dynamic]Engine_Checkout, context.temp_allocator)
	for p in projects_load().projects {
		path := engine_checkout(p.path)
		if path == "" do continue
		found := -1
		for c, i in checkouts do if c.path == path do found = i
		if found < 0 {
			append(&checkouts, Engine_Checkout{path = path, version = engine_version(path)})
			found = len(checkouts) - 1
		}
		names := make([dynamic]string, context.temp_allocator)
		append(&names, ..checkouts[found].projects)
		append(&names, p.name)
		checkouts[found].projects = names[:]
		paths := make([dynamic]string, context.temp_allocator)
		append(&paths, ..checkouts[found].project_paths)
		append(&paths, p.path)
		checkouts[found].project_paths = paths[:]
	}
	r.checkouts = checkouts[:]
	r.external = externals_report()
	r.size = dir_size(r.store)
	return r
}

@(private = "file")
_install_remove :: proc(i: Engine_Install) -> bool {
	if i.in_use {
		fmt.eprintfln("mh: %s is in use by %s, so it stays", i.name, i.project)
		return false
	}
	if run("git", "-C", engines_repo(), "worktree", "remove", "--force", i.path) != 0 do return false
	_ = os.remove(strings.concatenate({i.path, ".project"}, context.temp_allocator))
	fmt.printfln("mh: removed %s", i.path)
	return true
}

// One release tag reported by `mh engines --versions`.
Engine_Version_Entry :: struct {
	tag:    string,
	commit: string,
	date:   string, // YYYY-MM-DD
}

Engine_Versions_Report :: struct {
	versions: []Engine_Version_Entry,
}

Engine_Dirty_Report :: struct {
	worktree: string,
	dirty:    bool,
	files:    []string,
}

// Release tags known to the engine store and this checkout, newest version
// first. With `fetch`, fetches tags from origin first. Temp.
engine_versions_list :: proc(fetch := false) -> Engine_Versions_Report {
	repos := make([dynamic]string, context.temp_allocator)
	store := engines_repo()
	if os.is_dir(store) do append(&repos, store)
	append(&repos, ".")

	if fetch {
		for repo in repos {
			_, _ = run_capture("git", "-C", repo, "fetch", "--tags", "--quiet")
		}
	}

	seen := make(map[string]bool, context.temp_allocator)
	out := make([dynamic]Engine_Version_Entry, context.temp_allocator)
	for repo in repos {
		txt, code := run_capture("git", "-C", repo, "tag", "--sort=-v:refname", "--format=%(refname:short)\t%(objectname:short=8)\t%(creatordate:short)")
		if code != 0 do continue
		s := txt
		for line in strings.split_lines_iterator(&s) {
			trimmed := strings.trim_space(line)
			if trimmed == "" do continue
			parts := strings.split(trimmed, "\t", context.temp_allocator)
			if len(parts) < 1 || parts[0] == "" do continue
			tag := parts[0]
			if seen[tag] do continue
			seen[tag] = true
			commit := parts[1] if len(parts) > 1 else ""
			date := parts[2] if len(parts) > 2 else ""
			append(&out, Engine_Version_Entry{tag = tag, commit = commit, date = date})
		}
	}
	slice.cold_sort_by(out[:], _version_entry_newer)
	return Engine_Versions_Report{versions = out[:]}
}

@(private = "file")
_version_entry_newer :: proc(a, b: Engine_Version_Entry) -> bool {
	pa, aok := _parse_semver(a.tag)
	pb, bok := _parse_semver(b.tag)
	if aok && bok {
		for k in 0 ..< 3 do if pa[k] != pb[k] do return pa[k] > pb[k]
	}
	if aok != bok do return aok
	return a.tag > b.tag
}

@(private = "file")
_parse_semver :: proc(tag: string) -> (v: [3]int, ok: bool) {
	s := strings.trim_prefix(tag, "v")
	parts := strings.split(s, ".", context.temp_allocator)
	if len(parts) != 3 do return {}, false
	for k in 0 ..< 3 {
		n, nok := strconv.parse_int(parts[k])
		if !nok do return {}, false
		v[k] = n
	}
	return v, true
}

// mh engines [--json] [--versions [--fetch]] [--prune] [--prune-external]
// [--remove=<install>] [--remove-external=<name>]: the engines installed for
// projects, the engine checkouts projects use, and the cached external
// dependencies.
// --versions lists release tags known to the store and checkout, newest first;
// --fetch pulls tags from origin before listing.
// --prune removes the installs no project uses: the project is gone, or has
// another engine. It leaves the dependencies, which cost a download or a long
// build to get back: --prune-external removes the built ones no engine on
// this machine uses. --remove and --remove-external take one, by the name
// the list shows, and refuse one that is in use.
cmd_engines :: proc(args: []string) -> int {
	if dirty_arg := flag_value(args, "--dirty"); dirty_arg != "" {
		project := ""
		list := projects_load()
		if i := projects_find(list, dirty_arg); i >= 0 {
			project = list.projects[i].path
		} else {
			project, _ = abs_path(dirty_arg, context.temp_allocator)
		}
		worktree := engine_worktree_dir(project)
		target_ver := flag_value(args, "--target")
		if target_ver == "" {
			if pin, pok := engine_pin_load(project); pok do target_ver = pin.version
		}
		needs_checkout := true
		if target_ver != "" && os.is_dir(strings.concatenate({worktree, "/tools/mh"}, context.temp_allocator)) {
			head, hcode := run_capture("git", "-C", worktree, "rev-parse", "HEAD")
			if hcode == 0 {
				target_commit := _store_commit(target_ver)
				if target_commit == "" {
					if c, ccode := run_capture("git", "rev-parse", "--verify", "-q", fmt.tprintf("%s^{{commit}}", target_ver)); ccode == 0 {
						target_commit = strings.trim_space(c)
					}
				}
				if target_commit != "" && strings.trim_space(head) == target_commit {
					needs_checkout = false
				}
			}
		}
		files := engine_worktree_changes(worktree) if needs_checkout else nil
		dr := Engine_Dirty_Report{
			worktree = worktree,
			dirty    = len(files) > 0,
			files    = files,
		}
		if has_flag(args, "--json") {
			data, err := json.marshal(dr, {pretty = true}, context.temp_allocator)
			if err != nil do return 1
			fmt.println(string(data))
			return 0
		}
		if !dr.dirty {
			fmt.printfln("mh: %s is clean", worktree)
			return 0
		}
		fmt.printfln("mh: %s has %d uncommitted change(s):", worktree, len(dr.files))
		for f in dr.files do fmt.printfln("  %s", f)
		return 0
	}
	if has_flag(args, "--versions") {
		vr := engine_versions_list(has_flag(args, "--fetch"))
		if has_flag(args, "--json") {
			data, err := json.marshal(vr, {pretty = true}, context.temp_allocator)
			if err != nil do return 1
			fmt.println(string(data))
			return 0
		}
		if len(vr.versions) == 0 {
			fmt.println("mh: no engine release tags found")
			return 0
		}
		for v in vr.versions {
			fmt.printfln("  %-12s %-12s %s", v.tag, v.date, v.commit)
		}
		return 0
	}
	r := engines_report()
	changed := false
	failed := false
	remove := flag_value(args, "--remove")
	remove_external := flag_value(args, "--remove-external")
	for i in r.installs {
		if (has_flag(args, "--prune") && !i.in_use) || (remove != "" && i.name == remove) {
			if _install_remove(i) do changed = true
			else do failed = true
		}
	}
	for e in r.external {
		if (has_flag(args, "--prune-external") && e.kind == "built" && !e.in_use) || (remove_external != "" && e.name == remove_external) {
			if external_remove(e) do changed = true
			else do failed = true
		}
	}
	if failed do return 1
	if changed do r = engines_report()
	if has_flag(args, "--json") {
		data, err := json.marshal(r, {pretty = true}, context.temp_allocator)
		if err != nil do return 1
		fmt.println(string(data))
		return 0
	}
	fmt.printfln("mh: the engine store is %s, %s", r.store, size_text(r.size))
	if len(r.installs) == 0 do fmt.println("mh: no engines installed for projects")
	for i in r.installs {
		fmt.printfln("  %-10s %-8s %9s  %s  for %s", i.version, "in use" if i.in_use else "unused", size_text(i.size), i.path, i.project if i.project != "" else "no recorded project")
	}
	for c in r.checkouts {
		fmt.printfln("  %-10s %-8s %9s  %s  used by %s", c.version, "checkout", "", c.path, strings.join(c.projects, ", ", context.temp_allocator))
	}
	if len(r.external) == 0 do fmt.println("mh: no external dependencies cached")
	for e in r.external {
		fmt.printfln("  %-44s %9s  %s", e.name, size_text(e.size), "downloads, shared by every engine" if e.kind == "downloads" else ("in use" if e.in_use else "unused"))
	}
	return 0
}
