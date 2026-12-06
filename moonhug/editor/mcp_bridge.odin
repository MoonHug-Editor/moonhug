package editor

// MCP bridge (docs/core/McpBridge.md): a loopback TCP endpoint inside the editor
// that the mcp_shim binary translates to MCP for agent clients. Threadless —
// mcp_bridge_tick polls a non-blocking socket once per frame, right after
// gfx.frame_begin, so tools run on the main thread with every editor and
// engine API available. Wire protocol lives in editor/mcp (length-prefixed
// JSON envelope, token auth from the bridge file).
//
// This file holds the transport and the shell's own tools (console, menus,
// dialogs, settings, screenshots, the Project window). The tools that read or
// edit the world are the engine's, in plugins/engine/editor/mcp_tools.
//
// Screenshots complete across frames: the tick runs BEFORE windows draw, so a
// window's render target still holds the PREVIOUS frame's submitted contents —
// downloadable immediately (gfx.rt_download_begin), fence polled per tick,
// response sent when the pixels land. Full-resolution PNG goes to
// library/screenshots, a ≤max_size thumbnail rides the wire as base64.

import "base:runtime"
import "core:c"
import "core:crypto"
import "core:encoding/base64"
import "core:encoding/json"
import "core:fmt"
import "core:net"
import "core:os"
import "core:strings"
import sdl "vendor:sdl3"
import stbi "vendor:stb/image"
import im "moonhug:external/odin-imgui"
import mcp "moonhug:editor/mcp"
import assets "moonhug:libs/assets"
import core "moonhug:libs/core"
import gfx "moonhug:libs/gfx"
import "moonhug:libs/log"
import "menu"
import "moonhug:editor/session"
import "moonhug:editor/widgets"

_MCP_PORT_FIRST :: 6600
_MCP_PORT_COUNT :: 100
_MCP_SCREENSHOT_DIR :: "library/screenshots"
_MCP_DEFAULT_IMAGE_MAX :: 640

_Mcp_Shot :: struct {
	id:       i64,
	dl:       ^gfx.Texture_Download,
	target:   string,
	max_size: int,
	crop:     [4]i32, // x, y, width, height in the image's pixels, width 0 = all
}

// A pending full-window capture. Serviced at the END of the frame, because the
// swapchain only holds the finished UI after the imgui pass has drawn and the
// bridge tick runs before it.
_Mcp_Window_Shot :: struct {
	id:       i64,
	max_size: int,
	wanted:   bool,
	crop:     [4]i32, // target=window: that window's rectangle, width 0 = the whole editor
}

@(private = "file") _mcp: struct {
	active:       bool,
	listener:     net.TCP_Socket,
	client:       net.TCP_Socket,
	has_client:   bool,
	authed:       bool,
	token:        string,
	fb:           mcp.Frame_Buffer,
	shots:        [dynamic]_Mcp_Shot,
	shot_counter: int,
	pending_window_shot: _Mcp_Window_Shot,
	window_rt:           ^gfx.Render_Target, // the UI drawn again for a full-window capture
}

mcp_bridge_init :: proc() {
	core.project_settings_load("MCP", &mcp.mcp_settings)
	if !mcp.mcp_settings.enabled {
		// A file left by an earlier enabled run would send shims to a port
		// nobody is listening on — remove it so they report "not running".
		os.remove(mcp.BRIDGE_FILE_FROM_EDITOR)
		log.info("[MCP] Bridge disabled (Edit > Project Settings > MCP)")
		return
	}

	port := 0
	for candidate in _MCP_PORT_FIRST ..< _MCP_PORT_FIRST + _MCP_PORT_COUNT {
		listener, lerr := net.listen_tcp(net.Endpoint{address = net.IP4_Loopback, port = candidate})
		if lerr != nil do continue
		_mcp.listener = listener
		port = candidate
		break
	}
	if port == 0 {
		log.error("[MCP] No free port — bridge disabled")
		return
	}
	if net.set_blocking(_mcp.listener, false) != nil {
		net.close(_mcp.listener)
		log.error("[MCP] set_blocking failed — bridge disabled")
		return
	}

	raw: [16]u8
	crypto.rand_bytes(raw[:])
	_mcp.token = fmt.aprintf("%032x", transmute(u128be)raw)

	info := mcp.Bridge_Info{port = port, pid = os.get_pid(), token = _mcp.token, project = "moonhug"}
	data, merr := json.marshal(info, {pretty = true}, context.temp_allocator)
	if merr != nil {
		log.error("[MCP] Bridge file marshal failed — bridge disabled")
		net.close(_mcp.listener)
		return
	}
	os.make_directory("library")
	os.make_directory("library/state_cache")
	if os.write_entire_file(mcp.BRIDGE_FILE_FROM_EDITOR, data) != nil {
		log.error("[MCP] Bridge file write failed — bridge disabled")
		net.close(_mcp.listener)
		return
	}
	_mcp.active = true
	log.infof("[MCP] Bridge listening on 127.0.0.1:%d", port)
}

