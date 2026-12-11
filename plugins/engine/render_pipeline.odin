package engine

// The render pipeline: the frame as an asset (plugins/engine/docs/RenderPipeline.md).
//
// A `.renderpipeline` asset lists the steps a frame runs: the per-frame
// steps once, then one lane per slot. A camera names a slot (Camera.slot,
// "Main" by default) and renders through that lane. The project's active
// pipeline is the Rendering project setting, the essentials plugin's
// Default.renderpipeline when unset, and a built-in frame when neither
// exists, so the engine renders with no asset installed.
//
// A step is a proc declared with @(render_step) (render_step_registry.odin): the
// registry of what can be placed. The asset places instances of them, each
// with its own settings and port bindings, in the order the pipeline window
// lists them: a lane runs its steps in the order they appear in `steps`.
// Nothing is sorted: what you see is what runs.
//
// A placed step's ports are bound by name: a read takes the target of that
// name from the pool, a write creates it. The declared names are the
// defaults, and an entry may rebind a port (`binds`), so two blooms in one
// lane write `bloom` and `bloom_wide` and a tonemap picks which it reads.
// That is the whole wiring: a sequence with named ports carries the same
// information as a wired graph, laid out one way.
//
// Validation happens when a pipeline loads: a read no earlier step writes
// and an instance naming a step that is not installed (a removed plugin)
// are each warned once and the frame still renders, since both are the
// asset's business and not an engine invariant.

import "base:runtime"
import "core:encoding/json"
import "core:encoding/uuid"
import "core:fmt"
import "core:os"
import "core:strings"
import gfx "moonhug:libs/gfx"
import "moonhug:libs/log"
import "moonhug:libs/prof"
import "moonhug:libs/serialization"

// The slot a camera renders through when it names none, and the slot the
// editor's Scene window prefers (falling back to MAIN_SLOT).
MAIN_SLOT   :: "Main"
EDITOR_SLOT :: "Editor"

// One placed step: `step` names the registered @(render_step) proc, `slot`
// the lane ("" = the per-frame lane), `binds` the ports whose target differs
// from the declared name, `settings` the values of the step's settings struct
// as JSON (absent keys keep the step's defaults).
Pipeline_Entry :: struct {
	id:       i32,
	step:     string,
	slot:     string,
	muted:    bool, // placed but skipped: the frame runs as if it were not there
	binds:    [dynamic]Pipeline_Bind,
	settings: json.Value,
}

// A port of a placed step bound to another target name than it declares.
// `port` is the declared name (a read or a write of the step), `target` the
// pool name it uses instead. A read may bind to "final".
Pipeline_Bind :: struct {
	port:   string,
	target: string,
}

Pipeline_Slot :: struct {
	name: string,
}

@(typ_guid={guid = "6b1f3c2e-7d4a-4e85-9c0b-2a5f8d1e4c73"})
@(asset={menu = "Render Pipeline", file = "New Render Pipeline.renderpipeline", order = -4})
Render_Pipeline :: struct {
	slots:   [dynamic]Pipeline_Slot,
	steps:   [dynamic]Pipeline_Entry,
	next_id: i32,
}

// A new pipeline: the engine's frame on one Main slot. What the Create menu
// writes, and the built-in frame when no asset is installed.
type_reset_Render_Pipeline :: proc(p: ^Render_Pipeline) {
	type_cleanup_Render_Pipeline(p)
	p.next_id = 1
	pipeline_add_slot(p, MAIN_SLOT)
	pipeline_add_step(p, "environment_pass", "")
	pipeline_add_step(p, "shadow_atlas", "")
	for name in ([]string{"shadow_cascades", "scene_opaque", "scene_sky", "scene_under", "scene_transparent", "scene_over", "final_blit"}) {
		pipeline_add_step(p, name, MAIN_SLOT)
	}
}

type_cleanup_Render_Pipeline :: proc(p: ^Render_Pipeline) {
	for s in p.slots do delete(s.name)
	delete(p.slots)
	for &e in p.steps do pipeline_entry_destroy(&e)
	delete(p.steps)
	p^ = {}
}

