package window

// Plugin-openable editor windows (docs/core/Windows.md). A window is DECLARED with
// @(editor_window={id, title, icon, width, height, closed}) on its
// content-draw proc, which prebuild registers here, and OPENED by id, usually
// from a @(menu_item) proc.
//
// A window opens as instances. open(id) shows its plain instance, open(id,
// asset) the instance for that asset, so two assets are edited side by side,
// and open_another(id) one more plain instance, as Add Tab does, under a
// number no instance had before. Each
// instance has its own imgui id (`<id>`, `<id>/<asset guid>`, or `<id>/<n>`)
// and so its own dock place and size in imgui.ini, and its own state: the
// draw proc receives the instance and keeps what it needs in `data`, which the
// `closed` proc frees when the instance closes. A window can have that state
// saved with it (window_saved.odin). A new asset instance with
// nothing saved docks beside an open instance of the same window, or opens
// offset from it when that one floats, so it never hides behind it. An asset
// instance's tab shows the asset's name.
//
// The registry and the open instances live here for the process lifetime,
// and the editor persists the open keys (open_keys, open_saved). width and
// height apply only while imgui.ini has no entry for the instance
// (Cond.FirstUseEver). Window CONTENTS live in the owning plugin.
//
// An editor subpackage like menu/inspector/undo: plugin editor/ packages import
// it, the editor root draws it once per frame (draw_all).

import "base:runtime"
import "core:encoding/json"
import "core:encoding/uuid"
import "core:fmt"
import "core:math/rand"
import "core:path/filepath"
import "core:strconv"
import "core:strings"
import im "moonhug:external/odin-imgui"
import "moonhug:libs/assets"
import core "moonhug:libs/core"
import "moonhug:libs/log"
import "moonhug:libs/prof"
import "moonhug:editor/session"

// The padding of every editor window, in points, whatever the theme. The
// style's own padding is the popups' (menu.POPUP_PADDING).
WINDOW_PADDING :: f32(6)

// One open instance of a registered window.
Window :: struct {
	id:     string,          // the registered window's id, shared by its instances
	key:    string,          // the instance's imgui id: `id`, `id/<asset guid>` for an asset's instance, `id/<n>` for another plain one. Owned
	asset:  core.Asset_GUID, // the asset it is open for, {} for the plain instance
	// The window's own state for this instance: its draw proc sets it, its
	// closed proc frees it.
	data:   rawptr,
	// The type of `data` when the registry saves it (state with saved), nil
	// otherwise (window_saved.odin).
	saved:  typeid,
	open:   bool,
	reg:    int,   // index into _registry
	dock:   im.ID, // its dock node last frame, 0 while floating: a new sibling docks there
	pos:    im.Vec2, // its position last frame: a new sibling opens offset from it
	placed: bool,  // drawn once, so its place is imgui's to keep
	used:   u64,   // when it was last clicked in or opened: the highest is last(id)
	drawn:  u64,   // the draw pass it was last drawn in, so draw_all skips what draw(id) drew
	ran:    u64,   // the draw pass its draw proc last ran in: visible as a window, or drawn by its host
	// Created from its key to bring back an instance that closed or was saved
	// (reopen_closed, host_open, open_saved), not opened fresh. State the
	// closed instance left under its key, its window lock, belongs to it only
	// then.
	reopened: bool,
	// The key of the window that hosts it (a Workspace window), "" for a window
	// of its own. A hosted instance never draws as a window: its host draws
	// its content (draw_content) where it places it. Owned.
	host:    string,
	claimed: u64, // the draw pass its host last claimed it in (host_open)
	// A reopened instance's tab place to restore (_restore_tab_place):
	// the node, the index, -1 when none is pending, and the frames tried.
	reorder_node:  im.ID,
	reorder_tab:   int,
	reorder_tries: int,
}

Draw_Proc  :: proc(w: ^Window)
Close_Proc :: proc(w: ^Window)

_Registered :: struct {
	id:           string,  // stable handle from the attribute
	plain_title:  string,  // the title as declared, without icon or id
	icon:         string,  // the glyph before the label
	draw:         Draw_Proc,
	closed:       Close_Proc, // frees an instance's `data`, nil when the window keeps none
	default_size: im.Vec2, // {} = imgui's default
	canvas:       bool,    // edge to edge: no window padding, no scrollbars, the wheel stays with the content
	lock:         Lock_Mode, // the window's padlock (@(editor_window) lock, editor/window_lock.odin)
	// The @(editor_window) that declared it, with its file and line, as
	// rendered by the generator. Shown on the tab's menu button with debug tooltips on.
	origin:       string,
}