mcp_bridge_shutdown :: proc() {
	if _mcp.active {
		os.remove(mcp.BRIDGE_FILE_FROM_EDITOR)
		net.close(_mcp.listener)
	}
	_mcp_drop_client()
	for shot in _mcp.shots {
		gfx.texture_download_cancel(shot.dl)
	}
	delete(_mcp.shots)
	gfx.rt_destroy(_mcp.window_rt)
	mcp.frame_buffer_destroy(&_mcp.fb)
	delete(_mcp.token)
	_mcp = {}
}

@(private = "file")
_mcp_drop_client :: proc() {
	if _mcp.has_client do net.close(_mcp.client)
	_mcp.has_client = false
	_mcp.authed = false
	clear(&_mcp.fb.data)
}

mcp_bridge_tick :: proc() {
	if !_mcp.active do return

	// One shim at a time — a new connection replaces a dead predecessor.
	if client, _, aerr := net.accept_tcp(_mcp.listener); aerr == nil {
		_mcp_drop_client()
		_mcp.client = client
		_mcp.has_client = true
		_ = net.set_blocking(client, true)
		if !mcp.send_all(client, transmute([]u8)string(mcp.HANDSHAKE)) {
			_mcp_drop_client()
		} else {
			_ = net.set_blocking(client, false)
		}
	}

	_mcp_poll_shots()
	_mcp_item_rects_poll()

	if !_mcp.has_client do return
	buf: [65536]u8
	for {
		n, rerr := net.recv_tcp(_mcp.client, buf[:])
		if rerr != nil {
			if rerr == .Would_Block do break
			_mcp_drop_client()
			return
		}
		if n == 0 { // orderly shutdown from the peer
			_mcp_drop_client()
			return
		}
		mcp.frame_buffer_push(&_mcp.fb, buf[:n])
		if n < len(buf) do break
	}

	for {
		payload, ok, malformed := mcp.frame_buffer_next(&_mcp.fb)
		if malformed {
			_mcp_drop_client()
			return
		}
		if !ok do break
		// An agent's next request usually follows the answer: stay at the
		// full rate while it works.
		gfx.keep_awake(2)
		keep := _mcp_handle(payload)
		mcp.frame_buffer_consume(&_mcp.fb)
		if !keep {
			_mcp_drop_client()
			return
		}
	}
}

// --- Envelope ------------------------------------------------------------------

@(private = "file")
_mcp_send :: proc(payload: string) {
	if !_mcp.has_client do return
	_ = net.set_blocking(_mcp.client, true)
	if !mcp.write_frame(_mcp.client, transmute([]u8)payload) {
		_mcp_drop_client()
		return
	}
	_ = net.set_blocking(_mcp.client, false)
}

// result_json must be valid JSON (object/array/scalar). NOTE: fmt treats
// {} as placeholders — JSON braces in format strings are escaped as {{ }}.
@(private)
_mcp_respond :: proc(id: i64, result_json: string) {
	_mcp_send(fmt.tprintf(`{{"id":%d,"status":"ok","result":%s}}`, id, result_json))
}

@(private)
_mcp_respond_error :: proc(id: i64, code: string, message: string) {
	e, _ := json.marshal(mcp.Wire_Error{code = code, message = message}, {}, context.temp_allocator)
	_mcp_send(fmt.tprintf(`{{"id":%d,"status":"error","error":%s}}`, id, string(e)))
}

