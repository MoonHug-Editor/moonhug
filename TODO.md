# TODO

- [ ] sprite atlas (batching): a .spriteatlas asset packs slices from many textures into one atlas artifact, sprite_quad redirects texture + uvs through the atlas mapping — renderers and scenes untouched. PPtr sprite references are the mapping key

- [ ] spline package: a path through space, the spatial counterpart to the engine's scalar `Curve`
  - a Spline component holding control points, edited in the Scene window through the handles layer
  - sampling by parameter and by arc length
  - consumers decide what a path means: move a transform along it, aim a camera, place objects at intervals
  - first consumer: a sequencer track that drives a transform along a spline

- [ ] content on demand, packs and data-only updates: a game frees assets at count 0, the rest is planned in [Content Roadmap](docs/core/ContentRoadmap.md) milestones 2 to 4

- [x] ~~project file ops: Windows trash/reveal (darwin-only today, see project_os_stub.odin)~~

- [ ] the project's `moonhug/assets` folder: decide whether it stays. It belongs to no plugin, so it has no Odin package of its own, while every other asset lives in a plugin folder

- [ ] input_actions generated names: an Input Actions asset with Generate Names on, in a folder outside every plugin (such as `moonhug/assets`), gets no generated file and the build reports nothing. Decide what happens there once the fate of `moonhug/assets` is decided

- [ ] bulk entity tier for mass simulation (100k-scale sprite battles): SoA arrays + fixed-tick sim + GPU instancing, see [Components](plugins/engine/docs/Components.md) "Two data regimes"

- [ ] come up with more TODO and Considered features

- [ ] keep improving memory guide
  - must be explained simply as if for someone new to memory handling

- [ ] Node graph editor for different use-cases
  - VFX graph

- [ ] lightweight App: the generated glue of a runnable package imports `serialization` and `gizmos` (so `gfx`) even when the package declares no component and installs no engine. Emit both only when needed, so a package importing `moonhug:libs/core` alone builds as a small headless App

- [ ] Windows (Vulkan): the lit shader gets no direct light, so nothing casts a shadow. SDL's Vulkan backend lets a shader read only the start of a uniform block (4 KB), and the light list with its screen tiles (gfx `_Cluster_Uniform`, 21 KB) and the spot and point shadow tiles at the end of `_Light_Uniform` (5.6 KB) lie past it. Metal reads all of both. They need to move into a data texture or a storage buffer, or shrink to fit

- [ ] experiment: `using _:` blank embeds for fields shared by serialized structs. Odin's JSON flattens them into the parent object, so saved keys stay as they are. Check the inspector field walk, the prebuild generators and the prefab override paths before using it in a feature

- [ ] networking: three plugins for multiplayer (state sync with prediction, rewind, rollback) on a transport interface, see [Networking Roadmap](docs/core/NetworkingRoadmap.md)

- [ ] mhgui: the remaining tiers of the in-game UI (layouts, the full control set, scroll views, fewer draw calls), see [mhgui Roadmap](plugins/mhgui/docs/Roadmap.md)

- [ ] animation: the Next list (script and audio outputs, a graph asset, 2D blends, avatar masks), see [animation Roadmap](plugins/animation/docs/Roadmap.md)

## Considered Features (Backlog)

- preview section in hierarchy inspector (project inspector has one)

- Task tracking with backlog, todo, etc.

- popup manager
  - show serialized or in-memory asset inspector as popup with custom title
    - override property drawer for custom popup look

- ability to switch Value/Ref field in inspector where valid

- consider making transform regular component (required or optional), node will hold all components

- Web build target with examples on editor's site

- bug:[WON'T FIX] terminal-launched editor doesn't gain keyboard focus on some startups (macOS cooperative activation denies non-Launch-Services processes; refocus app to repair). Real fix: .app bundle + `open` in run scripts, icon via Info.plist (drops set_dock_icon)