_registry: [dynamic]_Registered
_windows: [dynamic]^Window // the open instances, pointer-stable for their state
_focus_request: ^Window    // the instance to focus next frame
_pass: u64                 // draw passes so far: draw_all ends one
_use_count: u64            // clicks and opens so far, for Window.used

// Asked before a closed instance goes: true keeps it open. The editor
// installs one that asks before a window holding unapplied edits closes
// (window_close_prompt.odin). nil closes every instance.
close_guard: proc(w: ^Window) -> bool

// Asked when open or open_another makes an instance while a hosted
// instance's content draws, and when open shows an instance that is hosted.
// `opener` is the hosted instance drawing then (nil for none), `w` the
// instance, `created` whether open made it. A hook that hosts `w` keeps it
// out of the dock. The Workspace window installs one: a window opened from a
// frame's window opens chained to that frame, and one already in a frame is
// shown there.
host_hook: proc(opener, w: ^Window, created: bool)

// The hosted instance whose content draws now (draw_content), nil outside one.
@(private = "file")
_drawing: ^Window

// The instance whose content the mouse was over, and the imgui frame it was.
@(private = "file")
_hovered: ^Window
@(private = "file")
_hovered_frame: i32

// The instance whose window, or a child of it, had imgui's focus, and the
// frame it had it.
@(private = "file")
_focused: ^Window
@(private = "file")
_focused_frame: i32

// Declares a dockable editor window whose content the proc draws.
//
// `id` identifies it, and its instances, in imgui.ini. `title` and `icon` (a
// Material Symbols name without ICON_MD_) label its plain instance's tab,
// `width` and `height` size an instance's first appearance. `closed` frees
// an instance's state. `lock` gives the window a padlock in its tab bar, which
// the shell draws (editor/window_lock.odin): "instance" for a lock per
// instance, "shared" for one lock all its instances share. A locked window
// reads what to show from session.window_objects / window_assets. Open it with
// window.open, usually from a @(menu_item).
//
// Called by the generated _register_editor_windows (editor_window_gen). The
// imgui window name is "<icon> <label>###<key>": the icon and label show, the
// key stays the imgui id whatever they are.
@(extension_point={attribute="editor_window", target="proc", fields="id title icon width height closed canvas lock"})
// Whether a window has a padlock, and whose lock it is:
//   - None: no padlock
//   - Instance: each instance locks on its own, by its key
//   - Shared: every instance shares one lock, by the window's id: for a window
//     whose instances show one state (the Animation window's preview)
Lock_Mode :: enum u8 {
	None,
	Instance,
	Shared,
}

register :: proc(id: string, title: string, icon: string, draw: Draw_Proc, width, height: f32, origin := "", closed: Close_Proc = nil, canvas := false, lock := Lock_Mode.None) {
	// Process-global: never borrows the caller's allocator.
	context.allocator = runtime.default_allocator()
	for &r in _registry {
		if r.id == id {
			log.errorf("editor_window: duplicate id %q (%s ignored)", id, title)
			return
		}
	}
	append(&_registry, _Registered{
		id           = id,
		plain_title  = title,
		icon         = icon,
		draw         = draw,
		closed       = closed,
		default_size = {width, height},
		origin       = origin,
		canvas       = canvas,
		lock         = lock,
	})
}

// The lock mode of the window `id` (its registration), None for an unknown id.
lock_mode :: proc(id: string) -> Lock_Mode {
	for r in _registry do if r.id == id do return r.lock
	return .None
}

// Every registered window's plain title, id and icon, for imgui.ini
// migration (the ini names a window "###<id>" now that titles carry icons)
// and for lists of windows.
Title_Id :: struct {
	title: string,
	id:    string,
	icon:  string,
}

registered :: proc(allocator := context.temp_allocator) -> []Title_Id {
	out := make([]Title_Id, len(_registry), allocator)
	for r, i in _registry do out[i] = {r.plain_title, r.id, r.icon}
	return out
}

// The keys of every open instance. The editor persists them in
// editor_settings so a session reopens what was open (imgui.ini already keeps
// position and size, but not whether the instance existed).
open_keys :: proc(allocator := context.temp_allocator) -> []string {
	out := make([dynamic]string, 0, len(_windows), allocator)
	for w in _windows do if w.open && w.host == "" do append(&out, w.key)
	return out[:]
}

