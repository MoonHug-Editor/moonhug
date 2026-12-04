package engine_tests

// Asset preload and scene_load_async. host.scene nests inner.scene, whose
// MeshRenderer names three assets: a material record of its own file, a
// material file, and a file of a type only this test loads (.zzpre).

import "core:encoding/json"
import "core:encoding/uuid"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import "core:time"
import asset_pipeline "moonhug:editor/assets"
import "moonhug:packages/engine"

@(private = "file")
_INNER_FMT :: `{{
  "root": 1,
  "transforms": [
    {{"local_id": 1, "name": "Inner", "is_active": true,
     "position": [0,0,0], "rotation": [0,0,0,1], "scale": [1,1,1], "render_layer": 1,
     "parent": {{"pptr": {{"local_id": 0, "guid": "00000000-0000-0000-0000-000000000000"}}}},
     "children": [], "components": [{{"local_id": 3}}]}}
  ],
  "nested_scenes": [], "breadcrumbs": [],
  "components": [
    {{"__type": "73e161a0-c599-4cfb-9826-447e05baa76c",
     "base": {{"local_id": 3, "enabled": true}},
     "materials": [
       {{"local_id": 77, "guid": "00000000-0000-0000-0000-000000000000"}},
       "%s",
       "%s"
     ]}}
  ],
  "assets": [{{"local_id": 77, "type": "mat", "name": "Green", "data": {{"color": [0, 1, 0, 1]}}}}]
}}`

@(private = "file")
_Files :: struct {
	host:                             string,
	inner_guid, stone_guid, zz_guid: engine.Asset_GUID,
}

@(private = "file")
_zz_loaded: [dynamic]engine.PPtr

@(private = "file")
_zz_preload :: proc(ref: engine.PPtr) {
	append(&_zz_loaded, ref)
}

@(private = "file")
_author :: proc(t: ^testing.T, tc: ^TestCtx, dir: string) -> (f: _Files, ok: bool) {
	path :: proc(dir, name: string) -> string {
		return strings.concatenate({dir, "/", name}, context.temp_allocator)
	}
	guid_of :: proc(t: ^testing.T, p: string) -> (engine.Asset_GUID, bool) {
		raw, known := engine.asset_db_get_guid(p)
		testing.expectf(t, known, "%s is in the asset db", p)
		return engine.Asset_GUID(raw), known
	}
	os.make_directory(dir)
	if !testing.expect(t, os.write_entire_file(path(dir, "stone.mat"), transmute([]byte)string(`{"color": [1, 0, 0, 1]}`)) == nil) do return
	if !testing.expect(t, os.write_entire_file(path(dir, "thing.zzpre"), transmute([]byte)string("x")) == nil) do return
	engine.asset_db_init(dir)
	asset_pipeline.asset_db_refresh()
	f.stone_guid = guid_of(t, path(dir, "stone.mat")) or_return
	f.zz_guid = guid_of(t, path(dir, "thing.zzpre")) or_return

	inner := fmt.tprintf(_INNER_FMT,
		uuid.to_string(uuid.Identifier(f.stone_guid), context.temp_allocator),
		uuid.to_string(uuid.Identifier(f.zz_guid), context.temp_allocator))
	if !testing.expect(t, os.write_entire_file(path(dir, "inner.scene"), transmute([]byte)inner) == nil) do return
	asset_pipeline.asset_db_refresh()
	f.inner_guid = guid_of(t, path(dir, "inner.scene")) or_return

	// host: the bootstrap scene with inner nested, saved.
	f.host = path(dir, "host.scene")
	if !testing.expect(t, engine.scene_instantiate_guid_nested(f.inner_guid, engine.Transform_Handle(tc.scene.root.handle)) != {}, "inner nests into host") do return
	if !testing.expect(t, engine.scene_save(tc.scene, f.host), "host saves") do return
	asset_pipeline.asset_db_refresh()
	return f, true
}

@(private = "file")
_has :: proc(list: []engine.PPtr, ref: engine.PPtr) -> bool {
	for r in list do if r == ref do return true
	return false
}