// Returns false when the connection must close (auth failure, bad payload).
@(private = "file")
_mcp_handle :: proc(payload: []u8) -> bool {
	val, jerr := json.parse(payload, allocator = context.temp_allocator)
	if jerr != nil do return false
	obj, is_obj := val.(json.Object)
	if !is_obj do return false

	if !_mcp.authed {
		token, has := obj["token"].(json.String)
		if !has || token != _mcp.token do return false
		_mcp.authed = true
		_mcp_send(`{"ok":true}`)
		return true
	}

	id := mcp.json_int(obj, "id", 0)
	tool, t_ok := obj["tool"].(json.String)
	if !t_ok {
		_mcp_respond_error(id, "bad_request", "missing tool")
		return true
	}
	params, _ := obj["params"].(json.Object)
	_mcp_dispatch(id, tool, params)
	return true
}


// --- Tool table ------------------------------------------------------------------

// Tools are DECLARED, not registered: @(mcp_tool={description=...,
// param_x="type!:desc"}) on an `mcp_tool_<name>` proc, and mcp_tool_gen emits
// _mcp_tool_table (mcp_tools_generated.odin). The schema the agent reads comes
// from the same declaration as the handler, so the two cannot drift.
//
// A handler returns (result_json, error). Returning a zero Mcp_Error means the
// result is sent as-is; screenshot-style tools that finish frames later return
// MCP_DEFERRED and respond themselves. There is no read/write classification:
// the bridge is on or off (mcp.mcp_settings), so no tool needs to declare
// what it touches and none can be mislabeled. The handler vocabulary
// (mcp.Tool_Error, mcp.tool_ok, mcp.tool_fail) is in editor/mcp, so tools in
// the engine's editor half and in plugins return the same types.
Mcp_Error :: mcp.Tool_Error

// Exposes a proc as a tool of the editor's MCP bridge, so an agent can call it.
//
// `description` is what the agent reads. Each `param_<name>` field declares one
// parameter as "type:description". The proc takes the request id and the
// params object and returns the result as JSON, or an Mcp_Error.
@(extension_point={attribute="mcp_tool", target="proc", fields="description param_*"})
Mcp_Tool_Def :: struct {
	name:        string,
	description: string,
	schema:      string,
	handler:     proc(id: i64, params: json.Object) -> (string, Mcp_Error),
}

// A handler that answers on its own schedule (across frames).
MCP_DEFERRED :: mcp.DEFERRED

// Runs one tool and hands back its marshaled result, without answering the
// client. Dispatch answers; batch collects. Both go through here so a batched
// call cannot diverge from the same call made on its own.
@(private = "file")
_mcp_invoke :: proc(id: i64, tool: string, params: json.Object) -> (string, Mcp_Error) {
	for def in _mcp_tool_table() {
		if def.name != tool do continue
		return def.handler(id, params)
	}
	return "", Mcp_Error{"unknown_tool", fmt.tprintf("no tool named %q", tool)}
}

// Runs a tool by name the way a client call does, for tests. The handlers are
// where the behaviour is, and reaching them through the socket would need a
// live editor.
run_mcp_tool_for_test :: proc(tool: string, params: json.Object) -> (string, Mcp_Error) {
	return _mcp_invoke(0, tool, params)
}

@(private = "file")
_mcp_dispatch :: proc(id: i64, tool: string, params: json.Object) {
	if tool == "describe" {
		_mcp_respond(id, _mcp_describe_json())
		return
	}
	result, err := _mcp_invoke(id, tool, params)
	if err.code != "" {
		_mcp_respond_error(id, err.code, err.message)
		return
	}
	if result == MCP_DEFERRED do return // handler responds later
	_mcp_respond(id, result)
}

// tools/list payload, built from the generated table.
@(private = "file")
_mcp_describe_json :: proc() -> string {
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "[")
	for def, i in _mcp_tool_table() {
		if i > 0 do strings.write_string(&b, ",")
		name, _ := json.marshal(def.name, {}, context.temp_allocator)
		desc, _ := json.marshal(def.description, {}, context.temp_allocator)
		fmt.sbprintf(&b, `{{"name":%s,"description":%s,"inputSchema":%s}}`,
			string(name), string(desc), def.schema)
	}
	strings.write_string(&b, "]")
	return strings.to_string(b)
}

// --- Tool helpers ----------------------------------------------------------------