// Reopens the instances named by a previous open_keys. Unknown windows (a
// package that is no longer installed) and assets that are gone are skipped
// quietly, unlike `open`.
open_saved :: proc(keys: []string) {
	for key in keys {
		id, asset, ok := _parse_key(key)
		if !ok do continue
		ri := _registered_index(id)
		if ri < 0 do continue
		if asset != {} {
			if _, known := assets.asset_db_get_path(uuid.Identifier(asset)); !known do continue
		}
		if find(key) == nil do _create(ri, asset, key).reopened = true
	}
}

// The instances closed this session, oldest first, the last _CLOSED_MAX of
// them: reopen_closed brings the newest back, to the tab place it left.
@(private = "file")
_Closed :: struct {
	key:  string, // owned
	host: string, // the window that hosted it, "" for a window of its own. Owned
	node: im.ID,  // the dock node it was in, 0 when floating or hosted
	tab:  int,    // its place in that node's tab bar, -1 for none
}

// Puts a reopened instance back into the window that hosted it when it closed
// (a Workspace window's frame), true when it did. The shell installs it. A
// reopened instance it refuses gets a window of its own.
reopen_hook: proc(w: ^Window, host: string) -> bool
@(private = "file")
_closed: [dynamic]_Closed
@(private = "file")
_CLOSED_MAX :: 16

// Records a closing instance. Its imgui window is still in its node's tab
// bar this frame: it was submitted the frame it closed, and imgui drops it
// at the next frame's start. A hosted instance that closes with its host is
// not recorded: reopening the host brings it back.
@(private = "file")
_remember_closed :: proc(w: ^Window) {
	context.allocator = runtime.default_allocator()
	if w.host != "" && find(w.host) == nil do return
	for c, i in _closed do if c.key == w.key {
		_closed_free(c)
		ordered_remove(&_closed, i)
		break
	}
	if len(_closed) == _CLOSED_MAX {
		_closed_free(_closed[0])
		ordered_remove(&_closed, 0)
	}
	c := _Closed{key = strings.clone(w.key), host = strings.clone(w.host), node = w.dock, tab = -1}
	if w.host == "" && w.dock != 0 {
		if node := im.DockBuilderGetNode(w.dock); node != nil do c.tab = _tab_index(node, session.window_title(_title(w)))
	}
	append(&_closed, c)
}

@(private = "file")
_closed_free :: proc(c: _Closed) {
	delete(c.key)
	delete(c.host)
}

// The place of the window `name`'s tab in the tab bar of `node`, -1 for none.
@(private = "file")
_tab_index :: proc(node: ^im.DockNode, name: cstring) -> int {
	if node.TabBar == nil do return -1
	win := im.FindWindowByName(name)
	if win == nil do return -1
	tabs := ([^]im.TabItem)(node.TabBar.Tabs.Data)
	for i in 0 ..< int(node.TabBar.Tabs.Size) do if tabs[i].Window_ == win do return i
	return -1
}

// A reopened instance comes back to its node as its last tab: imgui adds a
// window to a tab bar at the end. Once its tab is in the bar, it moves to the
// place it left. Gives up when the window docked elsewhere or the node is
// gone.
@(private = "file")
_restore_tab_place :: proc(w: ^Window) {
	if w.reorder_tab < 0 do return
	w.reorder_tries += 1
	if w.reorder_tries > 8 || (w.dock != 0 && w.dock != w.reorder_node) {
		w.reorder_tab = -1
		return
	}
	node := im.DockBuilderGetNode(w.reorder_node)
	if node == nil {
		w.reorder_tab = -1
		return
	}
	cur := _tab_index(node, session.window_title(_title(w)))
	if cur < 0 do return
	if cur != w.reorder_tab {
		tabs := ([^]im.TabItem)(node.TabBar.Tabs.Data)
		im.TabBarQueueReorder(node.TabBar, &tabs[cur], i32(min(w.reorder_tab, int(node.TabBar.Tabs.Size) - 1) - cur))
	}
	w.reorder_tab = -1
}

// Whether the instance `key` is among the closed ones reopen_closed can
// bring back.
is_closed_remembered :: proc(key: string) -> bool {
	for c in _closed do if c.key == key do return true
	return false
}

// Whether reopen_closed has an instance to bring back.
has_closed :: proc() -> bool {
	return len(_closed) > 0
}

