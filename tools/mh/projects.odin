package mh

// Projects (docs/core/Projects.md). A project is a folder with packages/,
// assets/ and ProjectSettings/. It names an engine version and works through
// `engine`, a link to that version on this machine or to an engine checkout
// (engines.odin). The machine keeps a list of projects in the per-machine
// settings folder, beside the editor's shortcuts.json.

import "core:crypto"
import "core:encoding/json"
import "core:encoding/uuid"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:time"

Project_Entry :: struct {
	name:     string,
	path:     string,
	command:  string, // the shell line mh-hub runs in the folder, "" for make run
	terminal: bool,   // mh-hub runs the command in an external terminal
}

Project_List :: struct {
	projects: [dynamic]Project_Entry,
}

// <config dir>/MoonHug/projects.json, where the editor keeps its machine-wide
// settings (libs/core/user_settings.odin). Temp.
projects_file :: proc() -> string {
	base, err := os.user_config_dir(context.temp_allocator)
	if err != nil do base = "."
	return strings.concatenate({base, "/MoonHug/projects.json"}, context.temp_allocator)
}

projects_load :: proc() -> Project_List {
	list: Project_List
	list.projects.allocator = context.temp_allocator
	data, err := os.read_entire_file(projects_file(), context.temp_allocator)
	if err != nil do return list
	if uerr := json.unmarshal(data, &list, allocator = context.temp_allocator); uerr != nil {
		fmt.eprintfln("mh: %s does not parse: %v", projects_file(), uerr)
		os.exit(1)
	}
	return list
}

// The list is read, changed and written by one mh at a time: a lock file
// beside it, held for the length of a change. A lock older than 30 seconds
// is a leftover of an mh that was killed, and is taken over.
projects_lock :: proc() -> bool {
	path := strings.concatenate({projects_file(), ".lock"}, context.temp_allocator)
	{
		context.allocator = context.temp_allocator
		_ = os.make_directory_all(filepath.dir(path))
	}
	for attempt in 0 ..< 100 {
		if f, err := os.open(path, {.Write, .Create, .Excl}, os.Permissions_Default_File); err == nil {
			os.close(f)
			return true
		}
		if made, merr := os.modification_time_by_path(path); merr == nil && time.diff(made, time.now()) > 30 * time.Second {
			_ = os.remove(path)
			continue
		}
		time.sleep(50 * time.Millisecond)
	}
	fmt.eprintfln("mh: another mh is changing the project list (%s)", path)
	return false
}

projects_unlock :: proc() {
	_ = os.remove(strings.concatenate({projects_file(), ".lock"}, context.temp_allocator))
}

projects_save :: proc(list: Project_List) -> bool {
	data, merr := json.marshal(list, {pretty = true}, context.temp_allocator)
	if merr != nil do return false
	path := projects_file()
	{
		context.allocator = context.temp_allocator
		_ = os.make_directory_all(filepath.dir(path))
	}
	// Written under another name, then renamed: a reader never sees half a list.
	part := strings.concatenate({path, ".part"}, context.temp_allocator)
	if err := os.write_entire_file(part, data); err != nil {
		fmt.eprintfln("mh: cannot write %s: %v", part, err)
		return false
	}
	if err := os.rename(part, path); err != nil {
		fmt.eprintfln("mh: cannot write %s: %v", path, err)
		return false
	}
	return true
}

// A path made absolute against the working directory, the folder need not
// exist. Temp.
abs_path :: proc(path: string, allocator := context.temp_allocator) -> (string, bool) {
	if filepath.is_abs(path) {
		clean, _ := filepath.clean(path, allocator)
		return clean, true
	}
	cwd, err := os.get_working_directory(context.temp_allocator)
	if err != nil do return path, false
	joined, _ := filepath.join({cwd, path}, allocator)
	return joined, true
}

// The entry for a name or a folder, -1 when the list has none.
projects_find :: proc(list: Project_List, key: string) -> int {
	abs, _ := abs_path(key, context.temp_allocator)
	for p, i in list.projects do if p.name == key || p.path == abs do return i
	return -1
}

