package editor

// The run configurations of the project and the Build Profiles window
// (docs/core/Plugins.md, "Build profiles"). The toolbar's Play list and the
// window read one listing, run_configs_scan, and start a build through one
// proc, run_config_launch.

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"
import "moonhug:libs/log"
import im "moonhug:external/odin-imgui"
import assets "moonhug:libs/assets"
import core "moonhug:libs/core"
import wnd "moonhug:editor/window"
import "moonhug:editor/runconfig"
import "moonhug:editor/simulate"
import "moonhug:editor/icons"
import "moonhug:editor/widgets"

// A run configuration = one Odin PROGRAM in a package's run_configs/ folder
// (docs/core/Plugins.md). The Play button compiles the selected one and runs it from
// the REPO ROOT with the scene snapshot path as its argument. The config builds
// and runs the game, forwarding that argument. Odin rather than sh because Odin
// is already a hard dependency, so configs work on every OS the editor does.
// A build profile (a .buildprofile file in a package's assets) is listed the
// same way: its source is the runner program, which gets the profile's path.
Run_Config :: struct {
    id:      string,  // "pkg/name" — persisted in editor_settings.run_config
    label:   cstring, // "pkg: name" — dropdown row
    source:  string,  // repo-root-relative path to the config's .odin file
    profile: string,  // project relative .buildprofile path, "" for a program
    // Another profile of the package has the same name: neither runs.
    clash:   bool,
}

// The runner of build profiles, compiled like a run config program.
_PROFILE_RUNNER :: "moonhug/editor/runconfig/run_configs/profile.odin"

// Frees the strings of every config in `list` and empties it.
run_configs_free :: proc(list: ^[dynamic]Run_Config) {
    context.allocator = runtime.default_allocator()
    for &rc in list {
        delete(rc.id)
        delete(rc.label)
        delete(rc.source)
        delete(rc.profile)
    }
    clear(list)
}

// Fills `list` with the project's run configs: every package's programs,
// then its build profiles. A list kept across frames: the default allocator,
// the list and its strings alike, whatever the caller's context is.
// Editor cwd is normalized to the project, so packages sit at "packages" and
// config source paths get the "moonhug/" prefix back for the repo-root spawn.
run_configs_scan :: proc(list: ^[dynamic]Run_Config) {
    context.allocator = runtime.default_allocator()
    run_configs_free(list)

    pkgs_dir, err := os.open("packages")
    if err != nil do return
    defer os.close(pkgs_dir)
    pkgs, rerr := os.read_dir(pkgs_dir, -1, context.temp_allocator)
    if rerr != nil do return
    defer os.file_info_slice_delete(pkgs, context.temp_allocator)

    for pkg in pkgs {
        // Symlinked packages (samples installed via symlink) read as
        // .Symlink — follow them like every other package scan.
        if pkg.type != .Directory {
            full, _ := filepath.join({"packages", pkg.name}, context.temp_allocator)
            if pkg.type != .Symlink || !os.is_dir(full) do continue
        }
        rc_path, _ := filepath.join({"packages", pkg.name, "run_configs"}, context.temp_allocator)
        rc_dir, rc_err := os.open(rc_path)
        if rc_err != nil do continue
        defer os.close(rc_dir)
        files, f_err := os.read_dir(rc_dir, -1, context.temp_allocator)
        if f_err != nil do continue
        defer os.file_info_slice_delete(files, context.temp_allocator)
        for file in files {
            if file.type == .Directory || !strings.has_suffix(file.name, ".odin") do continue
            name := strings.trim_suffix(file.name, ".odin")
            append(list, Run_Config{
                id     = fmt.aprintf("%s/%s", pkg.name, name),
                label  = fmt.caprintf("%s: %s", pkg.name, name),
                source = fmt.aprintf("moonhug/packages/%s/run_configs/%s", pkg.name, file.name),
            })
        }
    }

    // Build profiles, after every program: a program with the same package
    // and name wins.
    for pkg in pkgs {
        dir, _ := filepath.join({"packages", pkg.name, "assets"}, context.temp_allocator)
        _scan_build_profiles(list, pkg.name, dir)
    }
}