@(private = "file")
_renderer_count :: proc(tc: ^TestCtx, s: ^engine.Scene) -> int {
	n := 0
	it := engine.pool_iterator(&tc.world.transforms)
	for tr, ih in engine.pool_next(&it) {
		if tr.scene != s do continue
		th := ih
		th.type_key = .Transform
		_, mr := engine.transform_get_comp(engine.Transform_Handle(th), engine.MeshRenderer)
		if mr != nil do n += 1
	}
	return n
}

// The walk lists a nested prefab as a scene to open, and lists a sub-asset of
// the file, a file by guid and nothing else: no type guid, no object.
@(test)
test_scene_file_asset_refs_lists_files_sub_assets_and_nested_prefabs :: proc(t: ^testing.T) {
	tc := new(TestCtx)
	defer free(tc)
	setup(tc, "")
	context.user_ptr = &tc.uc
	defer teardown(tc)
	dir :: "moonhug/tests/fixtures/_scene_load_refs_tmp"
	defer _remove_tree(dir)
	defer engine.scene_lib_shutdown()
	defer engine.asset_db_shutdown()
	f, ok := _author(t, tc, dir)
	if !ok do return

	refs: engine.Scene_Asset_Refs
	refs.assets = make([dynamic]engine.PPtr, context.temp_allocator)
	refs.scenes = make([dynamic]engine.Asset_GUID, context.temp_allocator)

	host, host_ok := engine.scene_file_load(f.host)
	if !testing.expect(t, host_ok, "host parses") do return
	defer engine.scene_file_destroy(&host)
	host_raw, _ := engine.asset_db_get_guid(f.host)
	engine.scene_file_asset_refs(&host, engine.Asset_GUID(host_raw), &refs)
	testing.expectf(t, len(refs.scenes) == 1 && refs.scenes[0] == f.inner_guid, "host names inner as its one nested prefab, got %v", refs.scenes)

	inner, inner_ok := engine.scene_file_load(strings.concatenate({dir, "/inner.scene"}, context.temp_allocator))
	if !testing.expect(t, inner_ok, "inner parses") do return
	defer engine.scene_file_destroy(&inner)
	engine.scene_file_asset_refs(&inner, f.inner_guid, &refs)
	// An override record in host can name the same assets: each is listed once.
	testing.expectf(t, len(refs.assets) == 3, "three assets in all, got %v", refs.assets)
	testing.expect(t, _has(refs.assets[:], engine.PPtr{guid = f.inner_guid, local_id = 77}), "the record of inner's own file")
	testing.expect(t, _has(refs.assets[:], engine.PPtr{guid = f.stone_guid}), "the material file")
	testing.expect(t, _has(refs.assets[:], engine.PPtr{guid = f.zz_guid}), "the .zzpre file")

	// A second walk of the same file adds nothing.
	engine.scene_file_asset_refs(&inner, f.inner_guid, &refs)
	testing.expectf(t, len(refs.assets) == 3 && len(refs.scenes) == 1, "a second walk adds nothing")
}

// Outside a running game no frame runs the loads: the scene is loaded, and
// the assets of its nested prefab preloaded, when the call returns.
@(test)
test_scene_load_async_outside_a_game_loads_before_it_returns :: proc(t: ^testing.T) {
	tc := new(TestCtx)
	defer free(tc)
	setup(tc, "")
	context.user_ptr = &tc.uc
	defer teardown(tc)
	dir :: "moonhug/tests/fixtures/_scene_load_sync_tmp"
	defer _remove_tree(dir)
	defer engine.scene_lib_shutdown()
	defer engine.asset_db_shutdown()
	f, ok := _author(t, tc, dir)
	if !ok do return
	engine.asset_load_add("zzpre", _zz_preload)
	_zz_loaded = make([dynamic]engine.PPtr, context.temp_allocator)

	// A prefab by hand: its assets load.
	testing.expect(t, engine.asset_load(engine.PPtr{guid = f.inner_guid}), "a prefab preloads")
	testing.expectf(t, len(_zz_loaded) == 1, "the prefab's .zzpre file loads, got %v", _zz_loaded)
	clear(&_zz_loaded)

	h := engine.scene_load_async(f.host)
	testing.expect(t, engine.scene_load_done(h), "done at return")
	testing.expect(t, engine.scene_load_progress(h) == 1)
	s := engine.scene_load_scene(h)
	if !testing.expect(t, s != nil, "the scene is loaded") do return
	tc.scene = s
	testing.expectf(t, _renderer_count(tc, s) == 1, "inner's renderer is in the scene")
	testing.expectf(t, len(_zz_loaded) == 1 && _zz_loaded[0] == engine.PPtr{guid = f.zz_guid}, "the .zzpre file preloads once, got %v", _zz_loaded)

	missing := engine.scene_load_async(strings.concatenate({dir, "/nope.scene"}, context.temp_allocator), additive = true)
	testing.expect(t, engine.scene_load_done(missing) && engine.scene_load_scene(missing) == nil, "a missing file ends the load with no scene")
}