// Adds a project folder to the list. A name taken by another folder gets the
// folder's parent name in front.
projects_add :: proc(dir: string) -> bool {
	abs, _ := abs_path(dir, context.temp_allocator)
	if !is_project(abs) {
		fmt.eprintfln("mh: %s is not a project (no packages/ and ProjectSettings/)", abs)
		return false
	}
	if !projects_lock() do return false
	defer projects_unlock()
	list := projects_load()
	if projects_find(list, abs) >= 0 {
		fmt.printfln("mh: %s is already listed", abs)
		return true
	}
	name := filepath.base(abs)
	if projects_find(list, name) >= 0 {
		context.allocator = context.temp_allocator
		name = fmt.tprintf("%s/%s", filepath.base(filepath.dir(abs)), name)
	}
	append(&list.projects, Project_Entry{name = name, path = abs})
	if !projects_save(list) do return false
	fmt.printfln("mh: listed %s as %s", abs, name)
	return true
}

cmd_projects_add :: proc(args: []string) -> int {
	if len(args) == 0 || strings.has_prefix(args[0], "--") {
		fmt.eprintln("mh: mh projects-add <project folder>")
		return 1
	}
	return 0 if projects_add(args[0]) else 1
}

// mh projects-config <name or folder> [--command=<line>] [--terminal=on|off]
// [--engine=<checkout>|pinned] [--version=<tag or commit>]: changes how mh-hub
// runs a listed project, and a project's engine. An empty command is make run
// again. --engine takes an engine checkout, for engine work, or `pinned`, the
// project's own install of the version it names. --version changes that
// version first. With no option it says what the project runs and uses.
cmd_projects_config :: proc(args: []string) -> int {
	USAGE :: "mh projects-config <project name or folder> [--command=<line>] [--terminal=on|off] [--engine=<checkout>|pinned] [--version=<tag or commit>] [--discard]"
	if len(args) == 0 || strings.has_prefix(args[0], "--") {
		fmt.eprintln("mh:", USAGE)
		return 1
	}
	command, terminal, engine, version: string
	has_command := false
	discard := false
	for a in args[1:] {
		switch {
		case strings.has_prefix(a, "--command="):
			command = strings.trim_space(a[len("--command="):])
			if command == "make run" do command = ""
			has_command = true
		case a == "--terminal=on" || a == "--terminal=off":
			terminal = a[len("--terminal="):]
		case strings.has_prefix(a, "--engine=") && len(a) > len("--engine="):
			engine = a[len("--engine="):]
		case strings.has_prefix(a, "--version=") && len(a) > len("--version="):
			version = a[len("--version="):]
		case a == "--discard":
			discard = true
		case:
			fmt.eprintfln("mh: %s, not %s", USAGE, a)
			return 1
		}
	}
	// The project: a listed one by name or folder, and for its engine alone
	// any project folder, since a clone has an engine before it is listed.
	project := ""
	listed := false
	{
		list := projects_load()
		if i := projects_find(list, args[0]); i >= 0 {
			project = list.projects[i].path
			listed = true
		} else {
			project, _ = abs_path(args[0], context.temp_allocator)
		}
	}
	if !listed && (has_command || terminal != "" || !is_project(project)) {
		fmt.eprintfln("mh: no listed project %s", args[0])
		return 1
	}
	if has_command || terminal != "" {
		if !projects_lock() do return 1
		defer projects_unlock()
		list := projects_load()
		i := projects_find(list, project)
		if i < 0 {
			fmt.eprintfln("mh: no listed project %s", args[0])
			return 1
		}
		entry := &list.projects[i]
		if has_command do entry.command = command
		if terminal != "" do entry.terminal = terminal == "on"
		if !projects_save(list) do return 1
	}
	// The engine after the list is released: an install writes the list too.
	if engine != "" || version != "" {
		if !project_engine_set(project, engine, version, discard) do return 1
	}
	if listed {
		list := projects_load()
		if i := projects_find(list, project); i >= 0 {
			entry := list.projects[i]
			fmt.printfln("mh: %s runs %s%s", entry.name, entry.command if entry.command != "" else "make run", " in an external terminal" if entry.terminal else "")
		}
	}
	if engine == "" && version == "" do project_engine_say(project)
	return 0
}

