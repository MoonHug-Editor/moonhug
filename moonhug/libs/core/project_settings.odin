package core

// Project settings persistence (docs/core/Plugins.md "Project settings").
//
// The engine's own settings (Time, MCP) are in plugins/engine/engine_settings.odin.
//
// A project setting is a package-level struct var marked
// @(project_settings={name="Tab Name"}). The editor's Project Settings window
// lists every marked var as a tab (project_settings_gen), draws it through the
// inspector, and persists it to ProjectSettings/<slug>.json on change. The
// OWNING system loads its own file (these helpers) and consumes the var by
// polling, so an edit — typed, undone or redone — reaches the runtime without
// editor coupling, and the game binary reads the same files.

import "base:runtime"
import "core:encoding/json"
import "core:os"
import "core:strings"

// Settings about the PROJECT, committed: every developer on a checkout shares
// them, and the game binary reads the same files. Per-developer editor state
// lives in UserSettings (editor/window.odin).
PROJECT_SETTINGS_DIR :: "ProjectSettings"

// "Physics 2D" -> "physics_2d". A slug is its own slug. Temp-allocated.
project_settings_slug :: proc(name: string) -> string {
    slug, _ := strings.replace_all(strings.to_lower(name, context.temp_allocator), " ", "_", context.temp_allocator)
    return slug
}

// "Physics 2D" -> "ProjectSettings/physics_2d.json". Temp-allocated.
project_settings_file :: proc(name: string) -> string {
    return strings.concatenate({PROJECT_SETTINGS_DIR, "/", project_settings_slug(name), ".json"}, context.temp_allocator)
}

// Reads the tab's file into the settings struct, then the overlay registered
// for the tab, if any, over it. A missing or unreadable file leaves the struct
// as-is (its var initializer is the default), so this is safe to call
// unconditionally and more than once. Typed because unmarshal needs the
// pointer type — callers (owners and generated registration) always have it.
// True when the file or the overlay was read.
project_settings_load :: proc(name: string, v: ^$T) -> bool {
    if v == nil do return false
    file_data, file_err := os.read_entire_file(project_settings_file(name), context.temp_allocator)
    has_file := file_err == nil
    overlay, has_overlay := _overlays[project_settings_slug(name)]

    if has_file && has_overlay {
        // Merge in temp memory so fields overridden by the overlay are only
        // unmarshaled once (avoiding leaked allocations from overwritten strings/slices).
        base_val, berr := json.parse(file_data, allocator = context.temp_allocator)
        over_val, oerr := json.parse_string(overlay, allocator = context.temp_allocator)
        base_obj, b_ok := base_val.(json.Object)
        over_obj, o_ok := over_val.(json.Object)
        if berr == nil && oerr == nil && b_ok && o_ok {
            for k, val in over_obj do base_obj[k] = val
            merged, merr := json.marshal(base_obj, allocator = context.temp_allocator)
            if merr == nil {
                if json.unmarshal(merged, v) != nil {
                    panic(strings.concatenate({"project settings: the override of ", name, " does not read into its settings"}, context.temp_allocator))
                }
                return true
            }
        }
    }

    loaded := false
    if has_file {
        loaded = json.unmarshal(file_data, v) == nil
    }
    if has_overlay {
        if json.unmarshal_string(overlay, v) != nil {
            panic(strings.concatenate({"project settings: the override of ", name, " does not read into its settings"}, context.temp_allocator))
        }
        loaded = true
    }
    return loaded
}

// Overlays: a build's overrides of project settings (docs/core/Plugins.md,
// "Build profiles"). Each is the text of a JSON object with the fields to
// override, by settings slug. project_settings_load reads it over the file,
// so a field the overlay leaves out keeps the project's value. The asset
// database fills the registry when it opens a catalog that carries overrides.
// The editor never opens one, so it never applies them.
@(private = "file") _overlays: map[string]string

// Registers `values` as the overlay of the settings `name` (a tab name or its
// slug), replacing an earlier one. Copies both.
project_settings_overlay_set :: proc(name: string, values: string) {
    context.allocator = runtime.default_allocator()
    slug := project_settings_slug(name)
    if slug in _overlays {
        old_key, old_value := delete_key(&_overlays, slug)
        delete(old_key)
        delete(old_value)
    }
    _overlays[strings.clone(slug)] = strings.clone(values)
}

// Removes every overlay.
project_settings_overlays_clear :: proc() {
    context.allocator = runtime.default_allocator()
    for key, value in _overlays {
        delete(key)
        delete(value)
    }
    clear(&_overlays)
}

project_settings_save :: proc(name: string, ptr: rawptr, tid: typeid) -> bool {
    if ptr == nil || tid == nil do return false
    os.make_directory(PROJECT_SETTINGS_DIR)
    opts := json.Marshal_Options{
        spec = .JSON, pretty = true, use_spaces = true, spaces = 2,
        sort_maps_by_key = true,
    }
    marshaled, merr := json.marshal(any{ptr, tid}, opts, context.temp_allocator)
    if merr != nil do return false
    data := json_canonicalize_floats(marshaled, context.temp_allocator)
    return os.write_entire_file(project_settings_file(name), data) == nil
}
