package mh

// External dependencies of the engine, shared by every engine folder on the
// machine (docs/core/Projects.md, "External dependencies"). The store keeps,
// in external/:
//
//   git/<name>.git                    one repo per dependency: an engine's
//                                     submodule takes its objects from it,
//                                     so nothing is downloaded twice
//   <name>-<commit>-<os>-<arch>/      what a dependency builds, once: the
//                                     imgui library, the CoACD tool, the
//                                     Tracy client
//
// An engine that has a built file and finds none in the store copies it in.
// An engine that has none links the store's. The engine checkout takes part
// like any install.

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:time"

IMGUI_PATH :: "moonhug/external/odin-imgui"
TRACY_PATH :: "moonhug/external/tracy"
COACD_PATH :: "plugins/physics3d/external/CoACD"

// <os>-<arch> as `uname` spells it, the form the CoACD tool's folder has.
EXTERNAL_PLATFORM :: ODIN_OS_STRING + "-" + ("arm64" when ODIN_ARCH == .arm64 else "x86_64")
COACD_TOOL :: "plugins/physics3d/external/bin/" + EXTERNAL_PLATFORM + "/coacd" + EXE

external_dir :: proc() -> string {
	return strings.concatenate({engines_dir(), "/external"}, context.temp_allocator)
}

// A dependency's name from its submodule path: the folder, lower case. Temp.
external_name :: proc(path: string) -> string {
	return strings.to_lower(filepath.base(path), context.temp_allocator)
}

// The commit of the dependency an engine uses: the submodule's checkout when
// it has one, else the commit the engine's own commit names. "" for none.
external_commit :: proc(engine, path: string) -> string {
	sub := strings.concatenate({engine, "/", path}, context.temp_allocator)
	if os.exists(strings.concatenate({sub, "/.git"}, context.temp_allocator)) {
		if out, code := run_capture("git", "-C", sub, "rev-parse", "HEAD"); code == 0 do return strings.trim_space(out)
	}
	state, stdout, _, err := os.process_exec({command = {"git", "-C", engine, "rev-parse", "--verify", "-q", fmt.tprintf("HEAD:%s", path)}}, context.temp_allocator)
	if err != nil || state.exit_code != 0 do return ""
	return strings.trim_space(string(stdout))
}

// The store folder of what the dependency at `path` builds, for the commit
// `engine` uses: <name>-<12 characters of the commit>-<os>-<arch>. "" when
// the engine has no such dependency. Temp.
external_built :: proc(engine, path: string) -> string {
	commit := external_commit(engine, path)
	if len(commit) < 12 do return ""
	return fmt.tprintf("%s/%s-%s-%s", external_dir(), external_name(path), commit[:12], EXTERNAL_PLATFORM)
}

// One file an engine builds and the store shares. An engine that has it as a
// real file gives the store a copy when the store has none. An engine that
// has none gets a link to the store's. True when the engine has the file.
@(private = "file")
_share :: proc(engine_file, store_file: string) -> bool {
	info, err := os.lstat(engine_file, context.temp_allocator)
	if err == nil && info.type == .Symlink && !os.exists(engine_file) {
		// A link to a store folder that was pruned.
		_ = os.remove(engine_file)
		err = .Not_Exist
	}
	if err == nil {
		if info.type == .Regular && !os.exists(store_file) {
			context.allocator = context.temp_allocator
			_ = os.make_directory_all(filepath.dir(store_file))
			// Copied under another name first, so a reader never sees half a file.
			part := strings.concatenate({store_file, ".part"})
			if os.copy_file(part, engine_file) == nil {
				_ = os.rename(part, store_file)
			}
		}
		return true
	}
	if !os.exists(store_file) do return false
	{
		context.allocator = context.temp_allocator
		_ = os.make_directory_all(filepath.dir(engine_file))
	}
	if os.symlink(store_file, engine_file) == nil do return true
	// No links, as on Windows without Developer Mode: a copy.
	return os.copy_file(engine_file, store_file) == nil
}

// Shares what `engine` has built with the store, and links what the store
// has into `engine`. Cheap, so every command that builds runs it.
external_sync :: proc(engine: string) {
	// The imgui library. Windows needs none: the submodule ships its own.
	when ODIN_OS != .Windows {
		if built := external_built(engine, IMGUI_PATH); built != "" {
			dir := strings.concatenate({engine, "/", IMGUI_PATH}, context.temp_allocator)
			names := make([dynamic]string, context.temp_allocator)
			for from in ([2]string{dir, built}) {
				entries, err := os.read_all_directory_by_path(from, context.temp_allocator)
				if err != nil do continue
				for e in entries {
					if !strings.has_prefix(e.name, "imgui_") || filepath.ext(e.name) != ".a" do continue
					seen := false
					for n in names do if n == e.name do seen = true
					if !seen do append(&names, e.name)
				}
			}
			for n in names {
				_share(strings.concatenate({dir, "/", n}, context.temp_allocator), strings.concatenate({built, "/", n}, context.temp_allocator))
			}
		}
	}
	// The CoACD tool, for engines that have the physics3d plugin.
	if os.is_dir(strings.concatenate({engine, "/plugins/physics3d/external"}, context.temp_allocator)) {
		if built := external_built(engine, COACD_PATH); built != "" {
			_share(strings.concatenate({engine, "/", COACD_TOOL}, context.temp_allocator), strings.concatenate({built, "/coacd", EXE}, context.temp_allocator))
		}
	}
}

