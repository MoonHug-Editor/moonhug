#+build wasm32
package engine

import "base:runtime"

// One heap in a browser build. The page is linked with no C allocator
// (-sMALLOC=none), and Odin's libc shim supplies malloc, calloc, realloc and
// free over Odin's default allocator. These are the other names Emscripten's
// own code and SDL ask for, over the same allocator, so memory from either
// side is freed by either side.

@(private = "file")
_web_aligned :: proc "c" (alignment, size: uint) -> rawptr {
	context = runtime.default_context()
	ptr, err := runtime.mem_alloc_non_zeroed(int(size), int(max(alignment, 16)))
	if err != nil do return nil
	return raw_data(ptr)
}

@(export, link_name = "memalign")
_web_memalign :: proc "c" (alignment, size: uint) -> rawptr { return _web_aligned(alignment, size) }

@(export, link_name = "posix_memalign")
_web_posix_memalign :: proc "c" (out: ^rawptr, alignment, size: uint) -> i32 {
	out^ = _web_aligned(alignment, size)
	return 0 if out^ != nil else 12
}

@(export, link_name = "emscripten_builtin_memalign")
_web_builtin_memalign :: proc "c" (alignment, size: uint) -> rawptr { return _web_aligned(alignment, size) }

@(export, link_name = "emscripten_builtin_malloc")
_web_builtin_malloc :: proc "c" (size: uint) -> rawptr { return _web_aligned(16, size) }

@(export, link_name = "emscripten_builtin_calloc")
_web_builtin_calloc :: proc "c" (num, size: uint) -> rawptr {
	ptr := _web_aligned(16, num * size)
	if ptr != nil do runtime.mem_zero(ptr, int(num * size))
	return ptr
}

@(export, link_name = "emscripten_builtin_free")
_web_builtin_free :: proc "c" (ptr: rawptr) {
	context = runtime.default_context()
	runtime.mem_free(ptr)
}

// Emscripten's C library calls these names from inside itself.
@(export, link_name = "__libc_malloc")
_web_libc_malloc :: proc "c" (size: uint) -> rawptr { return _web_aligned(16, size) }

@(export, link_name = "__libc_calloc")
_web_libc_calloc :: proc "c" (num, size: uint) -> rawptr { return _web_builtin_calloc(num, size) }

@(export, link_name = "__libc_free")
_web_libc_free :: proc "c" (ptr: rawptr) { _web_builtin_free(ptr) }

// What the page's mhMemory() reads: the bytes the heap holds in all, and the
// bytes in use, which is that minus what the allocator has free. The wasm
// memory never shrinks, so the bytes in use are the number that shows
// whether unloading gave memory back. Walks the free lists: for a readout,
// not for every frame.
@(export, link_name = "mh_web_heap_bytes")
_web_heap_bytes :: proc "c" () -> f64 {
	context = runtime.default_context()
	return f64(runtime.wasm_allocator_size())
}

@(export, link_name = "mh_web_live_bytes")
_web_live_bytes :: proc "c" () -> f64 {
	context = runtime.default_context()
	return f64(runtime.wasm_allocator_size() - runtime.wasm_allocator_free_space())
}
