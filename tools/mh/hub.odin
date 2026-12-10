package mh

// mh-hub from mh: `mh hub` builds the hub when its sources changed and starts
// it, `mh hub-install` adds an app that runs `mh hub` in this checkout, and
// `mh hub-remove` takes the app away (docs/core/Projects.md, "mh-hub").
//
// The app holds a launcher, not the hub. The launcher runs the user's login
// shell, so the hub and every command it starts get the PATH a terminal has
// (odin, make), and each launch goes through `mh hub`, so the app never runs
// a stale hub after a pull.

import "core:fmt"
import "core:os"
import "core:strings"

HUB_APP_NAME :: "MoonHug Hub"
// The app's icon: the editor's in a blue gradient and white, a 512 point square.
HUB_ICON :: "HubIcon.png"
HUB_BUNDLE_ID :: "dev.moonhug.hub"
// The launcher's first lines, which mark a file as one hub-install wrote.
HUB_LAUNCHER_MARK :: "# MoonHug Hub launcher, written by mh hub-install."

cmd_hub :: proc(args: []string) -> int {
	root := engine_root()
	if err := os.set_working_directory(root); err != nil {
		fmt.eprintfln("mh: cannot enter the engine at %s: %v", root, err)
		return 1
	}
	bin, ok := tool_bin("mh-hub", "tools/mh-hub", nil)
	if !ok do return 1
	return become(bin, args)
}

cmd_hub_install :: proc(args: []string) -> int {
	root := engine_root()
	when ODIN_OS == .Darwin {
		app := hub_app_path()
		if !hub_app_is_ours(app) {
			fmt.eprintfln("mh: %s is not an app hub-install made, it stays", app)
			return 1
		}
		contents := strings.concatenate({app, "/Contents"}, context.temp_allocator)
		launcher := strings.concatenate({contents, "/MacOS/launcher"}, context.temp_allocator)
		if err := os.make_directory_all(strings.concatenate({contents, "/MacOS"}, context.temp_allocator)); err != nil && err != .Exist {
			fmt.eprintfln("mh: cannot make %s: %v", app, err)
			return 1
		}
		if !write_text(strings.concatenate({contents, "/Info.plist"}, context.temp_allocator), hub_info_plist()) do return 1
		if !write_launcher(launcher, root) do return 1
		if !write_icns(fmt.tprintf("%s/%s", root, HUB_ICON), strings.concatenate({contents, "/Resources/AppIcon.icns"}, context.temp_allocator)) do return 1
		// Spotlight and Launchpad find the app now, not at the next scan.
		lsregister :: "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
		if os.exists(lsregister) do _, _, _, _ = os.process_exec({command = {lsregister, "-f", app}}, context.temp_allocator)
		fmt.printfln("mh: installed %s, it runs mh hub in %s", app, root)
		return 0
	} else when ODIN_OS == .Linux {
		launcher, desktop := hub_linux_paths()
		if !write_launcher(launcher, root) do return 1
		entry := fmt.tprintf("[Desktop Entry]\nType=Application\nName=%s\nComment=The MoonHug project list\nExec=%s\nIcon=%s/%s\nTerminal=false\nCategories=Development;\n", HUB_APP_NAME, launcher, root, HUB_ICON)
		_ = os.make_directory_all(dir_of(desktop))
		if !write_text(desktop, entry) do return 1
		fmt.printfln("mh: installed %s, it runs mh hub in %s", desktop, root)
		return 0
	} else when ODIN_OS == .Windows {
		link := hub_windows_link()
		script := fmt.tprintf(
			"$s = (New-Object -ComObject WScript.Shell).CreateShortcut('%s'); $s.TargetPath = 'cmd.exe'; $s.Arguments = '/c cd /d \"%s\" && odin run tools/mh -out:builds/tools/mh.exe -- hub'; $s.WorkingDirectory = '%s'; $s.WindowStyle = 7; $s.Save()",
			link, root, root,
		)
		if run("powershell", "-NoProfile", "-Command", script) != 0 do return 1
		fmt.printfln("mh: installed %s, it runs mh hub in %s", link, root)
		return 0
	} else {
		fmt.eprintln("mh: hub-install knows macOS, Linux and Windows")
		return 1
	}
}

cmd_hub_remove :: proc(args: []string) -> int {
	when ODIN_OS == .Darwin {
		app := hub_app_path()
		if !os.exists(app) {
			fmt.println("mh: no hub app is installed")
			return 0
		}
		if !hub_app_is_ours(app) {
			fmt.eprintfln("mh: %s is not an app hub-install made, it stays", app)
			return 1
		}
		// remove_all on a link would empty its target: the app is a folder.
		info, err := os.lstat(app, context.temp_allocator)
		if err != nil || info.type != .Directory {
			fmt.eprintfln("mh: %s is not a folder, it stays", app)
			return 1
		}
		if rerr := os.remove_all(app); rerr != nil {
			fmt.eprintfln("mh: cannot remove %s: %v", app, rerr)
			return 1
		}
		fmt.printfln("mh: removed %s", app)
		return 0
	} else when ODIN_OS == .Linux {
		launcher, desktop := hub_linux_paths()
		_ = os.remove(desktop)
		_ = os.remove(launcher)
		fmt.printfln("mh: removed %s", desktop)
		return 0
	} else when ODIN_OS == .Windows {
		link := hub_windows_link()
		_ = os.remove(link)
		fmt.printfln("mh: removed %s", link)
		return 0
	} else {
		fmt.eprintln("mh: hub-remove knows macOS, Linux and Windows")
		return 1
	}
}