@(mcp_tool={
	description="Recent editor console entries, newest last.",
	param_max="integer:How many entries to return (default 30)",
})
mcp_tool_read_log :: proc(id: i64, params: json.Object) -> (string, Mcp_Error) {
	max_entries := int(mcp.json_int(params, "max", 30))
	Entry :: struct {
		level:   string,
		message: string,
	}
	out := make([dynamic]Entry, context.temp_allocator)
	first := max(0, len(log.entries) - max_entries)
	for e in log.entries[first:] {
		append(&out, Entry{level = fmt.tprintf("%v", e.level), message = e.message})
	}
	return mcp.tool_ok(out[:])
}

@(mcp_tool={
	description="Render statistics of recent frames: draw calls, instances (objects drawn, several per instanced call), triangles, render passes, CPU milliseconds per frame without the GPU waits, and milliseconds waiting for the GPU. Averaged over the last frames, plus the last frame alone. Editor UI draws are not counted. With idle throttling on, an idle editor draws a few frames a second, so averages span longer.",
	param_frames="integer:How many recent frames to average (default 60, at most 120)",
})
mcp_tool_render_stats :: proc(id: i64, params: json.Object) -> (string, Mcp_Error) {
	avg, n := gfx.stats_average(int(mcp.json_int(params, "frames", 60)))
	Result :: struct {
		frames:  int,
		average: gfx.Frame_Stats,
		last:    gfx.Frame_Stats,
	}
	return mcp.tool_ok(Result{frames = n, average = avg, last = gfx.stats_last()})
}

// Several tools in one round trip. The frame-polled bridge answers one call
// per frame, so N separate calls cost N frames and N envelopes; authoring a
// scene is mostly repetition, which is exactly what that penalizes.
//
// Every command goes through _mcp_invoke — the same path a standalone call
// takes — so batching changes when a tool runs, never what it does. Each
// command keeps its own undo step: a batch is a convenience, not a transaction,
// and nothing here merges or rolls back across commands.
@(mcp_tool={
	description="Run several tools in one round trip. Strongly preferred for repetitive work — setting many properties, renaming several objects — since the bridge otherwise answers one call per frame. Each command is {\"tool\": name, \"params\": {...}} and keeps its own undo step, so this is a convenience, not a transaction: a later failure does not roll back an earlier success. Max 100 commands. Cannot nest, and cannot carry the tools that answer across frames (screenshot, window_place, window_resize).",
	param_commands="object[]!:Commands to run in order, each {\"tool\": name, \"params\": {...}}",
	param_fail_fast="boolean:Stop at the first failure (default true)",
})
mcp_tool_batch :: proc(id: i64, params: json.Object) -> (string, Mcp_Error) {
	raw, has := params["commands"].(json.Array)
	if !has do return mcp.tool_fail("bad_request", "need commands: an array of {tool, params}")
	if len(raw) == 0 do return mcp.tool_fail("bad_request", "commands is empty")
	if len(raw) > 100 do return mcp.tool_fail("bad_request", "%d commands, max 100", len(raw))
	fail_fast := true
	if v, hf := params["fail_fast"].(json.Boolean); hf do fail_fast = bool(v)

	// Results splice each handler's already-marshaled JSON, the way
	// _mcp_describe_json does — no parse-and-remarshal round trip.
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "[")
	ran, failed := 0, 0
	for entry, i in raw {
		if i > 0 do strings.write_string(&b, ",")
		cmd, is_obj := entry.(json.Object)
		tool: string
		if is_obj {
			tool, _ = cmd["tool"].(json.String)
		}
		name_json, _ := json.marshal(tool, {}, context.temp_allocator)

		err: Mcp_Error
		result: string
		switch {
		case !is_obj:
			err = {"bad_request", "each command must be an object"}
		case tool == "":
			err = {"bad_request", "command has no tool"}
		case tool == "batch":
			err = {"bad_request", "batch cannot nest"}
		case:
			cmd_params, _ := cmd["params"].(json.Object)
			result, err = _mcp_invoke(id, tool, cmd_params)
			if err.code == "" && result == MCP_DEFERRED {
				// The batch answers once, so a handler that replies across
				// frames would strand its result.
				err = {"bad_request", fmt.tprintf("%s answers across frames and cannot run in a batch", tool)}
				result = ""
			}
		}

		if err.code != "" {
			failed += 1
			code, _ := json.marshal(err.code, {}, context.temp_allocator)
			msg, _ := json.marshal(err.message, {}, context.temp_allocator)
			fmt.sbprintf(&b, `{{"tool":%s,"status":"error","code":%s,"message":%s}}`,
				string(name_json), string(code), string(msg))
			if fail_fast {
				ran += 1
				break
			}
		} else {
			fmt.sbprintf(&b, `{{"tool":%s,"status":"ok","result":%s}}`, string(name_json), result)
		}
		ran += 1
	}
	strings.write_string(&b, "]")
	return fmt.tprintf(`{{"ran":%d,"failed":%d,"stopped_early":%t,"results":%s}}`,
		ran, failed, ran < len(raw), strings.to_string(b)), {}
}

