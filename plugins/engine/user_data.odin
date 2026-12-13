package engine

// The user data folder and the files a game keeps in it
// (plugins/engine/docs/UserData.md).
//
// The folder is the platform's own one for this user and game, from the
// Player setting's company and title (gfx.pref_path). It can be set to any
// other folder (user_data_dir_set, the game's --user-data=<folder>
// argument): the editor and every run a build profile starts use
// `UserSettings/user_data` in the project, tests a folder under builds/. A
// platform that gives no folder is an error said once: every write then
// fails and every read gives the caller's default. No other folder is used
// in its place.
//
// A user file is a JSON object of named values, `<folder>/<name>.json`. Any
// value the serializer writes can be stored: a number, a string, a struct.
// - A file is read once, on first use, and kept in memory, each value as its
//   JSON text. A change marks the file, and user_file_save writes it. Every
//   changed file is written when the engine shuts down.
// - A write goes to `<name>.json.tmp`, which is flushed to the disk. The
//   previous file becomes `<name>.json.bak`, then the new file takes its
//   name. A file that does not parse is read from its `.bak`, so a write cut
//   off part way loses at most the last save.
// - A read gives a new value and never writes into one the caller holds. A
//   struct with a typ_guid is read over its type's reset defaults: a field
//   the file does not have keeps its default, a field the type does not have
//   is skipped. So a game update that adds or removes a field still reads
//   its players' files.
// - Prefs (prefs_*) is the file named `prefs`. The save plugin keeps its slots
//   in `saves/`.
// - Main thread only.

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:time"
import gfx "moonhug:libs/gfx"
import "moonhug:libs/log"
import core "moonhug:libs/core"

// The folder a development run uses, relative to the project root (the
// working directory of the editor and the player): beside the developer's
// other own settings, and not in the library, which is cleared at will.
USER_DATA_DEV_DIR :: "UserSettings/user_data"

// The file prefs live in.
PREFS_FILE :: "prefs"

@(private = "file")
_User_File :: struct {
	values: map[string]string, // key -> the value's JSON text, on the default allocator
	dirty:  bool,
}

// Cross-frame state: default allocator, keys and values owned.
@(private = "file") _user_dir: string
@(private = "file") _user_dir_missing: bool // the platform gave none, said once
@(private = "file") _user_files: map[string]^_User_File

// The folder user files live in: the one set (user_data_dir_set), else the
// platform's folder for the Player setting's company and title, made when
// missing. "" when the platform gives none, with the error logged once.
user_data_dir :: proc() -> string {
	if _user_dir == "" && !_user_dir_missing {
		_ensure_player_settings()
		dir := gfx.pref_path(player_settings.company, player_settings.title)
		if dir == "" {
			_user_dir_missing = true
			log.errorf("[UserData] the platform gives no folder for this game's files (company %q, title %q): prefs and saves are not kept", player_settings.company, player_settings.title)
			return ""
		}
		_user_dir = strings.clone(dir, runtime.default_allocator())
	}
	return _user_dir
}

// Sets the folder user files live in, and forgets every file read from the
// old one, changes not saved included. The editor and game builds point it
// at USER_DATA_DEV_DIR, tests at a folder of their own, and a game takes it
// from --user-data=<folder>.
user_data_dir_set :: proc(dir: string) {
	_user_files_forget()
	delete(_user_dir, runtime.default_allocator())
	_user_dir = strings.clone(dir, runtime.default_allocator())
	_user_dir_missing = false
}

// --- One file -------------------------------------------------------------------

// Stores `value` under `key` in the user file `file` ("prefs", "saves/slot1").
// The file is written by user_file_save, or when the engine shuts down.
user_file_set :: proc(file, key: string, value: $T) {
	data, merr := json.marshal(value, {spec = .JSON}, context.temp_allocator)
	if merr != nil do fmt.panicf("user file %q: %q does not serialize: %v", file, key, merr)
	_user_value_put(file, key, data)
}

