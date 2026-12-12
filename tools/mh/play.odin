package mh

// `mh play [<package>[:<config>]] [--dev|--run-only|--build-only]`: run a
// package's run configuration from the terminal, the same program the
// editor's Play button runs. A run config is a program,
// `packages/<pkg>/run_configs/<config>.odin`, or a build profile,
// `<config>.buildprofile` anywhere under `packages/<pkg>/assets/`, which the
// runner program builds. A program with the same package and name wins. With
// one argument part it is the package and the config is `run`. With no
// argument and exactly one package shipping run configs, that package is
// picked. With no flag it exports and runs the export, the editor's
// Alt+click. --dev is the editor's plain click, --run-only its Shift (the
// editor adds --dev) and its Alt+Shift. --build-only builds and exports
// without running, which no toolbar input does.

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "../../moonhug/libs/runnable"

Run_Config :: struct {
	pkg:    string, // "app"
	config: string, // "run"
	// moonhug/packages/app/run_configs/run.odin for a program, the project
	// relative profile file (packages/app/assets/build/run.buildprofile) for
	// a profile.
	path:    string,
	profile: bool,
}

// The runner of build profiles, compiled with -file like a program.
PROFILE_RUNNER :: "moonhug/editor/runconfig/run_configs/profile.odin"
PROFILE_EXT :: ".buildprofile"

cmd_play :: proc(args: []string) -> int {
	configs := run_configs()
	if len(configs) == 0 {
		fmt.eprintln("mh: no run configurations installed (packages/<pkg>/run_configs/<config>.odin or packages/<pkg>/assets/**/<config>.buildprofile)")
		return 1
	}
	target := ""
	flags := make([dynamic]string, context.temp_allocator)
	for a in args {
		if strings.has_prefix(a, "--") {
			append(&flags, a)
		} else {
			target = a
		}
	}
	pkg, config := target, "run"
	if colon := strings.index_byte(target, ':'); colon >= 0 {
		pkg, config = target[:colon], target[colon + 1:]
	}
	if pkg == "" {
		pkgs := make([dynamic]string, context.temp_allocator)
		for c in configs do if !slice_has(pkgs[:], c.pkg) do append(&pkgs, c.pkg)
		// Several: the game's, the one package that declares main.
		if len(pkgs) > 1 {
			runnable_pkgs := make([dynamic]string, context.temp_allocator)
			for p in pkgs {
				if runnable.declares_main(strings.concatenate({PACKAGES_DIR, "/", p}, context.temp_allocator)) do append(&runnable_pkgs, p)
			}
			if len(runnable_pkgs) == 1 do pkgs = runnable_pkgs
		}
		if len(pkgs) != 1 {
			fmt.eprintln("mh: several packages ship run configurations, name one:")
			_play_list(configs)
			return 1
		}
		pkg = pkgs[0]
	}
	// A program wins over a profile of the same name.
	chosen: ^Run_Config
	for &c in configs {
		if c.pkg == pkg && c.config == config && !c.profile {
			chosen = &c
			break
		}
	}
	if chosen == nil {
		profiles := make([dynamic]^Run_Config, context.temp_allocator)
		for &c in configs do if c.pkg == pkg && c.config == config && c.profile do append(&profiles, &c)
		if len(profiles) > 1 {
			fmt.eprintfln("mh: several build profiles are named %s in the package %s, rename all but one:", config, pkg)
			for p in profiles do fmt.eprintfln("  %s", p.path)
			return 1
		}
		if len(profiles) == 1 do chosen = profiles[0]
	}
	if chosen == nil {
		fmt.eprintfln("mh: no run configuration %s:%s, installed ones:", pkg, config)
		_play_list(configs)
		return 1
	}
	if !prebuild() do return 1
	cmd := make([dynamic]string, context.temp_allocator)
	// -out keeps the executable out of the repo root, where `odin run` on
	// run.odin would otherwise leave a `run` binary. The attributes flag lets
	// the program import runconfig, which declares the build profile type.
	source := PROFILE_RUNNER if chosen.profile else chosen.path
	out := fmt.tprintf("builds/%s%s_%s", "profile_" if chosen.profile else "", pkg, config)
	append(&cmd, "odin", "run", source, "-file", attributes_flag(), COLLECTION, fmt.tprintf("-out:%s", out))
	if chosen.profile || len(flags) > 0 do append(&cmd, "--")
	if chosen.profile do append(&cmd, fmt.tprintf("--profile=%s", chosen.path))
	append(&cmd, ..flags[:])
	if !stage_sdl_runtime() do return 1
	return run(..cmd[:])
}

