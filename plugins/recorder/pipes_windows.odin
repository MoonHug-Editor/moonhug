#+build windows
package recorder

// Windows raises no signal on a broken pipe: the write returns an error.
@(private)
_ignore_broken_pipes :: proc() {}