pipeline_entry_destroy :: proc(e: ^Pipeline_Entry) {
	delete(e.step)
	delete(e.slot)
	for b in e.binds {
		delete(b.port)
		delete(b.target)
	}
	delete(e.binds)
	json.destroy_value(e.settings)
	e^ = {}
}

// The target a port of the entry uses: its binding, or the declared name.
pipeline_entry_port :: proc(e: Pipeline_Entry, port: string) -> string {
	for b in e.binds do if b.port == port do return b.target
	return port
}

// Binds a port to `target`, or unbinds it when `target` is "" or the declared name.
pipeline_entry_bind :: proc(e: ^Pipeline_Entry, port: string, target: string) {
	for b, i in e.binds {
		if b.port != port do continue
		if target == "" || target == port {
			delete(b.port)
			delete(b.target)
			ordered_remove(&e.binds, i)
		} else {
			delete(e.binds[i].target)
			e.binds[i].target = strings.clone(target)
		}
		return
	}
	if target == "" || target == port do return
	append(&e.binds, Pipeline_Bind{port = strings.clone(port), target = strings.clone(target)})
}

pipeline_add_slot :: proc(p: ^Render_Pipeline, name: string) -> bool {
	if name == "" || pipeline_find_slot(p, name) do return false
	append(&p.slots, Pipeline_Slot{name = strings.clone(name)})
	return true
}

pipeline_find_slot :: proc(p: ^Render_Pipeline, name: string) -> bool {
	for s in p.slots do if s.name == name do return true
	return false
}

// Removes a slot and every step placed in it.
pipeline_remove_slot :: proc(p: ^Render_Pipeline, name: string) {
	for i := len(p.steps) - 1; i >= 0; i -= 1 {
		if p.steps[i].slot == name {
			pipeline_entry_destroy(&p.steps[i])
			ordered_remove(&p.steps, i)
		}
	}
	for s, i in p.slots {
		if s.name == name {
			delete(s.name)
			ordered_remove(&p.slots, i)
			return
		}
	}
}

// Places a step in its lane: at the end, or at `index` within the lane
// (0 = first). The entry is inserted into `steps` right where that lane
// position falls, so array order and lane order agree.
pipeline_add_step :: proc(p: ^Render_Pipeline, step: string, slot: string, index := -1) -> i32 {
	if p.next_id < 1 do p.next_id = 1
	e := Pipeline_Entry{id = p.next_id, step = strings.clone(step), slot = strings.clone(slot)}
	p.next_id += 1
	at := _lane_insert_at(p, slot, index)
	inject_at(&p.steps, at, e)
	return e.id
}

// Moves a placed step to `slot` at lane position `index` (-1 = the end).
pipeline_move_step :: proc(p: ^Render_Pipeline, id: i32, slot: string, index := -1) -> bool {
	from := -1
	for e, i in p.steps do if e.id == id do from = i
	if from < 0 do return false
	e := p.steps[from]
	ordered_remove(&p.steps, from)
	if e.slot != slot {
		delete(e.slot)
		e.slot = strings.clone(slot)
	}
	at := _lane_insert_at(p, slot, index)
	inject_at(&p.steps, at, e)
	return true
}

// The steps of one lane, in order (temp-allocated pointers into `steps`).
pipeline_lane :: proc(p: ^Render_Pipeline, slot: string) -> []^Pipeline_Entry {
	out := make([dynamic]^Pipeline_Entry, context.temp_allocator)
	for &e in p.steps do if e.slot == slot do append(&out, &e)
	return out[:]
}

// The array index at which a step inserted at lane position `index` goes:
// before the lane's `index`-th step, or after the lane's last one (or at the
// array's end when the lane is empty).
@(private = "file")
_lane_insert_at :: proc(p: ^Render_Pipeline, slot: string, index: int) -> int {
	seen, last := 0, -1
	for e, i in p.steps {
		if e.slot != slot do continue
		if index >= 0 && seen == index do return i
		seen += 1
		last = i
	}
	return last + 1 if last >= 0 else len(p.steps)
}

pipeline_find_step :: proc(p: ^Render_Pipeline, id: i32) -> ^Pipeline_Entry {
	for &e in p.steps do if e.id == id do return &e
	return nil
}