cmd_projects_remove :: proc(args: []string) -> int {
	if len(args) == 0 {
		fmt.eprintln("mh: mh projects-remove <project name or folder>")
		return 1
	}
	if !projects_lock() do return 1
	defer projects_unlock()
	list := projects_load()
	i := projects_find(list, args[0])
	if i < 0 {
		fmt.eprintfln("mh: no listed project %s", args[0])
		return 1
	}
	removed := list.projects[i]
	ordered_remove(&list.projects, i)
	if !projects_save(list) do return 1
	fmt.printfln("mh: %s is off the list, %s is untouched", removed.name, removed.path)
	return 0
}

// One listed project as `mh projects` reports it. --json prints an array of
// these, the form mh-hub reads.
Project_Status :: struct {
	name:        string,
	path:        string,
	state:       string, // ok, missing, no engine
	engine:      string, // the version tag at the commit of the engine in use, else its short commit
	pinned:      string, // the version ProjectSettings/engine.json names, "" for none
	engine_link: string, // the engine checkout in use, "" when it is the project's pinned engine
	imgui:       bool,   // the engine has its built imgui library, which the editor build needs
	command:     string, // mh-hub's command for the project, "" for make run
	terminal:    bool,   // mh-hub runs it in an external terminal
}

cmd_projects :: proc(args: []string) -> int {
	list := projects_load()
	as_json := slice_has(args, "--json")
	if len(list.projects) == 0 && !as_json {
		fmt.println("mh: no projects listed, mh projects-new or mh projects-add lists one")
		return 0
	}
	statuses := make([dynamic]Project_Status, context.temp_allocator)
	for p in list.projects {
		s := Project_Status{name = p.name, path = p.path, state = "ok", command = p.command, terminal = p.terminal}
		if !os.is_dir(p.path) {
			s.state = "missing"
		} else {
			engine_dir := strings.concatenate({p.path, "/engine"}, context.temp_allocator)
			if pin, ok := engine_pin_load(p.path); ok do s.pinned = version_short(pin.version)
			// No engine/ is "no engine" already, git's error would repeat it.
			if !os.exists(engine_dir) {
				s.state = "no engine"
			} else if out, code := run_capture("git", "-C", engine_dir, "rev-parse", "--short", "HEAD"); code == 0 {
				s.engine = strings.trim_space(out)
				if tag := version_tag(engine_dir); tag != "" do s.engine = tag
				s.engine_link = engine_checkout(p.path)
				s.imgui = has_imgui_library(engine_dir)
			} else {
				s.state = "no engine"
			}
		}
		append(&statuses, s)
	}
	if as_json {
		data, err := json.marshal(statuses[:], {pretty = true}, context.temp_allocator)
		if err != nil {
			fmt.eprintfln("mh: cannot write the project list as json: %v", err)
			return 1
		}
		fmt.println(string(data))
		return 0
	}
	for s in statuses {
		engine := s.engine if s.engine_link == "" else fmt.tprintf("%s, the checkout at %s", s.engine, s.engine_link)
		if s.state == "no engine" && s.pinned != "" do engine = fmt.tprintf("%s, not installed", s.pinned)
		if s.state == "ok" && !s.imgui do engine = fmt.tprintf("%s, no imgui library", engine)
		fmt.printfln("  %-20s %-8s %s  engine %s", s.name, s.state, s.path, engine)
	}
	return 0
}

