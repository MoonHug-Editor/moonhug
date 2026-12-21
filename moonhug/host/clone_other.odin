#+build !darwin
package host

@(private)
_file_clone :: proc(src, dst: string) -> bool {
	_ = src
	_ = dst
	return false
}