// The .buildprofile files in `dir` and its folders, links followed.
@(private = "file")
_scan_build_profiles :: proc(list: ^[dynamic]Run_Config, pkg, dir: string) {
    if !os.is_dir(dir) do return
    handle, err := os.open(dir)
    if err != nil do return
    defer os.close(handle)
    entries, rerr := os.read_dir(handle, -1, context.temp_allocator)
    if rerr != nil do return
    defer os.file_info_slice_delete(entries, context.temp_allocator)
    slice.sort_by(entries, proc(a, b: os.File_Info) -> bool { return a.name < b.name })
    for e in entries {
        if strings.has_prefix(e.name, ".") do continue
        full, _ := filepath.join({dir, e.name}, context.temp_allocator)
        // The entry's own type is a link's, so the path is asked.
        if os.is_dir(full) {
            _scan_build_profiles(list, pkg, full)
            continue
        }
        if !strings.has_suffix(e.name, runconfig.PROFILE_EXT) do continue
        name := strings.trim_suffix(e.name, runconfig.PROFILE_EXT)
        id := fmt.aprintf("%s/%s", pkg, name)
        taken := false
        for &rc in list {
            if rc.id != id do continue
            if rc.profile == "" {
                taken = true
            } else {
                rc.clash = true
            }
        }
        if taken {
            delete(id)
            continue
        }
        clash := false
        for &rc in list do if rc.id == id && rc.profile != "" do clash = true
        slashed, _ := strings.replace_all(full, "\\", "/", context.temp_allocator)
        append(list, Run_Config{
            id      = id,
            label   = fmt.caprintf("%s: %s", pkg, name),
            source  = strings.clone(_PROFILE_RUNNER),
            profile = strings.clone(slashed),
            clash   = clash,
        })
    }
}

// The config the play thread builds or runs, by label, "" before the first.
// Owned, on the default allocator.
@(private = "file") _launched: string

// Builds or runs `rc` in `mode`, the one way the toolbar and the Build
// Profiles window start one. Does nothing while another build runs.
run_config_launch :: proc(rc: Run_Config, mode: Run_Mode, with_current_scene := false) {
    if play_busy() do return
    // A web build that cannot link on this machine does not start.
    if rc.profile != "" {
        if p, ok := runconfig.profile_read(rc.profile); ok && p.target == .Web {
            if problem := runconfig.web_tools_problem(); problem != "" {
                log.intake_remote(.Error, {}, "", 0, "", fmt.tprintf("%s is not built: %s", rc.label, problem))
                return
            }
        }
    }
    run_app_play(rc.id, rc.source, with_current_scene = with_current_scene, mode = mode, profile = rc.profile, clash = rc.clash)
    if !play_busy() do return
    context.allocator = runtime.default_allocator()
    delete(_launched)
    _launched = strings.clone(string(rc.label))
}

// Whether the play thread builds or runs a config now.
play_busy :: proc() -> bool {
    return _play_thread != nil && !thread.is_done(_play_thread)
}

// The label of the config the play thread builds or runs, "" while none does.
play_busy_label :: proc() -> string {
    return _launched if play_busy() else ""
}

run_config_launch_shutdown :: proc() {
    delete(_launched, runtime.default_allocator())
    _launched = ""
}

// --- Build Profiles window -----------------------------------------------------

// One row of the window: a config and what its profile says.
@(private = "file")
_Profile_Row :: struct {
    target: runconfig.Build_Target,
    known:  bool,   // a profile that reads: target and out are known
    out:    string, // project relative, owned
    // The last build's total from its report, else the bytes on disk at
    // out, -1 for none.
    size:   i64,
}

// The package whose configs the Build Profiles window lists, "" for the
// project's game package. Per developer.
Build_Profiles_Settings :: struct {
    package_name: string,
}

@(user_settings={name="Build Profiles"})
build_profiles_settings: Build_Profiles_Settings

// The package of a config id, "pkg/name".
@(private = "file")
_config_package :: proc(id: string) -> string {
    if i := strings.index_byte(id, '/'); i >= 0 do return id[:i]
    return id
}

// One Build Profiles copy's own state. Its lists and the report are owned, on
// the default allocator, and freed by build_profiles_window_closed.
@(private = "file")
_Build_Profiles_Window :: struct {
    configs:  [dynamic]Run_Config,
    rows:     [dynamic]_Profile_Row,
    scanned:  bool,
    // A build this copy started has not ended yet.
    waiting:  bool,
    // The row whose report shows below the table, -1 for none.
    selected: int,
    // The selected row's report, read when the row is picked and on refresh.
    report:   runconfig.Build_Report,
    has_report: bool,
    // What stops a web build on this machine, "" when nothing does. Asked on
    // refresh, owned.
    web_problem: string,
    // Every package with a config, and the one listed. Owned.
    packages: [dynamic]string,
    shown:    string,
}