// The typed procs above and below are made once per value type: what does
// not need the type is here, made once.
@(private = "file")
_user_value_put :: proc(file, key: string, data: []byte) {
	f := _user_file(file)
	text := strings.clone(string(core.json_canonicalize_floats(data, context.temp_allocator)), runtime.default_allocator())
	if old, has := f.values[key]; has {
		delete(old, runtime.default_allocator())
		f.values[key] = text
	} else {
		f.values[strings.clone(key, runtime.default_allocator())] = text
	}
	f.dirty = true
}

// The value under `key`, read as a T. `default` comes back, with found
// false, when the file has no such key or what it holds does not read as a
// T (said in the log). The value is a new one: nothing the caller holds is
// written into. Strings and arrays in a found value are allocated on
// context.allocator and are the caller's to free.
user_file_get :: proc(file, key: string, default: $T) -> (value: T, found: bool) {
	text, has := _user_file(file).values[key]
	if !has do return default, false
	// A registered type reads over its reset defaults, any other over zero.
	err: json.Unmarshal_Error
	if _user_type_registered(T) {
		err = _user_value_read_registered(text, &value, T)
	} else {
		err = json.unmarshal(transmute([]byte)text, &value)
	}
	if err != nil {
		_user_value_read_failed(file, key, T, err)
		return default, false
	}
	return value, true
}

@(private = "file")
_user_type_registered :: proc(tid: typeid) -> bool {
	_, registered := core.get_pointer_typeid_by_typeid(tid)
	return registered
}

@(private = "file")
_user_value_read_registered :: proc(text: string, ptr: rawptr, tid: typeid) -> json.Unmarshal_Error {
	return core.unmarshal_over_reset(transmute([]byte)text, ptr, tid)
}

@(private = "file")
_user_value_read_failed :: proc(file, key: string, tid: typeid, err: json.Unmarshal_Error) {
	log.errorf("[UserData] %s: %q does not read as %v: %v", _user_file_path(file), key, tid, err)
}

user_file_has :: proc(file, key: string) -> bool {
	return key in _user_file(file).values
}

// Whether the user file `file` holds anything: values in memory, written or
// not, else a file or its backup on disk.
user_file_exists :: proc(file: string) -> bool {
	if f, loaded := _user_files[file]; loaded do return len(f.values) > 0
	path := _user_file_path(file)
	return path != "" && (os.exists(path) || os.exists(fmt.tprintf("%s.bak", path)))
}

// Takes `key` out of the user file `file`.
user_file_delete_key :: proc(file, key: string) {
	f := _user_file(file)
	if key not_in f.values do return
	k, v := delete_key(&f.values, key)
	delete(k, runtime.default_allocator())
	delete(v, runtime.default_allocator())
	f.dirty = true
}

// Writes the user file `file` if it changed since it was read or written.
// False when the write failed: the file on disk is the previous one.
user_file_save :: proc(file: string) -> bool {
	f, loaded := _user_files[file]
	if !loaded || !f.dirty do return true
	if !_user_file_write(file, f) do return false
	f.dirty = false
	return true
}

// Deletes the user file `file` from memory and disk, its `.bak` with it.
user_file_delete :: proc(file: string) {
	if file in _user_files {
		k, f := delete_key(&_user_files, file)
		delete(k, runtime.default_allocator())
		_user_file_free(f)
	}
	path := _user_file_path(file)
	if path == "" do return
	os.remove(path)
	os.remove(fmt.tprintf("%s.bak", path))
	os.remove(fmt.tprintf("%s.tmp", path))
}

// Writes every user file that changed.
user_files_save :: proc() -> bool {
	ok := true
	for file in _user_files do if !user_file_save(file) do ok = false
	return ok
}

// A user file.
User_File_Info :: struct {
	name:     string, // without `.json`, the name the user_file procs take
	modified: time.Time, // zero for one not written yet
	size:     i64,       // 0 for one not written yet
}