// The submodule name and url of the submodule at `path`, from the engine's
// .gitmodules.
@(private = "file")
_submodule :: proc(engine, path: string) -> (name, url: string, ok: bool) {
	file := strings.concatenate({engine, "/.gitmodules"}, context.temp_allocator)
	out, code := run_capture("git", "config", "-f", file, "--get-regexp", `^submodule\..*\.path$`)
	if code != 0 do return
	for line in strings.split_lines(out, context.temp_allocator) {
		key, _, value := strings.partition(strings.trim_space(line), " ")
		if value != path do continue
		name = strings.trim_suffix(strings.trim_prefix(key, "submodule."), ".path")
		u, ucode := run_capture("git", "config", "-f", file, fmt.tprintf("submodule.%s.url", name))
		if ucode != 0 do return
		return name, strings.trim_space(u), true
	}
	return
}

@(private = "file")
_has_commit :: proc(repo, commit: string) -> bool {
	state, _, _, err := os.process_exec({command = {"git", "-C", repo, "cat-file", "-e", fmt.tprintf("%s^{{commit}}", commit)}}, context.temp_allocator)
	return err == nil && state.exit_code == 0
}

// Checks out the submodule at `path` of `engine` from the store's repo of
// that dependency, a clone between two folders of this machine. The store's
// repo gets the commit first, and only that commit, not its history: from
// `local`, an engine checkout that may have it, else from the dependency's
// own url. So a second engine downloads nothing.
external_submodule :: proc(engine, path, local: string) -> bool {
	name, url, found := _submodule(engine, path)
	commit := external_commit(engine, path)
	if !found || commit == "" do return true // this engine version has no such dependency
	repo := fmt.tprintf("%s/git/%s.git", external_dir(), external_name(path))
	// A commit is asked for by id, which a repo serves when told to.
	BY_ID :: "git -c uploadpack.allowAnySHA1InWant=true upload-pack"
	if !os.is_dir(repo) {
		_ = os.make_directory_all(strings.concatenate({external_dir(), "/git"}, context.temp_allocator))
		if run("git", "init", "-q", "--bare", repo) != 0 do return false
		_ = run("git", "-C", repo, "config", "uploadpack.allowAnySHA1InWant", "true")
	}
	if !_has_commit(repo, commit) && local != "" {
		// The checkout's own copy of the submodule.
		module := fmt.tprintf("%s/.git/modules/%s", local, name)
		if !os.is_dir(module) do module = fmt.tprintf("%s/%s", local, path)
		if os.exists(strings.concatenate({module, "/HEAD"}, context.temp_allocator)) || os.exists(strings.concatenate({module, "/.git"}, context.temp_allocator)) {
			_, _, _, _ = os.process_exec({command = {"git", "-C", repo, "fetch", "-q", "--depth", "1", "--upload-pack", BY_ID, module, commit}}, context.temp_allocator)
		}
	}
	if !_has_commit(repo, commit) {
		fmt.printfln("mh: downloading %s", url)
		if run("git", "-C", repo, "fetch", "-q", "--depth", "1", url, commit) != 0 {
			// A server that gives no commit by id: its branches and tags.
			_ = run("git", "-C", repo, "fetch", "-q", url, "+refs/heads/*:refs/remotes/origin/*", "+refs/tags/*:refs/tags/*")
		}
	}
	if _has_commit(repo, commit) {
		// A branch for the commit: the store's repo keeps it, and a clone gets it.
		_ = run("git", "-C", repo, "update-ref", fmt.tprintf("refs/heads/mh/%s", commit), commit)
		ok := run("git", "-C", engine, "submodule", "--quiet", "init", path) == 0
		ok = ok && run("git", "-C", engine, "config", fmt.tprintf("submodule.%s.url", name), repo) == 0
		// Git clones a submodule from a folder only when told it may.
		ok = ok && run("git", "-C", engine, "-c", "protocol.file.allow=always", "submodule", "--quiet", "update", path) == 0
		if ok do return true
		_ = run("git", "-C", engine, "config", fmt.tprintf("submodule.%s.url", name), url)
	}
	return run("git", "-C", engine, "submodule", "update", "--init", "-q", path) == 0
}

