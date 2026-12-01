package engine_tests

// The asset manager's table of loaded assets (moonhug:libs/assets,
// asset_manager.odin): one row per asset file, one entry per cache entry.

import "core:encoding/uuid"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import "core:time"
import asset_pipeline "moonhug:editor/assets"
import "moonhug:packages/engine"
import assets "moonhug:libs/assets"

@(private = "file")
_guid :: proc(text: string) -> engine.Asset_GUID {
	id, _ := uuid.read(text)
	return engine.Asset_GUID(id)
}

// Entries of one file make one row: parts of one cache, other caches, and
// sub-asset keys. Bytes add up, a second add replaces, a remove of an
// unknown entry does nothing.
@(test)
test_asset_manager_table_rows_are_files :: proc(t: ^testing.T) {
	model := _guid("5a5a5a5a-0000-4000-8000-000000000001")
	other := _guid("5a5a5a5a-0000-4000-8000-000000000002")
	defer engine.asset_cache_cleared("test mesh")
	defer engine.asset_cache_cleared("test texture")
	defer engine.asset_cache_cleared("test other")

	engine.asset_cache_added("test mesh", model, 100, part = 0)
	engine.asset_cache_added("test mesh", model, 50, part = 1)
	image := engine.asset_key(engine.PPtr{guid = model, local_id = 7})
	engine.asset_cache_added("test texture", image, 1000)
	engine.asset_cache_added("test other", other, 5)

	row, ok := engine.asset_loaded(model)
	testing.expect(t, ok, "the model is loaded")
	testing.expectf(t, row.entries == 3 && row.bytes == 1150, "a model's parts and its image are one row, got %d entries, %d bytes", row.entries, row.bytes)
	_, image_row := engine.asset_loaded(image)
	testing.expect(t, !image_row, "a sub-asset key has no row of its own")

	engine.asset_cache_added("test mesh", model, 70, part = 1)
	row, _ = engine.asset_loaded(model)
	testing.expectf(t, row.entries == 3 && row.bytes == 1170, "a second add replaces the entry's bytes, got %d entries, %d bytes", row.entries, row.bytes)

	engine.asset_cache_removed("test mesh", model, part = 9)
	engine.asset_cache_removed("test missing", model)
	row, _ = engine.asset_loaded(model)
	testing.expect(t, row.entries == 3, "removing an unknown entry does nothing")

	engine.asset_cache_removed("test texture", image)
	row, _ = engine.asset_loaded(model)
	testing.expectf(t, row.entries == 2 && row.bytes == 170, "the image leaves the model's row, got %d entries, %d bytes", row.entries, row.bytes)

	engine.asset_cache_cleared("test mesh")
	_, ok = engine.asset_loaded(model)
	testing.expect(t, !ok, "a file with no entry left has no row")
	_, ok = engine.asset_loaded(other)
	testing.expect(t, ok, "clearing one cache leaves the others")
}

// The caches report to the table: a material file loads into its row and
// leaves with its unload, a scene file's bytes are in the scene file cache.
@(test)
test_asset_manager_caches_report_loads_and_unloads :: proc(t: ^testing.T) {
	dir :: "moonhug/tests/fixtures/_asset_manager_tmp"
	defer _remove_tree(dir)
	os.make_directory(dir)
	text :: `{"color": [1, 0, 0, 1]}`
	if !testing.expect(t, os.write_entire_file(dir + "/stone.mat", transmute([]byte)string(text)) == nil) do return
	engine.asset_db_init(dir)
	defer engine.asset_db_shutdown()
	asset_pipeline.asset_db_refresh()
	raw, known := engine.asset_db_get_guid(dir + "/stone.mat")
	if !testing.expect(t, known, "stone.mat is in the asset db") do return
	stone := engine.Asset_GUID(raw)

	engine.material_cache_init()
	defer engine.material_cache_shutdown()
	_, mok := engine.material_load(stone)
	if !testing.expect(t, mok, "the material loads") do return
	row, ok := engine.asset_loaded(stone)
	testing.expectf(t, ok && row.type == "mat" && row.entries == 1, "the material is a loaded mat file, got %v", row)
	found := false
	for a in engine.assets_loaded() do if a.guid == stone do found = true
	testing.expect(t, found, "the list has it")
	testing.expect(t, engine.assets_loaded_count("mat") >= 1)

	engine.material_unload(stone)
	_, ok = engine.asset_loaded(stone)
	testing.expect(t, !ok, "the unload takes it out")

	engine.material_load(stone)
	engine.material_cache_shutdown()
	_, ok = engine.asset_loaded(stone)
	testing.expect(t, !ok, "the cache's shutdown takes it out")
	engine.material_cache_init()
}