// In a running game the load advances one piece per step, holds before it
// creates the scene when asked to, and finishes after scene_load_activate.
@(test)
test_scene_load_async_in_a_game_runs_over_steps_and_holds_activation :: proc(t: ^testing.T) {
	tc := new(TestCtx)
	defer free(tc)
	setup(tc, "")
	context.user_ptr = &tc.uc
	defer teardown(tc)
	dir :: "moonhug/tests/fixtures/_scene_load_steps_tmp"
	defer _remove_tree(dir)
	defer engine.scene_lib_shutdown()
	defer engine.asset_db_shutdown()
	f, ok := _author(t, tc, dir)
	if !ok do return
	engine.asset_load_add("zzpre", _zz_preload)
	_zz_loaded = make([dynamic]engine.PPtr, context.temp_allocator)

	engine.application_set_playing(true)
	defer engine.application_set_playing(false)

	h := engine.scene_load_async(f.host, additive = true, activate = false)
	testing.expect(t, !engine.scene_load_done(h) && engine.scene_load_progress(h) == 0, "nothing runs in the call")

	// A budget of 0 runs one piece per step. The file parses on a worker:
	// the steps go on until the parse is in, for up to two seconds.
	last := f32(0)
	steps := 0
	start := time.tick_now()
	for !engine.scene_load_ready(h) && time.duration_seconds(time.tick_since(start)) < 2 {
		engine.scene_loads_step(0)
		steps += 1
		p := engine.scene_load_progress(h)
		testing.expectf(t, p >= last, "progress never goes back: %v after %v", p, last)
		last = p
		time.sleep(100 * time.Microsecond)
	}
	testing.expectf(t, engine.scene_load_ready(h), "the load reaches its hold, after %d steps", steps)
	testing.expectf(t, steps > 3, "the work is spread over steps, got %d", steps)
	testing.expectf(t, len(_zz_loaded) == 1, "the assets are loaded at the hold, got %v", _zz_loaded)
	testing.expect(t, last < 1 && !engine.scene_load_done(h) && engine.scene_load_scene(h) == nil, "no scene yet")
	testing.expect(t, engine.asset_count(f.stone_guid) == 1, "the assets are counted before the scene exists")

	// Held: more steps change nothing.
	engine.scene_loads_step(0)
	testing.expect(t, engine.scene_load_ready(h), "still on hold")

	engine.scene_load_activate(h)
	for _ in 0 ..< 4 do engine.scene_loads_step(0)
	testing.expect(t, engine.scene_load_done(h) && engine.scene_load_progress(h) == 1, "done after activate")
	s := engine.scene_load_scene(h)
	if !testing.expect(t, s != nil, "the scene is loaded") do return
	testing.expect(t, s != tc.scene && engine.sm_scene_is_loaded(tc.scene), "additive: the first scene stays")
	testing.expectf(t, _renderer_count(tc, s) == 1, "inner's renderer is in the new scene")
	testing.expect(t, engine.asset_count(f.stone_guid) == 1, "the scene keeps the load's count")
}