@(editor_window={id="Build Profiles", title="Build Profiles", icon="RUN_CONFIG", width=720, height=300, closed=build_profiles_window_closed})
build_profiles_window_draw :: proc(w: ^wnd.Window) {
    v := wnd.state(w, _Build_Profiles_Window{selected = -1})
    busy := play_busy()
    if !v.scanned || (v.waiting && !busy) do _build_profiles_refresh(v)

    if im.Button(icons.ICON_MD_REFRESH + " Refresh") do _build_profiles_refresh(v)
    widgets.tooltip("Lists the run configs again and reads each last build's report, or measures its output on disk when it has none")
    im.SameLine()
    im.SetNextItemWidth(180)
    if im.BeginCombo("##package", fmt.ctprintf("%s", v.shown)) {
        picked := ""
        for name in v.packages {
            if im.Selectable(fmt.ctprintf("%s", name), name == v.shown) do picked = name
        }
        im.EndCombo()
        if picked != "" && picked != v.shown {
            // A user setting's text is on the caller's allocator.
            delete(build_profiles_settings.package_name)
            build_profiles_settings.package_name = strings.clone(picked)
            v.selected = -1
            _build_profiles_refresh(v)
        }
    }
    widgets.tooltip("The package whose build profiles and programs are listed. The project's game package at first, the choice is kept per developer")
    im.SameLine()
    im.AlignTextToFramePadding()
    if label := play_busy_label(); label != "" {
        phase := "running" if sync.atomic_load(&_play_phase) == .Running else "compiling"
        if im.SmallButton(icons.ICON_MD_STOP + " Stop") do play_stop()
        widgets.tooltip("Stops the build or the run in progress. A web run serves its page until it is stopped, and the other builds wait for it")
        im.SameLine()
        im.TextUnformatted(fmt.ctprintf("Building %s (%s), %.0f s", label, phase, play_elapsed_seconds()))
        im.SameLine()
        im.TextDisabledUnformatted(fmt.ctprintf("%s", play_progress_line()))
    } else if busy {
        im.TextDisabledUnformatted("A build is running")
    } else if code := play_last_code(); code != 0 {
        im.TextColoredUnformatted(_console_level_color(.Error), fmt.ctprintf("The last build failed (exit code %d)", code))
        im.SameLine()
        if im.SmallButton("Show Output") do wnd.open("Output")
    } else if _launched != "" {
        im.TextUnformatted(fmt.ctprintf("%s finished in %.0f s", _launched, play_last_seconds()))
    } else {
        im.TextDisabledUnformatted(fmt.ctprintf("%d run configs", len(v.configs)))
    }
    if v.web_problem != "" {
        im.PushStyleColorImVec4(.Text, _console_level_color(.Warning))
        im.TextWrapped("%s Web profiles do not build: %s", cstring(icons.ICON_MD_WARNING), fmt.ctprintf("%s", v.web_problem))
        im.PopStyleColor()
    }

    if len(v.configs) == 0 {
        im.TextDisabledUnformatted("No build profiles (packages/<package>/assets/**/*.buildprofile) or programs (packages/<package>/run_configs/*.odin)")
        return
    }

    // A selected row shares the window with its report.
    table_h: f32 = 0
    if v.selected >= 0 && v.selected < len(v.configs) {
        // As tall as its rows, up to half the window.
        rows_h := f32(len(v.configs) + 1) * im.GetFrameHeightWithSpacing() + im.GetStyle().CellPadding.y * 2
        table_h = max(min(rows_h, im.GetContentRegionAvail().y * 0.5), im.GetFrameHeightWithSpacing() * 3)
    }
    flags := im.TableFlags_RowBg | im.TableFlags_ScrollY | im.TableFlags_SizingStretchProp | im.TableFlags_BordersInnerV | im.TableFlags_PadOuterX
    if im.BeginTable("##build_profiles", 5, flags, {0, table_h}) {
        _build_profiles_table(v, busy)
        im.EndTable()
    }
    if table_h > 0 do _build_profiles_report(v)
}

