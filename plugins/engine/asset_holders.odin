package engine

// Holds and references: what keeps an asset in use, beside the live
// components that reference it.
//
// A holder is a counted set of asset files. It is optional: code that needs
// assets kept holds them with one, and a scene still loading has one from its
// start until its objects exist. After that the scene's live components keep
// its assets in use, and the scene holds nothing.
//
// A load records its set while it runs. It asks for each asset with
// asset_preload, and a type's preload proc asks for the assets its own file
// names (a material asks for its textures), so every asset the load asks for
// is added to the holder that is recording:
//
//   h := asset_holder_make("assets/level2.scene")
//   prev := asset_holder_record(h)
//   asset_preload(ref)             // `ref` and what it asks for are in `h`
//   asset_holder_record(prev)
//   ...
//   asset_holder_release(h)        // the scene's objects exist
//
// - A set lists files, by guid: an asset file is held as a whole, with its
//   sub-assets.
// - A loading scene holds its own file and the files of its nested prefabs
//   too.
// - A scene that a component field names does not load with the scene, so it
//   is not in the set.
//
// A reference is an asset file that another asset's file names: an
// asset_preload call made inside another asset's preload proc records one.
// asset_references(guid) lists them, so an asset in use keeps the assets it
// references in use (a material keeps its textures).
//
// - Nothing is freed here.
// - Main thread only, like asset_preload.

import "base:runtime"
import "core:strings"

// A set of held assets. 0 is no holder: adding to it and releasing it do
// nothing.
Asset_Holder :: distinct u32

@(private = "file")
_Holder :: struct {
	name:   string, // owned: who holds, a scene's path
	assets: map[Asset_GUID]struct{},
}

@(private = "file")
_holders: map[Asset_Holder]_Holder

// How many holders hold each asset. An asset with none is not in the map.
@(private = "file")
_held: map[Asset_GUID]int

@(private = "file")
_next_holder: Asset_Holder

// The holder asset_preload adds to.
@(private = "file")
_recording: Asset_Holder

// A new, empty holder. `name` says who holds: a scene's path.
asset_holder_make :: proc(name: string) -> Asset_Holder {
	context.allocator = runtime.default_allocator()
	_next_holder += 1
	_holders[_next_holder] = _Holder{name = strings.clone(name)}
	return _next_holder
}

// Adds the asset file `guid` to the set of `h`. An asset already in the set
// stays in it once.
asset_holder_add :: proc(h: Asset_Holder, guid: Asset_GUID) {
	if h == 0 || asset_guid_is_empty(guid) do return
	hd, ok := &_holders[h]
	if !ok do return
	if guid in hd.assets do return
	context.allocator = runtime.default_allocator()
	hd.assets[guid] = {}
	_held[guid] += 1
}

// Makes `h` the holder asset_preload adds to, and gives the one it replaces:
// the caller puts that one back when its loads are started. 0 records nothing.
asset_holder_record :: proc(h: Asset_Holder) -> (previous: Asset_Holder) {
	previous = _recording
	_recording = h
	return previous
}

// asset_preload calls it for every asset it is asked for.
asset_holder_note :: proc(guid: Asset_GUID) {
	asset_holder_add(_recording, guid)
}

// Ends the holder `h`: its assets lose one holder each. `unheld` counts the
// ones left with no holder.
asset_holder_release :: proc(h: Asset_Holder) -> (unheld: int) {
	if h == 0 do return 0
	hd, ok := _holders[h]
	if !ok do return 0
	delete_key(&_holders, h)
	if _recording == h do _recording = 0

	for guid in hd.assets {
		left := _held[guid] - 1
		if left > 0 {
			_held[guid] = left
		} else {
			delete_key(&_held, guid)
			unheld += 1
		}
	}
	delete(hd.assets)
	delete(hd.name, runtime.default_allocator())
	return unheld
}

// How many holders hold the asset file `guid`.
asset_holder_count :: proc(guid: Asset_GUID) -> int {
	return _held[guid]
}

// Whether `guid` is in the set of `h`.
asset_holder_holds :: proc(h: Asset_Holder, guid: Asset_GUID) -> bool {
	hd, ok := &_holders[h]
	return ok && guid in hd.assets
}

// How many assets the set of `h` lists. 0 for a released holder.
asset_holder_size :: proc(h: Asset_Holder) -> int {
	hd, ok := &_holders[h]
	return len(hd.assets) if ok else 0
}

// The asset files each asset's load asked for, by the asking file.
@(private = "file")
_references: map[Asset_GUID][dynamic]Asset_GUID

// Records that the file `from` names the file `to`. asset_preload calls it
// with the asset whose preload proc runs. Nothing happens for an empty
// `from`, for `from == to` (a model asking for its own sub-asset), and for a
// pair already recorded.
asset_reference_note :: proc(from, to: Asset_GUID) {
	if asset_guid_is_empty(from) || asset_guid_is_empty(to) || from == to do return
	context.allocator = runtime.default_allocator()
	_, refs, _, _ := map_entry(&_references, from)
	for g in refs do if g == to do return
	append(refs, to)
}

// The asset files the load of `guid` asked for. Valid until the next note.
asset_references :: proc(guid: Asset_GUID) -> []Asset_GUID {
	refs, ok := _references[guid]
	return refs[:] if ok else nil
}

// An edited asset can name other assets: its references are recorded again
// on its next load.
@(asset_on_changed)
asset_on_changed_asset_references :: proc(guid: Asset_GUID, path: string, change: Asset_Change) {
	if refs, ok := _references[guid]; ok {
		delete(refs)
		delete_key(&_references, guid)
	}
}

// Drops every holder and every reference. A load released after this
// releases nothing.
@(phase={key=EngineShutdown, order=20})
engine_shutdown_asset_holds :: proc() {
	for _, hd in _holders {
		delete(hd.assets)
		delete(hd.name, runtime.default_allocator())
	}
	delete(_holders)
	delete(_held)
	_holders = nil
	_held = nil
	_recording = 0
	for _, refs in _references do delete(refs)
	delete(_references)
	_references = nil
}
