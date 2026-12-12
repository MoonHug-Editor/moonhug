---
title: "Documentation"
description: "How the documentation site is assembled from the repo's markdown, generated reference pages and the README"
weight: 4
tags: ["build", "contributing", "prebuild"]
path: general
---

`mh docs` (or `make docs`) builds the site into `builds/docs`, clearing that folder first. Double-click `builds/docs/index.html` to read it from the file system. `mh docs --open` (or `make docs OPEN=1`, since make cannot pass `--open` through) serves the site with `hugo server` on port 7272 instead, rendering to memory, so it neither builds nor writes `builds/docs` (`DOCS_PORT` in `tools/mh/docs.odin`), and opens the browser, which is the mode where search works. While it serves, a saved or reverted `.md` shows by itself about a second later. Every page is a copy mh writes into `builds/docs-home` at its site path, carrying its repo file in `mh_source` for the link hook and the source link, because the server watches that folder and not a page mounted as a single file. mh checks the docs' `.md` files once a second and rewrites the copies that changed, so the server re-renders only that page and its livereload reloads it. No prebuild runs. The reference pages come from the code: the page's Rebuild button regenerates them, and reloads the page when the new build is served.

## What is here

- `hugo.toml` is the site config. Every path in it is relative to the repo root, because `mh docs` runs Hugo with `--source .`.
- `themes/hextra` is the theme, a git submodule. A fresh clone needs `git submodule update --init`.
- `layouts/_markup/render-link.html` is the theme's link hook with one addition: it translates repo paths into site paths, see Links below.
- `layouts/_partials/custom/head-end.html` fills one of the theme's empty hook partials: it lifts the article column's fixed 72rem cap, so with `params.page.width = 'full'` in the config every page uses the whole window. No theme file is copied.
- `layouts/_markup/render-image.html` is the theme's image hook with one rule added. A doc's picture is a file in `readme_files/`, written as a repo path so it shows on GitHub too: `../../readme_files/x.png` from `docs/general`. The site serves that folder at its root, and the hook drops the leading `../`. Pictures under `docs/` and the plugins are not on the site.
- `layouts/_partials/components/pager.html` is the theme's previous and next links, following the sidebar's order across sections, where the theme stops at a section's end: `layouts/_partials/custom/sidebar-order.html` lists the pages the way the sidebar shows them. A page's place in both is its `weight` front matter, lower first, as everywhere in Hugo. The order is cached once per root.
- `layouts/_partials/sidebar.html` is the theme's sidebar with its page tree, 6 levels deep where the theme stops at 4, written once for the whole site: `layouts/_partials/custom/sidebar-tree.html` is the tree with no current page, and `custom/sidebar-tree-script.html` writes it into `js/mh-sidebar-<content hash>.js`, which every page loads where the tree goes. The script inserts the tree while the page parses and puts the site root, found from its own `src`, before every `/` link, since the site makes links relative only inside pages. A `<script src>` loads on a `file://` page too. A second script in `sidebar.html` then marks the current page: its link gets the active classes (`custom/sidebar-classes.html`), it and its ancestors open, and the mobile tree gets the page's table of contents under it. A tree in every page, as the theme renders it, costs pages x tree entries in build time and makes each page over 1 MB.

## How the content is assembled

