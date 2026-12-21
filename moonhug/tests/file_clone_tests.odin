package tests

import "core:fmt"
import "core:os"
import "core:testing"
import "moonhug:libs/core"

@(test)
test_file_clone_and_copy :: proc(t: ^testing.T) {
	dir := "builds/_test_file_clone"
	_ = os.make_directory_all(dir)
	defer {
		_ = os.remove(fmt.tprintf("%s/src.bin", dir))
		_ = os.remove(fmt.tprintf("%s/cloned.bin", dir))
		_ = os.remove(fmt.tprintf("%s/copied.bin", dir))
		_ = os.remove(dir)
	}

	src := fmt.tprintf("%s/src.bin", dir)
	cloned := fmt.tprintf("%s/cloned.bin", dir)
	copied := fmt.tprintf("%s/copied.bin", dir)
	_ = os.remove(cloned)
	_ = os.remove(copied)

	testing.expect(t, os.write_entire_file(src, transmute([]u8)string("hello cow")) == nil)

	if core.file_clone(src, cloned) {
		data, err := os.read_entire_file(cloned, context.temp_allocator)
		testing.expect(t, err == nil)
		testing.expect_value(t, string(data), "hello cow")
		testing.expect(t, !core.file_clone(src, cloned), "file_clone must not overwrite existing destination")
	} else {
		testing.expect(t, !os.exists(cloned), "failed file_clone must leave no destination file")
	}

	testing.expect(t, !core.file_clone(fmt.tprintf("%s/missing.bin", dir), fmt.tprintf("%s/out.bin", dir)))

	testing.expect(t, core.file_copy(src, copied))
	data, err := os.read_entire_file(copied, context.temp_allocator)
	testing.expect(t, err == nil)
	testing.expect_value(t, string(data), "hello cow")

	// file_copy replaces an existing destination cleanly.
	testing.expect(t, os.write_entire_file(src, transmute([]u8)string("updated")) == nil)
	testing.expect(t, core.file_copy(src, copied))
	data2, err2 := os.read_entire_file(copied, context.temp_allocator)
	testing.expect(t, err2 == nil)
	testing.expect_value(t, string(data2), "updated")
}