@(private = "file")
_build_profiles_table :: proc(v: ^_Build_Profiles_Window, busy: bool) {
    im.TableSetupScrollFreeze(0, 1)
    im.TableSetupColumn("Name")
    im.TableSetupColumn("Target", {.WidthFixed})
    im.TableSetupColumn("Output")
    im.TableSetupColumn("Last Build", {.WidthFixed})
    im.TableSetupColumn("##actions", {.WidthFixed})
    im.TableHeadersRow()

    clipper: im.ListClipper
    im.ListClipper_Begin(&clipper, i32(len(v.configs)))
    for im.ListClipper_Step(&clipper) {
        for i in clipper.DisplayStart ..< clipper.DisplayEnd {
            _build_profiles_row(v, int(i), busy)
        }
    }
    im.ListClipper_End(&clipper)
}

@(private = "file")
_build_profiles_row :: proc(v: ^_Build_Profiles_Window, i: int, busy: bool) {
    rc := v.configs[i]
    row := v.rows[i]
    im.PushIDInt(i32(i))
    defer im.PopID()
    im.TableNextRow()
    _, _, name := strings.partition(rc.id, "/")

    im.TableNextColumn()
    im.AlignTextToFramePadding()
    if rc.profile != "" {
        // One click shows where the profile is, two select it, as with an
        // asset reference in the inspector.
        if im.Selectable(fmt.ctprintf("%s##name", name), v.selected == i, {.AllowDoubleClick}) {
            if guid, ok := assets.asset_db_get_guid(rc.profile); ok {
                if im.IsMouseDoubleClicked(.Left) {
                    core.inspector_request_select_asset(core.Asset_GUID(guid))
                } else {
                    core.inspector_request_ping_asset(core.Asset_GUID(guid))
                }
            }
            v.selected = i
            _build_profiles_report_load(v)
        }
        widgets.tooltip(fmt.ctprintf("%s\nClick to show it in the Project window and its last build's report below, double click to select it", rc.profile))
    } else {
        im.TextUnformatted(fmt.ctprintf("%s", name))
        im.SameLine()
        im.TextDisabledUnformatted("program")
        widgets.tooltip(fmt.ctprintf("A run config program: %s", rc.source))
    }

    im.TableNextColumn()
    im.TextUnformatted(fmt.ctprintf("%v", row.target) if row.known else "-")

    im.TableNextColumn()
    im.TextUnformatted(fmt.ctprintf("%s", row.out) if row.known else "-")

    im.TableNextColumn()
    if row.size >= 0 {
        im.TextUnformatted(fmt.ctprintf("%.1f MB", _mb(row.size)))
    } else {
        im.TextUnformatted("-")
    }

    im.TableNextColumn()
    blocked := row.known && row.target == .Web && v.web_problem != ""
    im.BeginDisabled(busy || blocked)
    if im.SmallButton("Build") {
        run_config_launch(rc, .Build_Only)
        v.waiting = play_busy()
    }
    widgets.tooltip(fmt.ctprintf("%s", v.web_problem) if blocked else fmt.ctprintf("Builds %s without running it, output in the Output window", rc.label), im.HoveredFlags_AllowWhenDisabled)
    im.SameLine()
    if im.SmallButton("Run") {
        // A web build has no run against the editor's assets: it runs its export.
        run_config_launch(rc, .Build_And_Run if row.known && row.target == .Web else .Dev)
        v.waiting = play_busy()
    }
    widgets.tooltip(fmt.ctprintf("%s", v.web_problem) if blocked else fmt.ctprintf("Builds and runs %s, as the toolbar's Play button does", rc.label), im.HoveredFlags_AllowWhenDisabled)
    im.EndDisabled()
}

// Lists the configs again and reads each profile and the size of its output.
@(private = "file")
_build_profiles_refresh :: proc(v: ^_Build_Profiles_Window) {
    context.allocator = runtime.default_allocator()
    v.scanned = true
    v.waiting = false
    run_configs_scan(&v.configs)
    _build_profiles_pick_package(v)
    _build_profiles_rows_free(v)
    for rc in v.configs {
        row := _Profile_Row{size = -1}
        if rc.profile != "" {
            if p, ok := runconfig.profile_read(rc.profile); ok {
                row.known = true
                row.target = p.target
                row.out = strings.clone(p.out)
                if r, rok := runconfig.report_read(_report_of(p.out)); rok {
                    row.size = r.totals.total
                } else {
                    row.size = _build_size(p.target, p.out)
                }
            }
        }
        append(&v.rows, row)
    }
    if v.selected >= len(v.configs) do v.selected = -1
    delete(v.web_problem)
    v.web_problem = ""
    for row in v.rows do if row.known && row.target == .Web {
        v.web_problem = strings.clone(runconfig.web_tools_problem())
        break
    }
    _build_profiles_report_load(v)
}

