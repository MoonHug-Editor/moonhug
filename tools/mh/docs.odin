package mh

// `mh docs`: build the documentation site into builds/docs, and with --open
// open it. The site is read from the file system, no server involved.
//
// Hugo's config is tools/docs/hugo.toml. Each plugin keeps its pages in its
// own docs/ folder, and Hugo has no glob for mounts, so one mount per plugin
// is written into a second config file passed beside the first. The prebuild
// runs first so the generated reference pages are current.

import "base:runtime"
import "core:fmt"
import "core:net"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"

DOCS_CONFIG :: "tools/docs/hugo.toml"
DOCS_MOUNTS :: "builds/docs-mounts.toml"
DOCS_INDEX  :: "builds/docs/index.html"
DOCS_PKG_DIR :: "docs/reference/packages"
DOCS_HOME_DIR :: "builds/docs-home"
// The External Tools user setting, read for its source_url field
// (core.user_settings_file names it).
DOCS_USER_TOOLS :: "moonhug/UserSettings/external_tools.json"
// Not Hugo's 1313, so a docs server and any other Hugo project on the
// machine do not fight over a port. Hugo moves on if this one is busy.
DOCS_PORT :: "7272"

cmd_docs :: proc(args: []string) -> int {
	// Served or read from disk decides what a source link opens, so it is
	// known before the pages are generated.
	docs_serving = slice.contains(args, "--open")
	if !docs_regenerate() do return 1
	if docs_serving do return docs_serve()
	// Hugo never removes files from publishDir on its own, and its clean flag
	// left a whole folder behind after the site's layout changed, so the
	// output is removed outright. It is a build artifact, nothing lives there.
	os.remove_all("builds/docs")
	if code := run("hugo", "--source", ".", "--config", DOCS_CONFIG + "," + DOCS_MOUNTS); code != 0 {
		fmt.eprintfln("mh: hugo failed (exit %d)", code)
		return code
	}
	if !docs_strip_integrity() do return 1
	fmt.printfln("mh: docs at %s", DOCS_INDEX)
	return 0
}

// `mh docs --open`: the site served from memory, with no build into
// builds/docs first, since the server renders every page itself and a
// served build's source links point at the server's viewer.
docs_serve :: proc() -> int {
	// Served rather than opened as a file: search in every theme loads its
	// index with fetch(), which browsers refuse on a file:// page, and over
	// http nothing needs patching. Reading without search is the file:
	// double-click builds/docs/index.html.
	// Rendered to memory: by default the server writes into publishDir,
	// and a running server and a later `mh docs` then overwrite each
	// other's pages.
	// The config's baseURL is '/' for file:// reading, which makes the
	// server announce itself as "//localhost:1313" and the browser opener
	// treat that as a path. The server gets a URL with a scheme and no
	// port: Hugo appends whichever port it actually binds, so a busy 1313
	// does not leave the links pointing at the wrong one.
	// The Rebuild button's endpoint runs beside the server, for as long
	// as the server does.
	docs_rebuild_listen()
	return run("hugo", "server", "--source", ".", "--config", DOCS_CONFIG + "," + DOCS_MOUNTS, "--baseURL", "http://localhost/", "--port", DOCS_PORT, "--renderToMemory", "--openBrowser")
}

// Everything the site is built from that is not committed: the reference
// pages, the mounts file, the home and viewer pages. The served site's
// Rebuild button runs it again, and Hugo reloads what changed.
docs_regenerate :: proc() -> bool {
	if !prebuild(docs = true) do return false
	if !docs_write_plugin_mounts() do return false
	if !docs_write_package_pages() do return false
	return true
}

// Writes `data` to `path` unless the file already holds it. The served site
// watches what it reads, and an unchanged write would re-render pages.
docs_write_if_changed :: proc(path: string, data: []byte) -> os.Error {
	if old, rerr := os.read_entire_file(path, context.temp_allocator); rerr == nil && string(old) == string(data) do return nil
	return os.write_entire_file(path, data)
}

// The files written into the home folder by this regenerate. docs_write_plugin_mounts
// prunes the rest at its end, so a page that moved or went leaves no copy.
@(private = "file") _home_written: map[string]bool

// A write into the home folder: the folders made, the file kept from the
// prune, and nothing written when it already holds `data`.
docs_home_write :: proc(path: string, data: []byte) -> os.Error {
	{
		context.allocator = context.temp_allocator
		os.make_directory_all(filepath.dir(path))
	}
	_home_written[strings.clone(path, context.temp_allocator)] = true
	return docs_write_if_changed(path, data)
}

// Deletes every file under `dir` this regenerate did not write, and the
// folders left empty. True when `dir` itself is empty after it.
@(private = "file")
_home_prune :: proc(dir: string) -> (empty: bool) {
	handle, oerr := os.open(dir)
	if oerr != nil do return true
	entries, rerr := os.read_dir(handle, -1, context.temp_allocator)
	os.close(handle)
	if rerr != nil do return false
	empty = true
	for e in entries {
		path := fmt.tprintf("%s/%s", dir, e.name)
		if e.type == .Directory {
			if _home_prune(path) {
				os.remove(path)
			} else {
				empty = false
			}
		} else if path in _home_written {
			empty = false
		} else {
			os.remove(path)
		}
	}
	return
}

// `page` with `mh_source: "<repo path>"` added to its front matter, or a
// front matter holding it when the page has none.
@(private = "file")
_with_source :: proc(page, repo_path: string) -> string {
	line := fmt.tprintf("mh_source: %q\n", repo_path)
	if strings.has_prefix(page, "---\n") do return strings.concatenate({"---\n", line, page[4:]}, context.temp_allocator)
	return strings.concatenate({"---\n", line, "---\n", page}, context.temp_allocator)
}

// The served site's Rebuild button: a loopback-only HTTP endpoint on
// DOCS_REBUILD_PORT, beside the Hugo server. `GET /ping` answers so the page
// knows to show the button, `POST /rebuild` runs docs_regenerate and answers
// once it is done. Only the served site's own origin may call it. A port
// already taken leaves the site without the button.
//
// A saved or reverted .md shows on its own. Every page is a copy in the home
// folder (docs_page_mounts), which the server watches, so a thread checks the
// docs' .md files once a second and on a change rewrites the copies, the home
// page (the README's copy) and the section indexes, each only if it changed,
// and prunes copies of pages that went. The server re-renders the one page
// that changed, in tens of milliseconds, and its livereload reloads it. A
// page added, removed or moved by its `path:` also changes the sidebar, which
// re-renders more. No prebuild runs: the reference pages, which come from the
// code, regenerate with the Rebuild button.
DOCS_REBUILD_PORT :: 7271