Each page says where it sits on the site with a `path:` line in its front matter: a site folder (`path: general/architecture`) or a full site path ending in `.md`. A page without one follows its folder: `docs/<section>/X.md` is `/<section>/X`, `plugins/<name>/docs/X.md` is `/plugins/<name>/X`. The sections are General, Editor, Engine (the engine plugin's pages, which carry `path: engine/...`), Plugins and the generated Reference, and the README is the home page. `mh docs` mounts every page on its own and writes the repo path to site path table (`builds/docs-data/pages.json`) the link hook uses, so links stay repo paths and a page moves by editing one line. A group folder is a sidebar section with a landing page: `mh docs` writes a placeholder titled after the folder, and a page with `path: <group>/_index.md` replaces it with real text and an `order` that places the group. `order` is how every page is placed among its siblings: 1 first. The navbar search box is a `[[menu.main]]` entry with `params.type = 'search'`, which is the only way the theme renders one. `mh docs` writes every Hugo mount into `builds/docs-mounts.toml`, because a later config file replaces an earlier one's mounts array rather than adding to it, so they all have to come from one place.

`mh docs` also writes `builds/docs-home/`, every page that exists only on the site: a copy of the README with frontmatter (an empty title, since the README has its own heading and the theme prints the title as one), the notices file it links, the Plugins section index, and a landing page per plugin titled from `mh_plugin.json`. Nothing hand-written lives outside `docs/` and the plugins' `docs/` folders. The README's links are repo paths like every page's, and the link hook resolves them.

## Plugin pages

A plugin's pages live in its `docs/` folder and appear under Plugins, one group per plugin. Every plugin uses the same layout, so the left pane reads the same under each:

```
plugins/<name>/docs/
  _index.md        the plugin's landing page
  components/      one page per component, components only
  scripts/         one page per important type that is not a component
  assets/          one page per asset type
  windows/         one page per editor window
  attributes/      one page per family of attributes the plugin declares
  render-steps/    one page per render step
  guides/          one page per task, steps to follow
  concepts/        how its systems work, and why they are built this way
  extends/<other>/ what it adds to another plugin, in the same sections: extends/sequencer/components/
  Roadmap.md       what comes next, open questions, known concerns, what is not planned
```

Each section answers one question:

| Section | The reader's question |
|---|---|
| Components, Scripts, Assets, Windows, Attributes, Render steps | What does this thing do |
| Guides | How do I do X |
| Concepts | How does it work, and why is it built this way |
| Extends | What does it add to another plugin, when both are installed |
| Roadmap | What is missing, undecided or out of scope |

- A plugin has only the folders it needs. `mh docs` gives each folder a group in the left pane with a standard title, in this order (`PLUGIN_DOC_SECTIONS` in `tools/mh/docs.odin`). A folder of another name builds after them, with a warning.
- Pages inside a folder are ordered by their `weight`. `Roadmap.md` has weight 900, so it sits after the groups.
- Everything except the roadmap states how things are, in present tense. Rationale goes in the concept page it explains, in a "Why" section or beside the rule it justifies.

### Landing page

Its `title` is the plugin's package name, `animation` or `sequencer`, the same name the left pane shows for a plugin without a landing page.

What the plugin adds, every page linked by section, what it needs, a quick start, its limits, how to extend it, and links to its API reference and samples.

- **What it needs** lists the plugins it requires and the optional ones, each with what it enables.
- **Extending** lists every way code extends the plugin. Attributes come first, each family linked to its page under Attributes. Then registries, providers and the procs a driver calls, each in one line with a link to the page that explains it. A plugin that declares no attributes says so.

### Settings

Settings have no section of their own, since a settings tab is usually a short table. It goes on the page of what it configures: an editor window's preferences on the window's page, a project settings tab on the concept page of the system it tunes or on the landing page. A tab too large for that gets its own page at the root of `docs/`.

### Integrations

A plugin that extends another from an integration subpackage ([Plugins](../core/Plugins.md)) documents that integration, since it imports the other plugin and knows both sides.

- Its pages go under `docs/extends/<other>/`, in the usual section folders: `extends/sequencer/components/TrackAudio.md`, `extends/tween/scripts/SpriteTweens.md`.
- The left pane shows them in an Extends group after Concepts, one sub-group per extended plugin, named as that plugin, and inside it the standard sections in the standard order.
- A page's lead says which plugin it needs.
- Its landing page lists them under an **Extends** heading in "What it adds", one line per extended plugin, and names the plugin under "What it needs".

The plugin it extends documents only its own extension points, such as how to add a track kind, and names no plugin that uses them. `mh docs` writes it an "Extended by" page, after its groups and before the roadmap: every plugin with a `docs/extends/<its name>/` folder, with links to the pages in it. The list follows what is installed and never needs editing by hand.

### Page templates

- A component page: a short lead of at most three sentences, what it does and what it needs, then Example, Properties (field, default, what it does), Behavior, In the editor, From code, Limits and See also. A page has only the sections it needs, but every component page has an Example: a typical setup as an object tree, or a short piece of code.
- Types that all plug into one component, such as the scripts and the tweens a timeline clip lists, are child pages of that component: its page becomes `components/<Component>/_index.md`, with one short page per type beside it. When several types plug into one component and none is a component, they can instead form a sub-group under `scripts/`.
- A child or scripts page shows only the important parts: a one-sentence lead naming the component it goes in, Properties and Behavior.
- An asset page: Example, Import settings, Artifact, In the editor, From code, Limits and See also.
- An attributes page covers one family of attributes, a lifecycle for instance, with an example each, and links each attribute's generated reference page, which holds its fields.

The [animation plugin](../../plugins/animation/docs/_index.md) follows this layout.

## Links

Links are relative paths in the repo, so they work on GitHub and on the site alike: `[Undo](Undo.md)` within a section, `[Concepts](../general/Concepts.md)` across sections.

A plugin page linking into `docs/` starts the path at the repo root instead, since its relative path would climb three levels: `[Undo](/docs/core/Undo.md)`. GitHub reads a leading `/` as the repository root.

On the site, `layouts/_markup/render-link.html` maps a repo path to the site path before looking the page up: `docs/<section>/` loses its `docs/` prefix, `plugins/<name>/docs/` loses its `docs/` folder, and `README.md` is the home page. A link it cannot resolve stays a `.md` link, which is how a broken one shows up.

## Reading from the file system

Two things stand between a Hugo theme and a double-clicked `index.html`:

- Subresource integrity. Themes put `integrity="…"` on their stylesheets and scripts. Browsers verify it through CORS, and a `file://` page has no origin to pass that with, so the resources are refused and the page opens unstyled. `mh docs` strips `integrity` and `crossorigin` from every built page after the build. The attributes guard against a tampered CDN, which a local file read does not have.
- Search. Every theme loads its index with `fetch()`, which browsers refuse on a `file://` page. Patching a theme's search script works but has to be redone for each theme, so it is not done. `mh docs --open` serves the site over http, where search works untouched.

## Generated pages

`docs/reference/` is generated and gitignored, and written by `mh docs` only. The prebuild checks attributes, field tags and naming conventions on every build, and writes their pages when `mh docs` runs it with `--docs`. The four parts:

- `attributes/<layer>/`, one folder per layer (`libs`, `editor`, then each plugin by name) with one page per attribute, written by `moonhug/prebuild/attributes_gen`.
- `field_tags/<layer>/`, the same layout with one page per field tag key, written by `moonhug/prebuild/field_tags_gen`.
- `naming/<layer>/`, the same layout with one page per naming convention, written by `moonhug/prebuild/naming_gen`.
- `packages/<layer>/`, the same layout with one page per package of the libs, the editor and every installed plugin, written by `mh docs` (`tools/mh/package_docs.odin`). `mh docs` writes an entry file that imports every package, runs `odin doc -doc-format` on it once, and reads the binary `.odin-doc` file Odin writes (`core:odin/doc-format`), the way pkg.odin-lang.org documents Odin's own libraries. Each page lists the package's public declarations by kind, with signatures whose types link to the declaring package's page, attributes linked to their reference pages, the doc comment and `file:line`. `_name` and `@(private)` declarations are left out. A signature longer than one line puts its parameters one per line. In a doc comment, a `name` in backticks links to the declaration when it names one of the package's own, `pkg.Name` of a documented package, or `@(attribute)`, so writing names in backticks is what makes them links. A named proc type lists every procedure with its signature, and a struct does the same for each field written as a `proc(...)`, such as the fields of a provider. A signature that takes and returns nothing gets no list. An extension point links to its attribute's page.

Every `file:line` on these pages is a link that opens the source, through the `source_url` URL template of the External Tools user setting (such as `vscode://file/{file}:{line}`), or to the site's own copy of the file under `/source` when it is empty: `mh docs` writes every `.odin` file as a highlighted page with a line anchor per line, so a local build opens the code it was built from. A GitHub template works too: `https://github.com/<owner>/<repo>/blob/main/{file}#L{line}`. The served site's raw copies under `/source` are the `.odin` and `.md` files only. Every other type under the source roots is an `ignoreFiles` pattern (`DOCS_SOURCE_IGNORE` in `tools/mh/docs.odin`), because the server syncs any changed file under a mount whatever the mount's include patterns say, and a mount negation turns that sync into an error the site shows. A saved asset of a type not on the list is served and reloads the open page. `*_generated.odin` is on it too, since every build rewrites those. So is every path under `moonhug/`, `plugins/` and `tools/mh` whose name starts with `_`, except a `.md` file: tests create and delete their temp folders under those names, and each event would rebuild the site.

## Attributes

Attributes are how code extends the engine and the editor, so each one is declared, and the declaration is what its reference page is made from. The declaration sits on the declaration that receives the attribute's registrations, in the package the attribute extends:

```odin
// Adds a widget to the editor toolbar, in its left, center or right zone.
//
// `zone` is "left", "center" or "right", and `order` sorts items inside a zone. ...
@(extension_point={attribute="toolbar", target="proc", fields="zone order"})
toolbar_add_item :: proc(zone: Toolbar_Zone, draw: proc(), order := 0, origin := "") {
```

- The doc comment is the attribute's explanation, and its first sentence is the summary on the index.
- The package the declaration sits in is the package the attribute extends. The index groups attributes by layer, Libs, Editor, then each plugin by name, and by that package inside a layer.
- `fields` lists the keys the attribute takes. A trailing `*` matches by prefix, as in `param_*`.
- `target` says what the attribute goes on (`proc`, `var`, `type`). It is documentation only.

The prebuild checks every attribute in the scanned code against these declarations and stops on an attribute that is neither Odin's nor declared, or on a field its declaration does not list. It names the closest declared attribute for a misspelled `@(menu_iten)`. The prebuild also writes every declared name to `builds/custom_attributes.txt`, and every build passes that list to the compiler as `-custom-attribute`, so the compiler reports an unknown attribute too, in code the prebuild does not scan such as run configs. Before the first prebuild there is no list, and the build ignores unknown attributes. A new attribute, from the engine or from a plugin's `gen/`, needs its `@(extension_point)` in the same change.

An attribute nothing uses is a warning. `@(reserved)` on a declaration says it is kept on purpose while nothing uses it yet, as `@(before_serialize)` is kept for plugins, and the prebuild skips the unused warning for it. It works the same on an attribute's declaration, a field tag constant and a proc of a naming convention, and never turns off an error.

## Field tags

A struct field's tag tells the inspector how to draw the field and what it accepts: `ref:"Transform"`, `ext:"mat" expand`, `decor:min(0)`. Field tags are not attributes. Each key is declared as a value, a `Field_Tag` constant in the package that reads it, and the declaration is what its reference page is made from:

```odin
// Limits an Asset_GUID field to files with the given extensions.
//
// A comma list without dots: `ext:"glb,gltf"`. ...
TAG_EXT :: Field_Tag{key = "ext", form = .Value}
```

- The doc comment is the key's explanation, and its first sentence is the summary on the index.
- `form` is how the key is written: `.Value` is `key:"text"`, `.Flag` is a bare `key` (`key:""` reads the same), `.Call` is `key:name(args)`, and only a Call key may appear several times in one tag, as `decor` does.
- The package the constant sits in decides its layer on the index: `libs`, `editor`, then each plugin by name.

The `decor` page also lists every decorator, each a `decorator_<name>` proc in `moonhug:editor/inspector`, with its parameters and its number of uses.

`Field_Tag`, `Field_Tag_Form`, the editor's own keys and the readers are in `moonhug/editor/inspector/field_tags.odin`. Code reads a key through its constant rather than a string literal:

- `tag_value(tag, TAG_EXT)` returns a Value key's text, or a Call key's first call as written (`min(0.5)`), and whether the tag carries the key.
- `tag_has(tag, TAG_EXPAND)` says whether the tag carries the key, in any spelling its form accepts.

A plugin declares its own keys the same way, in its `editor/` part, which imports `moonhug:editor/inspector`, and reads them with the same procs:

```odin
import "moonhug:editor/inspector"

// Draws the field as a layer mask, with one toggle per layer the project names.
TAG_LAYERS :: inspector.Field_Tag{key = "layers", form = .Flag}
```

Value keys come first in a tag. Odin's `reflect.struct_tag_lookup`, which `tag_value` and `core:encoding/json` both use, stops reading at the first bare word, call or line break.

The prebuild checks every struct field tag in the scanned code against the declarations and stops on:

- a key no declaration names, with the nearest declared key as a suggestion
- a key written in another form than its declaration's, as `expand:"x"` or a bare `ref`
- a Value key after a bare word, a call or a line break, where it is never read
- a Value or Flag key that appears twice in one tag
- a tag it cannot split into keys, as an unclosed quote or parenthesis
- a key declared twice, a declaration without `key`, and a `form` that is not `.Value`, `.Flag` or `.Call`

A declared key no field uses is a warning, unless its constant carries `@(reserved)`, as `TAG_PICK` does. Generated files and test packages are not checked. Without the check a misspelled `exapnd` compiles and silently does nothing, so a new key needs its `Field_Tag` constant in the same change.

## Naming

Some procs are called because of their name. `type_cleanup_Camera` runs because type_guid_gen looks for `type_cleanup_<T>` in the file of every `@(typ_guid)` type, `decorator_min` because a field says `decor:min(...)`, `apply_Value_Command` because the undo command dispatch calls it. Naming conventions are neither attributes nor field tags. Each belongs to the generator that resolves it, which declares it at `@(init)` and records its subjects in its provide step:

```odin
gen_facts.register_naming({
	key     = "clip_tween",
	title   = "Clip tween procs",
	subject = "a type embedding `base: Clip_Tween`",
	layer   = "sequencer",
	owner   = "tween_gen",
	scope   = .Subject_File,
	procs   = {
		{prefix = "evaluate_", signature = "proc(v: ^T, t: f32, ctx: ^core.Tween_Ctx)", summary = "Poses the target at clip-normalized time t."},
	},
	doc     = "...",
})

// In provide, for every variant found:
gen_facts.naming_subject("clip_tween", decl.name, decl.file_path, where_)
```

- `procs` lists the names the convention resolves, `<prefix><Subject>`, with their signature and whether every subject must have one.
- `scope` is where the owner looks: `.Subject_File` (the file that declares the subject), `.Package` (one package, `package_path`) or `.Any`.
- `unclaimed` decides what a proc with the prefix and no subject behind it is: `.Near_Miss` (the default, an error only when it is a typo of a subject), `.Warn` or `.Error` for a convention that owns its prefix, as `decorator_` and `mcp_tool_` do.
- `layer` places the convention on the index: `libs`, `editor`, or the plugin whose `gen/` declares it.

The types and the registry are in `moonhug/prebuild/gen_facts/naming.odin`. The prebuild stops on:

- a proc that names a subject but is not where the owner looks, so it is never called: `type_on_validate_Camera` in another file than `Camera`
- a proc that is a near miss of a subject, with the subject as a suggestion: `type_cleanup_Camra`
- for a convention with `unclaimed = .Error`, a proc with its prefix that is not one of its subjects: `mcp_tool_probe` without `@(mcp_tool)`

With `unclaimed = .Warn` such a proc is a warning instead, as an unused decorator is, unless the proc carries `@(reserved)`. Missing required procs are the owner's error, since the owner knows what it cannot generate without them. A generator that finds code by name declares its convention in the same change.
