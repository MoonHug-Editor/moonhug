package save

// Game saves (plugins/save/docs/Saves.md): named slots, each holding values by
// key, the same kind of values prefs hold. A slot is the user file
// `saves/<slot>` in the user data folder (plugins/engine/user_data.odin), so a
// slot is written atomically with a backup, read over its types' defaults,
// and kept in memory once read.
//
//   save.set("slot1", "progress", progress)
//   save.write("slot1")
//   ...
//   p, found := save.get("slot1", "progress", Progress{})
//
// A slot is named by code: "slot1", "autosave". A name a player gives a save
// is data in the slot, a value like any other:
//
//   save.set("slot1", "name", typed_name)
//
// Main thread only.

import "core:fmt"
import "core:strings"
import "core:time"
import "moonhug:packages/engine"

// The folder of the user data folder that holds the slots.
SAVES_DIR :: "saves"

// A slot on disk.
Info :: struct {
	slot:     string,
	modified: time.Time,
	size:     i64,
}

// Stores `value` under `key` in the slot. The slot is written by `write`, or
// when the engine shuts down.
set :: proc(slot, key: string, value: $T) {
	engine.user_file_set(_file(slot), key, value)
}

// The value under `key` in the slot, or `default` with found false when the
// slot has no such key (engine.user_file_get).
get :: proc(slot, key: string, default: $T) -> (value: T, found: bool) {
	return engine.user_file_get(_file(slot), key, default)
}

has :: proc(slot, key: string) -> bool {
	return engine.user_file_has(_file(slot), key)
}

// Takes `key` out of the slot.
delete_key :: proc(slot, key: string) {
	engine.user_file_delete_key(_file(slot), key)
}

// Writes the slot now. False when the write failed: the slot on disk is the
// previous one.
write :: proc(slot: string) -> bool {
	return engine.user_file_save(_file(slot))
}

// Whether the slot holds anything, written or not.
exists :: proc(slot: string) -> bool {
	return engine.user_file_exists(_file(slot))
}

// Deletes the slot from memory and disk, its backup with it.
delete_slot :: proc(slot: string) {
	engine.user_file_delete(_file(slot))
}

// Every slot `exists` is true for, by file name: one not written yet has no
// time and no size. Temp-allocated.
list :: proc() -> []Info {
	files := engine.user_files_list(SAVES_DIR)
	out := make([]Info, len(files), context.temp_allocator)
	for f, i in files {
		out[i] = Info{slot = strings.trim_prefix(f.name, SAVES_DIR + "/"), modified = f.modified, size = f.size}
	}
	return out
}

// A slot's name is a file name on every platform: letters, digits, `_` and
// `-`. It comes from code, so anything else is a bug in the caller.
@(private = "file")
_file :: proc(slot: string) -> string {
	ok := len(slot) > 0
	for c in transmute([]u8)slot {
		switch c {
		case 'a' ..= 'z', 'A' ..= 'Z', '0' ..= '9', '_', '-':
		case:
			ok = false
		}
	}
	if !ok do fmt.panicf("save slot %q: letters, digits, _ and - only. A name a player gives a save is a value in the slot: save.set(slot, \"name\", name)", slot)
	return fmt.tprintf("%s/%s", SAVES_DIR, slot)
}