// The Tracy client library for a profiling build: the engine's own when it
// is newer than its build script, else the store's, built there first when
// missing, from the tracy submodule. The engine gets a copy, not a link: `mh clean` empties builds/.
tracy_client :: proc() -> bool {
	fresh :: proc(lib: string) -> bool {
		built, berr := os.modification_time_by_path(lib)
		script, serr := os.modification_time_by_path(TRACY_SCRIPT)
		return berr == nil && serr == nil && time.diff(script, built) >= 0
	}
	if fresh(TRACY_LIB) do return true
	built := external_built(".", TRACY_PATH)
	if built == "" do return step("tracy client", "sh", TRACY_SCRIPT, TRACY_LIB)
	shared := strings.concatenate({built, "/libtracy.a"}, context.temp_allocator)
	if !fresh(shared) {
		// Its source is fetched only now: an engine that never builds the
		// client holds no copy of it.
		if !os.exists(TRACY_PATH + "/public/TracyClient.cpp") && !external_submodule(".", TRACY_PATH, "") do return false
		_ = os.make_directory_all(built)
		if !step("tracy client", "sh", TRACY_SCRIPT, shared) do return false
	}
	_ = os.make_directory_all("builds/tracy")
	if err := os.copy_file(TRACY_LIB, shared); err != nil {
		fmt.eprintfln("mh: cannot copy %s to %s: %v", shared, TRACY_LIB, err)
		return false
	}
	return true
}

// The size of everything below `dir`, links not followed.
dir_size :: proc(dir: string) -> (size: i64) {
	entries, err := os.read_all_directory_by_path(dir, context.temp_allocator)
	if err != nil do return 0
	for e in entries {
		path := strings.concatenate({dir, "/", e.name}, context.temp_allocator)
		info, lerr := os.lstat(path, context.temp_allocator)
		if lerr != nil do continue
		#partial switch info.type {
		case .Directory: size += dir_size(path)
		case .Regular: size += info.size
		}
	}
	return
}

size_text :: proc(bytes: i64) -> string {
	if bytes >= 1 << 30 do return fmt.tprintf("%.1f GB", f64(bytes) / f64(1 << 30))
	return fmt.tprintf("%.1f MB", f64(bytes) / f64(1 << 20))
}

// The store folders the engines on this machine use: every install, the
// engine that runs mh, and the checkouts listed projects use.
@(private = "file")
_used_built :: proc() -> []string {
	engines := make([dynamic]string, context.temp_allocator)
	append(&engines, engine_root())
	for w in store_worktrees() do append(&engines, w.path)
	for p in projects_load().projects {
		if checkout := engine_checkout(p.path); checkout != "" do append(&engines, checkout)
	}
	used := make([dynamic]string, context.temp_allocator)
	for e in engines {
		for path in ([3]string{IMGUI_PATH, TRACY_PATH, COACD_PATH}) {
			if built := external_built(e, path); built != "" do append(&used, filepath.base(built))
		}
	}
	return used[:]
}

// One folder of the store's external/: what a dependency built, or "git",
// the downloads.
External_Entry :: struct {
	name:   string,
	kind:   string, // "built" or "downloads"
	in_use: bool,   // an engine on this machine uses it. The downloads always are.
	size:   i64,
}

// The store's external dependencies. Temp.
externals_report :: proc() -> []External_Entry {
	out := make([dynamic]External_Entry, context.temp_allocator)
	entries, err := os.read_all_directory_by_path(external_dir(), context.temp_allocator)
	if err != nil do return out[:]
	used := _used_built()
	for e in entries {
		if e.type != .Directory do continue
		path := strings.concatenate({external_dir(), "/", e.name}, context.temp_allocator)
		entry := External_Entry{name = e.name, kind = "built", size = dir_size(path)}
		if e.name == "git" {
			entry.kind = "downloads"
			entry.in_use = true
		} else {
			for u in used do if u == e.name do entry.in_use = true
		}
		append(&out, entry)
	}
	return out[:]
}

// Removes one built dependency from the store. One an engine uses stays, and
// so do the downloads: installed engines read their submodules from them.
external_remove :: proc(e: External_Entry) -> bool {
	if e.kind != "built" || e.in_use {
		fmt.eprintfln("mh: %s is in use, so it stays", e.name)
		return false
	}
	path := strings.concatenate({external_dir(), "/", e.name}, context.temp_allocator)
	if info, err := os.lstat(path, context.temp_allocator); err != nil || info.type != .Directory do return false
	if rerr := os.remove_all(path); rerr != nil {
		fmt.eprintfln("mh: cannot remove %s: %v", path, rerr)
		return false
	}
	fmt.printfln("mh: removed %s", path)
	return true
}
