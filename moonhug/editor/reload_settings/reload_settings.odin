package reload_settings

// How a reload starts the editor again, read by moonhug/editor/reload.odin.
// A package of its own so the inspector's generated field tags can name it.

Reload :: struct {
	restart_process: bool `decor:help(text="Off: a reload starts the editor again inside the running process, and the window stays.\nOn: a reload starts a new process in place of the running one. The window closes and opens again, and the system takes back everything the old process held.\nTurn it on when the editor misbehaves after a reload: something was not released at shutdown.")`,
	restart_every:   int `decor:min(0) decor:help(text="After this many reloads inside one process, the next reload starts a new process instead. Each reload in the process keeps about 5 MB the system takes back only with the process. 0: never.")`,
}

@(user_settings={name="Reload", tab="Reload"})
settings: Reload = {restart_every = 40}
