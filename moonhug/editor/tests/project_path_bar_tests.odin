package editor_tests

// The Project window's path bar: the current folder as clickable segments.

import "moonhug:editor"
import "core:testing"

// ---------------------------------------------------------------------------
// Project window path bar (project_path_segments): the current folder as
// segments, root first, each carrying the path it navigates to. Regular
// package roots show the package name under the Packages node; top packages
// (top_packages) are top-level roots of their own.

@(test)
test_project_path_bar_packages_root_is_one_segment :: proc(t: ^testing.T) {
	segments := editor.project_path_segments("packages")
	testing.expect_value(t, len(segments), 1)
	testing.expect_value(t, segments[0].label, "packages")
	testing.expect_value(t, segments[0].path, "packages")
}

@(test)
test_project_path_bar_package_root_shows_package_name :: proc(t: ^testing.T) {
	// A regular package's assets folder is labelled with the package name,
	// and its parent is the Packages node.
	segments := editor.project_path_segments("packages/sprites/assets")
	testing.expect_value(t, len(segments), 2)
	testing.expect_value(t, segments[0].label, "packages")
	testing.expect_value(t, segments[0].path, "packages")
	testing.expect_value(t, segments[1].label, "sprites")
	testing.expect_value(t, segments[1].path, "packages/sprites/assets")
}

@(test)
test_project_path_bar_inside_a_package :: proc(t: ^testing.T) {
	segments := editor.project_path_segments("packages/sprites/assets/icons")
	testing.expect_value(t, len(segments), 3)
	testing.expect_value(t, segments[0].label, "packages")
	testing.expect_value(t, segments[1].label, "sprites")
	testing.expect_value(t, segments[2].label, "icons")
	testing.expect_value(t, segments[2].path, "packages/sprites/assets/icons")
}

@(test)
test_project_path_bar_top_package_is_top_level_root :: proc(t: ^testing.T) {
	append(&editor.project_packages_settings.top_packages, "my_game")
	defer {
		delete(editor.project_packages_settings.top_packages)
		editor.project_packages_settings.top_packages = nil
	}

	root_segs := editor.project_path_segments("packages/my_game/assets")
	testing.expect_value(t, len(root_segs), 1)
	testing.expect_value(t, root_segs[0].label, "my_game")
	testing.expect_value(t, root_segs[0].path, "packages/my_game/assets")

	nested := editor.project_path_segments("packages/my_game/assets/textures/ui")
	testing.expect_value(t, len(nested), 3)
	testing.expect_value(t, nested[0].label, "my_game")
	testing.expect_value(t, nested[0].path, "packages/my_game/assets")
	testing.expect_value(t, nested[1].label, "textures")
	testing.expect_value(t, nested[1].path, "packages/my_game/assets/textures")
	testing.expect_value(t, nested[2].label, "ui")
	testing.expect_value(t, nested[2].path, "packages/my_game/assets/textures/ui")
}