// The version tag (v1.2.3) on the checkout's commit, "" when it has none.
// Without one git fails, which is no error here, so its message stays out.
version_tag :: proc(dir: string) -> string {
	state, stdout, _, err := os.process_exec({command = {"git", "-C", dir, "describe", "--tags", "--exact-match", "--match", "v[0-9]*", "HEAD"}}, context.temp_allocator)
	if err != nil || state.exit_code != 0 do return ""
	return strings.trim_space(string(stdout))
}

// True when the engine's odin-imgui folder holds a built library: build.py's
// output on macOS and Linux, the committed one on Windows.
has_imgui_library :: proc(engine: string) -> bool {
	dir := strings.concatenate({engine, "/", IMGUI_PATH}, context.temp_allocator)
	entries, err := os.read_all_directory_by_path(dir, context.temp_allocator)
	if err != nil do return false
	for e in entries {
		// This platform's kind: the submodule ships a Windows .lib on every platform.
		if strings.has_prefix(e.name, "imgui_") && filepath.ext(e.name) == (".lib" when ODIN_OS == .Windows else ".a") do return true
	}
	return false
}

// mh projects-open [name or folder]: builds the project's editor with the project's own
// engine and starts it. No argument opens the project of the current folder.
cmd_projects_open :: proc(args: []string) -> int {
	project := ""
	if len(args) > 0 && !strings.has_prefix(args[0], "--") {
		list := projects_load()
		if i := projects_find(list, args[0]); i >= 0 {
			project = list.projects[i].path
		} else {
			project, _ = abs_path(args[0], context.temp_allocator)
		}
	} else {
		found, ok := find_project(engine_root())
		if !ok {
			fmt.eprintln("mh: not in a project folder, name one: mh projects-open <name or folder>")
			return 1
		}
		project = found
	}
	if !is_project(project) {
		fmt.eprintfln("mh: %s is not a project", project)
		return 1
	}
	if !ensure_engine(project) do return 1
	engine := strings.concatenate({project, "/engine"}, context.temp_allocator)
	if !os.is_dir(strings.concatenate({engine, "/tools/mh"}, context.temp_allocator)) {
		fmt.eprintfln("mh: %s has no engine (engine/tools/mh)", project)
		return 1
	}
	env := make([dynamic]string, context.temp_allocator)
	if cur, err := os.environ(context.temp_allocator); err == nil {
		for kv in cur do if !strings.has_prefix(kv, "MH_PROJECT=") do append(&env, kv)
	}
	append(&env, fmt.tprintf("MH_PROJECT=%s", project))
	command := make([dynamic]string, context.temp_allocator)
	append(&command, "odin", "run", strings.concatenate({engine, "/tools/mh"}, context.temp_allocator), fmt.tprintf("-out:%s/builds/tools/mh", engine), "--", "run")
	append(&command, ..args[1:] if len(args) > 0 && !strings.has_prefix(args[0], "--") else args)
	_ = os.make_directory_all(strings.concatenate({engine, "/builds/tools"}, context.temp_allocator))
	p, err := os.process_start({command = command[:], working_dir = project, env = env[:], stdout = os.stdout, stderr = os.stderr, stdin = os.stdin})
	if err != nil {
		fmt.eprintfln("mh: cannot start the project's mh: %v", err)
		return 1
	}
	state, _ := os.process_wait(p)
	return state.exit_code
}

