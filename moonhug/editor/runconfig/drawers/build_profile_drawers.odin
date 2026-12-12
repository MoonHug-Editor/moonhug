package runconfig_drawers

// The pickers of a build profile's name fields (runconfig/profile.odin): an
// extra plugin, a build step and a settings override name are names, not
// assets, so each is a dropdown of what exists. A saved name that matches
// nothing shows as missing and stays until it is changed.
//
// A package of its own: the drawers are registered by the generated
// registration package, which the editor package imports.

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import im "moonhug:external/odin-imgui"
import "moonhug:editor/inspector"
import "moonhug:editor/runconfig"

// One row: a dropdown of `options` for the string at ctx.ptr. The string is
// on context.allocator, as every inspected string (property_drawer_string).
@(private = "file")
_name_picker :: proc(ctx: ^inspector.Ctx, options: []string, what: string) {
    value := cast(^string)ctx.ptr
    known := slice.contains(options, value^)
    preview: cstring
    switch {
    case inspector.current_field_mixed: preview = inspector.MIXED_VALUE_TEXT
    case value^ == "":                  preview = fmt.ctprintf("(no %s)", what)
    case !known:                        preview = fmt.ctprintf("%s (missing)", value^)
    case:                               preview = fmt.ctprintf("%s", value^)
    }
    missing := value^ != "" && !known && !inspector.current_field_mixed
    if missing do im.PushStyleColorImVec4(.Text, {1, 0.42, 0.38, 1})
    open := im.BeginCombo(inspector.field_row(ctx.label), preview)
    if missing do im.PopStyleColor()
    if !open do return
    defer im.EndCombo()
    inspector.field_edit_row_hold()
    if len(options) == 0 do im.TextDisabledUnformatted(fmt.ctprintf("No %s found", what))
    for option in options {
        if !im.Selectable(fmt.ctprintf("%s", option), option == value^) do continue
        if !inspector.current_field_mixed do delete(value^)
        value^ = strings.clone(option)
        inspector.mark_inspector_changed()
    }
}

// The folders of packages/, sorted (temp). A symlinked package counts.
@(private = "file")
_installed_plugins :: proc() -> []string {
    out := make([dynamic]string, context.temp_allocator)
    dir, err := os.open("packages")
    if err != nil do return out[:]
    defer os.close(dir)
    entries, _ := os.read_dir(dir, -1, context.temp_allocator)
    for e in entries {
        if strings.has_prefix(e.name, ".") do continue
        if !os.is_dir(strings.concatenate({"packages/", e.name}, context.temp_allocator)) do continue
        append(&out, e.name)
    }
    slice.sort(out[:])
    return out[:]
}

@(property_drawer={type = runconfig.Plugin_Name})
property_drawer_Plugin_Name :: proc(ctx: ^inspector.Ctx) {
    _name_picker(ctx, _installed_plugins(), "plugin")
}

@(property_drawer={type = runconfig.Build_Step_Name})
property_drawer_Build_Step_Name :: proc(ctx: ^inspector.Ctx) {
    _name_picker(ctx, runconfig.build_steps_scan("packages", context.temp_allocator), "build step")
}

// The project settings the editor declares (runconfig.project_settings_names).
@(property_drawer={type = runconfig.Settings_Name})
property_drawer_Settings_Name :: proc(ctx: ^inspector.Ctx) {
    _name_picker(ctx, runconfig.project_settings_names(), "settings")
}