// A file's count: the caller's own, and one for each file that names it,
// however often. A count that reaches 0 gives back the counts of the files
// it names, and the files that reached 0 are listed once.
@(test)
test_asset_counts_follow_loads_references_and_releases :: proc(t: ^testing.T) {
	guid :: proc(text: string) -> engine.Asset_GUID {
		id, _ := uuid.read(text)
		return engine.Asset_GUID(id)
	}
	level := guid("11111111-1111-4111-8111-111111111111")
	shared := guid("22222222-2222-4222-8222-222222222222")
	other := guid("33333333-3333-4333-8333-333333333333")
	_ = engine.assets_unused_take()

	engine.asset_hold(engine.PPtr{guid = level})
	engine.asset_hold(engine.PPtr{guid = level})
	engine.asset_load_for(level, engine.PPtr{guid = shared})
	engine.asset_load_for(level, engine.PPtr{guid = shared, local_id = 4})
	engine.asset_load_for(level, engine.PPtr{guid = level, local_id = 7})
	engine.asset_load_for(other, engine.PPtr{guid = shared})
	testing.expect(t, engine.asset_count(level) == 2, "two holds, and naming its own sub-asset adds nothing")
	testing.expect(t, engine.asset_count(shared) == 2, "one count per file that names it")
	testing.expectf(t, len(engine.asset_references(level)) == 1, "the level names one file, got %v", engine.asset_references(level))

	engine.asset_release(engine.PPtr{guid = level})
	testing.expect(t, engine.asset_count(level) == 1 && engine.asset_count(shared) == 2, "a count left keeps what it names")
	engine.asset_release(engine.PPtr{guid = level})
	testing.expect(t, engine.asset_count(level) == 0 && engine.asset_count(shared) == 1, "at 0 the level gives back its references")
	testing.expect(t, len(engine.asset_references(level)) == 0, "and forgets them")
	unused := engine.assets_unused_take()
	testing.expectf(t, len(unused) == 1 && unused[0] == level, "only the level reached 0, got %v", unused)

	// `other` was never held: it gives back its reference all the same.
	engine.asset_hold(engine.PPtr{guid = other})
	engine.asset_release(engine.PPtr{guid = other})
	testing.expect(t, engine.asset_count(shared) == 0)
	unused = engine.assets_unused_take()
	testing.expectf(t, len(unused) == 2, "other and shared reached 0, got %v", unused)

	// Counted again from 0: a file that reached 0 and came back is not unused.
	engine.asset_hold(engine.PPtr{guid = shared})
	engine.asset_release(engine.PPtr{guid = shared})
	engine.asset_hold(engine.PPtr{guid = shared})
	testing.expect(t, len(engine.assets_unused_take()) == 0, "a file counted again by the time of the list is not unused")
	engine.asset_release(engine.PPtr{guid = shared})
	_ = engine.assets_unused_take()
}

@(private = "file")
_chain_target: engine.PPtr

// A type whose file names another asset: its preload proc asks for that one.
@(private = "file")
_chain_preload :: proc(ref: engine.PPtr) {
	engine.asset_load(_chain_target)
}

