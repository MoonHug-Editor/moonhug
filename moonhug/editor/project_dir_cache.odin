package editor

// Cached directory listings for the Project window. Both panes used to hit the
// filesystem EVERY FRAME — draw_file_list re-read + re-sorted the current
// folder, draw_directory_tree re-read every open tree folder, and
// _project_dir_has_subdir re-scanned per visible node — with a sort
// comparator calling the ALLOCATING strings.to_lower per comparison. At
// 120 fps that was the editor's single biggest CPU consumer (profiled).
//
// Listings are sorted once per scan (case-insensitive, keys computed once)
// and cached per path. Invalidation: explicitly after editor-side file
// mutations (rename, file ops, asset refresh on focus), plus a short TTL so
// external changes still show up quickly — same "no file watcher" stance as
// the asset db, at 2 Hz instead of 120 Hz. At the TTL a folder is read again
// only when its modification time moved.

import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:time"
import strings "core:strings"

Project_Dir_Entry :: struct {
	name:    string, // owned
	is_dir:  bool,
	is_link: bool, // a symlink (is_dir says what it points at); drawn with its own icon
}

@(private = "file")
_Dir_Listing :: struct {
	entries: []Project_Dir_Entry, // owned; sorted case-insensitive, dirs mixed
	ok:      bool,                // false = the scan itself failed
	scan_ns: i64,
	// The folder's own modification time at the scan: it changes when an
	// entry is added, removed or renamed, which is what a listing shows.
	mtime:   i64,
}

@(private = "file")
_dir_listings: map[string]_Dir_Listing // keys owned

@(private = "file")
_DIR_CACHE_TTL_NS :: i64(500_000_000)

// Sorted listing of `path` (500ms freshness). The slice is owned by the
// cache — use it within the frame, don't hold it.
//
// A listing older than that is checked, not read again: the folder is read
// only when its modification time moved. The check is one stat, so a tree of
// unchanged folders costs a stat each twice a second.
project_dir_listing :: proc(path: string) -> (entries: []Project_Dir_Entry, ok: bool) {
	now := time.now()._nsec
	old, found := _dir_listings[path]
	if found && now - old.scan_ns < _DIR_CACHE_TTL_NS {
		return old.entries, old.ok
	}
	mtime := project_dir_mtime_ns(path)
	if found && old.ok && mtime != 0 && mtime == old.mtime {
		old.scan_ns = now
		_dir_listings[path] = old
		return old.entries, old.ok
	}

	fresh, scan_ok := _dir_scan(path)
	if found {
		_listing_free(old)
		_dir_listings[path] = _Dir_Listing{entries = fresh, ok = scan_ok, scan_ns = now, mtime = mtime}
	} else {
		_dir_listings[strings.clone(path)] = _Dir_Listing{entries = fresh, ok = scan_ok, scan_ns = now, mtime = mtime}
	}
	return fresh, scan_ok
}

// The listing of `path` as it was last read, however long ago, read now only
// when there is none: for a question a stale answer serves until the folder
// is looked at properly, as a closed folder's arrow in the Project tree.
project_dir_listing_kept :: proc(path: string) -> (entries: []Project_Dir_Entry, ok: bool) {
	if old, found := _dir_listings[path]; found do return old.entries, old.ok
	return project_dir_listing(path)
}

// Counts invalidations, for caches built from the same tree (the Project
// window's search hits): a different number means they are stale.
_dir_cache_gen: u64

project_dir_cache_gen :: proc() -> u64 {
	return _dir_cache_gen
}

// Drop everything — call after any editor-side file mutation so the UI
// updates the same frame (external changes ride the TTL).
project_dir_cache_invalidate :: proc() {
	_dir_cache_gen += 1
	for k, l in _dir_listings {
		_listing_free(l)
		delete(k)
	}
	clear(&_dir_listings)
}

project_dir_cache_shutdown :: proc() {
	project_dir_cache_invalidate()
	delete(_dir_listings)
	_dir_listings = nil
}

@(private = "file")
_listing_free :: proc(l: _Dir_Listing) {
	for e in l.entries do delete(e.name)
	delete(l.entries)
}

@(private = "file")
_dir_scan :: proc(path: string) -> ([]Project_Dir_Entry, bool) {
	handle, err := os.open(path)
	if err != nil do return nil, false
	defer os.close(handle)
	infos, rerr := os.read_dir(handle, -1, context.temp_allocator)
	if rerr != nil do return nil, false
	defer os.file_info_slice_delete(infos, context.temp_allocator)

	// Case-insensitive sort with the lowercase key computed ONCE per entry.
	Sort_Row :: struct {
		lower:   string,
		name:    string,
		is_dir:  bool,
		is_link: bool,
	}
	rows := make([dynamic]Sort_Row, 0, len(infos), context.temp_allocator)
	for info in infos {
		// Symlinked dirs (samples installed via symlink) count as dirs —
		// os.is_dir follows the link.
		is_dir := info.type == .Directory
		if !is_dir && info.type == .Symlink {
			full, _ := filepath.join({path, info.name}, context.temp_allocator)
			is_dir = os.is_dir(full)
		}
		append(&rows, Sort_Row{
			lower   = strings.to_lower(info.name, context.temp_allocator),
			name    = info.name,
			is_dir  = is_dir,
			is_link = info.type == .Symlink,
		})
	}
	slice.cold_sort_by(rows[:], proc(a, b: Sort_Row) -> bool {
		return a.lower < b.lower
	})

	out := make([]Project_Dir_Entry, len(rows))
	for r, i in rows {
		out[i] = Project_Dir_Entry{name = strings.clone(r.name), is_dir = r.is_dir, is_link = r.is_link}
	}
	return out, true
}