docs_rebuild_listen :: proc() {
	sock, err := net.listen_tcp({address = net.IP4_Loopback, port = DOCS_REBUILD_PORT})
	if err != nil {
		fmt.eprintfln("mh: the Rebuild button is off, port %d is taken: %v", DOCS_REBUILD_PORT, err)
		return
	}
	thread.create_and_start_with_poly_data(sock, _docs_rebuild_serve, self_cleanup = true)
	thread.create_and_start_with_poly_data(rawptr(nil), _docs_watch, self_cleanup = true)
}

// The button and the watcher regenerate from their own threads: one at a time.
@(private = "file") _docs_regen_lock: sync.Mutex

@(private = "file")
_docs_regenerate_locked :: proc() -> bool {
	sync.mutex_lock(&_docs_regen_lock)
	defer sync.mutex_unlock(&_docs_regen_lock)
	return docs_regenerate()
}

// The pages part of docs_regenerate: mounts, home, indexes. No prebuild.
@(private = "file")
_docs_pages_locked :: proc() -> bool {
	sync.mutex_lock(&_docs_regen_lock)
	defer sync.mutex_unlock(&_docs_regen_lock)
	return docs_write_plugin_mounts()
}

@(private = "file")
_docs_watch :: proc(_: rawptr) {
	context.allocator = runtime.default_allocator()
	last := _docs_md_fingerprint()
	free_all(context.temp_allocator)
	for {
		time.sleep(time.Second)
		now := _docs_md_fingerprint()
		if now != last {
			last = now
			_docs_pages_locked()
		}
		free_all(context.temp_allocator)
	}
}

// The folders whose .md files the watcher follows: the docs without the
// generated reference, the README, and every plugin's docs/ folder, including
// a plugin inside a plugin.
@(private = "file")
_docs_md_fingerprint :: proc() -> u64 {
	h: u64 = 14695981039346656037
	_fold_md_dir(&h, "docs", skip = "docs/reference")
	_fold_md_file(&h, "README.md")
	handle, oerr := os.open("plugins")
	if oerr != nil do return h
	defer os.close(handle)
	entries, rerr := os.read_dir(handle, -1, context.temp_allocator)
	if rerr != nil do return h
	for e in entries {
		if strings.has_prefix(e.name, ".") do continue
		dir := fmt.tprintf("plugins/%s", e.name)
		_fold_md_dir(&h, fmt.tprintf("%s/docs", dir))
		sub_handle, serr := os.open(dir)
		if serr != nil do continue
		defer os.close(sub_handle)
		if subs, suberr := os.read_dir(sub_handle, -1, context.temp_allocator); suberr == nil {
			for s in subs do if os.is_dir(fmt.tprintf("%s/%s", dir, s.name)) && !strings.has_prefix(s.name, ".") do _fold_md_dir(&h, fmt.tprintf("%s/%s/docs", dir, s.name))
		}
	}
	return h
}

@(private = "file")
_fold_md_dir :: proc(h: ^u64, dir: string, skip := "") {
	if dir == skip do return
	handle, oerr := os.open(dir)
	if oerr != nil do return
	defer os.close(handle)
	entries, rerr := os.read_dir(handle, -1, context.temp_allocator)
	if rerr != nil do return
	for e in entries {
		if strings.has_prefix(e.name, ".") do continue
		path := fmt.tprintf("%s/%s", dir, e.name)
		if os.is_dir(path) {
			_fold_md_dir(h, path, skip)
		} else if strings.has_suffix(e.name, ".md") {
			_fold(h, path, e.modification_time._nsec)
		}
	}
}

@(private = "file")
_fold_md_file :: proc(h: ^u64, path: string) {
	t, err := os.modification_time_by_path(path)
	if err != nil do return
	_fold(h, path, t._nsec)
}

// FNV-1a over the path and the modification time.
@(private = "file")
_fold :: proc(h: ^u64, path: string, nsec: i64) {
	for b in transmute([]byte)path {
		h^ = (h^ ~ u64(b)) * 1099511628211
	}
	n := u64(nsec)
	for i in 0 ..< 8 {
		h^ = (h^ ~ ((n >> (8 * u64(i))) & 0xff)) * 1099511628211
	}
}

@(private = "file")
_docs_rebuild_serve :: proc(sock: net.TCP_Socket) {
	context.allocator = runtime.default_allocator()
	for {
		client, _, aerr := net.accept_tcp(sock)
		if aerr != nil do continue
		buf: [4096]byte
		n, _ := net.recv_tcp(client, buf[:])
		request := string(buf[:n])
		status, body := "404 Not Found", "unknown"
		switch {
		case strings.has_prefix(request, "GET /ping "):
			status, body = "200 OK", "ok"
		case strings.has_prefix(request, "POST /rebuild "):
			fmt.println("mh: rebuilding the docs for the Rebuild button")
			if _docs_regenerate_locked() {
				status, body = "200 OK", "ok"
			} else {
				status, body = "500 Internal Server Error", "failed, see the terminal"
			}
		}
		origin := fmt.tprintf("http://localhost:%s", DOCS_PORT)
		response := fmt.tprintf("HTTP/1.1 %s\r\nAccess-Control-Allow-Origin: %s\r\nContent-Type: text/plain\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s", status, origin, len(body), body)
		net.send_tcp(client, transmute([]byte)response)
		net.close(client)
		free_all(context.temp_allocator)
	}
}

// True for `mh docs --open`: the site is served over http, where a page can
// fetch a source file, so the source viewer works and the raw files are
// mounted. Read from disk nothing can be fetched.
docs_serving: bool

// The folders the viewer can show, mounted raw under /source when serving,
// .odin and .md files only: the docs, the libs, the shell, the prebuild, the
// tests, every plugin by its real path, and this tool.
DOCS_SOURCE_ROOTS :: []string{"docs", "moonhug/libs", "moonhug/editor", "moonhug/prebuild", "moonhug/registration", "moonhug/tests", "plugins", "tools/mh"}