// mh projects-new <folder> [--template=<name>] [--engine=<checkout>]
cmd_projects_new :: proc(args: []string) -> int {
	if len(args) == 0 || strings.has_prefix(args[0], "--") {
		fmt.eprintln("mh: mh projects-new <folder> [--template=<name>] [--engine=<checkout>] [--version=<tag or commit>]")
		return 1
	}
	dir, _ := abs_path(args[0], context.temp_allocator)
	template_name := flag_value(args, "--template")
	if template_name == "" do template_name = "3d"
	engine_src := engine_root()
	template := strings.concatenate({engine_src, "/templates/", template_name}, context.temp_allocator)
	if !os.is_dir(template) {
		fmt.eprintfln("mh: no template %s (%s)", template_name, template)
		return 1
	}
	if os.exists(dir) {
		entries, _ := os.read_all_directory_by_path(dir, context.temp_allocator)
		if len(entries) > 0 {
			fmt.eprintfln("mh: %s exists and is not empty", dir)
			return 1
		}
	}
	// A project that fails half way leaves no folder behind, when the folder
	// is this command's own. One that was there, empty, only loses what was put in.
	made_here := !os.exists(dir)
	done := false
	defer if !done {
		if made_here {
			_ = os.remove_all(dir)
			fmt.eprintfln("mh: removed the unfinished %s", dir)
		} else {
			fmt.eprintfln("mh: %s is unfinished, empty it before another try", dir)
		}
	}
	if !copy_tree(template, dir) do return 1
	name := game_name(filepath.base(dir))
	has_game := os.is_dir(strings.concatenate({dir, "/packages/game"}, context.temp_allocator))
	if !rename_game(dir, name) do return 1

	// The project pins this engine's version. It uses its own install of it,
	// or the checkout --engine names.
	pin, pok := engine_pin_of(engine_src)
	if !pok do return 1
	// --version names another version than this engine's.
	if version := flag_value(args, "--version"); version != "" do pin.version = version
	if !engine_pin_save(dir, pin) do return 1
	engine := flag_value(args, "--engine")
	if engine != "" {
		engine, _ = abs_path(engine, context.temp_allocator)
	} else {
		worktree, ok := engine_install(dir, engine_src)
		if !ok do return 1
		engine = worktree
	}
	if !set_engine_link(dir, engine) do return 1
	// The project is a repo that starts as one commit, so its first change is a diff.
	message := fmt.tprintf("New project from the %s template", template_name)
	if !os.exists(strings.concatenate({dir, "/.git"}, context.temp_allocator)) && run("git", "-C", dir, "init", "-q") != 0 do return 1
	if run("git", "-C", dir, "add", "-A") != 0 || run("git", "-C", dir, "commit", "-q", "-m", message) != 0 {
		fmt.eprintfln("mh: the files are staged but not committed: set git's user.name and user.email, then git commit in %s", dir)
	}
	if !link_engine_to_project(engine, dir) do return 1
	if !projects_add(dir) do return 1
	done = true
	fmt.printfln("mh: made %s from the %s template", dir, template_name)
	if has_game do fmt.printfln("mh: the game plugin is packages/%s", name)
	fmt.printfln("mh: cd %s, then make run (or odin run engine/tools/mh -- run)", dir)
	return 0
}

// The game plugin's name from the folder's: lower case, letters, digits and
// underscores, starting with a letter.
game_name :: proc(folder: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	for r in strings.to_lower(folder, context.temp_allocator) {
		switch r {
		case 'a' ..= 'z', '0' ..= '9':
			strings.write_rune(&b, r)
		case:
			strings.write_byte(&b, '_')
		}
	}
	name := strings.trim(strings.to_string(b), "_")
	if name == "" || (name[0] >= '0' && name[0] <= '9') do name = strings.concatenate({"game_", name}, context.temp_allocator)
	return name
}