// A file's row carries its count and the files it names. A change in the
// editor keeps both: they go when the count reaches 0.
@(test)
test_asset_manager_rows_carry_counts_and_references :: proc(t: ^testing.T) {
	from := _guid("5a5a5a5a-0000-4000-8000-000000000003")
	to := _guid("5a5a5a5a-0000-4000-8000-000000000004")
	defer engine.asset_cache_cleared("test refs")
	engine.asset_hold(engine.PPtr{guid = from})
	engine.asset_load_for(from, engine.PPtr{guid = to})
	engine.asset_load_for(from, engine.PPtr{guid = to})
	engine.asset_cache_added("test refs", from)
	row, _ := engine.asset_loaded(from)
	testing.expectf(t, row.count == 1 && len(row.references) == 1 && row.references[0] == to, "the row has its count and names `to` once, got %v", row)
	by := engine.asset_named_by(to)
	testing.expectf(t, len(by) == 1 && by[0] == from, "`to` is named by `from` alone, got %v", by)
	assets.asset_changed(from, "x.mat", .Modified)
	testing.expect(t, len(engine.asset_references(from)) == 1, "a change keeps the references")
	engine.asset_release(engine.PPtr{guid = from})
	testing.expect(t, len(engine.asset_references(from)) == 0 && engine.asset_count(to) == 0, "the count reaching 0 gives them back")
	_ = engine.assets_unused_take()
}

@(private = "file")
_order: [dynamic]string

@(private = "file")
_unloaded: [dynamic]engine.PPtr

@(private = "file")
_zz_unload :: proc(ref: engine.PPtr) {
	append(&_order, "unload")
	append(&_unloaded, ref)
}

@(private = "file")
_zz_before :: proc(guid: engine.Asset_GUID, path: string, change: engine.Asset_Change) {
	append(&_order, "before")
}

@(private = "file")
_zz_after :: proc(guid: engine.Asset_GUID, path: string, change: engine.Asset_Change) {
	append(&_order, "after")
}

// A changed file goes through the unload procs of its type, with no local
// id: after the change hooks of a negative order (the end of its jobs), and
// before the rest (an import). asset_unload calls the same procs.
@(test)
test_asset_manager_unload_procs_run_for_a_changed_file :: proc(t: ^testing.T) {
	_order = make([dynamic]string, context.temp_allocator)
	_unloaded = make([dynamic]engine.PPtr, context.temp_allocator)
	engine.asset_unload_add("zzun", _zz_unload)
	engine.asset_on_changed_add("zzun", _zz_before, order = -5)
	engine.asset_on_changed_add("zzun", _zz_after, order = 5)
	guid := _guid("5a5a5a5a-0000-4000-8000-000000000005")

	assets.asset_changed(guid, "dir/x.zzun", .Modified)
	testing.expectf(t, len(_unloaded) == 1 && _unloaded[0] == engine.PPtr{guid = guid}, "the unload proc gets the whole file, got %v", _unloaded)
	found := false
	for step, i in _order {
		if step != "unload" do continue
		found = true
		testing.expectf(t, i > 0 && _order[i - 1] == "before", "the unload runs after the negative orders, got %v", _order)
		testing.expectf(t, i + 1 < len(_order) && _order[i + 1] == "after", "and before the rest, got %v", _order)
	}
	testing.expect(t, found, "the unload ran")

	assets.asset_changed(guid, "dir/x.other", .Modified)
	testing.expect(t, len(_unloaded) == 1, "a file of another type does not reach it")
}