pipeline_remove_step :: proc(p: ^Render_Pipeline, id: i32) {
	for &e, i in p.steps {
		if e.id == id {
			pipeline_entry_destroy(&e)
			ordered_remove(&p.steps, i)
			return
		}
	}
}

pipeline_load_file :: proc(path: string) -> (p: Render_Pipeline, ok: bool) {
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return {}, false
	return pipeline_parse(data)
}

pipeline_parse :: proc(data: []u8) -> (p: Render_Pipeline, ok: bool) {
	if json.unmarshal(data, &p, .JSON, context.allocator) != nil {
		type_cleanup_Render_Pipeline(&p)
		return {}, false
	}
	return p, true
}

pipeline_save_file :: proc(p: ^Render_Pipeline, path: string) -> bool {
	return serialization.write_asset_to_path(path, get_guid_by_typeid(Render_Pipeline), p^)
}

// A deep copy, for the runtime's own copy of the asset. Each entry is copied
// whole and then its owned fields are replaced by copies, so a field added
// to Pipeline_Entry is carried without touching this proc.
pipeline_clone :: proc(src: Render_Pipeline) -> (p: Render_Pipeline) {
	p.next_id = src.next_id
	for s in src.slots do append(&p.slots, Pipeline_Slot{name = strings.clone(s.name)})
	for e in src.steps {
		c := e
		c.step = strings.clone(e.step)
		c.slot = strings.clone(e.slot)
		c.settings = _json_clone(e.settings)
		c.binds = nil
		for b in e.binds do append(&c.binds, Pipeline_Bind{port = strings.clone(b.port), target = strings.clone(b.target)})
		append(&p.steps, c)
	}
	return p
}

@(private = "file")
_json_clone :: proc(v: json.Value) -> json.Value {
	if v == nil do return nil
	bytes, merr := json.marshal(v, {spec = .JSON}, context.temp_allocator)
	if merr != nil do return nil
	out, perr := json.parse(bytes, .JSON, true)
	if perr != nil do return nil
	return out
}

// ---------------------------------------------------------------------------
// The active pipeline, as the frame runs it.

// The Rendering project setting: which pipeline asset the project renders
// through. Unset is the essentials plugin's Default.renderpipeline, or the
// built-in frame when that is not installed either.
Rendering_Settings :: struct {
	pipeline: Asset_GUID `ref:"Render_Pipeline"`,
}

@(project_settings={name="Rendering"})
rendering_settings: Rendering_Settings

// Loads ProjectSettings/rendering.json into rendering_settings, once per
// engine run.
rendering_settings_ensure_loaded :: proc() {
	if _settings_loaded do return
	_settings_loaded = true
	project_settings_load("Rendering", &rendering_settings)
}

// The render layer a new object is on.
RENDER_LAYER_DEFAULT :: 0
// The render layer the editor's thumbnail renderer draws on. The layer picker
// does not list it.
RENDER_LAYER_EDITOR :: 31

// The pipeline asset a project renders through when its Rendering setting
// names none: the essentials plugin sets it to its Default.renderpipeline
// at EngineInit. Empty = the built-in frame.
render_pipeline_default: Asset_GUID

// One placed step as it runs: the registered step, this instance's settings
// (a copy of the step's defaults with the entry's JSON applied) and its ports
// after binding, parallel to the step's declared reads and writes.
Pipeline_Instance :: struct {
	id:       i32,
	step:     ^Render_Step,
	settings: rawptr, // settings_size bytes on the default allocator, nil when the step has none
	muted:    bool,
	reads:    []string,
	writes:   []Render_Target_Decl,
}

Pipeline_Runtime :: struct {
	guid:  Asset_GUID, // {} = the built-in frame
	src:   Render_Pipeline,
	frame: [dynamic]Pipeline_Instance,
	slots: map[string][dynamic]Pipeline_Instance,
}

@(private = "file") _active: Pipeline_Runtime
@(private = "file") _active_built: bool
@(private = "file") _settings_loaded: bool
@(private = "file") _warned_slots: map[string]bool
// A frame step's last run, per placed instance and world: a frame that
// renders two worlds (the scene and an asset preview's) runs the frame lane
// for each, right before that world's first lane, so one world's sky light
// and shadow atlas never serve the other's views.
@(private = "file")
_Frame_Run_Key :: struct {
	id:    i32,
	world: ^World,
}
@(private = "file") _frame_ran: map[_Frame_Run_Key]u64 // -> gfx.frame_index + 1 of the last run

