package core

import "core:os"

// Copies `src` to `dst` (replacing `dst` if it exists). Uses copy-on-write
// `file_clone` on APFS (macOS) when available, falling back to `os.copy_file`.
file_copy :: proc(src, dst: string) -> bool {
	if os.exists(dst) {
		_ = os.remove(dst)
	}
	if file_clone(src, dst) do return true
	return os.copy_file(dst, src) == nil
}