@(private = "file")
_freed: [dynamic]engine.PPtr

// A test cache: the unload proc drops the file's entry, as a real cache does.
@(private = "file")
_test_unload :: proc(ref: engine.PPtr) {
	append(&_freed, ref)
	engine.asset_cache_removed("test free", ref.guid)
}

// At the end of a frame a game frees the files whose count reached 0 through
// the unload procs of their type. A file under a resources folder stays, so
// does a type with no unload proc, and the editor frees nothing.
@(test)
test_unused_assets_are_freed_at_the_end_of_the_frame :: proc(t: ^testing.T) {
	tc := new(TestCtx)
	defer free(tc)
	setup(tc, "")
	context.user_ptr = &tc.uc
	defer teardown(tc)
	// Freed at the end of the frame its count reaches 0.
	delay := engine.asset_settings.unload_delay
	engine.asset_settings.unload_delay = 0
	defer engine.asset_settings.unload_delay = delay
	dir :: "moonhug/tests/fixtures/_asset_free_tmp"
	defer _remove_tree(dir)
	defer engine.asset_cache_cleared("test free")
	os.make_directory(dir)
	os.make_directory(dir + "/resources")
	files := []string{"/rock.zzfree", "/resources/icon.zzfree", "/notes.zzkeep"}
	for f in files do testing.expect(t, os.write_entire_file(strings.concatenate({dir, f}, context.temp_allocator), transmute([]byte)string("x")) == nil)
	engine.asset_db_init(dir)
	defer engine.asset_db_shutdown()
	asset_pipeline.asset_db_refresh()
	refs: [3]engine.PPtr
	for f, i in files {
		raw, _ := engine.asset_db_get_guid(strings.concatenate({dir, f}, context.temp_allocator))
		refs[i] = engine.PPtr{guid = engine.Asset_GUID(raw)}
	}
	rock, icon, notes := refs[0], refs[1], refs[2]
	_freed = make([dynamic]engine.PPtr, context.temp_allocator)
	engine.asset_unload_add("zzfree", _test_unload)
	_ = engine.assets_unused_take()
	use :: proc(refs: ..engine.PPtr) {
		for r in refs {
			engine.asset_cache_added("test free", r.guid)
			engine.asset_hold(r)
		}
		for r in refs do engine.asset_release(r)
	}

	// The editor: a count reaching 0 frees nothing.
	use(rock)
	engine.assets_unused_frame()
	testing.expect(t, len(_freed) == 0, "the editor frees nothing")

	tc.uc.is_editor = false
	defer tc.uc.is_editor = true
	use(rock, icon, notes)
	engine.assets_unused_frame()
	testing.expectf(t, len(_freed) == 1 && _freed[0] == rock, "the file with an unload proc is freed, got %v", _freed)
	_, rock_loaded := engine.asset_loaded(rock.guid)
	_, icon_loaded := engine.asset_loaded(icon.guid)
	_, notes_loaded := engine.asset_loaded(notes.guid)
	testing.expect(t, !rock_loaded && icon_loaded && notes_loaded, "a resources file and a type with no unload proc stay loaded")

	// Counted again within the frame: not freed.
	engine.asset_cache_added("test free", rock.guid)
	engine.asset_hold(rock)
	engine.asset_release(rock)
	engine.asset_hold(rock)
	engine.assets_unused_frame()
	testing.expect(t, len(_freed) == 1, "a file counted again by the end of the frame stays")
	engine.asset_release(rock)
	engine.assets_unused_frame()
}

