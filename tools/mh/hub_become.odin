#+build !windows
package mh

import "core:fmt"
import "core:strings"
import "core:sys/posix"

// Replaces this process with `bin`, so an app that runs mh hub ends as the
// hub's process. Returns only when it cannot.
become :: proc(bin: string, args: []string) -> int {
	argv := make([]cstring, len(args) + 2, context.temp_allocator)
	argv[0] = strings.clone_to_cstring(bin, context.temp_allocator)
	for a, i in args do argv[i + 1] = strings.clone_to_cstring(a, context.temp_allocator)
	posix.execv(argv[0], raw_data(argv))
	fmt.eprintfln("mh: cannot start %s: %v", bin, posix.strerror(posix.errno()))
	return 1
}