// Lists the packages that hold a config, picks the one to show and drops the
// other packages' configs from v.configs. The one shown is the setting's, else
// the project's game package, else the first that holds a config.
@(private = "file")
_build_profiles_pick_package :: proc(v: ^_Build_Profiles_Window) {
    context.allocator = runtime.default_allocator()
    for name in v.packages do delete(name)
    clear(&v.packages)
    for rc in v.configs {
        name := _config_package(rc.id)
        if !slice.contains(v.packages[:], name) do append(&v.packages, strings.clone(name))
    }
    slice.sort(v.packages[:])

    want := build_profiles_settings.package_name
    if !slice.contains(v.packages[:], want) {
        want = ""
        if host, ok := simulate.active_host(); ok do want = runconfig.host_name(host.path)
    }
    if !slice.contains(v.packages[:], want) do want = v.packages[0] if len(v.packages) > 0 else ""
    delete(v.shown)
    v.shown = strings.clone(want)

    kept := make([dynamic]Run_Config)
    drop := make([dynamic]Run_Config)
    defer delete(drop)
    for rc in v.configs {
        if _config_package(rc.id) == v.shown do append(&kept, rc)
        else do append(&drop, rc)
    }
    run_configs_free(&drop)
    delete(v.configs)
    v.configs = kept
}

// The report of a build whose output is `out` (project relative). Temp.
@(private = "file")
_report_of :: proc(out: string) -> string {
    return strings.concatenate({strings.trim_right(out, "/\\"), runconfig.REPORT_SUFFIX}, context.temp_allocator)
}

@(private = "file")
_mb :: proc(n: i64) -> f64 { return f64(n) / (1024 * 1024) }

// Reads the selected row's report into the window's state, or drops the one
// it held.
@(private = "file")
_build_profiles_report_load :: proc(v: ^_Build_Profiles_Window) {
    alloc := runtime.default_allocator()
    if v.has_report do runconfig.report_destroy(&v.report, alloc)
    v.has_report = false
    if v.selected < 0 || v.selected >= len(v.rows) do return
    row := v.rows[v.selected]
    if !row.known do return
    v.report, v.has_report = runconfig.report_read(_report_of(row.out), alloc)
}

// The selected row's report: the plugins with why each is there, the largest
// files and the largest functions.
@(private = "file")
_build_profiles_report :: proc(v: ^_Build_Profiles_Window) {
    if !im.BeginChild("##build_report", {0, 0}) {
        im.EndChild()
        return
    }
    defer im.EndChild()
    rc := v.configs[v.selected]
    row := v.rows[v.selected]
    if !v.has_report {
        if row.known {
            im.TextDisabledUnformatted(fmt.ctprintf("No report at %s: build %s to write one", _report_of(row.out), rc.label))
        } else {
            im.TextDisabledUnformatted(fmt.ctprintf("%s is a program: the window does not know its output", rc.label))
        }
        return
    }
    r := &v.report
    im.TextUnformatted(fmt.ctprintf("%s, %s, %s", r.name, r.target, r.optimization))
    im.SameLine()
    im.TextDisabledUnformatted(fmt.ctprintf("built %s in %.0f s, %s", r.time, r.seconds, _report_of(row.out)))
    if r.target == "web" {
        im.TextUnformatted(fmt.ctprintf("%.1f MB in all, wasm %.1f MB, %.1f MB gzipped, data %.1f MB, %d assets left out", _mb(r.totals.total), _mb(r.totals.binary), _mb(r.totals.wasm_gzip), _mb(r.totals.data), r.assets_left_out))
    } else {
        im.TextUnformatted(fmt.ctprintf("%.1f MB in all, binary %.1f MB, data %.1f MB, %d assets left out", _mb(r.totals.total), _mb(r.totals.binary), _mb(r.totals.data), r.assets_left_out))
    }

    list_flags := im.TableFlags_RowBg | im.TableFlags_SizingStretchProp | im.TableFlags_BordersInnerV | im.TableFlags_PadOuterX
    im.SeparatorText(fmt.ctprintf("Plugins (%d)", len(r.plugins)))
    if im.BeginTable("##report_plugins", 2, list_flags) {
        im.TableSetupColumn("Plugin")
        im.TableSetupColumn("Why")
        for p in r.plugins {
            im.TableNextRow()
            im.TableNextColumn()
            im.TextUnformatted(fmt.ctprintf("%s", p.name))
            im.TableNextColumn()
            im.TextUnformatted(fmt.ctprintf("%s", p.why))
            for l in r.native_libraries {
                if l.plugin != p.name do continue
                im.SameLine()
                im.TextDisabledUnformatted(fmt.ctprintf("links %s", l.file))
            }
        }
        im.EndTable()
    }

    im.SeparatorText("Largest files")
    if im.BeginTable("##report_files", 2, list_flags) {
        im.TableSetupColumn("Size", {.WidthFixed})
        im.TableSetupColumn("File")
        for f, i in r.files {
            if i == 10 do break
            im.TableNextRow()
            im.TableNextColumn()
            im.TextUnformatted(fmt.ctprintf("%.2f MB", _mb(f.size)))
            im.TableNextColumn()
            im.TextUnformatted(fmt.ctprintf("%s", f.asset if f.asset != "" else f.path))
            if f.asset != "" do widgets.tooltip(fmt.ctprintf("%s", f.path))
        }
        im.EndTable()
    }

    im.SeparatorText("Largest functions")
    if len(r.functions) == 0 {
        im.TextDisabledUnformatted(fmt.ctprintf("None listed: %s", r.functions_note))
    } else if im.BeginTable("##report_functions", 2, list_flags) {
        im.TableSetupColumn("Size", {.WidthFixed})
        im.TableSetupColumn("Function")
        for f, i in r.functions {
            if i == 10 do break
            im.TableNextRow()
            im.TableNextColumn()
            im.TextUnformatted(fmt.ctprintf("%.1f KB", f64(f.size) / 1024))
            im.TableNextColumn()
            im.TextUnformatted(fmt.ctprintf("%s", f.name))
        }
        im.EndTable()
        if r.functions_note != "" do im.TextDisabledUnformatted(fmt.ctprintf("%s", r.functions_note))
    }
}

