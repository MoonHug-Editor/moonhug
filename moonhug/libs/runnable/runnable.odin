package runnable

// Which packages are runnable: a package whose own folder declares `main`
// builds as its own executable. The run config library and mh both ask, so the
// rule lives once. Core imports only, since mh builds without the moonhug
// collection.

import "core:os"
import "core:strings"

// True when a .odin file in `dir` itself, not a subfolder, declares `main`.
declares_main :: proc(dir: string) -> bool {
	handle, err := os.open(dir)
	if err != nil do return false
	defer os.close(handle)
	entries, rerr := os.read_dir(handle, -1, context.temp_allocator)
	if rerr != nil do return false
	for e in entries {
		if !strings.has_suffix(e.name, ".odin") || strings.has_suffix(e.name, "_test.odin") do continue
		data, derr := os.read_entire_file(strings.concatenate({dir, "/", e.name}, context.temp_allocator), context.temp_allocator)
		if derr != nil do continue
		text := string(data)
		for line in strings.split_lines_iterator(&text) {
			if strings.has_prefix(line, "main ::") || strings.has_prefix(line, "main::") do return true
		}
	}
	return false
}