@(private = "file")
_play_unload :: proc(ref: engine.PPtr) {
	append(&_freed, ref)
	engine.asset_cache_removed("test play", ref.guid)
}

// Play mode counts and frees the way a game does. What was loaded when Play
// started keeps a count the editor holds for the run, so the run frees none
// of it and Stop reloads nothing. What the run loaded and dropped is freed
// during the run. After Stop the editor frees nothing.
@(test)
test_play_mode_frees_what_the_run_dropped_and_keeps_what_play_started_with :: proc(t: ^testing.T) {
	tc := new(TestCtx)
	defer free(tc)
	setup(tc, "")
	context.user_ptr = &tc.uc
	defer teardown(tc)
	// Freed at the end of the frame its count reaches 0.
	delay := engine.asset_settings.unload_delay
	engine.asset_settings.unload_delay = 0
	defer engine.asset_settings.unload_delay = delay
	dir :: "moonhug/tests/fixtures/_asset_play_tmp"
	defer _remove_tree(dir)
	defer engine.asset_cache_cleared("test play")
	os.make_directory(dir)
	for f in ([]string{"/before.zzplay", "/during.zzplay"}) do testing.expect(t, os.write_entire_file(strings.concatenate({dir, f}, context.temp_allocator), transmute([]byte)string("x")) == nil)
	engine.asset_db_init(dir)
	defer engine.asset_db_shutdown()
	asset_pipeline.asset_db_refresh()
	b_raw, _ := engine.asset_db_get_guid(dir + "/before.zzplay")
	d_raw, _ := engine.asset_db_get_guid(dir + "/during.zzplay")
	before := engine.PPtr{guid = engine.Asset_GUID(b_raw)}
	during := engine.PPtr{guid = engine.Asset_GUID(d_raw)}
	_freed = make([dynamic]engine.PPtr, context.temp_allocator)
	engine.asset_unload_add("zzplay", _play_unload)
	_ = engine.assets_unused_take()

	testing.expect(t, !engine.assets_counted(), "the editor outside Play mode counts nothing")
	engine.asset_cache_added("test play", before.guid)
	engine.assets_exiting_edit_mode()
	engine.application_set_playing(true)
	testing.expect(t, engine.assets_counted(), "Play mode counts")
	testing.expect(t, engine.asset_count(before.guid) == 1, "the editor holds what Play started with")

	// A level of the run uses both and is unloaded.
	engine.asset_cache_added("test play", during.guid)
	engine.asset_hold(before)
	engine.asset_hold(during)
	engine.asset_release(before)
	engine.asset_release(during)
	engine.assets_unused_frame()
	testing.expectf(t, len(_freed) == 1 && _freed[0] == during, "the run frees what it loaded and dropped, got %v", _freed)
	_, kept := engine.asset_loaded(before.guid)
	testing.expect(t, kept, "what Play started with stays")

	engine.application_set_playing(false)
	engine.assets_entered_edit_mode()
	testing.expect(t, engine.asset_count(before.guid) == 0, "Stop gives the editor's counts back")
	engine.assets_unused_frame()
	_, kept = engine.asset_loaded(before.guid)
	testing.expect(t, kept && len(_freed) == 1, "and the editor frees nothing")
}

@(private = "file")
_delay_unload :: proc(ref: engine.PPtr) {
	append(&_freed, ref)
	engine.asset_cache_removed("test delay", ref.guid)
}