// The launcher: the login shell enters the engine, brings mh up to date with
// make, and runs mh hub, which builds the hub when needed and becomes it.
// Each step replaces the one before, so the app's process ends as the hub.
// Its output goes to builds/tools/mh-hub-launch.log.
write_launcher :: proc(path, root: string) -> bool {
	// Built without fmt: its format reads the { in ${SHELL...}.
	script := strings.concatenate(
		{
			"#!/bin/sh\n",
			HUB_LAUNCHER_MARK, "\n",
			"# Runs mh hub in the engine checkout below through the login shell,\n",
			"# which brings the PATH a terminal has.\n",
			"ROOT=", shell_quote(root), "\n",
			`mkdir -p "$ROOT/builds/tools"`, "\n",
			`exec >"$ROOT/builds/tools/mh-hub-launch.log" 2>&1`, "\n",
			`exec "${SHELL:-/bin/sh}" -lc 'cd "$1" && make -s builds/tools/mh && exec ./builds/tools/mh hub' launcher "$ROOT"`, "\n",
		},
		context.temp_allocator,
	)
	_ = os.make_directory_all(dir_of(path))
	if !write_text(path, script) do return false
	if err := os.change_mode(path, os.Permissions_Read_All + os.Permissions_Execute_All + {.Write_User}); err != nil {
		fmt.eprintfln("mh: cannot make %s executable: %v", path, err)
		return false
	}
	return true
}

// An .icns from a square PNG: sips scales it to each size of an iconset,
// iconutil packs the set. The source is 512 points, so the set stops there.
write_icns :: proc(png, icns: string) -> bool {
	set := fmt.tprintf("%s/AppIcon.iconset", dir_of(icns))
	_ = os.remove_all(set)
	if err := os.make_directory_all(set); err != nil {
		fmt.eprintfln("mh: cannot make %s: %v", set, err)
		return false
	}
	defer os.remove_all(set)
	Size :: struct {
		name: string,
		px:   int,
	}
	sizes := [?]Size {
		{"icon_16x16", 16}, {"icon_16x16@2x", 32}, {"icon_32x32", 32}, {"icon_32x32@2x", 64},
		{"icon_128x128", 128}, {"icon_128x128@2x", 256}, {"icon_256x256", 256}, {"icon_256x256@2x", 512},
		{"icon_512x512", 512},
	}
	for s in sizes {
		px := fmt.tprint(s.px)
		state, _, stderr, err := os.process_exec({command = {"sips", "-z", px, px, png, "--out", fmt.tprintf("%s/%s.png", set, s.name)}}, context.temp_allocator)
		if err != nil || state.exit_code != 0 {
			fmt.eprintfln("mh: sips cannot scale %s: %v %s", png, err, string(stderr))
			return false
		}
	}
	state, _, stderr, err := os.process_exec({command = {"iconutil", "-c", "icns", set, "-o", icns}}, context.temp_allocator)
	if err != nil || state.exit_code != 0 {
		fmt.eprintfln("mh: iconutil cannot make %s: %v %s", icns, err, string(stderr))
		return false
	}
	return true
}

write_text :: proc(path, text: string) -> bool {
	if err := os.write_entire_file(path, transmute([]u8)text); err != nil {
		fmt.eprintfln("mh: cannot write %s: %v", path, err)
		return false
	}
	return true
}

// `s` in single quotes for sh. Temp.
shell_quote :: proc(s: string) -> string {
	escaped, _ := strings.replace_all(s, "'", `'\''`, context.temp_allocator)
	return strings.concatenate({"'", escaped, "'"}, context.temp_allocator)
}

// The folder holding `path`. Temp.
dir_of :: proc(path: string) -> string {
	i := strings.last_index_any(path, "/\\")
	return path[:i] if i > 0 else "."
}

home_dir :: proc() -> string {
	return os.get_env("HOME", context.temp_allocator)
}

// ~/Applications/MoonHug Hub.app: per user, so installing needs no password.
hub_app_path :: proc() -> string {
	return fmt.tprintf("%s/Applications/%s.app", home_dir(), HUB_APP_NAME)
}

// No app yet, or one whose launcher hub-install wrote.
hub_app_is_ours :: proc(app: string) -> bool {
	if !os.exists(app) do return true
	data, err := os.read_entire_file(strings.concatenate({app, "/Contents/MacOS/launcher"}, context.temp_allocator), context.temp_allocator)
	return err == nil && strings.contains(string(data), HUB_LAUNCHER_MARK)
}

hub_info_plist :: proc() -> string {
	return fmt.tprintf(
		`<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key>
	<string>%s</string>
	<key>CFBundleDisplayName</key>
	<string>%s</string>
	<key>CFBundleIdentifier</key>
	<string>%s</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleExecutable</key>
	<string>launcher</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>NSHighResolutionCapable</key>
	<true/>
</dict>
</plist>
`,
		HUB_APP_NAME, HUB_APP_NAME, HUB_BUNDLE_ID,
	)
}

// The launcher and the desktop entry, in the user's share folder.
hub_linux_paths :: proc() -> (launcher, desktop: string) {
	share := os.get_env("XDG_DATA_HOME", context.temp_allocator)
	if share == "" do share = fmt.tprintf("%s/.local/share", home_dir())
	return fmt.tprintf("%s/moonhug-hub/launcher", share), fmt.tprintf("%s/applications/moonhug-hub.desktop", share)
}

// A shortcut in the user's Start menu.
hub_windows_link :: proc() -> string {
	return fmt.tprintf("%s\\Microsoft\\Windows\\Start Menu\\Programs\\%s.lnk", os.get_env("APPDATA", context.temp_allocator), HUB_APP_NAME)
}