// A level keeps one count of its scene file from the start of its load. The
// file counts the prefab nested in it, the prefab counts the assets it
// names, and a load proc that asks for another asset counts it. Unloading
// the level brings every count back to 0.
@(test)
test_scene_load_counts_its_file_and_what_the_file_names :: proc(t: ^testing.T) {
	tc := new(TestCtx)
	defer free(tc)
	setup(tc, "")
	context.user_ptr = &tc.uc
	defer teardown(tc)
	dir :: "moonhug/tests/fixtures/_scene_load_counts_tmp"
	defer _remove_tree(dir)
	defer engine.scene_lib_shutdown()
	defer engine.asset_db_shutdown()
	os.make_directory(dir)
	if !testing.expect(t, os.write_entire_file(dir + "/deep.zzdeep", transmute([]byte)string("x")) == nil) do return
	f, ok := _author(t, tc, dir)
	if !ok do return
	deep_raw, deep_known := engine.asset_db_get_guid(dir + "/deep.zzdeep")
	if !testing.expect(t, deep_known, "deep.zzdeep is in the asset db") do return
	deep := engine.Asset_GUID(deep_raw)
	host_raw, _ := engine.asset_db_get_guid(f.host)
	host := engine.Asset_GUID(host_raw)
	counted := []engine.Asset_GUID{host, f.inner_guid, f.stone_guid, f.zz_guid, deep}

	// thing.zzpre asks for deep.zzdeep, which no scene names. The load
	// procs stay registered for the tests after this one: they find no target.
	_chain_target = engine.PPtr{guid = deep}
	defer _chain_target = {}
	engine.asset_load_add("zzpre", _chain_preload)
	_zz_loaded = make([dynamic]engine.PPtr, context.temp_allocator)
	_ = engine.assets_unused_take()

	engine.application_set_playing(true)
	defer engine.application_set_playing(false)

	h := engine.scene_load_async(f.host, additive = true, activate = false)
	start := time.tick_now()
	for !engine.scene_load_ready(h) && time.duration_seconds(time.tick_since(start)) < 2 {
		engine.scene_loads_step(0)
		time.sleep(100 * time.Microsecond)
	}
	if !testing.expect(t, engine.scene_load_ready(h), "the load reaches its hold") do return
	for guid in counted {
		testing.expectf(t, engine.asset_count(guid) == 1, "%v has one count on hold, got %d", guid, engine.asset_count(guid))
	}
	testing.expectf(t, len(engine.asset_references(host)) == 1 && engine.asset_references(host)[0] == f.inner_guid, "the level's file names its prefab, got %v", engine.asset_references(host))
	refs := engine.asset_references(f.zz_guid)
	testing.expectf(t, len(refs) == 1 && refs[0] == deep, "thing.zzpre names deep.zzdeep alone, got %v", refs)

	engine.scene_load_activate(h)
	for _ in 0 ..< 4 do engine.scene_loads_step(0)
	s := engine.scene_load_scene(h)
	if !testing.expect(t, s != nil && s.count_key == host, "the scene exists and keeps the count of its file") do return
	for guid in counted {
		testing.expectf(t, engine.asset_count(guid) == 1, "%v keeps its count once the scene exists", guid)
	}

	engine.sm_scene_unload(s)
	for guid in counted {
		testing.expectf(t, engine.asset_count(guid) == 0, "%v has no count once the scene is unloaded", guid)
	}
	unused := engine.assets_unused_take()
	testing.expectf(t, len(unused) == len(counted), "every counted file reached 0, got %v", unused)

	// A load that fails counts nothing.
	failed := engine.scene_load_async(dir + "/nope.scene", additive = true)
	start = time.tick_now()
	for !engine.scene_load_done(failed) && time.duration_seconds(time.tick_since(start)) < 2 {
		engine.scene_loads_step(0)
		time.sleep(100 * time.Microsecond)
	}
	testing.expect(t, engine.scene_load_done(failed) && engine.scene_load_scene(failed) == nil, "the load fails")
	for guid in counted {
		testing.expectf(t, engine.asset_count(guid) == 0, "a failed load counts nothing, %v", guid)
	}
}