// The keys of instances a host keeps while they are not open: the windows of
// the frames of every workspace (window_workspace.odin), loaded or not. The
// shell installs it. They come back when their host shows them again, after
// a restart too.
kept_keys_hook: proc(out: ^[dynamic]string)

// Whether a host keeps the instance `key`: a workspace frame lists it.
is_kept :: proc(key: string) -> bool {
	if kept_keys_hook == nil do return false
	kept := make([dynamic]string, context.temp_allocator)
	kept_keys_hook(&kept)
	for k in kept do if k == key do return true
	return false
}

// Whether no instance is open under `key` and one can open again under it,
// with the state its closed instance left: it is closing this frame, the
// closed list remembers it (reopen_closed), or a host keeps it
// (kept_keys_hook).
can_reopen :: proc(key: string) -> bool {
	return _can_reopen(key, "")
}

// can_reopen for any instance of the window declared under `id`.
can_reopen_id :: proc(id: string) -> bool {
	return _can_reopen("", id)
}

// Matches the key `key`, or with `id` set any key of that window.
@(private = "file")
_can_reopen :: proc(key, id: string) -> bool {
	matches :: proc(k, key, id: string) -> bool {
		if id == "" do return k == key
		kid, _, ok := _parse_key(k)
		return ok && kid == id
	}
	if id == "" && find(key) != nil do return false
	if id != "" && is_open(id) do return false
	for w in _windows do if !w.open && matches(w.key, key, id) do return true
	for c in _closed do if matches(c.key, key, id) do return true
	if kept_keys_hook == nil do return false
	kept := make([dynamic]string, context.temp_allocator)
	kept_keys_hook(&kept)
	for k in kept do if matches(k, key, id) do return true
	return false
}

// Reopens the instance closed last, as a window of its own, and focuses it.
// Skips keys that cannot open anymore: an asset that is gone, a window that
// is open again already. Returns it, nil when nothing reopened.
reopen_closed :: proc() -> ^Window {
	context.allocator = runtime.default_allocator()
	for len(_closed) > 0 {
		c := pop(&_closed)
		defer _closed_free(c)
		id, asset, ok := _parse_key(c.key)
		if !ok do continue
		ri := _registered_index(id)
		if ri < 0 || find(c.key) != nil do continue
		if asset != {} {
			if _, known := assets.asset_db_get_path(uuid.Identifier(asset)); !known do continue
		}
		w := _create(ri, asset, c.key)
		w.reopened = true
		if c.host != "" && reopen_hook != nil && reopen_hook(w, c.host) do return w
		w.reorder_node = c.node
		w.reorder_tab = c.tab if c.node != 0 else -1
		focus(w)
		return w
	}
	return nil
}

// Shows the instance of the window declared under `id` for `asset`, or its
// plain instance without one, and focuses it. Returns it, nil for an unknown
// id.
open :: proc(id: string, asset := core.Asset_GUID{}) -> ^Window {
	ri := _registered_index(id)
	if ri < 0 {
		log.errorf("editor_window: unknown id %q (declare it with @(editor_window={{id=...}}))", id)
		return nil
	}
	w := _find(ri, asset)
	created := w == nil
	if created do w = _create(ri, asset)
	_use_count += 1
	w.used = _use_count
	if host_hook != nil && (w.host != "" || (created && _drawing != nil)) {
		host_hook(_drawing, w, created)
		if w.host != "" do return w
	}
	_focus_request = w
	return w
}

// The open instance under the mouse this frame or the last, nil for none: its
// content, not its tab. Maximize acts on it (maximize.odin).
hovered :: proc() -> ^Window {
	if _hovered == nil || _hovered_frame < im.GetFrameCount() - 1 do return nil
	for w in _windows do if w == _hovered && w.open do return w
	return nil
}

// The open instance whose window or a child window has imgui's focus this
// frame or the last, nil for none (a popup, the menu bar, a dialog, the
// background). The keymap resolver asks it for the window a key goes to: the
// clicked window, never the hovered one.
focused :: proc() -> ^Window {
	if _focused == nil || _focused_frame < im.GetFrameCount() - 1 do return nil
	for w in _windows do if w == _focused && w.open do return w
	return nil
}

// Marks `w` as the focused instance for the rest of this frame, while a
// widget over the windows acts for the window below it: the command palette
// lists and runs commands for the window focused when it opened.
focused_hold :: proc(w: ^Window) {
	if w == nil do return
	_focused = w
	_focused_frame = im.GetFrameCount()
}