// The pipeline the project renders through, built on first use and rebuilt
// when the Rendering setting names another asset.
render_pipeline_active :: proc() -> ^Pipeline_Runtime {
	context.allocator = runtime.default_allocator()
	rendering_settings_ensure_loaded()
	// The frame is where a change of the Layers setting or of its assets is
	// picked up.
	layers_sync()
	want := rendering_settings.pipeline
	// An export made for a target names its own pipeline (a run config's
	// render_pipeline), which wins over the project's setting.
	if exported := asset_db_render_pipeline(); exported != {} do want = exported
	if want == {} && render_pipeline_default != {} {
		if _, installed := asset_db_get_path(uuid.Identifier(render_pipeline_default)); installed do want = render_pipeline_default
	}
	if _active_built && _active.guid == want do return &_active
	_pipeline_runtime_destroy(&_active)
	src, ok := _pipeline_asset_load(want)
	if !ok {
		if want != {} do log.warningf("[Render] the Rendering setting names no readable .renderpipeline, using the built-in frame")
		type_reset_Render_Pipeline(&src)
		want = {}
	}
	_active = _pipeline_runtime_build(src, want)
	_active_built = true
	return &_active
}

// Editor hook: a pipeline document's current values replace the active
// pipeline when it is the one the project renders through, so edits in the
// window change the frame as they are made (material_preview's twin).
render_pipeline_preview :: proc(guid: Asset_GUID, p: Render_Pipeline) {
	context.allocator = runtime.default_allocator()
	active := render_pipeline_active()
	if active.guid != guid do return
	_pipeline_runtime_destroy(&_active)
	_active = _pipeline_runtime_build(pipeline_clone(p), guid)
	_active_built = true
}

@(init)
_pipeline_register :: proc "contextless" () {
	context = runtime.default_context()
	// A `ref:"Render_Pipeline"` field's picker lists the pipeline assets.
	asset_db_add_indexer(".renderpipeline", asset_db_index_typed_asset)
	_frame_ran = make(map[_Frame_Run_Key]u64, runtime.default_allocator())
	_warned_slots = make(map[string]bool, runtime.default_allocator())
}

// The asset file changed on disk or went away: rebuild from it next frame.
@(asset_on_changed={ext="renderpipeline"})
asset_on_changed_render_pipeline :: proc(guid: Asset_GUID, path: string, change: Asset_Change) {
	if _active_built && _active.guid == guid {
		_active_built = false // rebuilt from the file on next use
	}
}

_render_pipeline_shutdown :: proc() {
	context.allocator = runtime.default_allocator()
	_pipeline_runtime_destroy(&_active)
	_active_built = false
	_settings_loaded = false
	_layers_shutdown()
	_groups_shutdown()
	delete(_frame_ran)
	_frame_ran = nil
	for k in _warned_slots do delete(k)
	delete(_warned_slots)
	_warned_slots = nil
}

@(private = "file")
_pipeline_asset_load :: proc(guid: Asset_GUID) -> (Render_Pipeline, bool) {
	if guid == {} do return {}, false
	path, ok := asset_db_get_path(uuid.Identifier(guid))
	if !ok do return {}, false
	return pipeline_load_file(path)
}

_pipeline_runtime_destroy :: proc(r: ^Pipeline_Runtime) {
	destroy_lane :: proc(lane: ^[dynamic]Pipeline_Instance) {
		for inst in lane {
			if inst.settings != nil do free(inst.settings)
			for r in inst.reads do delete(r)
			delete(inst.reads)
			for w in inst.writes do delete(w.name)
			delete(inst.writes)
		}
		delete(lane^)
	}
	destroy_lane(&r.frame)
	for name, &lane in r.slots {
		destroy_lane(&lane)
		delete(name)
	}
	delete(r.slots)
	type_cleanup_Render_Pipeline(&r.src)
	r^ = {}
}

