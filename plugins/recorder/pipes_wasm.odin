#+build wasm32
package recorder

// A browser build starts no encoder process, so there is no pipe to break.
@(private)
_ignore_broken_pipes :: proc() {}