// The user files in the folder `dir` of the user data folder ("" for the
// folder itself, "saves" for the save plugin's), by name: every one
// user_file_exists is true for. So one that holds values and is not written
// yet is listed, and so is one with only its backup left. Temp-allocated.
user_files_list :: proc(dir: string) -> []User_File_Info {
	out := make([dynamic]User_File_Info, context.temp_allocator)
	known :: proc(out: []User_File_Info, name: string) -> bool {
		for o in out do if o.name == name do return true
		return false
	}
	if root := user_data_dir(); root != "" {
		full := dir == "" ? root : fmt.tprintf("%s/%s", root, dir)
		if handle, oerr := os.open(full); oerr == nil {
			defer os.close(handle)
			infos, _ := os.read_dir(handle, -1, context.temp_allocator)
			// The files first, then the backups of files that are gone.
			for suffix in ([]string{".json", ".json.bak"}) {
				for info in infos {
					if info.type == .Directory || !strings.has_suffix(info.name, suffix) do continue
					stem := strings.trim_suffix(info.name, suffix)
					name := dir == "" ? stem : fmt.tprintf("%s/%s", dir, stem)
					if known(out[:], name) do continue
					// A file read and emptied since is no file any more.
					if f, loaded := _user_files[name]; loaded && len(f.values) == 0 do continue
					append(&out, User_File_Info{name = name, modified = info.modification_time, size = info.size})
				}
			}
		}
	}
	for name, f in _user_files {
		if len(f.values) == 0 || known(out[:], name) do continue
		slash := strings.last_index_byte(name, '/')
		if (slash < 0 ? "" : name[:slash]) != dir do continue
		append(&out, User_File_Info{name = name})
	}
	slice.cold_sort_by(out[:], proc(a, b: User_File_Info) -> bool { return a.name < b.name })
	return out[:]
}

// --- Prefs ------------------------------------------------------------------------

// Stores `value` under `key` in the prefs file: settings a player keeps from
// run to run (a volume, a language, key bindings), or anything small.
prefs_set :: proc(key: string, value: $T) {
	user_file_set(PREFS_FILE, key, value)
}

// The pref under `key`, or `default` with found false (user_file_get):
//   volume := engine.prefs_get("volume", f32(1))
prefs_get :: proc(key: string, default: $T) -> (value: T, found: bool) {
	return user_file_get(PREFS_FILE, key, default)
}

prefs_has :: proc(key: string) -> bool {
	return user_file_has(PREFS_FILE, key)
}

prefs_delete :: proc(key: string) {
	user_file_delete_key(PREFS_FILE, key)
}

// Writes the prefs file now. It is written when the engine shuts down too,
// but a phone can end an app without a shutdown.
prefs_save :: proc() -> bool {
	return user_file_save(PREFS_FILE)
}

// --- Internals --------------------------------------------------------------------

// A user file's name names a file inside the user data folder: no absolute
// path, no `..`, no extension. It comes from code, so anything else is a bug
// in the caller. A name a player typed is data in a file, not a file name.
// "" when there is no user data folder.
@(private = "file")
_user_file_path :: proc(file: string) -> string {
	if file == "" || filepath.is_abs(file) || strings.contains(file, "..") || strings.contains(file, "\\") || strings.has_suffix(file, ".json") {
		fmt.panicf("user file name %q: a name inside the user data folder, with no extension", file)
	}
	dir := user_data_dir()
	if dir == "" do return ""
	return fmt.tprintf("%s/%s.json", dir, file)
}

// The user file, read from disk on first use.
@(private = "file")
_user_file :: proc(file: string) -> ^_User_File {
	if f, loaded := _user_files[file]; loaded do return f
	context.allocator = runtime.default_allocator()
	if _user_files == nil do _user_files = make(map[string]^_User_File)
	f := new(_User_File)
	f.values = make(map[string]string)
	if path := _user_file_path(file); path != "" {
		if !_user_file_read(path, f) && os.exists(path) {
			backup := fmt.tprintf("%s.bak", path)
			if _user_file_read(backup, f) {
				log.warningf("[UserData] %s does not parse, its last good copy %s is used", path, backup)
				f.dirty = true
			} else {
				log.errorf("[UserData] %s does not parse and has no good copy: it reads as empty", path)
			}
		} else if !os.exists(path) {
			// A write cut off after the old file was moved away.
			if _user_file_read(fmt.tprintf("%s.bak", path), f) do f.dirty = true
		}
	}
	_user_files[strings.clone(file)] = f
	return f
}

