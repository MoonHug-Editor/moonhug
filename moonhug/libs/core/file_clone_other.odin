#+build !darwin
package core

// Non-macOS stub: returns false so `file_copy` falls back to a regular copy.
file_clone :: proc(src, dst: string) -> bool {
	_ = src
	_ = dst
	return false
}