// The files under the source roots the server ignores, as `ignoreFiles`
// regexes. The mount's include patterns (.odin and .md) hold at startup only:
// a change event syncs the changed file and reloads the open page whatever
// they say, and a mount negation makes that sync an error the served site
// shows. `ignoreFiles` drops the event itself. So every asset type under the
// roots is named here, and a new one that makes the site reload on save
// belongs on this list. The patterns are anchored to the roots: the README's
// images, the theme's files and the data mount keep their types.
DOCS_SOURCE_IGNORE :: []string{
	`_generated\.odin$`,
	`/\.DS_Store$`,
	`/(docs|moonhug|plugins|tools/mh)/.*\.(meta|scene|prefab|mat|anim|asset|json|renderpipeline|shadergraph|spriteatlas)$`,
	`/(docs|moonhug|plugins|tools/mh)/.*\.(glsl|spv|msl|hlsl|metal)$`,
	`/(docs|moonhug|plugins|tools/mh)/.*\.(png|jpe?g|hdr|ttf|otf|glb|gltf|bin|mp3|wav|ogg)$`,
	// The folders and files tests create and delete under the roots: any
	// path under moonhug/, plugins/ or tools/mh with a name that starts with
	// `_`, except a `.md` file (the `_index.md` pages). Each event is a
	// rebuild, and a folder the test removed before the server copied it
	// leaves the served site on an error page until a restart. RE2 has no
	// lookahead, so "not .md" is three cases: the name ends in a character
	// other than `d`, in `d` after a character other than `m`, or in `md`
	// after a character other than `.`.
	`/(moonhug|plugins|tools/mh)/(.*/)?_(([^/]*[^d/])?|([^/]*[^m/])?d|([^/]*[^./])?md)(/.*)?$`,
}

// The URL template every source location in the reference pages links to,
// with {file} and {line} to fill in. It is the `source_url` field of the
// External Tools user setting when set, an editor's URL scheme. Otherwise,
// served, it is the site's source viewer (docs_write_viewer), which reads
// the file as it is on disk when the link is clicked. Read from disk it is
// the file itself. Resolved once per run.
docs_source_url :: proc() -> string {
	@(static) resolved: string
	@(static) done: bool
	if done do return resolved
	done = true
	if data, err := os.read_entire_file(DOCS_USER_TOOLS, context.temp_allocator); err == nil {
		if t := strings.trim_space(_json_string_field(string(data), "source_url")); t != "" {
			resolved = strings.clone(t)
			return resolved
		}
	}
	// Site-absolute, which relativeURLs rewrites per page.
	resolved = "/source.html?file={file}&line={line}" if docs_serving else "file://{file}"
	return resolved
}

// docs_source_href fills a docs_source_url template for a repo-relative
// path. {file} is the relative path for GitHub and the absolute path for any
// other template, since an editor URL needs the absolute one.
// This tool imports nothing from the moonhug collection, so this is the
// same rule as gen_core.SourceHref: {file} is the real path, the packages
// link resolved, repo-relative for GitHub and absolute for an editor URL.
docs_source_href :: proc(rel_path: string, line: int) -> string {
	template := docs_source_url()
	file := docs_source_real_path(rel_path)
	if docs_source_wants_absolute(template) {
		cwd, _ := os.get_working_directory(context.temp_allocator)
		file = fmt.tprintf("%s/%s", cwd, file)
	}
	href, _ := strings.replace_all(template, "{file}", file, context.temp_allocator)
	href, _ = strings.replace_all(href, "{line}", fmt.tprintf("%d", line), context.temp_allocator)
	return href
}

// An editor's URL scheme (zed://, vscode://, file://) wants the absolute
// path, a web URL (GitHub) and the site's own pages the repo-relative one.
docs_source_wants_absolute :: proc(template: string) -> bool {
	return strings.contains(template, "://") && !strings.has_prefix(template, "https://") && !strings.has_prefix(template, "http://")
}

// A plugin's moonhug/packages/<name> link replaced by the folder it points
// to: a link is a file on GitHub, not a folder. Temp-allocated.
docs_source_real_path :: proc(rel_path: string) -> string {
	PACKAGES :: "moonhug/packages/"
	context.allocator = context.temp_allocator // filepath.dir and clean take no allocator
	path := rel_path
	// A sample is a link to a folder inside another plugin's link
	// (timeline_sample -> animation/samples/timeline_sample), so links are
	// followed until the path leaves moonhug/packages. The bound stops a cycle.
	for _ in 0 ..< 8 {
		if !strings.has_prefix(path, PACKAGES) do break
		rest := path[len(PACKAGES):]
		slash := strings.index_byte(rest, '/')
		if slash <= 0 do break
		link := path[:len(PACKAGES) + slash]
		target, err := os.read_link(link, context.temp_allocator)
		if err != nil do break
		real, _ := filepath.join({filepath.dir(link), target})
		path, _ = filepath.clean(strings.concatenate({real, rest[slash:]}))
	}
	return path
}

// Removes integrity="…" and crossorigin="…" from every built page. Browsers
// check subresource integrity through CORS, and a file:// page has no origin
// to pass it, so a stylesheet or script carrying the attribute is refused
// and the site opens unstyled. The attributes protect against a tampered
// CDN, which a local file read does not have. Theme-independent, so a theme
// change does not reopen this.
docs_strip_integrity :: proc() -> bool {
	return _strip_in_dir("builds/docs")
}

@(private = "file")
_strip_in_dir :: proc(dir: string) -> bool {
	handle, oerr := os.open(dir)
	if oerr != nil do return true
	defer os.close(handle)
	entries, rerr := os.read_dir(handle, -1, context.temp_allocator)
	if rerr != nil do return true
	for e in entries {
		path := fmt.tprintf("%s/%s", dir, e.name)
		if e.type == .Directory {
			if !_strip_in_dir(path) do return false
			continue
		}
		if !strings.has_suffix(e.name, ".html") do continue
		// Every page is read, copied and written: freed per page, or the
		// site's whole size stays in the temp allocator until the run ends.
		runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
		data, derr := os.read_entire_file(path, context.temp_allocator)
		if derr != nil do continue
		out, changed := _strip_tags(string(data))
		if !changed do continue
		if err := os.write_entire_file(path, transmute([]byte)out); err != nil {
			fmt.eprintfln("mh: cannot rewrite %s: %v", path, err)
			return false
		}
	}
	return true
}