// Fills `f` from the file at `path`. False for a file that is missing or
// does not parse as an object, with `f` left empty.
@(private = "file")
_user_file_read :: proc(path: string, f: ^_User_File) -> bool {
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return false
	v, perr := json.parse(data, .JSON, true, context.temp_allocator)
	if perr != nil do return false
	obj, is_obj := v.(json.Object)
	if !is_obj do return false
	for key, value in obj {
		text, merr := json.marshal(value, {spec = .JSON}, context.temp_allocator)
		if merr != nil do continue
		f.values[strings.clone(key, runtime.default_allocator())] = strings.clone(string(text), runtime.default_allocator())
	}
	return true
}

// Writes `<name>.json.tmp` and flushes it to the disk, moves the current
// file to `.bak`, then moves the new one into place. One value a line, keys
// in order, so the file reads and diffs well.
@(private = "file")
_user_file_write :: proc(file: string, f: ^_User_File) -> bool {
	path := _user_file_path(file)
	if path == "" do return false // no user data folder: said once by user_data_dir
	if err := os.make_directory_all(filepath.dir(path)); err != nil && err != .Exist {
		log.errorf("[UserData] cannot make the folder of %s: %v", path, err)
		return false
	}
	keys := make([dynamic]string, 0, len(f.values), context.temp_allocator)
	for key in f.values do append(&keys, key)
	slice.cold_sort(keys[:])
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "{\n")
	for key, i in keys {
		name, _ := json.marshal(key, {spec = .JSON}, context.temp_allocator)
		fmt.sbprintf(&b, "  %s: %s%s\n", string(name), f.values[key], "," if i + 1 < len(keys) else "")
	}
	strings.write_string(&b, "}\n")

	tmp := fmt.tprintf("%s.tmp", path)
	if !_write_flushed(tmp, b.buf[:]) {
		log.errorf("[UserData] cannot write %s", tmp)
		return false
	}
	if os.exists(path) {
		backup := fmt.tprintf("%s.bak", path)
		os.remove(backup)
		if err := os.rename(path, backup); err != nil {
			log.errorf("[UserData] cannot keep %s as %s: %v", path, backup, err)
			return false
		}
	}
	if err := os.rename(tmp, path); err != nil {
		log.errorf("[UserData] cannot move %s to %s: %v", tmp, path, err)
		return false
	}
	return true
}

// Writes `data` to `path` and has the system put it on the disk before
// returning: a rename right after it then never names an empty file, even
// when the power goes.
@(private = "file")
_write_flushed :: proc(path: string, data: []u8) -> bool {
	file, oerr := os.open(path, {.Write, .Create, .Trunc})
	if oerr != nil do return false
	defer os.close(file)
	if _, werr := os.write(file, data); werr != nil do return false
	return os.sync(file) == nil
}

@(private = "file")
_user_file_free :: proc(f: ^_User_File) {
	for k, v in f.values {
		delete(k, runtime.default_allocator())
		delete(v, runtime.default_allocator())
	}
	delete(f.values)
	free(f, runtime.default_allocator())
}

@(private = "file")
_user_files_forget :: proc() {
	for k, f in _user_files {
		delete(k, runtime.default_allocator())
		_user_file_free(f)
	}
	delete(_user_files)
	_user_files = nil
}

// The changed files are written while the world still works, then everything
// is freed.
@(phase={key=EngineShutdown, order=900})
engine_shutdown_user_data :: proc() {
	user_files_save()
	_user_files_forget()
	delete(_user_dir, runtime.default_allocator())
	_user_dir = ""
	_user_dir_missing = false
}

// The editor keeps its runs' files in the project.
@(phase={key=EngineInit, order=2, mode=Editor})
editor_user_data_init :: proc() {
	user_data_dir_set(USER_DATA_DEV_DIR)
}