@(private = "file")
_play_list :: proc(configs: []Run_Config) {
	for c in configs {
		if c.profile {
			fmt.eprintfln("  mh play %s:%s    (profile %s)", c.pkg, c.config, c.path)
		} else {
			fmt.eprintfln("  mh play %s:%s", c.pkg, c.config)
		}
	}
}

// Every `<pkg>/run_configs/*.odin` under moonhug/packages, then every
// `<pkg>/assets/**/*.buildprofile`, links followed.
run_configs :: proc(allocator := context.temp_allocator) -> []Run_Config {
	out := make([dynamic]Run_Config, allocator)
	pkgs, err := filepath.glob(PACKAGES_DIR + "/*/run_configs/*.odin", allocator)
	if err == nil {
		for p in pkgs {
			slashed, _ := strings.replace_all(p, "\\", "/", allocator)
			parts := strings.split(slashed, "/", allocator)
			if len(parts) < 5 do continue
			pkg := parts[len(parts) - 3]
			config := strings.trim_suffix(parts[len(parts) - 1], ".odin")
			append(&out, Run_Config{pkg = pkg, config = config, path = p})
		}
	}
	if handle, oerr := os.open(PACKAGES_DIR); oerr == nil {
		defer os.close(handle)
		entries, _ := os.read_dir(handle, -1, context.temp_allocator)
		names := make([dynamic]string, context.temp_allocator)
		for e in entries do if !strings.has_prefix(e.name, ".") do append(&names, e.name)
		slice.sort(names[:])
		for name in names {
			// Project relative, the form the runner reads.
			rel := strings.concatenate({"packages/", name, "/assets"}, allocator)
			_profiles_walk(&out, name, strings.concatenate({PACKAGES_DIR, "/", name, "/assets"}, context.temp_allocator), rel, allocator)
		}
	}
	return out[:]
}

// The profiles in `dir` and its folders. `rel` is `dir` relative to the project.
@(private = "file")
_profiles_walk :: proc(out: ^[dynamic]Run_Config, pkg, dir, rel: string, allocator := context.temp_allocator) {
	if !os.is_dir(dir) do return
	handle, err := os.open(dir)
	if err != nil do return
	defer os.close(handle)
	entries, _ := os.read_dir(handle, -1, context.temp_allocator)
	slice.sort_by(entries, proc(a, b: os.File_Info) -> bool { return a.name < b.name })
	for e in entries {
		if strings.has_prefix(e.name, ".") do continue
		full := strings.concatenate({dir, "/", e.name}, context.temp_allocator)
		path := strings.concatenate({rel, "/", e.name}, allocator)
		// The entry's own type is a link's, so the path is asked.
		if os.is_dir(full) {
			_profiles_walk(out, pkg, full, path, allocator)
		} else if strings.has_suffix(e.name, PROFILE_EXT) {
			append(out, Run_Config{pkg = strings.clone(pkg, allocator), config = strings.clone(strings.trim_suffix(e.name, PROFILE_EXT), allocator), path = path, profile = true})
		}
	}
}

slice_has :: proc(list: []string, s: string) -> bool {
	for x in list do if x == s do return true
	return false
}