// Resolves every entry to its step, builds each instance's settings and
// bound ports, keeps each lane in asset order, and warns once per load about
// what will not run as listed.
_pipeline_runtime_build :: proc(src: Render_Pipeline, guid: Asset_GUID) -> (r: Pipeline_Runtime) {
	r.guid = guid
	r.src = src
	r.slots = make(map[string][dynamic]Pipeline_Instance)
	for s in src.slots do r.slots[strings.clone(s.name)] = make([dynamic]Pipeline_Instance)

	for e in src.steps {
		step := render_step_find(e.step)
		if step == nil {
			log.warningf("[Render] pipeline step %q is not installed, skipped (a plugin's step whose link is gone?)", e.step)
			continue
		}
		if e.slot != "" && e.slot not_in r.slots {
			log.warningf("[Render] pipeline step %q sits in slot %q, which the pipeline does not declare, skipped", e.step, e.slot)
			continue
		}
		if step.frame != (e.slot == "") {
			log.warningf("[Render] pipeline step %q is %s and cannot sit in %s, skipped", e.step, step.frame ? "per frame" : "per view", e.slot == "" ? "the frame lane" : "a slot")
			continue
		}
		inst := Pipeline_Instance{id = e.id, step = step, muted = e.muted, settings = _instance_settings(step, e.settings)}
		inst.reads = make([]string, len(step.reads))
		for t, i in step.reads do inst.reads[i] = strings.clone(pipeline_entry_port(e, t))
		inst.writes = make([]Render_Target_Decl, len(step.writes))
		for d, i in step.writes {
			inst.writes[i] = d
			inst.writes[i].name = strings.clone(pipeline_entry_port(e, d.name))
		}
		if e.slot == "" do append(&r.frame, inst)
		else do append(&r.slots[e.slot], inst)
	}
	_pipeline_check_reads(&r)
	return r
}


// A copy of the step's defaults with the entry's JSON applied over it.
@(private = "file")
_instance_settings :: proc(step: ^Render_Step, v: json.Value) -> rawptr {
	if step.settings_size == 0 do return nil
	ptr := runtime.mem_alloc_bytes(step.settings_size, 16) or_else nil
	if ptr == nil do return nil
	p := raw_data(ptr)
	runtime.mem_copy(p, step.settings_default, step.settings_size)
	if _, is_null := v.(json.Null); v != nil && !is_null { // a JSON null is "no settings stored" too
		bytes, merr := json.marshal(v, {spec = .JSON}, context.temp_allocator)
		if merr == nil {
			pp := p
			if json.unmarshal_any(bytes, any{&pp, step.settings_ptr_tid}) != nil {
				log.warningf("[Render] pipeline step %q: its settings do not match %v, defaults used", step.name, step.settings_tid)
			}
		}
	}
	return p
}

// Every read has a writer that ran before it: the frame lane for a slot's
// step, earlier steps in the same lane, an earlier final for "final". An
// optional read (`name?`) may have none.
@(private = "file")
_pipeline_check_reads :: proc(r: ^Pipeline_Runtime) {
	check_lane :: proc(lane: []Pipeline_Instance, frame: []Pipeline_Instance, slot: string) {
		written := make(map[string]bool, context.temp_allocator)
		has_final := false
		for inst in frame do for d in inst.writes do written[d.name] = true
		for inst in lane {
			for t, i in inst.reads {
				if render_step_read_optional(inst.step, i) do continue
				ok := t == SCENE_INPUT || (t == FINAL_INPUT ? has_final : (t in written || _writes_name(inst, t)))
				if !ok do log.warningf("[Render] pipeline step %q in %s reads %q, which nothing before it writes", inst.step.name, slot == "" ? "the frame lane" : fmt.tprintf("slot %q", slot), t)
			}
			for d in inst.writes {
				written[d.name] = true
				if d.final && !inst.step.frame do has_final = true
			}
		}
	}
	check_lane(r.frame[:], nil, "")
	for name, lane in r.slots do check_lane(lane[:], r.frame[:], name)
}

@(private = "file")
_writes_name :: proc(inst: Pipeline_Instance, name: string) -> bool {
	for d in inst.writes do if d.name == name do return true
	return false
}