// A file at a count of 0 waits the Assets setting's unload_delay before it is
// freed. Counted again while it waits, it stays.
@(test)
test_unused_assets_wait_the_unload_delay :: proc(t: ^testing.T) {
	tc := new(TestCtx)
	defer free(tc)
	setup(tc, "")
	context.user_ptr = &tc.uc
	defer teardown(tc)
	delay := engine.asset_settings.unload_delay
	engine.asset_settings.unload_delay = 0.2
	defer engine.asset_settings.unload_delay = delay
	dir :: "moonhug/tests/fixtures/_asset_delay_tmp"
	defer _remove_tree(dir)
	defer engine.asset_cache_cleared("test delay")
	os.make_directory(dir)
	for f in ([]string{"/a.zzdelay", "/b.zzdelay"}) do testing.expect(t, os.write_entire_file(strings.concatenate({dir, f}, context.temp_allocator), transmute([]byte)string("x")) == nil)
	engine.asset_db_init(dir)
	defer engine.asset_db_shutdown()
	asset_pipeline.asset_db_refresh()
	a_raw, _ := engine.asset_db_get_guid(dir + "/a.zzdelay")
	b_raw, _ := engine.asset_db_get_guid(dir + "/b.zzdelay")
	a := engine.PPtr{guid = engine.Asset_GUID(a_raw)}
	b := engine.PPtr{guid = engine.Asset_GUID(b_raw)}
	_freed = make([dynamic]engine.PPtr, context.temp_allocator)
	engine.asset_unload_add("zzdelay", _delay_unload)
	_ = engine.assets_unused_take()
	tc.uc.is_editor = false
	defer tc.uc.is_editor = true

	for r in ([]engine.PPtr{a, b}) {
		engine.asset_cache_added("test delay", r.guid)
		engine.asset_hold(r)
		engine.asset_release(r)
	}
	engine.assets_unused_frame()
	testing.expect(t, len(_freed) == 0, "nothing is freed before the delay")
	seconds, waiting := engine.asset_unload_in(a.guid)
	testing.expectf(t, waiting && seconds > 0 && seconds <= 0.2, "it waits, freed in at most 0.2 seconds, got %v %v", waiting, seconds)

	// `b` is counted again while it waits.
	engine.asset_hold(b)
	time.sleep(250 * time.Millisecond)
	engine.assets_unused_frame()
	testing.expectf(t, len(_freed) == 1 && _freed[0] == a, "after the delay the file still at 0 is freed, got %v", _freed)
	_, b_loaded := engine.asset_loaded(b.guid)
	testing.expect(t, b_loaded, "the file counted again stays")

	// Its count reaching 0 again starts a new wait. A use while it waits, a
	// count taken and given back in one frame, starts the wait again too.
	engine.asset_release(b)
	engine.assets_unused_frame()
	time.sleep(120 * time.Millisecond)
	engine.asset_hold(b)
	engine.asset_release(b)
	engine.assets_unused_frame()
	time.sleep(120 * time.Millisecond)
	engine.assets_unused_frame()
	testing.expect(t, len(_freed) == 1, "the use restarted the wait, so the first one's 0.2 seconds free nothing")
	engine.assets_unused_frame()
	testing.expect(t, len(_freed) == 1, "a new wait starts")
	time.sleep(250 * time.Millisecond)
	engine.assets_unused_frame()
	testing.expect(t, len(_freed) == 2, "and ends with the free")
}