// `html` with both attributes dropped from its `<script>` and `<link>`
// tags, the only tags that take them. It jumps from `<` to `<`, so the
// attribute search runs on those tags alone and not on the whole page,
// which is mostly the sidebar's tree.
@(private = "file")
_strip_tags :: proc(html: string) -> (out: string, changed: bool) {
	b := strings.builder_make(context.temp_allocator)
	copied := 0
	at := 0
	for {
		i := strings.index_byte(html[at:], '<')
		if i < 0 do break
		start := at + i
		tag := html[start:]
		at = start + 1
		if !strings.has_prefix(tag, "<script") && !strings.has_prefix(tag, "<link") do continue
		end := strings.index_byte(tag, '>')
		if end < 0 do break
		t := tag[:end + 1]
		stripped := _strip_attr(_strip_attr(t, ` integrity="`), ` crossorigin="`)
		at = start + end + 1
		if len(stripped) == len(t) do continue
		strings.write_string(&b, html[copied:start])
		strings.write_string(&b, stripped)
		copied = at
		changed = true
	}
	if !changed do return html, false
	strings.write_string(&b, html[copied:])
	return strings.to_string(b), true
}

// Drops every ` name="value"` occurrence of one attribute.
@(private = "file")
_strip_attr :: proc(html: string, prefix: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	rest := html
	for {
		i := strings.index(rest, prefix)
		if i < 0 {
			strings.write_string(&b, rest)
			break
		}
		strings.write_string(&b, rest[:i])
		after := rest[i + len(prefix):]
		q := strings.index_byte(after, '"')
		if q < 0 {
			strings.write_string(&b, rest[i:])
			break
		}
		rest = after[q + 1:]
	}
	return strings.to_string(b)
}

// Every content mount, in one file: the hand-written tree, the landing pages,
// and one entry per plugins/<name>/docs folder in name order so the file is
// identical between runs. ALL of them live here because a later config file
// replaces an earlier file's [[module.mounts]] array rather than adding to it,
// so a split list would silently drop whichever half came first.
docs_write_plugin_mounts :: proc() -> bool {
	_home_written = make(map[string]bool, context.temp_allocator)
	handle, oerr := os.open("plugins")
	if oerr != nil {
		fmt.eprintfln("mh: cannot open plugins/: %v", oerr)
		return false
	}
	defer os.close(handle)
	entries, rerr := os.read_dir(handle, -1, context.temp_allocator)
	if rerr != nil {
		fmt.eprintfln("mh: cannot read plugins/: %v", rerr)
		return false
	}
	names := make([dynamic]string, context.temp_allocator)
	for e in entries {
		if e.type != .Directory do continue
		if os.is_dir(fmt.tprintf("plugins/%s/docs", e.name)) do append(&names, e.name)
	}
	slice.cold_sort(names[:])

	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "# Written by `mh docs`. Not committed, not edited.\n")
	// The source link template, for the layout's "open this page's file"
	// link (custom/content-begin.html).
	strings.write_string(&b, "ignoreFiles = [")
	for re in DOCS_SOURCE_IGNORE do fmt.sbprintf(&b, "'%s', ", re)
	strings.write_string(&b, "]\n")
	fmt.sbprintf(&b, "[params]\nsource_url = '%s'\n", docs_source_url())
	// Every hand-written page is mounted on its own, where its front matter
	// puts it (docs_page_mounts). The generated reference is one folder.
	strings.write_string(&b, "[[module.mounts]]\nsource = 'docs/reference'\ntarget = 'content/reference'\n")
	groups, gok := docs_page_mounts(&b, names[:])
	if !gok do return false
	strings.write_string(&b, "[[module.mounts]]\nsource = 'builds/docs-home'\ntarget = 'content'\n")
	// The README's images, at the path the README uses, so the home page
	// shows them without the README changing.
	strings.write_string(&b, "[[module.mounts]]\nsource = 'readme_files'\ntarget = 'static/readme_files'\n")
	// The repo path -> site path table the link hook reads (site.Data.pages).
	strings.write_string(&b, "[[module.mounts]]\nsource = 'builds/docs-data'\ntarget = 'data'\n")
	// The raw source files the viewer fetches, served only: a static mount
	// in a disk build would copy them into the output.
	if docs_serving {
		for root in DOCS_SOURCE_ROOTS {
			if !os.is_dir(root) do continue
			// The folders match too, or the walk prunes them before any file.
			fmt.sbprintf(&b, "[[module.mounts]]\nsource = '%s'\ntarget = 'static/source/%s'\nfiles = ['**/', '**.odin', '**.md']\n", root, root)
		}
	}
	if !docs_write_home(names[:]) do return false
	if !docs_write_viewer() do return false
	if !docs_write_group_indexes(groups) do return false
	if !docs_write_extended_by(names[:]) do return false
	_home_prune(DOCS_HOME_DIR)
	os.make_directory("builds")
	// Unchanged content is not rewritten: the served site watches this file
	// as config, and a write would reload the whole site.
	if old, rerr := os.read_entire_file(DOCS_MOUNTS, context.temp_allocator); rerr == nil && string(old) == strings.to_string(b) do return true
	if err := os.write_entire_file(DOCS_MOUNTS, transmute([]byte)strings.to_string(b)); err != nil {
		fmt.eprintfln("mh: cannot write %s: %v", DOCS_MOUNTS, err)
		return false
	}
	return true
}