// Focuses an open instance next frame, as open does.
focus :: proc(w: ^Window) {
	_focus_request = w
	_use_count += 1
	w.used = _use_count
}

// Opens one more plain instance of the window declared under `id`, as Add
// Tab does: `id/<n>` with a random number, so its key is its own for good. A
// key is never handed out twice: what is saved under one, a workspace frame's
// tab, a window lock, a dock place in imgui.ini, belongs to that instance
// alone, in every project a shared workspace is seen from. Returns it, nil
// for an unknown id.
open_another :: proc(id: string) -> ^Window {
	ri := _registered_index(id)
	if ri < 0 {
		log.errorf("editor_window: unknown id %q (declare it with @(editor_window={{id=...}}))", id)
		return nil
	}
	// Checked against what this session knows of. Small numbers are left to
	// keys saved before numbers were random.
	key: string
	for {
		n := rand.uint32()
		if n < 1000 do continue
		key = fmt.tprintf("%s/%d", id, n)
		if find(key) == nil && !is_closed_remembered(key) do break
	}
	w := _create(ri, {}, key)
	if host_hook != nil && _drawing != nil {
		host_hook(_drawing, w, true)
		if w.host != "" do return w
	}
	_focus_request = w
	return w
}

// Whether a window is declared under `id`: the plugin that declares it may
// be absent.
is_registered :: proc(id: string) -> bool {
	return _registered_index(id) >= 0
}

// The open instances of the window declared under `id`, plain first.
instances :: proc(id: string, allocator := context.temp_allocator) -> []^Window {
	out := make([dynamic]^Window, allocator)
	for w in _windows do if w.open && w.id == id && w.key == id do append(&out, w)
	for w in _windows do if w.open && w.id == id && w.key != id do append(&out, w)
	return out[:]
}

// Closes the instance whose key is `key`.
close :: proc(key: string) {
	for w in _windows do if w.key == key do w.open = false
}

// The open instance whose key is `key`, nil when there is none. For work that
// runs outside the draw, such as a dialog's action.
find :: proc(key: string) -> ^Window {
	for w in _windows do if w.open && w.key == key do return w
	return nil
}

// The origin of the window an instance key belongs to, for debug tooltips.
// Unknown keys (a built-in window, which is not a registered window) answer "".
origin_of :: proc(key: string) -> string {
	id, _, _ := _parse_key(key)
	for &r in _registry {
		if r.id == id do return r.origin
	}
	return ""
}

// Whether any instance of the window declared under `id` is open.
is_open :: proc(id: string) -> bool {
	for w in _windows do if w.open && w.id == id do return true
	return false
}

// Draws the open instances of the window declared under `id` now, for a
// window that has to draw at a set point of the frame (the Scene window, inside
// the preview pose). draw_all then skips them.
draw :: proc(id: string) {
	for i := 0; i < len(_windows); i += 1 {
		w := _windows[i]
		if w.open && w.id == id && w.host == "" do _draw_instance(w)
	}
}

// One call per editor frame, after the windows that draw at a set point.
// Removal happens here, the frame after the close button flips `open`.
// Instances draw in the order they opened, so an earlier one has its place
// when a later one looks for a sibling to dock beside.
draw_all :: proc() {
	destroyed := false
	for i := len(_windows) - 1; i >= 0; i -= 1 {
		w := _windows[i]
		if w.open do continue
		if close_guard != nil && close_guard(w) {
			w.open = true
			continue
		}
		_remember_closed(w)
		_destroy(i)
		destroyed = true
	}
	if destroyed do _saved_prune()
	for i := 0; i < len(_windows); i += 1 {
		w := _windows[i]
		if w.open && w.host == "" && w.drawn != _pass + 1 do _draw_instance(w)
	}
	_release_unclaimed()
	_pass += 1
}

// --- Hosting ---------------------------------------------------------------
//
// A host claims each instance it holds with host_open once per draw pass,
// whether it draws its content or not (a tab in the back). The rule:
// - An instance belongs to the host that claimed it. Another host's
//   host_open gets nil while that host goes on claiming it.
// - At the end of draw_all, a hosted instance no host claimed in the pass
//   gets its own window back (host_release), unless its host did not draw
//   at all (a hidden tab), which keeps what it holds. So a window is never
//   hosted and drawn by nobody: a host that closed, shows another
//   workspace, or dropped the window's frame lets it go.

