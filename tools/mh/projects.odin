package mh

// Projects (docs/core/Projects.md). A project is a folder with packages/,
// assets/ and ProjectSettings/, and the engine in its `engine` folder: a git
// submodule, or a link to a checkout. The machine keeps a list of projects in
// the per-machine settings folder, beside the editor's shortcuts.json.

import "core:crypto"
import "core:encoding/json"
import "core:encoding/uuid"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"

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

projects_save :: proc(list: Project_List) -> bool {
	data, merr := json.marshal(list, {pretty = true}, context.temp_allocator)
	if merr != nil do return false
	path := projects_file()
	{
		context.allocator = context.temp_allocator
		_ = os.make_directory_all(filepath.dir(path))
	}
	if err := os.write_entire_file(path, data); err != nil {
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

// mh projects-config <name or folder> [--command=<line>] [--terminal=on|off]: changes how
// mh-hub runs a listed project. An empty command is make run again.
cmd_projects_config :: proc(args: []string) -> int {
	if len(args) == 0 || strings.has_prefix(args[0], "--") {
		fmt.eprintln("mh: mh projects-config <project name or folder> [--command=<line>] [--terminal=on|off]")
		return 1
	}
	list := projects_load()
	i := projects_find(list, args[0])
	if i < 0 {
		fmt.eprintfln("mh: no listed project %s", args[0])
		return 1
	}
	entry := &list.projects[i]
	for a in args[1:] {
		switch {
		case strings.has_prefix(a, "--command="):
			entry.command = strings.trim_space(a[len("--command="):])
			if entry.command == "make run" do entry.command = ""
		case a == "--terminal=on":
			entry.terminal = true
		case a == "--terminal=off":
			entry.terminal = false
		case:
			fmt.eprintfln("mh: mh projects-config takes --command=<line> and --terminal=on|off, not %s", a)
			return 1
		}
	}
	if !projects_save(list) do return 1
	command := entry.command if entry.command != "" else "make run"
	fmt.printfln("mh: %s runs %s%s", entry.name, command, " in an external terminal" if entry.terminal else "")
	return 0
}

cmd_projects_remove :: proc(args: []string) -> int {
	if len(args) == 0 {
		fmt.eprintln("mh: mh projects-remove <project name or folder>")
		return 1
	}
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
	engine:      string, // the engine's version tag at its commit, else its short commit
	engine_link: string, // a linked engine's target, "" for a submodule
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
			// No engine/ is "no engine" already, git's error would repeat it.
			if !os.exists(engine_dir) {
				s.state = "no engine"
			} else if out, code := run_capture("git", "-C", engine_dir, "rev-parse", "--short", "HEAD"); code == 0 {
				s.engine = strings.trim_space(out)
				if tag := version_tag(engine_dir); tag != "" do s.engine = tag
				if info, err := os.lstat(engine_dir, context.temp_allocator); err == nil && info.type == .Symlink {
					s.engine_link, _ = os.read_link(engine_dir, context.temp_allocator)
				}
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
		engine := s.engine if s.engine_link == "" else fmt.tprintf("%s, link to %s", s.engine, s.engine_link)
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
	dir := strings.concatenate({engine, "/", IMGUI_DIR}, context.temp_allocator)
	entries, err := os.read_all_directory_by_path(dir, context.temp_allocator)
	if err != nil do return false
	for e in entries {
		ext := filepath.ext(e.name)
		if strings.has_prefix(e.name, "imgui_") && (ext == ".a" || ext == ".lib") do return true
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
		fmt.eprintln("mh: mh projects-new <folder> [--template=<name>] [--engine=<checkout>]")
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
	if !copy_tree(template, dir) do return 1
	name := game_name(filepath.base(dir))
	has_game := os.is_dir(strings.concatenate({dir, "/packages/game"}, context.temp_allocator))
	if !rename_game(dir, name) do return 1

	// The engine: a link to a checkout, or a submodule at this engine's commit.
	engine := strings.concatenate({dir, "/engine"}, context.temp_allocator)
	if checkout := flag_value(args, "--engine"); checkout != "" {
		abs, _ := abs_path(checkout, context.temp_allocator)
		if err := os.symlink(abs, engine); err != nil {
			fmt.eprintfln("mh: cannot link %s to %s: %v", engine, abs, err)
			return 1
		}
	} else if !add_engine_submodule(dir, engine_src) {
		return 1
	} else {
		// The project starts as one commit, so its first change is a diff.
		message := fmt.tprintf("New project from the %s template", template_name)
		if run("git", "-C", dir, "add", "-A") != 0 || run("git", "-C", dir, "commit", "-q", "-m", message) != 0 {
			fmt.eprintfln("mh: the files are staged but not committed: set git's user.name and user.email, then git commit in %s", dir)
		}
	}
	if !link_engine_to_project(engine, dir) do return 1
	if !projects_add(dir) do return 1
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
// manifest's name and a new guid, and the run configs' output names.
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
	ok := true
	game := name
	walk_files(to, proc(path: string, data: rawptr) {
		name := (cast(^string)data)^
		if filepath.ext(path) != ".odin" && filepath.base(path) != "mh_plugin.json" do return
		text, err := os.read_entire_file(path, context.temp_allocator)
		if err != nil do return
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
		_ = os.write_entire_file(path, transmute([]u8)out)
	}, &game)
	return ok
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

// Makes the project a git repo with this engine as the `engine` submodule, at
// this engine's commit. The clone comes from this checkout, so an unpushed
// commit works, and .gitmodules gets the engine's own remote.
add_engine_submodule :: proc(dir, engine_src: string) -> bool {
	if !os.exists(strings.concatenate({dir, "/.git"}, context.temp_allocator)) {
		if run("git", "-C", dir, "init", "-q") != 0 do return false
	}
	head, code := run_capture("git", "-C", engine_src, "rev-parse", "HEAD")
	if code != 0 do return false
	if run("git", "-C", dir, "-c", "protocol.file.allow=always", "submodule", "add", "-q", engine_src, "engine") != 0 do return false
	engine := strings.concatenate({dir, "/engine"}, context.temp_allocator)
	if run("git", "-C", engine, "checkout", "-q", strings.trim_space(head)) != 0 do return false
	if url, ucode := run_capture("git", "-C", engine_src, "remote", "get-url", "origin"); ucode == 0 {
		_ = run("git", "-C", dir, "config", "-f", ".gitmodules", "submodule.engine.url", strings.trim_space(url))
		_ = run("git", "-C", dir, "submodule", "sync", "-q")
	}
	// The engine's own submodules the editor build needs.
	if run("git", "-C", engine, "submodule", "update", "--init", "-q", "moonhug/external/odin-imgui", "moonhug/external/tracy") != 0 do return false
	copy_imgui_build(engine_src, engine)
	return true
}

// odin-imgui's build.py writes its library into the submodule, untracked. A
// clone has none, so it comes from the engine that runs mh projects-new when it has one.
IMGUI_DIR :: "moonhug/external/odin-imgui"

copy_imgui_build :: proc(from_engine, to_engine: string) {
	from := strings.concatenate({from_engine, "/", IMGUI_DIR}, context.temp_allocator)
	to := strings.concatenate({to_engine, "/", IMGUI_DIR}, context.temp_allocator)
	entries, err := os.read_all_directory_by_path(from, context.temp_allocator)
	if err != nil do return
	present := 0
	for e in entries {
		ext := filepath.ext(e.name)
		if ext != ".a" && ext != ".lib" do continue
		dst := strings.concatenate({to, "/", e.name}, context.temp_allocator)
		if os.exists(dst) || os.copy_file(dst, strings.concatenate({from, "/", e.name}, context.temp_allocator)) == nil do present += 1
	}
	if present == 0 do fmt.printfln("mh: %s has no imgui library to copy, run python3 build.py in %s/%s", from_engine, to_engine, IMGUI_DIR)
}