// The README is the home page. It is copied rather than mounted directly so
// it can carry frontmatter: an empty title, because the README has its own
// heading and the theme prints the title as one. Its links are repo paths
// like every page's, which the site's link hook translates
// (tools/docs/layouts/_markup/render-link.html).
docs_write_home :: proc(plugins: []string) -> bool {
	data, rerr := os.read_entire_file("README.md", context.temp_allocator)
	if rerr != nil {
		fmt.eprintfln("mh: cannot read README.md: %v", rerr)
		return false
	}
	body := string(data)
	// LICENSE is a repo file with no page, so the README's link to it would be
	// dead on the site. The site gets a License page (written below), and the
	// site's copy of the README links there. GitHub keeps the plain link.
	body, _ = strings.replace_all(body, "](LICENSE)", "](docs/general/legal/License.md)", context.temp_allocator)
	page := strings.concatenate({"---\ntitle: \"\"\ntype: \"docs\"\n---\n\n", body}, context.temp_allocator)
	if err := docs_home_write(DOCS_HOME_DIR + "/_index.md", transmute([]byte)page); err != nil {
		fmt.eprintfln("mh: cannot write %s/_index.md: %v", DOCS_HOME_DIR, err)
		return false
	}
	// The License page the README's link points at, under General beside the
	// third-party notices.
	license, lerr := os.read_entire_file("LICENSE", context.temp_allocator)
	if lerr != nil {
		fmt.eprintfln("mh: cannot read LICENSE: %v", lerr)
		return false
	}
	os.make_directory_all(fmt.tprintf("%s/general/legal", DOCS_HOME_DIR))
	lp := strings.concatenate({"---\ntitle: \"License\"\ndescription: \"The license MoonHug is distributed under\"\nweight: 1004\ntags: [\"contributing\"]\n---\n\n", string(license)}, context.temp_allocator)
	if err := docs_home_write(fmt.tprintf("%s/general/legal/License.md", DOCS_HOME_DIR), transmute([]byte)lp); err != nil {
		fmt.eprintfln("mh: cannot write the License page: %v", err)
		return false
	}
	// The Plugins section index. The repo has no plugins/docs folder to hold
	// one, the section exists only on the site, so it is written here.
	os.make_directory(fmt.tprintf("%s/plugins", DOCS_HOME_DIR))
	sec := "---\ntitle: \"Plugins\"\ndescription: \"Documentation that ships with each plugin\"\nweight: 30\n---\n\nEach plugin keeps its pages in its own `docs/` folder and they are collected here at build time. The plugins model itself is described in [Plugins](/docs/core/Plugins.md), and how this site is put together in [Documentation](/docs/general/Documentation.md).\n"
	if err := docs_home_write(fmt.tprintf("%s/plugins/_index.md", DOCS_HOME_DIR), transmute([]byte)sec); err != nil {
		fmt.eprintfln("mh: cannot write plugins/_index.md: %v", err)
		return false
	}
	// A landing page per plugin, so the sidebar has a titled, clickable
	// section. The description comes from the manifest when it has one.
	for n in plugins {
		// A plugin that writes its own section page places its pages itself
		// (the engine's sit at /engine), so it gets no entry under Plugins.
		if os.exists(fmt.tprintf("plugins/%s/docs/_index.md", n)) do continue
		desc := fmt.tprintf("Pages of the %s plugin", n)
		if m, merr := os.read_entire_file(fmt.tprintf("plugins/%s/mh_plugin.json", n), context.temp_allocator); merr == nil {
			if d := _json_string_field(string(m), "description"); d != "" do desc = d
		}
		dir := fmt.tprintf("%s/plugins/%s", DOCS_HOME_DIR, n)
		os.make_directory(dir)
		ip := fmt.tprintf("---\ntitle: \"%s\"\ndescription: \"%s\"\n---\n", n, desc)
		if err := docs_home_write(fmt.tprintf("%s/_index.md", dir), transmute([]byte)ip); err != nil {
			fmt.eprintfln("mh: cannot write %s/_index.md: %v", dir, err)
			return false
		}
	}
	return true
}


// The string value of one top-level field in a small flat JSON object, "" when
// absent or empty. Enough for the manifest and the External Tools user setting,
// which this tool does not otherwise parse.
@(private = "file")
_json_string_field :: proc(json: string, field: string) -> string {
	key := fmt.tprintf("\"%s\"", field)
	i := strings.index(json, key)
	if i < 0 do return ""
	rest := json[i + len(key):]
	c := strings.index_byte(rest, ':')
	if c < 0 do return ""
	rest = strings.trim_left_space(rest[c + 1:])
	if len(rest) == 0 || rest[0] != '"' do return ""
	rest = rest[1:]
	e := strings.index_byte(rest, '"')
	if e < 0 do return ""
	return rest[:e]
}


// The source viewer page, /source.html?file=<repo path>&line=<n>: fetches the
// file from the raw mount and shows it with line numbers, a small Odin
// tokenizer coloring it with the site's syntax classes, scrolled to the
// line. It works served (the mount exists and fetch is allowed) and explains
// itself otherwise. The page is markdown: each HTML block starts after a
// blank line and holds none inside, or the renderer turns its tail into
// paragraphs. The script block ends at the first line that contains a
// closing pre, style or textarea tag, so the script writes "<\/pre>".
docs_write_viewer :: proc() -> bool {
	path := fmt.tprintf("%s/source.md", DOCS_HOME_DIR)
	if err := docs_home_write(path, transmute([]byte)string(DOCS_VIEWER_PAGE)); err != nil {
		fmt.eprintfln("mh: cannot write %s: %v", path, err)
		return false
	}
	return true
}