// The instance whose key is `key`, hosted by the window `host`: an open one
// moves there, a missing one opens from the key (`id`, `id/<asset guid>`,
// `id/<n>`). It claims the instance for this draw pass. nil when the key
// names no registered window, or an asset that is gone, or when another host
// holds it: it claimed it this pass or the last.
host_open :: proc(key: string, host: string) -> ^Window {
	context.allocator = runtime.default_allocator()
	w := find(key)
	if w != nil && w.host != "" && w.host != host && w.claimed >= _pass do return nil
	if w == nil {
		id, asset, ok := _parse_key(key)
		if !ok do return nil
		ri := _registered_index(id)
		if ri < 0 do return nil
		if asset != {} {
			if _, known := assets.asset_db_get_path(uuid.Identifier(asset)); !known do return nil
		}
		w = _create(ri, asset, key)
		w.reopened = true
	}
	if w.host != host {
		delete(w.host)
		w.host = strings.clone(host)
	}
	w.claimed = _pass + 1
	return w
}

// Whether another host than `host` holds the instance `key`: host_open
// gives nil for it.
host_held_elsewhere :: proc(key: string, host: string) -> bool {
	w := find(key)
	return w != nil && w.host != "" && w.host != host && w.claimed >= _pass
}

// The end of a draw pass: every hosted instance no host claimed in it gets
// its own window back, unless its host did not draw.
@(private = "file")
_release_unclaimed :: proc() {
	for w in _windows {
		if !w.open || w.host == "" || w.claimed == _pass + 1 do continue
		if h := find(w.host); h != nil && h.ran != _pass + 1 do continue
		// A workspace changes no layout outside its own window, so a window it
		// let go of closes instead of getting a window of its own.
		host_release(w)
		w.open = false
	}
}

// The open instances the window `host` hosts (temp).
hosted_by :: proc(host: string, allocator := context.temp_allocator) -> []^Window {
	out := make([dynamic]^Window, allocator)
	for w in _windows do if w.open && w.host == host do append(&out, w)
	return out[:]
}

// Gives a hosted instance back its own window. It docks beside an instance
// of the same window, as a new one does.
host_release :: proc(w: ^Window) {
	context.allocator = runtime.default_allocator()
	delete(w.host)
	w.host = ""
	w.placed = false
}

// Draws a hosted instance's content into the current window, which its host
// sized and placed. A canvas window's host gives it no padding and no
// scrollbars (is_canvas).
draw_content :: proc(w: ^Window) {
	w.drawn = _pass + 1
	w.ran = _pass + 1
	prev := _drawing
	_drawing = w
	_registry[w.reg].draw(w)
	_drawing = prev
	if im.IsWindowFocused({.ChildWindows}) {
		_focused = w
		_focused_frame = im.GetFrameCount()
	}
	// Over its host, which counted as hovered when it began: the hosted
	// instance is the one under the mouse.
	if im.IsWindowHovered(im.HoveredFlags_ChildWindows) {
		_hovered = w
		_hovered_frame = im.GetFrameCount()
	}
	if im.IsWindowHovered(im.HoveredFlags_ChildWindows) && (im.IsMouseClicked(.Left) || im.IsMouseClicked(.Right) || im.IsMouseClicked(.Middle)) {
		_use_count += 1
		w.used = _use_count
		_focus_on_click()
	}
}

// Any click on a window's content focuses it, so the keys go there next. imgui
// focuses on a left click only, a right click just closes popups: the Scene
// window's right-button flythrough would start in an unfocused window. A click
// in a child window that already has the focus is left alone.
@(private = "file")
_focus_on_click :: proc() {
	if !im.IsWindowFocused({.ChildWindows}) do im.SetWindowFocus()
}

// The drag-and-drop type of a window's tab dragged out of its tab bar. The
// payload is the instance key's bytes, so any drop target can read it
// (tab_payload_key).
TAB_PAYLOAD :: "WINDOW_TAB"

// Sets the dragged tab's payload, between BeginDragDropSource and
// EndDragDropSource. imgui copies the key.
tab_payload_set :: proc(key: string) {
	im.SetDragDropPayload(TAB_PAYLOAD, raw_data(key), uint(len(key)))
}

