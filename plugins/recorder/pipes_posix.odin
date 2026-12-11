#+build !windows
#+build !wasm32
package recorder

import "core:sys/posix"

// A write to a pipe whose reader died (ffmpeg crashed) raises SIGPIPE, which
// ends the process. Ignored, the write returns an error the recorder logs.
@(private)
_ignore_broken_pipes :: proc() {
	posix.signal(.SIGPIPE, auto_cast posix.SIG_IGN)
}