DOCS_VIEWER_PAGE :: `---
title: "Source"
sidebar:
  exclude: true
excludeSearch: true
---

<style>
  .mh-src { font-size: 0.85rem; line-height: 1.45; }
  .mh-src .mh-path { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; margin-bottom: 0.75rem; opacity: 0.8; }
  .mh-src pre { padding: 0.5rem 0; overflow-x: auto; }
  .mh-src pre code { display: block; width: max-content; min-width: 100%; }
  .mh-src .line { padding: 0 0.75rem; }
  .mh-src .line:target, .mh-src .line.hl { background: rgba(255, 200, 0, 0.18); outline: 1px solid rgba(255, 200, 0, 0.5); }
  .mh-src .ln { display: inline-block; width: 4ch; margin-right: 1.5ch; text-align: right; opacity: 0.4; user-select: none; }
  .mh-src .ln a { color: inherit; text-decoration: none; }
  .mh-src .msg { padding: 1rem; border: 1px solid rgba(128,128,128,0.4); border-radius: 6px; }
</style>

<div class="mh-src">
  <div class="mh-path" id="mh-path"></div>
  <div id="mh-body"><div class="msg">Loading…</div></div>
</div>

<script>
(function () {
  var params = new URLSearchParams(location.search);
  var file = params.get("file") || "";
  var line = parseInt(params.get("line") || "0", 10);
  var pathEl = document.getElementById("mh-path");
  var bodyEl = document.getElementById("mh-body");
  pathEl.textContent = file;
  document.title = (file.split("/").pop() || "Source") + " – MoonHug";
  if (!file) { bodyEl.innerHTML = '<div class="msg">No file given.</div>'; return; }
  var KEYWORDS = new Set(("package import foreign proc struct union enum bit_set bit_field map dynamic matrix if else when for in not_in do switch case break continue fallthrough return defer using where or_else or_return or_break or_continue cast transmute auto_cast distinct context typeid asm").split(" "));
  var CONSTANTS = new Set(["nil", "true", "false", "---"]);
  var TYPES = new Set(("int uint uintptr i8 i16 i32 i64 i128 u8 u16 u32 u64 u128 f16 f32 f64 bool b8 b16 b32 b64 string cstring rune rawptr any byte complex64 complex128 quaternion128 quaternion256 i16le i32le i64le u16le u32le u64le i16be i32be i64be u16be u32be u64be").split(" "));
  function esc(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"); }
  // A token that spans lines (a block comment, a raw string) is closed and
  // reopened at each newline, so every line holds whole spans.
  function span(cls, text) {
    if (!cls) return esc(text);
    return text.split("\n").map(function (p) { return '<span class="' + cls + '">' + esc(p) + "</span>"; }).join("\n");
  }
  // Tokens to Chroma classes, so the site's syntax theme colors them in
  // light and dark: c comment, s string, m number, k keyword, kt type,
  // kc constant, nd attribute, cp directive, nf declared or called name.
  function highlight(src) {
    var out = [], i = 0, n = src.length;
    var ident = /[A-Za-z_][A-Za-z0-9_]*/y;
    var number = /0[xXbBoOdDzZ][0-9A-Fa-f_]+|\d[\d_]*(\.\d[\d_]*)?([eE][+-]?\d+)?[ij]?/y;
    while (i < n) {
      var c = src[i], d = src[i + 1];
      if (c === "/" && d === "/") {
        var e = src.indexOf("\n", i); if (e < 0) e = n;
        out.push(span("c", src.slice(i, e))); i = e; continue;
      }
      if (c === "/" && d === "*") {
        var depth = 0, j = i;
        do {
          if (src.startsWith("/*", j)) { depth++; j += 2; }
          else if (src.startsWith("*/", j)) { depth--; j += 2; }
          else j++;
        } while (depth > 0 && j < n);
        out.push(span("c", src.slice(i, j))); i = j; continue;
      }
      if (c === '"' || c === "'" || c === "` + "`" + `") {
        var j = i + 1;
        while (j < n && src[j] !== c) { if (c !== "` + "`" + `" && src[j] === "\\") j++; if (src[j] === "\n" && c !== "` + "`" + `") break; j++; }
        j = Math.min(j + 1, n);
        out.push(span("s", src.slice(i, j))); i = j; continue;
      }
      if (c === "@") {
        var j = i + 1;
        // The arguments of @(...) are tokenized as code, so their strings and
        // numbers keep their own colors.
        if (src[j] === "(") j++;
        else { ident.lastIndex = j; var m = ident.exec(src); if (m) j = ident.lastIndex; }
        out.push(span("nd", src.slice(i, j))); i = j; continue;
      }
      if (c === "#") {
        ident.lastIndex = i + 1; var m = ident.exec(src);
        var j = m ? ident.lastIndex : i + 1;
        out.push(span("cp", src.slice(i, j))); i = j; continue;
      }
      if (/[0-9]/.test(c)) {
        number.lastIndex = i; var m = number.exec(src);
        if (m) { out.push(span("m", m[0])); i = number.lastIndex; continue; }
      }
      if (/[A-Za-z_]/.test(c)) {
        ident.lastIndex = i; var m = ident.exec(src); var w = m[0]; var j = ident.lastIndex;
        var cls = "";
        if (KEYWORDS.has(w)) cls = "k";
        else if (CONSTANTS.has(w)) cls = "kc";
        else if (TYPES.has(w)) cls = "kt";
        else {
          var rest = src.slice(j, j + 4);
          if (/^\s*::/.test(rest) || src[j] === "(") cls = "nf";
        }
        out.push(span(cls, w)); i = j; continue;
      }
      if (c === "-" && src.startsWith("---", i)) { out.push(span("kc", "---")); i += 3; continue; }
      out.push(esc(c)); i++;
    }
    return out.join("");
  }
  fetch("source/" + file).then(function (r) {
    if (!r.ok) throw new Error(r.status + " " + r.statusText);
    return r.text();
  }).then(function (text) {
    var lines = (file.endsWith(".odin") ? highlight(text) : esc(text)).split("\n");
    if (lines.length && lines[lines.length - 1] === "") lines.pop();
    // The markup Chroma writes: the theme makes each line a flex row, so
    // the code sits in its own .cl item, where the newline and the
    // indentation survive and tab stops start at the code, not the number.
    var html = lines.map(function (code, idx) {
      var no = idx + 1;
      return '<span class="line' + (no === line ? " hl" : "") + '" id="L-' + no + '"><span class="ln"><a href="#L-' + no + '">' + no + '</a></span><span class="cl">' + code + "\n</span></span>";
    }).join("");
    bodyEl.innerHTML = '<div class="highlight"><pre class="chroma"><code>' + html + "</code><\/pre></div>";
    var target = document.getElementById("L-" + line);
    if (target) target.scrollIntoView({ block: "center" });
  }).catch(function (err) {
    bodyEl.innerHTML = '<div class="msg">Cannot read <code>' + esc(file) + "</code> (" + esc(String(err.message || err)) + "). The viewer reads files over http: run <code>make docs OPEN=1</code>, or set <code>source_url</code> in Settings &gt; External Tools to open files in your editor.</div>";
  });
})();
</script>
`