@(mcp_tool={description="Every invokable editor menu path, actions and toggles alike, including per-window menus addressed Window Menu/<window>/<label>. invoke_menu fires any of them: an action runs, a toggle flips and the reply says which way it landed."})
mcp_tool_list_menus :: proc(id: i64, params: json.Object) -> (string, Mcp_Error) {
	// The main menu and the per-window menus are separate registries, so a
	// listing that showed only one would hide half the editor's commands.
	paths := make([dynamic]string, context.temp_allocator)
	append(&paths, ..menu.collect_invokable_paths())
	append(&paths, ..window_menu_paths())
	return mcp.tool_ok(paths[:])
}

@(mcp_tool={
	description="Open a scene file as the active scene — same flow as double-clicking it in the Project window (unloads every loaded scene first).",
	param_path="string:Scene path relative to the project root, e.g. packages/app/assets/demo_prefabs/bullet.scene",
})
mcp_tool_open_scene :: proc(id: i64, params: json.Object) -> (string, Mcp_Error) {
	path, ok := params["path"].(json.String)
	if !ok || !strings.has_suffix(string(path), ".scene") {
		return mcp.tool_fail("bad_path", "path must name a .scene file")
	}
	if _, gok := assets.asset_db_get_guid(string(path)); !gok {
		return mcp.tool_fail("not_found", "no asset at %q", string(path))
	}
	// The Project window's own flow, then the engine's active document.
	_project_activate_file(string(path))
	active, aok := session.document_active_path()
	if !aok do return mcp.tool_fail("load_failed", "scene did not load")
	return mcp.tool_ok(struct{ path: string }{path = active})
}

@(mcp_tool={
	description="Ping an asset in the Project window — reveal its folder and flash it, the same as clicking a scene title or a Ref field value. Navigating the Project window also renders thumbnails for the revealed folder. Pass select to also make it the active file, which is what Assets menu actions like Create Scene Variant act on.",
	param_path="string:Asset path relative to the project root",
	param_select="boolean:Also select it, so Assets menu actions target it",
	param_sub_id="integer:With select: the sub-asset of the file to select, by its local id (a sprite slice, a material a scene file holds)",
})
mcp_tool_ping_asset :: proc(id: i64, params: json.Object) -> (string, Mcp_Error) {
	path, ok := params["path"].(json.String)
	if !ok do return mcp.tool_fail("bad_path", "path required")
	guid, gok := assets.asset_db_get_guid(string(path))
	if !gok do return mcp.tool_fail("not_found", "no asset at %q", string(path))
	select, _ := params["select"].(json.Boolean)
	if sub := core.Local_ID(mcp.json_int(params, "sub_id", 0)); select && sub != 0 {
		// A sub-asset is selected as its row's click selects it.
		core.inspector_request_ping_asset(core.Asset_GUID(guid))
		sel_proj_only(string(path), sub)
		_project_set_active(string(path))
		_project_unfold_sub_assets(string(path))
		return mcp.tool_ok(struct{ pinged: string, selected: bool, sub_id: core.Local_ID }{pinged = string(path), selected = true, sub_id = sub})
	}
	if select {
		core.inspector_request_select_asset(core.Asset_GUID(guid))
	} else {
		core.inspector_request_ping_asset(core.Asset_GUID(guid))
	}
	return mcp.tool_ok(struct{ pinged: string, selected: bool }{pinged = string(path), selected = bool(select)})
}