// Each prefab a game spawns keeps one count of its prefab file until its
// root is destroyed. The last one gives the prefab, and what only it names,
// back to 0.
@(test)
test_spawned_prefab_counts_until_destroyed :: proc(t: ^testing.T) {
	tc := new(TestCtx)
	defer free(tc)
	setup(tc, "")
	context.user_ptr = &tc.uc
	defer teardown(tc)
	// Freed at the end of the frame its count reaches 0.
	delay := engine.asset_settings.unload_delay
	engine.asset_settings.unload_delay = 0
	defer engine.asset_settings.unload_delay = delay
	dir :: "moonhug/tests/fixtures/_spawn_counts_tmp"
	defer _remove_tree(dir)
	defer engine.scene_lib_shutdown()
	defer engine.asset_db_shutdown()
	f, ok := _author(t, tc, dir)
	if !ok do return
	root := engine.Transform_Handle(tc.scene.root.handle)
	// A game: the editor counts nothing yet.
	tc.uc.is_editor = false
	defer tc.uc.is_editor = true
	engine.material_cache_init()
	defer engine.material_cache_shutdown()

	a := engine.scene_instantiate_guid(f.inner_guid, root)
	b := engine.scene_instantiate_guid(f.inner_guid, root)
	if !testing.expect(t, a != {} && b != {}, "both spawn") do return
	testing.expectf(t, engine.asset_count(f.inner_guid) == 2, "one count per spawned instance, got %d", engine.asset_count(f.inner_guid))
	testing.expectf(t, engine.asset_count(f.stone_guid) == 1, "the prefab names its material once, got %d", engine.asset_count(f.stone_guid))

	engine.transform_destroy(a)
	testing.expect(t, engine.asset_count(f.inner_guid) == 1 && engine.asset_count(f.stone_guid) == 1, "one instance left keeps the prefab")
	engine.transform_destroy(b)
	testing.expect(t, engine.asset_count(f.inner_guid) == 0 && engine.asset_count(f.stone_guid) == 0 && engine.asset_count(f.zz_guid) == 0, "the last instance gives everything back")

	// The end of the frame frees the prefab: its bytes and the materials it
	// named, its own record included.
	_, cached_before := engine.scene_lib[f.inner_guid]
	testing.expect(t, cached_before, "the prefab's bytes are cached after the spawns")
	testing.expect(t, f.stone_guid in engine.material_cache, "the material it names is cached after the spawns")
	engine.assets_unused_frame()
	_, cached := engine.scene_lib[f.inner_guid]
	testing.expect(t, !cached, "the prefab's bytes left memory")
	testing.expect(t, f.stone_guid not_in engine.material_cache, "the material file it named left memory")
	testing.expect(t, engine.asset_key(engine.PPtr{guid = f.inner_guid, local_id = 77}) not_in engine.material_cache, "its own material record left memory")
}

@(private = "file")
_slow_done: int

@(private = "file")
_slow_work :: proc(job: ^engine.Asset_Job) {
	time.sleep(250 * time.Millisecond)
}

@(private = "file")
_slow_finish :: proc(job: ^engine.Asset_Job) {
	_slow_done += 1
}

// An asset type that loads on a worker thread.
@(private = "file")
_slow_preload :: proc(ref: engine.PPtr) {
	engine.asset_job_start(ref, "", _slow_finish, _slow_work, read = false)
}

// A load waits for the asset jobs its preload procs start: the scene is not
// created while a job runs, and the frame steps stay short meanwhile.
@(test)
test_scene_load_async_waits_for_asset_jobs :: proc(t: ^testing.T) {
	tc := new(TestCtx)
	defer free(tc)
	setup(tc, "")
	context.user_ptr = &tc.uc
	defer teardown(tc)
	dir :: "moonhug/tests/fixtures/_scene_load_jobs_tmp"
	defer _remove_tree(dir)
	defer engine.scene_lib_shutdown()
	defer engine.asset_db_shutdown()
	defer engine.asset_jobs_shutdown()
	f, ok := _author(t, tc, dir)
	if !ok do return
	engine.asset_load_add("zzpre", _slow_preload)
	_zz_loaded = make([dynamic]engine.PPtr, context.temp_allocator)
	_slow_done = 0

	engine.application_set_playing(true)
	defer engine.application_set_playing(false)

	h := engine.scene_load_async(f.host, additive = true)
	// Steps until the slow job starts: the file parses on a worker first.
	p: f32
    start := time.tick_now()

    for time.duration_seconds(time.tick_since(start)) < 2 {
        engine.scene_loads_step(0)
        p = engine.scene_load_progress(h)
        if p > 0.5 do break
        time.sleep(1 * time.Millisecond)
    }
	// The job's 250 ms are not over: the load is not done.
	testing.expect(t, !engine.scene_load_done(h) && _slow_done == 0, "the load waits for the job")
	testing.expectf(t, p > 0 && p < 1, "progress is part way, got %v", p)

	longest: f64
	for _ in 0 ..< 400 {
		start := time.tick_now()
		engine.scene_loads_step(1)
		longest = max(longest, time.duration_milliseconds(time.tick_since(start)))
		if engine.scene_load_done(h) do break
		time.sleep(2 * time.Millisecond)
	}
	testing.expect(t, engine.scene_load_done(h) && engine.scene_load_scene(h) != nil, "the load ends after the job")
	testing.expectf(t, _slow_done == 1, "the job finished once, got %d", _slow_done)
	testing.expectf(t, longest < 30, "no step waits for the 40 ms job, the longest took %.1f ms", longest)
}

