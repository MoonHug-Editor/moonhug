package mh

// Windows has no exec: runs `bin` and waits for it.
become :: proc(bin: string, args: []string) -> int {
	command := make([dynamic]string, context.temp_allocator)
	append(&command, bin)
	append(&command, ..args)
	return run(..command[:])
}