@(mcp_tool={
	description="Read editor settings (no args) or set ONE scalar field.",
	param_name="string:Setting field name, e.g. project_zoom",
	param_value="string:JSON-encoded scalar, e.g. 0.5 or true",
})
mcp_tool_editor_setting :: proc(id: i64, params: json.Object) -> (string, Mcp_Error) {
	name, has_name := params["name"].(json.String)
	if !has_name do return mcp.tool_ok(editor_settings)
	value, has_value := params["value"].(json.String)
	if !has_value do return mcp.tool_fail("bad_request", "set needs value (JSON-encoded scalar as string)")

	patch := fmt.tprintf(`{{"%s": %s}}`, name, value)
	if json.unmarshal(transmute([]u8)patch, &editor_settings) != nil {
		return mcp.tool_fail("bad_value", "could not apply %s = %s", name, value)
	}
	return mcp.tool_ok(struct{ applied: bool }{true})
}

@(mcp_tool={
	description="Invoke an editor menu item by path, e.g. Edit/Undo (same as clicking it). An action runs. A TOGGLE FLIPS — it does not take a value — so the reply carries its resulting state, and asking twice puts it back.",
	param_path="string!:Menu path from list_menus",
})
mcp_tool_invoke_menu :: proc(id: i64, params: json.Object) -> (string, Mcp_Error) {
	path, has := params["path"].(json.String)
	if !has do return mcp.tool_fail("bad_request", "missing path")
	ok, state := menu.invoke_path(path)
	if !ok do ok, state = window_menu_invoke(path)
	if !ok {
		return mcp.tool_fail("menu_unavailable", "%q not found, not invokable, or disabled — see list_menus", path)
	}
	// A toggle FLIPS, so the reply carries where it landed — an agent has no
	// other way to read menu state, and asking twice would undo the first ask.
	// An item that asks first (Delete) opens a dialog: the reply names it, so
	// the agent knows to answer it with the dialog tool.
	d, _ := widgets.dialog_current()
	return mcp.tool_ok(struct {
		invoked: bool,
		state:   bool,
		dialog:  string,
	}{invoked = true, state = state, dialog = d.title})
}

@(mcp_tool={
	description="Quits the editor without asking: unsaved changes are dropped. The reply comes first, the editor ends after the frame. For a script that is done with the editor, File/Quit asks about unsaved changes.",
})
mcp_tool_quit :: proc(id: i64, params: json.Object) -> (string, Mcp_Error) {
	quit_now()
	return mcp.tool_ok(struct { quitting: bool }{quitting = true})
}

@(mcp_tool={
	description="The open confirmation dialog (title, text, buttons), or none. Pass press=<button label> to answer it, same as clicking the button.",
	param_press="string:Label of the button to press",
})
mcp_tool_dialog :: proc(id: i64, params: json.Object) -> (string, Mcp_Error) {
	d, open := widgets.dialog_current()
	press, has_press := params["press"].(json.String)
	if !has_press {
		labels := make([]string, len(d.buttons), context.temp_allocator)
		for b, i in d.buttons do labels[i] = b.label
		return mcp.tool_ok(struct {
			open:        bool,
			title:       string,
			description: string,
			buttons:     []string,
		}{open = open, title = d.title, description = d.description, buttons = labels})
	}
	if !open do return mcp.tool_fail("no_dialog", "no dialog is open")
	for b, i in d.buttons {
		if b.label == press {
			widgets.dialog_choose(i)
			return mcp.tool_ok(struct{ pressed: string }{press})
		}
	}
	return mcp.tool_fail("bad_request", "%q is not a button of %q", press, d.title)
}

// --- Screenshot ------------------------------------------------------------------