// A scene file the asset database does not know counts its assets under a
// key of its own, so destroying the scene still gives every count back.
@(test)
test_unknown_scene_counts_under_a_key_of_its_own :: proc(t: ^testing.T) {
	tc := new(TestCtx)
	defer free(tc)
	setup(tc, "")
	context.user_ptr = &tc.uc
	defer teardown(tc)
	dir :: "moonhug/tests/fixtures/_scene_load_unknown_tmp"
	defer _remove_tree(dir)
	defer engine.scene_lib_shutdown()
	defer engine.asset_db_shutdown()
	f, ok := _author(t, tc, dir)
	if !ok do return
	// The same content under a path no refresh has seen.
	data, rerr := os.read_entire_file(f.host, context.temp_allocator)
	if !testing.expect(t, rerr == nil) do return
	unknown := dir + "/unknown.scene"
	testing.expect(t, os.write_entire_file(unknown, data) == nil)
	_, known := engine.asset_db_get_guid(unknown)
	testing.expect(t, !known, "the asset database does not know the file")

	engine.application_set_playing(true)
	defer engine.application_set_playing(false)
	h := engine.scene_load_async(unknown, additive = true)
	start := time.tick_now()
	for !engine.scene_load_done(h) && time.duration_seconds(time.tick_since(start)) < 2 {
		engine.scene_loads_step(0)
		time.sleep(100 * time.Microsecond)
	}
	s := engine.scene_load_scene(h)
	if !testing.expect(t, s != nil, "the scene loads") do return
	testing.expect(t, s.count_key != {} && s.count_key != s.asset_guid, "it counts under a key of its own")
	testing.expect(t, engine.asset_count(f.inner_guid) == 1 && engine.asset_count(f.stone_guid) == 1, "its prefab and the prefab's material are counted")
	engine.sm_scene_unload(s)
	testing.expect(t, engine.asset_count(f.inner_guid) == 0 && engine.asset_count(f.stone_guid) == 0, "destroying it gives every count back")
}

// A Lazy value is written as {"$lazy": <reference>}, reads back the same, and
// a plain reference reads into one too.
@(test)
test_lazy_json_form :: proc(t: ^testing.T) {
	Holder :: struct {
		skin: engine.Lazy,
	}
	id, _ := uuid.read("6a6a6a6a-0000-4000-8000-000000000001")
	g := engine.Asset_GUID(id)
	guid_text := uuid.to_string(id, context.temp_allocator)
	h := Holder{skin = {ref = {guid = g}}}
	data, merr := json.marshal(h, {spec = .JSON}, context.temp_allocator)
	if !testing.expect(t, merr == nil) do return
	testing.expectf(t, strings.contains(string(data), fmt.tprintf(`{{"$lazy": "%s"}}`, guid_text)), "written as a lazy object, got %s", string(data))
	back: Holder
	testing.expect(t, json.unmarshal(data, &back, allocator = context.temp_allocator) == nil && back.skin.ref == h.skin.ref, "it reads back")

	plain: Holder
	testing.expect(t, json.unmarshal(transmute([]byte)fmt.tprintf(`{{"skin": "%s"}}`, guid_text), &plain, allocator = context.temp_allocator) == nil && plain.skin.ref.guid == g, "a plain reference reads")
	sub: Holder
	testing.expect(t, json.unmarshal(transmute([]byte)fmt.tprintf(`{{"skin": {{"$lazy": {{"local_id": 5, "guid": "%s"}}}}}}`, guid_text), &sub, allocator = context.temp_allocator) == nil && sub.skin.ref == engine.PPtr{guid = g, local_id = 5}, "a sub-asset reads")
}