// A kept default loads once loads are counted, so the files it names are
// counted for it: a level that names its texture too cannot free it.
@(test)
test_kept_default_counts_the_files_it_names :: proc(t: ^testing.T) {
	tc := new(TestCtx)
	defer free(tc)
	setup(tc, "")
	context.user_ptr = &tc.uc
	defer teardown(tc)
	dir :: "moonhug/tests/fixtures/_asset_keep_tmp"
	defer _remove_tree(dir)
	os.make_directory(dir)
	testing.expect(t, os.write_entire_file(dir + "/skin.zzkeeptex", transmute([]byte)string("x")) == nil)
	engine.asset_db_init(dir)
	defer engine.asset_db_shutdown()
	asset_pipeline.asset_db_refresh()
	tex_raw, _ := engine.asset_db_get_guid(dir + "/skin.zzkeeptex")
	texture := engine.PPtr{guid = engine.Asset_GUID(tex_raw)}
	mat_text := fmt.tprintf(`{{"color": [1, 1, 1, 1], "texture": "%s"}}`, uuid.to_string(uuid.Identifier(texture.guid), context.temp_allocator))
	testing.expect(t, os.write_entire_file(dir + "/kept.mat", transmute([]byte)mat_text) == nil)
	asset_pipeline.asset_db_refresh()
	mat_raw, _ := engine.asset_db_get_guid(dir + "/kept.mat")
	material := engine.PPtr{guid = engine.Asset_GUID(mat_raw)}
	engine.material_cache_init()
	defer engine.material_cache_shutdown()
	_ = engine.assets_unused_take()

	engine.asset_keep(material)
	testing.expect(t, engine.asset_count(material.guid) == 1 && engine.asset_count(texture.guid) == 0, "kept, not loaded yet")
	tc.uc.is_editor = false
	defer tc.uc.is_editor = true
	engine.assets_unused_frame()
	testing.expect(t, engine.asset_count(material.guid) == 1, "the keep's count stays")
	testing.expectf(t, engine.asset_count(texture.guid) == 1, "the first counted frame loads it, and it counts its texture, got %d", engine.asset_count(texture.guid))
	_ = engine.assets_unused_take()
}

@(private = "file")
_cycle_partner: map[engine.Asset_GUID]engine.Asset_GUID

// A file that names the other file of a broken pair, as a prefab nests one.
@(private = "file")
_cycle_load :: proc(ref: engine.PPtr) {
	if partner, ok := _cycle_partner[ref.guid]; ok do engine.asset_load(engine.PPtr{guid = partner})
}

// Two files that name each other, a broken nesting cycle: their loads end,
// and one of the two references is left out, so releasing them brings both
// to 0 whichever loads first.
@(test)
test_asset_files_naming_each_other_load_and_reach_zero :: proc(t: ^testing.T) {
	dir :: "moonhug/tests/fixtures/_asset_cycle_tmp"
	defer _remove_tree(dir)
	os.make_directory(dir)
	for f in ([]string{"/a.zzcycle", "/b.zzcycle"}) do testing.expect(t, os.write_entire_file(strings.concatenate({dir, f}, context.temp_allocator), transmute([]byte)string("x")) == nil)
	engine.asset_db_init(dir)
	defer engine.asset_db_shutdown()
	asset_pipeline.asset_db_refresh()
	a_raw, _ := engine.asset_db_get_guid(dir + "/a.zzcycle")
	b_raw, _ := engine.asset_db_get_guid(dir + "/b.zzcycle")
	a := engine.PPtr{guid = engine.Asset_GUID(a_raw)}
	b := engine.PPtr{guid = engine.Asset_GUID(b_raw)}
	_cycle_partner = make(map[engine.Asset_GUID]engine.Asset_GUID, context.temp_allocator)
	_cycle_partner[a.guid] = b.guid
	_cycle_partner[b.guid] = a.guid
	defer _cycle_partner = nil
	engine.asset_load_add("zzcycle", _cycle_load)
	_ = engine.assets_unused_take()

	// A, then B on its own while A is loaded: the order that would close the
	// loop.
	engine.asset_load(a)
	engine.asset_load(b)
	testing.expectf(t, len(engine.asset_references(a.guid)) + len(engine.asset_references(b.guid)) == 1, "one of the two references is recorded, got %v and %v", engine.asset_references(a.guid), engine.asset_references(b.guid))
	engine.asset_release(a)
	engine.asset_release(b)
	testing.expect(t, engine.asset_count(a.guid) == 0 && engine.asset_count(b.guid) == 0, "both reach 0")

	// A file that names itself loads too.
	_cycle_partner[a.guid] = a.guid
	engine.asset_load(a)
	testing.expect(t, engine.asset_count(a.guid) == 1, "naming itself adds no count")
	engine.asset_release(a)
	_ = engine.assets_unused_take()
}