// Runs the frame lane (each instance once per frame, whichever slot asks
// first) and then the slot's lane on `ctx`. A slot the pipeline does not
// declare falls back to Main with one warning. False when not even Main
// exists.
render_pipeline_run :: proc(slot: string, ctx: ^Render_Ctx) -> bool {
	r := render_pipeline_active()
	lane, ok := r.slots[slot]
	if !ok {
		if slot != MAIN_SLOT {
			_warn_missing_slot(slot)
			lane, ok = r.slots[MAIN_SLOT]
		}
		if !ok do return false
	}
	// The frame lane, captured for the Render Pipeline window whenever it
	// runs while the window is open (render_inspect.odin).
	inspect_frame := render_inspect_active()
	world := ctx_get() != nil ? ctx_world() : nil
	for inst in r.frame {
		// Stored +1 so frame 0 (tests, the first frame) runs too.
		key := _Frame_Run_Key{inst.id, world}
		if _frame_ran[key] == gfx.frame_index + 1 do continue
		_frame_ran[key] = gfx.frame_index + 1
		if inst.muted {
			if inspect_frame do _inspect_step_skipped(inst.id)
			continue
		}
		frame_ctx := Render_Ctx{view = ctx.view, pool = render_frame_pool(), step = inst.step, settings = inst.settings, reads = inst.reads, writes = inst.writes}
		if inspect_frame do _inspect_step_begins(inst.id)
		{
			prof.zone_call(inst.step.name)
			inst.step.run(&frame_ctx)
		}
		if inspect_frame do _inspect_step_ends(inst.id, frame_ctx.pool)
	}
	return _lane_run(slot, lane[:], ctx, inspect = true)
}

// Runs one slot lane for the view in `ctx`. `inspect` offers the run to
// the Render Pipeline window (a view's run); a capture of its own (a
// reflection probe's faces) runs without it.
_lane_run :: proc(slot: string, lane: []Pipeline_Instance, ctx: ^Render_Ctx, inspect: bool) -> bool {
	inspect := inspect && _inspect_lane_begins(slot, ctx)
	// Temporal anti-aliasing jitters the camera for the scene steps when the
	// lane resolves it (render_taa.odin). The debug view modes draw steady,
	// and so does the captured run while the Render Pipeline window looks at
	// a step before the resolve: its images would shake.
	ctx.jitter = {}
	if ctx.view.mode == .Shaded {
		for inst, i in lane {
			if inst.step.name == TAA_STEP && !inst.muted {
				if !(inspect && _inspect_looks_at(lane[:i])) do ctx.jitter = taa_jitter(ctx)
				break
			}
		}
	}
	// The volumes the camera is in blend their overrides into the steps'
	// settings for this view (render_volumes.odin).
	volume_settings := _volumes_settings(lane, ctx.view.cam_pos)
	for inst, i in lane {
		if inst.muted {
			if inspect do _inspect_step_skipped(inst.id)
			continue
		}
		ctx.step = inst.step
		ctx.settings = inst.settings
		if volume_settings != nil && volume_settings[i] != nil do ctx.settings = volume_settings[i]
		ctx.reads = inst.reads
		ctx.writes = inst.writes
		if inspect do _inspect_step_begins(inst.id)
		{
			prof.zone_call(inst.step.name)
			inst.step.run(ctx)
		}
		if inspect do _inspect_step_ends(inst.id, ctx.pool)
	}
	ctx.step = nil
	ctx.settings = nil
	ctx.reads = nil
	ctx.writes = nil
	if inspect do _inspect_lane_ends(ctx)
	return true
}

// Whether the active pipeline declares the slot (the Scene window asks for
// Editor and takes Main otherwise, without a warning).
render_pipeline_has_slot :: proc(slot: string) -> bool {
	return slot in render_pipeline_active().slots
}

@(private = "file")
_warn_missing_slot :: proc(slot: string) {
	if slot in _warned_slots do return
	context.allocator = runtime.default_allocator()
	_warned_slots[strings.clone(slot)] = true
	log.warningf("[Render] no slot %q in the render pipeline, rendering through %q", slot, MAIN_SLOT)
}