// The key a tab payload carries, "" for a payload of another type. It points
// into imgui's copy: clone it to keep it past the frame.
tab_payload_key :: proc(p: ^im.Payload) -> string {
	if p == nil || !im.Payload_IsDataType(p, TAB_PAYLOAD) || p.DataSize <= 0 do return ""
	return string(([^]u8)(p.Data)[:p.DataSize])
}

// Whether the instance draws edge to edge (@(editor_window) canvas).
is_canvas :: proc(w: ^Window) -> bool {
	return _registry[w.reg].canvas
}

// The instance's tab title, "<icon> <label>###<key>" with the star while its
// asset has unsaved changes, for a host's tab bar.
title :: proc(w: ^Window) -> cstring {
	return session.window_title(_title(w))
}

// The instance's label without icon or key: the window's title for the
// plain instance, the asset's file name without its extension for an
// asset's instance.
label :: proc(w: ^Window) -> string {
	r := &_registry[w.reg]
	if w.asset != {} {
		if path, ok := assets.asset_db_get_path(uuid.Identifier(w.asset)); ok do return filepath.stem(path)
	}
	return r.plain_title
}

// The instance's state, made from `init` on first use. It lives on the
// default allocator, since it outlives frames. A window whose state owns no
// memory needs no closed proc: the instance frees `data` when it closes.
//
// With `saved` the registry saves the state under the instance's key
// (window_saved.odin): every field without `json:"-"` comes back after a
// restart, and the whole struct when the instance is reopened in the session.
state :: proc(w: ^Window, init: $T, saved := false) -> ^T {
	if w.data == nil {
		p := new(T, runtime.default_allocator())
		p^ = init
		w.data = p
		if saved {
			// A field the record lacks keeps its `init` value.
			if text := _saved_begin(w, T); text != "" do _ = json.unmarshal_string(text, p, allocator = runtime.default_allocator())
		}
	}
	return (^T)(w.data)
}

// The open instance of the window declared under `id` that was clicked in
// or opened last, nil when none is open. Code outside a window that needs one
// of its instances (a menu action, the bridge) acts on this one.
last :: proc(id: string) -> ^Window {
	best: ^Window
	for w in _windows do if w.open && w.id == id && (best == nil || w.used > best.used) do best = w
	return best
}

@(private = "file")
_draw_instance :: proc(w: ^Window) {
	w.drawn = _pass + 1
	r := &_registry[w.reg]
	if r.default_size != {} {
		im.SetNextWindowSize(r.default_size, .FirstUseEver)
	}
	if !w.placed {
		w.placed = true
		if sibling := _sibling(w, docked = true); sibling != nil {
			im.SetNextWindowDockID(sibling.dock, .FirstUseEver)
		} else if sibling := _sibling(w, docked = false); sibling != nil {
			im.SetNextWindowPos(sibling.pos + _SIBLING_OFFSET, .FirstUseEver)
		}
	}
	if _focus_request == w {
		im.SetNextWindowFocus()
		_focus_request = nil
	}
	// NoCollapse matches every window: no collapse triangle when the window
	// floats. A star on the tab while the instance's asset has unsaved
	// changes. A window's padding is WINDOW_PADDING, a canvas window's none,
	// popped right after Begin, so the tooltips and popups raised over it
	// keep the style's own, which is theirs.
	flags: im.WindowFlags = {.NoCollapse}
	padding := im.Vec2{WINDOW_PADDING, WINDOW_PADDING}
	if r.canvas {
		flags += {.NoScrollbar, .NoScrollWithMouse}
		padding = {0, 0}
	}
	im.PushStyleVarImVec2(.WindowPadding, padding)
	visible := im.Begin(session.window_title(_title(w)), &w.open, flags)
	im.PopStyleVar()
	if visible {
		if im.IsWindowHovered(im.HoveredFlags_ChildWindows) {
			_hovered = w
			_hovered_frame = im.GetFrameCount()
		}
		w.ran = _pass + 1
		if im.IsWindowFocused({.ChildWindows}) {
			_focused = w
			_focused_frame = im.GetFrameCount()
		}
		{
			prof.zone_call(w.id)
			r.draw(w)
		}
		if im.IsWindowHovered(im.HoveredFlags_RootAndChildWindows) && (im.IsMouseClicked(.Left) || im.IsMouseClicked(.Right) || im.IsMouseClicked(.Middle)) {
			_use_count += 1
			w.used = _use_count
			_focus_on_click()
		}
	}
	w.dock = im.GetWindowDockID()
	w.pos = im.GetWindowPos()
	im.End()
	_restore_tab_place(w)
}