@(mcp_tool={
	description="Capture a window's render target (previous frame). Full PNG saved to library/screenshots, downscaled copy returned inline as an image. Costs context — prefer text tools unless the question is visual.",
	param_target="string:scene (default), game, editor for the whole editor window including the inspector and other panels, or window for one window of the editor (with window=)",
	param_window="string:With target=window: the window's title or id (window_list)",
	param_max_size="integer:Inline image longest edge in pixels (default 640)",
})
mcp_tool_screenshot :: proc(id: i64, params: json.Object) -> (string, Mcp_Error) {
	// A call with the parameter's old name gets an error, not a Scene capture.
	if _, old := params["view"]; old do return mcp.tool_fail("bad_request", "screenshot takes target, not view: scene, game, editor or window")
	target, _ := params["target"].(json.String)
	if target == "" do target = "scene"
	max_size := int(mcp.json_int(params, "max_size", _MCP_DEFAULT_IMAGE_MAX))

	// The shot completes frames later, after this frame's temp allocations
	// are gone — store the STATIC literal, never the parsed param string.
	// The whole editor window, imgui panels included. Those panels draw straight
	// to the swapchain and never reach a render target, so this copies the
	// swapchain itself — which is only legal AFTER the UI pass has drawn, and the
	// bridge tick runs before it. So the request is queued and serviced at the
	// end of this frame (mcp_bridge_capture_frame). Nothing outside the editor's
	// own window exists in a swapchain image, so there is nothing else to leak.
	// One capture a frame: a second request would take the first one's place,
	// and the first would never be answered.
	if (target == "editor" || target == "window") && _mcp.pending_window_shot.wanted {
		return mcp.tool_fail("busy", "a screenshot of the editor is already pending, ask again once it is answered")
	}
	if target == "editor" {
		_mcp.pending_window_shot = _Mcp_Window_Shot{
			id = id, max_size = max(max_size, 16), wanted = true,
		}
		return MCP_DEFERRED, {} // answered once the frame's image is copied
	}
	// One window: the editor capture cropped to its rectangle (mcp_window_tools.odin).
	if target == "window" {
		query, _ := params["window"].(json.String)
		rect, _, err := mcp_window_capture_rect(query)
		if err.code != "" do return "", err
		_mcp.pending_window_shot = _Mcp_Window_Shot{
			id = id, max_size = max(max_size, 16), wanted = true, crop = rect,
		}
		return MCP_DEFERRED, {}
	}

	rt: ^gfx.Render_Target
	switch target {
	case "scene":
		rt = _sv.rt
		target = "scene"
	case "game":
		rt = game_rt
		target = "game"
	case:
		return mcp.tool_fail("bad_request", "target must be scene, game, editor or window")
	}
	if rt == nil || rt.width < 2 || rt.height < 2 {
		return mcp.tool_fail("window_not_available", "%s window has not rendered yet", target)
	}
	dl := gfx.rt_download_begin(rt)
	if dl == nil do return mcp.tool_fail("readback_failed", "could not begin GPU readback")

	append(&_mcp.shots, _Mcp_Shot{id = id, dl = dl, target = target, max_size = max(max_size, 16)})
	return MCP_DEFERRED, {} // _mcp_poll_shots responds when the pixels land
}

// Services a queued full-window capture. Called at the END of the frame, after
// the imgui pass, while the command buffer is still open. The window's image
// cannot be read (Metal makes it framebuffer-only), so the frame's UI draw
// data is rendered a second time into a Display target of the window's size,
// and that target is read (gfx.frame_capture_begin, in this frame's buffer).
mcp_bridge_capture_frame :: proc() {
	if !_mcp.active || !_mcp.pending_window_shot.wanted do return
	req := _mcp.pending_window_shot
	_mcp.pending_window_shot = {}

	// The window image's size, or with none this frame (a hidden window on
	// Vulkan gets none) the window's own size in pixels.
	w, h, ok := gfx.swapchain_size()
	if !ok {
		px := gfx.pixel_size()
		w, h = px.x, px.y
	}
	if w < 2 || h < 2 {
		_mcp_respond_error(req.id, "capture_failed", "the window has no size this frame (minimized?)")
		return
	}
	if _mcp.window_rt == nil do _mcp.window_rt = gfx.rt_create(w, h)
	else do gfx.rt_resize(_mcp.window_rt, w, h)
	gfx.pass_begin_target(_mcp.window_rt, [4]f32{0.96, 0.96, 0.96, 1}, depth = false)
	gfx.pass_end(proc(cmd: ^sdl.GPUCommandBuffer, rp: ^sdl.GPURenderPass) {
		imgui_render_draw_data(im.GetDrawData(), cmd, rp)
	})
	dl := gfx.frame_capture_begin(_mcp.window_rt)
	if dl == nil {
		_mcp_respond_error(req.id, "capture_failed", "could not read the window capture")
		return
	}
	append(&_mcp.shots, _Mcp_Shot{id = req.id, dl = dl, target = req.crop.z > 0 ? "window" : "editor", max_size = req.max_size, crop = req.crop})
}