// Where a page sits on the site is the page's own say: a `path:` line in its
// front matter, a site folder ("general/architecture") or a full site path
// ending in .md ("general/Documentation.md"). A page without one keeps its
// folder's place: docs/<section>/X.md is /<section>/X, plugins/<name>/docs/X.md
// is /plugins/<name>/X. One mount per page, so no file moves when a page
// changes place, and builds/docs-data/pages.json maps every repo path to
// its site path for the link hook, since links are written as repo paths.
// Returns the site folders pages were placed in that got no `_index.md` of
// their own, for docs_write_group_indexes.
docs_page_mounts :: proc(b: ^strings.Builder, plugins: []string) -> (groups: []string, ok: bool) {
	pages := strings.builder_make(context.temp_allocator)
	strings.write_string(&pages, "{\n")
	first := true
	// Site folder -> whether a page mounted its _index.md there.
	dirs := make(map[string]bool, context.temp_allocator)
	// Each page is copied into the home folder at its site path, not mounted:
	// the served site watches that folder, so an edit, copied over by the docs
	// watcher, re-renders that page alone. A single-file mount is not watched,
	// and only a full config reload would re-read it. The copy names its repo
	// file in `mh_source`, which the link hook and the source link read
	// instead of the copy's own path.
	add :: proc(b, pages: ^strings.Builder, first: ^bool, dirs: ^map[string]bool, repo_path, default_dir: string) -> bool {
		data, rerr := os.read_entire_file(repo_path, context.temp_allocator)
		if rerr != nil {
			fmt.eprintfln("mh: cannot read %s", repo_path)
			return false
		}
		page := string(data)
		name := filepath.base(repo_path)
		target := fmt.tprintf("%s/%s", default_dir, name)
		if p := _front_matter_value(page, "path"); p != "" {
			target = p if strings.has_suffix(p, ".md") else fmt.tprintf("%s/%s", strings.trim_suffix(p, "/"), name)
		}
		if err := docs_home_write(fmt.tprintf("%s/%s", DOCS_HOME_DIR, target), transmute([]byte)_with_source(page, repo_path)); err != nil {
			fmt.eprintfln("mh: cannot copy %s: %v", repo_path, err)
			return false
		}
		{
			context.allocator = context.temp_allocator
			dir := filepath.dir(target)
			has_index := dirs[dir] || filepath.base(target) == "_index.md"
			dirs[dir] = has_index
			// A folder holding only folders, such as extends/ and
			// extends/sequencer/ of a plugin, is a group of the sidebar too.
			for up := filepath.dir(dir); strings.count(up, "/") >= 2 && strings.has_prefix(up, "plugins/"); up = filepath.dir(up) {
				if up not_in dirs do dirs[up] = false
			}
		}
		if !first^ do strings.write_string(pages, ",\n")
		first^ = false
		fmt.sbprintf(pages, "\t%q: %q", repo_path, strings.trim_suffix(target, ".md"))
		return true
	}
	walk :: proc(b, pages: ^strings.Builder, first: ^bool, dirs: ^map[string]bool, dir, default_dir: string) -> bool {
		handle, oerr := os.open(dir)
		if oerr != nil do return true
		defer os.close(handle)
		entries, rerr := os.read_dir(handle, -1, context.temp_allocator)
		if rerr != nil do return true
		slice.cold_sort_by(entries, proc(a, c: os.File_Info) -> bool { return a.name < c.name })
		for e in entries {
			if e.type == .Directory {
				if !walk(b, pages, first, dirs, fmt.tprintf("%s/%s", dir, e.name), fmt.tprintf("%s/%s", default_dir, e.name)) do return false
				continue
			}
			if !strings.has_suffix(e.name, ".md") do continue
			if !add(b, pages, first, dirs, fmt.tprintf("%s/%s", dir, e.name), default_dir) do return false
		}
		return true
	}
	// docs/<section>, the generated reference excluded.
	if handle, oerr := os.open("docs"); oerr == nil {
		defer os.close(handle)
		entries, _ := os.read_dir(handle, -1, context.temp_allocator)
		slice.cold_sort_by(entries, proc(a, c: os.File_Info) -> bool { return a.name < c.name })
		for e in entries {
			if e.type != .Directory || e.name == "reference" do continue
			if !walk(b, &pages, &first, &dirs, fmt.tprintf("docs/%s", e.name), e.name) do return {}, false
		}
	}
	for n in plugins {
		if !walk(b, &pages, &first, &dirs, fmt.tprintf("plugins/%s/docs", n), fmt.tprintf("plugins/%s", n)) do return {}, false
	}
	strings.write_string(&pages, "\n}\n")
	os.make_directory_all("builds/docs-data")
	if err := docs_write_if_changed("builds/docs-data/pages.json", transmute([]byte)strings.to_string(pages)); err != nil {
		fmt.eprintfln("mh: cannot write builds/docs-data/pages.json: %v", err)
		return {}, false
	}
	missing := make([dynamic]string, context.temp_allocator)
	for dir, has_index in dirs {
		// The sections themselves and a plugin's folder have index pages of
		// their own (the section files, docs_write_home). A plugin's section
		// folders do not: they get the standard groups below.
		if has_index || strings.count(dir, "/") == 0 do continue
		if strings.has_prefix(dir, "plugins/") && strings.count(dir, "/") == 1 do continue
		append(&missing, dir)
	}
	slice.cold_sort(missing[:])
	return missing[:], true
}

// The sections a plugin's docs folder is split into, in the order the sidebar
// shows them under every plugin (docs/general/Documentation.md, "Plugin
// pages"). A plugin has only the sections it needs. A folder of another name
// still builds, after these, with a warning.
PLUGIN_DOC_SECTIONS :: [?]struct {
	dir:   string,
	title: string,
}{
	{"components", "Components"},
	{"scripts", "Scripts"},
	{"assets", "Assets"},
	{"windows", "Windows"},
	{"attributes", "Attributes"},
	{"render-steps", "Render Steps"},
	{"guides", "Guides"},
	{"concepts", "Concepts"},
	{"extends", "Extends"},
}

PLUGIN_DOC_UNKNOWN_WEIGHT :: 1000