shutdown :: proc() {
	context.allocator = runtime.default_allocator()
	for c in _closed do _closed_free(c)
	delete(_closed)
	_closed = nil
	for len(_windows) > 0 do _destroy(len(_windows) - 1)
	delete(_windows)
	_windows = nil
	_saved_shutdown()
	delete(_registry)
	_registry = nil
}

@(private = "file")
_registered_index :: proc(id: string) -> int {
	for &r, ri in _registry do if r.id == id do return ri
	return -1
}

// The plain instance (key `id`) without an asset, the asset's instance with one.
@(private = "file")
_find :: proc(ri: int, asset: core.Asset_GUID) -> ^Window {
	for w in _windows {
		if !w.open || w.reg != ri || w.asset != asset do continue
		if asset != {} || w.key == w.id do return w
	}
	return nil
}

// A new instance. `key` defaults to `id`, or `id/<asset guid>` for an asset.
@(private = "file")
_create :: proc(ri: int, asset: core.Asset_GUID, key := "") -> ^Window {
	context.allocator = runtime.default_allocator()
	r := &_registry[ri]
	w := new(Window)
	w^ = {id = r.id, reg = ri, asset = asset, open = true, reorder_tab = -1}
	switch {
	case key != "":   w.key = strings.clone(key)
	case asset == {}: w.key = strings.clone(r.id)
	case:             w.key = fmt.aprintf("%s/%s", r.id, uuid.to_string(uuid.Identifier(asset), context.temp_allocator))
	}
	if asset != {} do session.window_asset_set(w.key, asset)
	_saved_unpark(w)
	_use_count += 1
	w.used = _use_count
	append(&_windows, w)
	return w
}

// The instance's state goes through its window's closed proc, then the
// instance itself. A saved state leaves its record, and its struct stays for
// the instance that opens under the key next (window_saved.odin).
@(private = "file")
_destroy :: proc(i: int) {
	w := _windows[i]
	_saved_closing(w)
	if closed := _registry[w.reg].closed; closed != nil {
		closed(w)
	} else if w.data != nil && w.saved == nil {
		free(w.data, runtime.default_allocator())
		w.data = nil
	}
	_saved_park(w)
	// An instance reopened under the same key keeps the mapping.
	if w.asset != {} && find(w.key) == nil do session.window_asset_clear(w.key)
	if _focus_request == w do _focus_request = nil
	ordered_remove(&_windows, i)
	context.allocator = runtime.default_allocator()
	delete(w.key)
	delete(w.host)
	free(w)
}

// How far a new instance opens from a floating sibling: one title bar down
// and right, so both stay visible.
@(private = "file")
_SIBLING_OFFSET :: im.Vec2{32, 32}

// An open, already drawn instance of the same window, one in a dock node
// with `docked`, a floating one without.
@(private = "file")
_sibling :: proc(w: ^Window, docked: bool) -> ^Window {
	for other in _windows {
		if other == w || !other.open || !other.placed || other.reg != w.reg do continue
		if (other.dock != 0) == docked do return other
	}
	return nil
}

// "<icon> <label>###<key>". The plain instance's label is the window's title,
// an asset instance's the asset's file name without its extension.
@(private = "file")
_title :: proc(w: ^Window) -> cstring {
	r := &_registry[w.reg]
	label := r.plain_title
	if w.asset != {} {
		if path, ok := assets.asset_db_get_path(uuid.Identifier(w.asset)); ok do label = filepath.stem(path)
	}
	return fmt.ctprintf("%s %s###%s", r.icon, label, w.key)
}

// The id of the window an instance key belongs to, false for a key that
// names none.
parse_key_id :: proc(key: string) -> (id: string, ok: bool) {
	id, _, ok = _parse_key(key)
	return
}

// A key's window id and asset: `id`, `id/<asset guid>`, or `id/<n>` for
// another plain instance, which has no asset.
@(private = "file")
_parse_key :: proc(key: string) -> (id: string, asset: core.Asset_GUID, ok: bool) {
	slash := strings.index_byte(key, '/')
	if slash < 0 do return key, {}, true
	suffix := key[slash + 1:]
	if g, err := uuid.read(suffix); err == nil do return key[:slash], core.Asset_GUID(g), true
	if _, is_number := strconv.parse_int(suffix); is_number do return key[:slash], {}, true
	return "", {}, false
}