// A scene's load skips what a Lazy value names and loads a plain reference.
@(test)
test_scene_asset_refs_skip_lazy_values :: proc(t: ^testing.T) {
	tc := new(TestCtx)
	defer free(tc)
	setup(tc, "")
	context.user_ptr = &tc.uc
	defer teardown(tc)
	dir :: "moonhug/tests/fixtures/_scene_refs_lazy_tmp"
	defer _remove_tree(dir)
	defer engine.scene_lib_shutdown()
	defer engine.asset_db_shutdown()
	f, ok := _author(t, tc, dir)
	if !ok do return
	stone := uuid.to_string(uuid.Identifier(f.stone_guid), context.temp_allocator)
	zz := uuid.to_string(uuid.Identifier(f.zz_guid), context.temp_allocator)
	comp, perr := json.parse_string(fmt.tprintf(`{{"__type": "73e161a0-c599-4cfb-9826-447e05baa76c", "materials": ["%s"], "skins": [{{"$lazy": "%s"}}]}}`, stone, zz), parse_integers = true, allocator = context.temp_allocator)
	if !testing.expect(t, perr == nil) do return
	sf: engine.SceneFile
	sf.components = make([dynamic]json.Value, context.temp_allocator)
	append(&sf.components, comp)
	refs: engine.Scene_Asset_Refs
	refs.assets = make([dynamic]engine.PPtr, context.temp_allocator)
	refs.scenes = make([dynamic]engine.Asset_GUID, context.temp_allocator)
	engine.scene_file_asset_refs(&sf, {}, &refs)
	testing.expectf(t, len(refs.assets) == 1 && refs.assets[0].guid == f.stone_guid, "the plain reference alone, got %v", refs.assets)
}

// The file a _naming_preload names.
@(private = "file")
_named: engine.PPtr

// An asset type that loads at once and names a file that loads on a worker,
// as a material names its texture.
@(private = "file")
_naming_preload :: proc(ref: engine.PPtr) {
	engine.asset_load(_named)
}

// asset_load starts the load in the background: asset_loading is true until
// its job ends. asset_load_now waits for it. Both cover the files the asset
// names.
@(test)
test_asset_load_in_the_background_and_now :: proc(t: ^testing.T) {
	tc := new(TestCtx)
	defer free(tc)
	setup(tc, "")
	context.user_ptr = &tc.uc
	defer teardown(tc)
	dir :: "moonhug/tests/fixtures/_asset_load_bg_tmp"
	defer _remove_tree(dir)
	os.make_directory(dir)
	testing.expect(t, os.write_entire_file(dir + "/slow.zzbg", transmute([]byte)string("x")) == nil)
	testing.expect(t, os.write_entire_file(dir + "/outer.zzout", transmute([]byte)string("x")) == nil)
	engine.asset_db_init(dir)
	defer engine.asset_db_shutdown()
	asset_pipeline.asset_db_refresh()
	raw, _ := engine.asset_db_get_guid(dir + "/slow.zzbg")
	ref := engine.PPtr{guid = engine.Asset_GUID(raw)}
	engine.asset_load_add("zzbg", _slow_preload)
	_slow_done = 0

	engine.asset_load(ref)
	testing.expect(t, engine.asset_loading(ref), "the job runs after asset_load returns")
	engine.asset_release(ref)
	engine.asset_jobs_wait_all()
	testing.expect(t, !engine.asset_loading(ref) && _slow_done == 1, "and ends")

	_slow_done = 0
	engine.asset_load_now(ref)
	testing.expect(t, !engine.asset_loading(ref) && _slow_done == 1, "asset_load_now returns with the job done")
	engine.asset_release(ref)

	// A file whose own load ends at once and names the slow one.
	outer_raw, _ := engine.asset_db_get_guid(dir + "/outer.zzout")
	outer := engine.PPtr{guid = engine.Asset_GUID(outer_raw)}
	engine.asset_load_add("zzout", _naming_preload)
	_named = ref
	_slow_done = 0
	engine.asset_load(outer)
	testing.expect(t, engine.asset_loading(outer), "an asset is loading while a file it names is")
	engine.asset_jobs_wait_all()
	testing.expect(t, !engine.asset_loading(outer) && _slow_done == 1, "and is ready when that file is")
	engine.asset_release(outer)

	_slow_done = 0
	engine.asset_load_now(outer)
	testing.expect(t, _slow_done == 1 && !engine.asset_loading(outer), "asset_load_now waits for the file it names")
	engine.asset_release(outer)
	_ = engine.assets_unused_take()
}