@(private = "file")
_build_profiles_rows_free :: proc(v: ^_Build_Profiles_Window) {
    for r in v.rows do delete(r.out, runtime.default_allocator())
    clear(&v.rows)
}

build_profiles_window_closed :: proc(w: ^wnd.Window) {
    v := (^_Build_Profiles_Window)(w.data)
    if v == nil do return
    _build_profiles_rows_free(v)
    delete(v.rows)
    if v.has_report do runconfig.report_destroy(&v.report, runtime.default_allocator())
    delete(v.web_problem, runtime.default_allocator())
    for name in v.packages do delete(name, runtime.default_allocator())
    delete(v.packages)
    delete(v.shown, runtime.default_allocator())
    run_configs_free(&v.configs)
    delete(v.configs)
    free(v, runtime.default_allocator())
    w.data = nil
}

// The bytes a build left at `out` (project relative), for a build with no
// report: the binary and its
// `<out>_data` folder for a desktop build, the `<out>` folder for a web build.
// -1 when none of it is there.
@(private = "file")
_build_size :: proc(target: runconfig.Build_Target, out: string) -> i64 {
    total: i64 = 0
    found := false
    switch target {
    case .Desktop:
        exe := strings.concatenate({out, runconfig.EXE_SUFFIX}, context.temp_allocator)
        if info, err := os.stat(exe, context.temp_allocator); err == nil && info.type != .Directory {
            total += info.size
            found = true
        }
        data := strings.concatenate({out, "_data"}, context.temp_allocator)
        if os.is_dir(data) {
            total += _dir_size(data)
            found = true
        }
    case .Web:
        if os.is_dir(out) {
            total += _dir_size(out)
            found = true
        }
    }
    return total if found else -1
}

// The sum of the sizes of the files under `dir`, links not followed.
@(private = "file")
_dir_size :: proc(dir: string) -> i64 {
    entries, err := os.read_all_directory_by_path(dir, context.temp_allocator)
    if err != nil do return 0
    total: i64 = 0
    for e in entries {
        #partial switch e.type {
        case .Directory: total += _dir_size(e.fullpath)
        case .Regular:   total += e.size
        }
    }
    return total
}

@(menu_item={path="Window/General/Build Profiles", order=11, shortcut="", help="Opens the Build Profiles window, the project's build profiles and run config programs"})
window_menu_build_profiles :: proc() { wnd.open("Build Profiles") }
