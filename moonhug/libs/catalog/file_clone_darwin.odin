#+build darwin
package catalog

import "core:c"
import "core:strings"

foreign import libc "system:System"

@(private = "file")
foreign libc {
	clonefile :: proc "c" (src, dst: cstring, flags: u32) -> c.int ---
}

@(private)
_file_clone :: proc(src, dst: string) -> bool {
	a, e1 := strings.clone_to_cstring(src, context.temp_allocator)
	b, e2 := strings.clone_to_cstring(dst, context.temp_allocator)
	return e1 == nil && e2 == nil && clonefile(a, b, 0) == 0
}