// The template's packages/game becomes packages/<name>: the folder, its
// package declarations (game, game_editor, game_tests), its imports, the
// manifest's name and a new guid, and the build profiles' output names.
rename_game :: proc(dir, name: string) -> bool {
	from := strings.concatenate({dir, "/packages/game"}, context.temp_allocator)
	if !os.is_dir(from) do return true
	to := strings.concatenate({dir, "/packages/", name}, context.temp_allocator)
	if name != "game" {
		if err := os.rename(from, to); err != nil {
			fmt.eprintfln("mh: cannot rename %s: %v", from, err)
			return false
		}
	}
	Rename :: struct {
		name: string,
		ok:   bool,
	}
	state := Rename{name, true}
	walk_files(to, proc(path: string, data: rawptr) {
		state := cast(^Rename)data
		name := state.name
		if filepath.ext(path) != ".odin" && filepath.ext(path) != ".buildprofile" && filepath.base(path) != "mh_plugin.json" do return
		text, err := os.read_entire_file(path, context.temp_allocator)
		if err != nil {
			fmt.eprintfln("mh: cannot read %s: %v", path, err)
			state.ok = false
			return
		}
		out := string(text)
		out, _ = strings.replace_all(out, "package game", strings.concatenate({"package ", name}, context.temp_allocator), context.temp_allocator)
		out, _ = strings.replace_all(out, "moonhug:packages/game", strings.concatenate({"moonhug:packages/", name}, context.temp_allocator), context.temp_allocator)
		out, _ = strings.replace_all(out, "\"builds/game\"", fmt.tprintf("\"builds/%s\"", name), context.temp_allocator)
		if filepath.base(path) == "mh_plugin.json" {
			out, _ = strings.replace_all(out, "\"name\": \"game\"", fmt.tprintf("\"name\": %q", name), context.temp_allocator)
			context.random_generator = crypto.random_generator()
			guid := uuid.to_string(uuid.generate_v4(), context.temp_allocator)
			out, _ = strings.replace_all(out, "00000000-0000-0000-0000-000000000000", guid, context.temp_allocator)
		}
		if werr := os.write_entire_file(path, transmute([]u8)out); werr != nil {
			fmt.eprintfln("mh: cannot write %s: %v", path, werr)
			state.ok = false
		}
	}, &state)
	// Update ProjectSettings/project.json top_packages from "game" to the new package name.
	proj_settings := strings.concatenate({dir, "/ProjectSettings/project.json"}, context.temp_allocator)
	if text, rerr := os.read_entire_file(proj_settings, context.temp_allocator); rerr == nil {
		out, _ := strings.replace_all(string(text), "\"game\"", fmt.tprintf("%q", name), context.temp_allocator)
		if werr := os.write_entire_file(proj_settings, transmute([]u8)out); werr != nil {
			fmt.eprintfln("mh: cannot write %s: %v", proj_settings, werr)
			state.ok = false
		}
	}
	return state.ok
}

// Calls `visit` on every file below `dir`, links not followed.
walk_files :: proc(dir: string, visit: proc(path: string, data: rawptr), data: rawptr) {
	entries, err := os.read_all_directory_by_path(dir, context.temp_allocator)
	if err != nil do return
	for e in entries {
		path := strings.concatenate({dir, "/", e.name}, context.temp_allocator)
		info, lerr := os.lstat(path, context.temp_allocator)
		if lerr != nil do continue
		#partial switch info.type {
		case .Directory: walk_files(path, visit, data)
		case .Regular: visit(path, data)
		}
	}
}

// Copies a folder, links kept as links.
copy_tree :: proc(from, to: string) -> bool {
	if err := os.make_directory_all(to); err != nil && err != .Exist {
		fmt.eprintfln("mh: cannot make %s: %v", to, err)
		return false
	}
	entries, err := os.read_all_directory_by_path(from, context.temp_allocator)
	if err != nil {
		fmt.eprintfln("mh: cannot list %s: %v", from, err)
		return false
	}
	for e in entries {
		src := strings.concatenate({from, "/", e.name}, context.temp_allocator)
		dst := strings.concatenate({to, "/", e.name}, context.temp_allocator)
		info, lerr := os.lstat(src, context.temp_allocator)
		if lerr != nil do return false
		#partial switch info.type {
		case .Symlink:
			target, rerr := os.read_link(src, context.temp_allocator)
			if rerr != nil || os.symlink(target, dst) != nil {
				fmt.eprintfln("mh: cannot copy the link %s", src)
				return false
			}
		case .Directory:
			if !copy_tree(src, dst) do return false
		case:
			if cerr := os.copy_file(dst, src); cerr != nil {
				fmt.eprintfln("mh: cannot copy %s: %v", src, cerr)
				return false
			}
		}
	}
	return true
}