// A folder is a section of the sidebar only with an `_index.md`, so each
// group folder a page was placed in gets one, titled after the folder
// ("render-steps" is "Render Steps"). A page mounted as the folder's own
// `_index.md` replaces it. Written into the home folder, which is mounted at
// the content root after docs_write_home cleared it.
docs_write_group_indexes :: proc(groups: []string) -> bool {
	for dir in groups {
		words := strings.split(filepath.base(dir), "-", context.temp_allocator)
		for &w in words do if len(w) > 0 do w = strings.concatenate({strings.to_upper(w[:1], context.temp_allocator), w[1:]}, context.temp_allocator)
		title := strings.join(words, " ", context.temp_allocator)
		weight := 0
		// A section folder of a plugin's docs, plugins/<name>/<section>: the
		// standard title and its place in the standard order, so every plugin
		// shows the same groups in the same order.
		// The engine's pages sit in a site section of their own, /engine, so
		// its section folders are engine/<section>.
		plugin_section := strings.has_prefix(dir, "plugins/") && strings.count(dir, "/") == 2
		plugin_section ||= strings.has_prefix(dir, "engine/") && strings.count(dir, "/") == 1
		// Under a plugin's Extends group: one group per extended plugin, named
		// as the plugin, holding the standard sections in the standard order.
		// plugins/<p>/extends/<other> and plugins/<p>/extends/<other>/<section>.
		rel := _plugin_rel_dir(dir)
		parts := strings.split(rel, "/", context.temp_allocator)
		if len(parts) == 2 && parts[0] == "extends" {
			title = parts[1]
		} else if len(parts) == 3 && parts[0] == "extends" {
			plugin_section = true
		}
		if plugin_section {
			weight = PLUGIN_DOC_UNKNOWN_WEIGHT
			for sec, i in PLUGIN_DOC_SECTIONS {
				if sec.dir != filepath.base(dir) do continue
				title, weight = sec.title, (i + 1) * 10
				break
			}
			if weight == PLUGIN_DOC_UNKNOWN_WEIGHT {
				names := make([dynamic]string, context.temp_allocator)
				for sec in PLUGIN_DOC_SECTIONS do append(&names, sec.dir)
				fmt.eprintfln("mh: warning: %s/docs/%s is not a standard plugin docs section (%s), it sorts after them", filepath.dir(dir), filepath.base(dir), strings.join(names[:], ", ", context.temp_allocator))
			}
		}
		out_dir := fmt.tprintf("%s/%s", DOCS_HOME_DIR, dir)
		os.make_directory_all(out_dir)
		page := weight != 0 ? fmt.tprintf("---\ntitle: \"%s\"\nweight: %d\n---\n", title, weight) : fmt.tprintf("---\ntitle: \"%s\"\n---\n", title)
		if err := docs_home_write(fmt.tprintf("%s/_index.md", out_dir), transmute([]byte)page); err != nil {
			fmt.eprintfln("mh: cannot write %s/_index.md: %v", out_dir, err)
			return false
		}
	}
	return true
}

// A site folder's path below its plugin's own folder: "extends/sequencer"
// for plugins/audio/extends/sequencer, "" for a folder outside a plugin.
@(private = "file")
_plugin_rel_dir :: proc(dir: string) -> string {
	if strings.has_prefix(dir, "plugins/") {
		rest := dir[len("plugins/"):]
		i := strings.index_byte(rest, '/')
		return rest[i + 1:] if i >= 0 else ""
	}
	if strings.has_prefix(dir, "engine/") do return dir[len("engine/"):]
	return ""
}

// The "Extended by" page of every plugin another plugin extends: the plugins
// with a docs/extends/<name> folder, each with links to the pages in it. So
// the page always lists what is installed and needs no editing by hand. It
// sits beside the plugin's own pages, after its groups and before the
// roadmap.
docs_write_extended_by :: proc(plugins: []string) -> bool {
	for n in plugins {
		b := strings.builder_make(context.temp_allocator)
		for m in plugins {
			if m == n do continue
			dir := fmt.tprintf("plugins/%s/docs/extends/%s", m, n)
			if !os.is_dir(dir) do continue
			pages := make([dynamic]string, context.temp_allocator)
			_collect_md(dir, &pages)
			slice.cold_sort(pages[:])
			fmt.sbprintf(&b, "\n## %s\n\n", m)
			for page in pages {
				title := filepath.stem(page)
				if data, rerr := os.read_entire_file(page, context.temp_allocator); rerr == nil {
					if t := _front_matter_value(string(data), "title"); t != "" do title = t
				}
				fmt.sbprintf(&b, "- [%s](/%s)\n", title, page)
			}
		}
		if strings.builder_len(b) == 0 do continue
		// Beside the plugin's landing page: its own path for a plugin that
		// places its pages itself (the engine), plugins/<name> otherwise.
		site_dir := fmt.tprintf("plugins/%s", n)
		if data, rerr := os.read_entire_file(fmt.tprintf("plugins/%s/docs/_index.md", n), context.temp_allocator); rerr == nil {
			if p := _front_matter_value(string(data), "path"); p != "" {
				site_dir = filepath.dir(p) if strings.has_suffix(p, ".md") else strings.trim_suffix(p, "/")
			}
		}
		page := fmt.tprintf("---\ntitle: \"Extended by\"\ndescription: \"The plugins that extend %s, and what each adds\"\nweight: 850\n---\n\nThese plugins extend %s from an integration subpackage. Each documents what it adds in its own Extends group.\n%s", n, n, strings.to_string(b))
		if err := docs_home_write(fmt.tprintf("%s/%s/ExtendedBy.md", DOCS_HOME_DIR, site_dir), transmute([]byte)page); err != nil {
			fmt.eprintfln("mh: cannot write the Extended by page of %s: %v", n, err)
			return false
		}
	}
	return true
}

// Every .md file under `dir`, recursively.
@(private = "file")
_collect_md :: proc(dir: string, out: ^[dynamic]string) {
	handle, oerr := os.open(dir)
	if oerr != nil do return
	defer os.close(handle)
	entries, _ := os.read_dir(handle, -1, context.temp_allocator)
	for e in entries {
		path := fmt.tprintf("%s/%s", dir, e.name)
		if e.type == .Directory {
			_collect_md(path, out)
		} else if strings.has_suffix(e.name, ".md") {
			append(out, path)
		}
	}
}

// The value of a `key:` line in a page's front matter, quotes stripped, ""
// when the page has none.
_front_matter_value :: proc(text, key: string) -> string {
	if !strings.has_prefix(text, "---") do return ""
	rest := text[3:]
	end := strings.index(rest, "\n---")
	if end < 0 do return ""
	for line in strings.split_lines(rest[:end], context.temp_allocator) {
		if !strings.has_prefix(line, key) do continue
		after := line[len(key):]
		if !strings.has_prefix(after, ":") do continue
		return strings.trim(strings.trim_space(after[1:]), "\"'")
	}
	return ""
}