@(private = "file")
_mcp_poll_shots :: proc() {
	for i := 0; i < len(_mcp.shots); {
		shot := _mcp.shots[i]
		if !gfx.texture_download_ready(shot.dl) {
			i += 1
			continue
		}
		unordered_remove(&_mcp.shots, i)
		w := int(shot.dl.width)
		h := int(shot.dl.height)
		pixels := gfx.texture_download_take(shot.dl, context.temp_allocator) // frees dl
		if pixels == nil {
			_mcp_respond_error(shot.id, "readback_failed", "GPU readback returned no pixels")
			continue
		}
		if shot.crop.z > 0 do pixels, w, h = _mcp_crop(pixels, w, h, shot.crop)
		_mcp_finish_shot(shot, pixels, w, h)
	}
}

// The part of an RGBA8 image inside `crop` (x, y, width, height), clamped to
// the image, temp-allocated.
@(private = "file")
_mcp_crop :: proc(pixels: []u8, w, h: int, crop: [4]i32) -> ([]u8, int, int) {
	x0 := clamp(int(crop.x), 0, w - 1)
	y0 := clamp(int(crop.y), 0, h - 1)
	cw := clamp(int(crop.z), 1, w - x0)
	ch := clamp(int(crop.w), 1, h - y0)
	out := make([]u8, cw * ch * 4, context.temp_allocator)
	for row in 0 ..< ch {
		src := ((y0 + row) * w + x0) * 4
		copy(out[row * cw * 4:(row + 1) * cw * 4], pixels[src:src + cw * 4])
	}
	return out, cw, ch
}

// PNG bytes in memory via stb's to-func writer (c callback, no context).
@(private = "file")
_mcp_png_encode :: proc(pixels: []u8, w, h: int) -> []u8 {
	sink := make([dynamic]u8, 0, w * h, context.temp_allocator)
	cb :: proc "c" (ctx: rawptr, data: rawptr, size: c.int) {
		context = runtime.default_context()
		context.allocator = context.temp_allocator
		out := (^[dynamic]u8)(ctx)
		bytes := ([^]u8)(data)[:size]
		append(out, ..bytes)
	}
	if stbi.write_png_to_func(cb, &sink, c.int(w), c.int(h), 4, raw_data(pixels), c.ptrdiff_t(w * 4)) == 0 {
		return nil
	}
	return sink[:]
}

@(private = "file")
_mcp_finish_shot :: proc(shot: _Mcp_Shot, pixels: []u8, w, h: int) {
	// Full resolution to disk.
	os.make_directory("library")
	os.make_directory(_MCP_SCREENSHOT_DIR)
	_mcp.shot_counter += 1
	path := fmt.tprintf("%s/%s_%03d.png", _MCP_SCREENSHOT_DIR, shot.target, _mcp.shot_counter)
	full_png := _mcp_png_encode(pixels, w, h)
	if full_png == nil {
		_mcp_respond_error(shot.id, "encode_failed", "PNG encode failed")
		return
	}
	if os.write_entire_file(path, full_png) != nil {
		log.errorf("[MCP] Screenshot write failed: %s", path)
		path = ""
	}

	// Inline copy, downscaled so the longest edge fits max_size.
	inline_pixels := pixels
	iw, ih := w, h
	if w > shot.max_size || h > shot.max_size {
		scale := f32(shot.max_size) / f32(max(w, h))
		iw = max(int(f32(w) * scale), 1)
		ih = max(int(f32(h) * scale), 1)
		scaled := make([]u8, iw * ih * 4, context.temp_allocator)
		if stbi.resize_uint8_linear(raw_data(pixels), i64(w), i64(h), i64(w * 4),
			raw_data(scaled), i64(iw), i64(ih), i64(iw * 4), .CHANNEL_4) == nil {
			_mcp_respond_error(shot.id, "encode_failed", "downscale failed")
			return
		}
		inline_pixels = scaled
	}
	inline_png := _mcp_png_encode(inline_pixels, iw, ih)
	if inline_png == nil {
		_mcp_respond_error(shot.id, "encode_failed", "PNG encode failed")
		return
	}
	b64, b64err := base64.encode(inline_png, allocator = context.temp_allocator)
	if b64err != nil {
		_mcp_respond_error(shot.id, "encode_failed", "base64 encode failed")
		return
	}

	result, err := mcp.tool_ok(struct {
		path:         string,
		width:        int,
		height:       int,
		image_base64: string,
		image_mime:   string,
	}{
		path = path, width = w, height = h,
		image_base64 = b64, image_mime = "image/png",
	})
	if err.code != "" {
		_mcp_respond_error(shot.id, err.code, err.message)
		return
	}
	_mcp_respond(shot.id, result)
}
