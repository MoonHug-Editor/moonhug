## [0.206.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.205.0...v0.206.0) (2026-12-24)

### Features

* **simulate:** recover from game panics, asserts, and hardware faults without crashing the editor ([fe274a0](https://github.com/MoonHug-Editor/moonhug/commit/fe274a051f5a396c191b09c561a93d8dd2c96ce5))

## [0.205.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.204.0...v0.205.0) (2026-12-23)

### Features

* **prefabs:** add In-Context Prefab Mode, fix multi-scene Play/Stop crash, and log bake timing ([b174df9](https://github.com/MoonHug-Editor/moonhug/commit/b174df9a516de7fa9f3a11a7a7954fe2151ef1fc))
* **prefabs:** isolate Prefab Mode in dedicated PrefabStage worlds with white-wash Gray and Isolated modes ([12ff29f](https://github.com/MoonHug-Editor/moonhug/commit/12ff29fd0de81fc91886d0e2890c9a36dcb295ec))

### Bug Fixes

* **prefabs:** guard Prefab Mode exit during Play and hide host visually without mutating is_active ([f307691](https://github.com/MoonHug-Editor/moonhug/commit/f3076919f0d46d499f26480697c9e36397ea45c7))

## [0.204.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.203.0...v0.204.0) (2026-12-23)

### Features

* **editor:** add Hierarchy added-object badge, variant tooltip, and Replace Prefab ([aa47c6d](https://github.com/MoonHug-Editor/moonhug/commit/aa47c6d7b8b82892dbf4fd9c4d75130ae4aa3cb4))
* **prefabs:** add Missing Prefab auto-relink, Hierarchy warning, and Inspector banner ([af5faaa](https://github.com/MoonHug-Editor/moonhug/commit/af5faaa0b781ecebe6226ca3f1b9526de7875651))
* **prefabs:** hide default root overrides, add inline removed components, and fix structural revert undo/redo ([0e71d33](https://github.com/MoonHug-Editor/moonhug/commit/0e71d3386e53809a1271e2c79bcfed4a5da263c1))

## [0.203.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.202.0...v0.203.0) (2026-12-23)

### Features

* **editor:** add Time Scale scene overlay with user-configurable presets ([8252720](https://github.com/MoonHug-Editor/moonhug/commit/8252720377f3fcaa26db391f8f0dd124a1ec6ce9))
* **editor:** overhaul prefab Overrides popup with side-by-side diff table and per-field revert/apply ([15096fd](https://github.com/MoonHug-Editor/moonhug/commit/15096fd19351cc9c8e8852f5c943dae30357b6ad))
* **navigation:** add 2D polygon navmesh cutting, stationary ORCA avoidance, and grid sample obstacles ([a10b953](https://github.com/MoonHug-Editor/moonhug/commit/a10b953a6b3a784d648da61c0c8d916823499c7a))
* **navigation:** add 3D tiled Recast NavMesh, overlay modes, and recast sample ([6414e25](https://github.com/MoonHug-Editor/moonhug/commit/6414e25310a2272100bff5a49a71c543468b1c61))
* **navigation:** add NavObstacle dynamic carving, would-block query, and sample visuals ([6de3c2f](https://github.com/MoonHug-Editor/moonhug/commit/6de3c2ffc71ca4f8c221ff72179b5dd0c236df10))
* **navigation:** add PointGraph, NavPoint component, sample scene, and tests ([da1ed03](https://github.com/MoonHug-Editor/moonhug/commit/da1ed03b4248fed6449419fecf76cb21dd2608ef))
* **navigation:** add stateless graph queries, Navigation window, and simplify NavObstacle modes ([4b95c3b](https://github.com/MoonHug-Editor/moonhug/commit/4b95c3bfb66b9c1d8e7c4bc33ec4533feca96a82))

### Bug Fixes

* **inspector:** respect union tag size, run type_reset on switch, and scope union tooltips to header ([650ee64](https://github.com/MoonHug-Editor/moonhug/commit/650ee64ef2bdf5fa93c731a8d3d23deff99bb72a))
* **navigation:** add corner braking, lateral damping, and bisector advancement to NavAgent ([a441a87](https://github.com/MoonHug-Editor/moonhug/commit/a441a87bcd6f47aa6f5aab5519d44c9cd609d20a))
* **navigation:** stabilize grid A* tie-breaking and waypoint progression ([7997655](https://github.com/MoonHug-Editor/moonhug/commit/7997655fdad1ab93cd9875fd75d43b813df25ea3))

## [0.202.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.201.0...v0.202.0) (2026-12-22)

### Features

* **engine,vcam:** add RenderFeed clear modes (Skybox/Color/Depth/None), smooth Persp-Ortho blend, and RenderFeed demo ([f19f2a2](https://github.com/MoonHug-Editor/moonhug/commit/f19f2a2a5a575c03adba90a98a689711327f836c))
* **inspector,docs:** add tooltip to inspector_button, add dependency_graph docs, update stale engine docs ([2a3fa74](https://github.com/MoonHug-Editor/moonhug/commit/2a3fa74733a99f19866d4560fb8e35f80577c3b4))
* **inspector,navigation_sample:** bold header decorator, 3-zone grid demo with agent prefabs and HUD ([df79b06](https://github.com/MoonHug-Editor/moonhug/commit/df79b0684dd01ecfb0c2add7d108e22ca586ce45))
* **navigation:** add .navgraph assets, hex layout, runtime updates, sample plugin, and simplify corridor check ([472fc6b](https://github.com/MoonHug-Editor/moonhug/commit/472fc6b91927defea31dd47b46665bf33a0f7406))
* **navigation:** add A* search, Path Test handles, NavModifierVolume, and path modifiers ([dc27e78](https://github.com/MoonHug-Editor/moonhug/commit/dc27e78a29b8f1f61e7c400d2bcbc16e83e5bdf5))
* **navigation:** add NavAgent component, gizmos, and click-to-move demo ([99ef28a](https://github.com/MoonHug-Editor/moonhug/commit/99ef28a2ba8c58f2b704d3ecfbf397579ca2173b))
* **navigation:** add NavLink off-mesh links and pure-Odin ORCA local avoidance ([84c9931](https://github.com/MoonHug-Editor/moonhug/commit/84c9931d8174d5793c53b338ba3c01b8d63fb8bc))
* **navigation:** scaffold plugin, prebuild generator, GridGraph builder, NavSurface, and Scene overlay ([d01cdad](https://github.com/MoonHug-Editor/moonhug/commit/d01cdad64f2dbc40b8f42545ad58d89fe3ec0d04))

### Bug Fixes

* **navigation:** enforce step_height elevation checks in raycast simplify and smooth modifiers ([66c9431](https://github.com/MoonHug-Editor/moonhug/commit/66c943135382d23ba2211d4550bb5aeee7016d75))
* **navigation:** fix Agent.mat GUID, gate handles with undo, add headers and samples ([46e9a0c](https://github.com/MoonHug-Editor/moonhug/commit/46e9a0cd0cf57fe5bca88d101074d5116998d1ac))
* **vcam:** stay hands-off on feeds without active vcam features ([e093296](https://github.com/MoonHug-Editor/moonhug/commit/e093296d1e87b3d774ef69bbfe325bf89a58ae79))

### Performance Improvements

* **core,catalog,host:** use macOS APFS clonefile CoW for file copies and staging ([acc950f](https://github.com/MoonHug-Editor/moonhug/commit/acc950f2527944319540f9f49c3a3652e248bd00))

## [0.201.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.200.0...v0.201.0) (2026-12-21)

### Features

* **vcam,editor:** add CameraLayerManager, Camera Solo preview, Snap Pose, i8 drawer, and CameraLayer demo ([604092f](https://github.com/MoonHug-Editor/moonhug/commit/604092f88c7ee803cd5b14a2bbb71c62400a5893))

## [0.200.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.199.0...v0.200.0) (2026-12-21)

### Features

* **engine,vcam:** decouple Camera and RenderViewport, add vcam plugin with layers, blending, motion, and modifiers ([5d38776](https://github.com/MoonHug-Editor/moonhug/commit/5d3877621c50b5b22d5224bf0508067f6be899b0))
* **sequencer:** draw exact curve-driven clip blend envelopes and seamless crossfades ([0d57bed](https://github.com/MoonHug-Editor/moonhug/commit/0d57bed9f94220f0bb50aa98243e7909c852d548))
* **vcam:** add TrackCamera sequencer track, vcam_sample demo, Ref_Local targets, and sphere_cast SpringArm ([18d7a36](https://github.com/MoonHug-Editor/moonhug/commit/18d7a3608c18196a09b0167fff4eeb2abec6df18))

## [0.199.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.198.0...v0.199.0) (2026-12-20)

### Features

* **dependency_graph,prebuild:** frozen-layout filtering, UI polish, and project package dep scopes ([c121938](https://github.com/MoonHug-Editor/moonhug/commit/c121938cb3b1b8cc0032435e8fcc53892a0b1359))
* **dependency_graph:** add 3-column Miller list view toggle ([f5ca8e8](https://github.com/MoonHug-Editor/moonhug/commit/f5ca8e87db43628b74633a433f3b4c7a11c8a928))
* **dependency_graph:** fix asset ref paths, async scan, transitive reduction, hover-focus and legend ([2d92772](https://github.com/MoonHug-Editor/moonhug/commit/2d927725bf8137f341796397829c578d73704abe))
* **plugins:** add editor-only dependency_graph plugin ([f382839](https://github.com/MoonHug-Editor/moonhug/commit/f382839c122134e8ceabacc7d0ff0ff685dd76d2))

### Bug Fixes

* **dependency_graph:** handle cyclic edges in layering and show mutual refs in both columns ([2d42f6e](https://github.com/MoonHug-Editor/moonhug/commit/2d42f6e2348b6d09e0c2aeed6fdccfde3638794a))
* **dependency_graph:** show true BFS hop_dist for L<n> badges instead of visual layout column ([69f6eb8](https://github.com/MoonHug-Editor/moonhug/commit/69f6eb89913e97892ed8b5f6a55dbae5fe73b22b))
* **dependency_graph:** use tab bar, fix selection drop on actions, include project packages like app ([ff688bc](https://github.com/MoonHug-Editor/moonhug/commit/ff688bcc0e8086835faeb698a8bbf98a1ff8d054))

## [0.198.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.197.0...v0.198.0) (2026-12-20)

### Features

* **hub,mh:** add engine version picker and dirty-worktree discard flow ([5ffba2e](https://github.com/MoonHug-Editor/moonhug/commit/5ffba2ed178974bd03c8edea6905646747bc5d9f))

### Bug Fixes

* **hub,prebuild:** skip dirty prompt on same commit and write deps cache atomically ([2831216](https://github.com/MoonHug-Editor/moonhug/commit/2831216c05bfb7196082184ace3f33c55d7f0b91))

### Performance Improvements

* **mh:** skip rebuilding moonhug/host loader when up to date ([72c3c60](https://github.com/MoonHug-Editor/moonhug/commit/72c3c600935a630357fb063563584bcf41094a17))
* **prebuild:** cache plugin_facts per file and optimize UUID/binary scanning ([87de42f](https://github.com/MoonHug-Editor/moonhug/commit/87de42faa2f4373c125751a70b38bc5d98948ca8))

## [0.197.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.196.0...v0.197.0) (2026-12-16)

### Features

* remove root assets folder and add top_packages to Project window ([fae0e42](https://github.com/MoonHug-Editor/moonhug/commit/fae0e42cd007760cde438f1c2c68358152b0df62))

### Bug Fixes

* **prebuild:** skip main_wrapper in editor update_gen for no-plugins builds ([99cac57](https://github.com/MoonHug-Editor/moonhug/commit/99cac57cb68e9dc57dd9c7b526eec415297fcd59))
* **scenarios:** update hull_file PPtr lookup and input_demo stick touch coordinates ([e0e1bd9](https://github.com/MoonHug-Editor/moonhug/commit/e0e1bd9fd43c2ac6fbc0fe97eca6f745ed11d91f))
* **tests,prebuild,core:** fix no-plugins update_gen, speed up shader test, fix 3 memory leaks ([f6f884f](https://github.com/MoonHug-Editor/moonhug/commit/f6f884f9342f3ce21f68f5055c29abfdc0587c74))

## [0.196.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.195.0...v0.196.0) (2026-12-13)

### Features

* **build:** a profile whose package declares no main builds moonhug/main_wrapper, the standalone player with no code of its own, with the profile's package as a root, so a sample's build no longer ships the project's game and its imports. Web demos are 18-37% smaller. ([337d96e](https://github.com/MoonHug-Editor/moonhug/commit/337d96e66709979eff0abd44275b57877ebabb99))
* **editor:** the Scene flythrough's speed grows with the square root of the camera's distance from what it looks at, so a framed canvas is crossed at a usable speed, and the wheel changes the speed with Shift held, which macOS sends as horizontal scroll. ([e826f40](https://github.com/MoonHug-Editor/moonhug/commit/e826f40a2102c6ab69ca41c30e4ae46eb1df39f2))

### Bug Fixes

* **build:** a profile's output depends only on the profile. Web builds and Build Only take no open scene, and a desktop run of the open scene builds into <out>_open_scene with its own report. ([cc6d6d9](https://github.com/MoonHug-Editor/moonhug/commit/cc6d6d96514e71480dafa65d7535a85bdba55378))

## [0.195.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.194.0...v0.195.0) (2026-12-13)

### Features

* **projects:** the demo game lives in the engine repo as demo/. Its engine is a committed link to the parent folder, so a demo change and the engine change it needs are one commit and the demo names no engine version. mh takes a project inside the engine whose engine link points at it, falls back to demo/ when moonhug/packages points nowhere, and refuses to change its engine. ([9892ead](https://github.com/MoonHug-Editor/moonhug/commit/9892eadf2ad964886a8e7c4c5be5b0b733e46829))

### Bug Fixes

* input actions demo flexible layout ([7632868](https://github.com/MoonHug-Editor/moonhug/commit/7632868d70c770c7a940c6e25c98215fd8c0d7f2))
* **mhgui:** AspectRatioFitter sets the size only. Fit_In_Parent and Envelope_Parent resize around the pivot like the other modes, so the anchors, the pivot and anchored_position place the node instead of the parent's centre. ([fd13b14](https://github.com/MoonHug-Editor/moonhug/commit/fd13b143abb01cad0d1cac3227da3cdcde509da6))

## [0.194.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.193.0...v0.194.0) (2026-12-13)

### Features

* **build:** a build profile is an asset. A .buildprofile file names the target, the start scene, the output, the optimization, extra flags and plugins, and the web page fields. One runner builds it with the calls a run config program makes, and mh play and the toolbar find it by package and name. A program with the same name wins. The physics 2D sample builds from two profiles in place of its two programs. ([1122c22](https://github.com/MoonHug-Editor/moonhug/commit/1122c225fd7c0f0fc919b5feb0d3c527739b9715))
* **build:** a build profile references its files and picks its names. The page template and the smoke frame of a web build are asset references, so a rename keeps them, and the rendering sample's frame is an asset of the sample. An extra plugin, a build step and a settings override name are dropdowns of what exists, and a name that matches nothing shows as missing. A build step is a proc marked @(build_step), and a build stops on a step that is no marked proc. ([e236dd6](https://github.com/MoonHug-Editor/moonhug/commit/e236dd6c24252a9baddabde6e0251f85b33aaddc))
* **build:** a build profile runs build steps. A step is a proc in a package's build_steps folder, and a profile lists the ones it runs in its steps field as <package>/<proc name>. Each step runs before the build, where it changes the build's settings (step_add_flag adds a compiler flag), and after it, where it reads the result. The runner writes and compiles a program that imports the steps and hands the build to it. ([d761c32](https://github.com/MoonHug-Editor/moonhug/commit/d761c323a0fc132be5fe554049f241df9c1cd3c4))
* **build:** a build starts from the run config's scene. The scene names the plugins it needs, by the owner of every guid in it, and the game holds those, what its own code imports and its dependencies_custom. The run config passes them to prebuild as --game-roots, so a sample page builds the project's game without the other samples. A scene of the game itself takes the game's whole list. One build at a time: the game's generated files are written for the last build. ([425df82](https://github.com/MoonHug-Editor/moonhug/commit/425df82596273e32aa986796a8430f0ae5e19b73))
* **build:** a build step adds a plugin to the build. A step runs in the build and not in the game, so a step that needs code in the game ships it as a plugin and adds it with step_add_plugin: the build holds the plugin only when the profile runs the step. The generated step program is named after the package and the profile, since two packages may each hold a profile of one name. ([1f7b2ba](https://github.com/MoonHug-Editor/moonhug/commit/1f7b2baf14e748626ffbd7265d3bde76d3309d86))
* **build:** a build step adds an asset to the build's data. An export ships what its scenes name, so an asset that only code loads by guid is left out of a build whose scenes do not name it. step_add_asset adds one by guid or path, for a step whose plugin draws with such assets. ([dea764f](https://github.com/MoonHug-Editor/moonhug/commit/dea764f29a69397b9dbd30ab1a8a44f7452dde50))
* **build:** a game holds only the plugins it uses. One rule in plugin_facts answers which packages a build names, from the game package's dependency lists followed through every plugin they reach. The export packs nothing from a plugin left out and stops when a packed asset needs one. A game stops on a component type it does not know. The editor ticks through its own copy, so it stays unfiltered. ([64c2543](https://github.com/MoonHug-Editor/moonhug/commit/64c25434f0a77f8c8ad6d189d6b43c2df762e9a9))
* **build:** a profile lists its scenes and overrides project settings. The first scene is the start scene and the export walks from all of them. An override holds the fields of one setting to change, the export stamps it into the catalog, and the game reads it over the setting's file. The catalog opens before the window so the Player setting sees it. render_pipeline is gone as a field of its own: another pipeline is an override of the Rendering setting. ([3a56f92](https://github.com/MoonHug-Editor/moonhug/commit/3a56f9271b8194c02b1f6dcfb0426771c90d06b6))
* **build:** a running build or run can be stopped. The toolbar shows a stop button beside the phase, and the Build Profiles window a Stop button beside the progress line. A web run serves its page until it is stopped, and the other builds wait for it. A stopped run is a Console line, not a failure. ([7431c6b](https://github.com/MoonHug-Editor/moonhug/commit/7431c6b9806e1956f75438dfc4d56ce7932d1b39))
* **build:** Build Profiles window. Window/General/Build Profiles lists every profile and run config program with its target, output and the size of its last build, and builds or runs one. The toolbar's Play list reads the same listing and launches through the same proc. A build-only run mode sends --build-only. item_rect takes window "toolbar". Three scenarios cover the window, a profile edited in the inspector and read back by profile_read, and the Play list. ([02975e6](https://github.com/MoonHug-Editor/moonhug/commit/02975e67cf66ac9ffa0651776aedd480816a7467))
* **build:** build report, native libraries in the manifest, a program wraps a profile. Every build writes <out>_report.json: the plugins with the reason each is in, the shipped files with sizes, the totals, the largest functions and the libraries linked. The web size lines and the Build Profiles window read it. A plugin names its native libraries per target in mh_plugin.json and the web runner links only those of the plugins in the build, so box2d and box3d leave the fixed lists. play, play_web and play_profile return a result under --build-only, and build_profile builds without running, so a run config program can work on the output. ([3cdee8b](https://github.com/MoonHug-Editor/moonhug/commit/3cdee8be43d839adb223daf72cec3aabc73442c1))
* **build:** Cmd+B opens the Build Profiles window ([4145f58](https://github.com/MoonHug-Editor/moonhug/commit/4145f585ffea05640e67b39f462871c5809ae58f))
* **build:** every sample builds from profiles. Each sample's run and web programs are .buildprofile assets in assets/build with the same scene and output, so mh play <sample>:<name> works as before. The rendering sample's comparison image stays in run_configs. ([b7be982](https://github.com/MoonHug-Editor/moonhug/commit/b7be982d7e689028966ca21fdcc7978a3b45d10e))
* **build:** one click on a profile's name pings it, a double click selects it. The Build Profiles window follows an asset reference in the inspector: the click shows where the profile is in the Project window and its last build's report, and the double click selects the asset. ([bfebd65](https://github.com/MoonHug-Editor/moonhug/commit/bfebd65c5c78954841990266ef9b12d7dee69c4e))
* **build:** the active profile has its own toggle. The Build Profiles window's Active column holds a radio button per profile, and the active one is what the toolbar's scene button builds. A click on a profile's name only pings it and shows its report. The toolbar drops its stray separator before Reload Editor. ([2803fdc](https://github.com/MoonHug-Editor/moonhug/commit/2803fdc4557ba95e5b0670643a8b75020e1f3b72))
* **build:** the Build Profiles window lists one package. A dropdown picks the package whose profiles and programs are listed, the project's game package at first. The choice is a user setting. The Package column is gone. ([28961e9](https://github.com/MoonHug-Editor/moonhug/commit/28961e962ce753159c6ccdacb6a4d2c7e1d0bbec))
* **build:** the Build Profiles window's buttons explain themselves like the toolbar's Play. Run follows the Alt and Shift keys, and both tooltips name the profile and list what each key does. A plain click on a web profile builds and serves its export, and Shift serves the last build, from the toolbar too, since a page reads only exported data. ([8d658e6](https://github.com/MoonHug-Editor/moonhug/commit/8d658e6970d5eadede00060823124f9ef1994128))
* **build:** the Build Profiles window's Run always runs the export. The window is about the build product, so Run builds, exports and runs what ships, and Shift runs the last export. The run against the editor's assets stays the toolbar's plain Play click. ([c4fa9fc](https://github.com/MoonHug-Editor/moonhug/commit/c4fa9fca4319b8cdc2230353443b8f2bbc93085c))
* **build:** the emsdk folder falls back to the External Tools user setting. With EMSDK not set, a browser build reads the folder from the setting's emsdk field, so the editor builds a web profile however it was started. The messages name the setting. ([f0f08fb](https://github.com/MoonHug-Editor/moonhug/commit/f0f08fb87fb092e5dfd9799f376e50e34df43179))
* **build:** the toolbar drops its Play button and profile list. Builds start from the Build Profiles window, whose Run takes Alt for a run against the editor's assets, and the row picked there is the profile the toolbar's scene button builds. The toolbar shows a build's phase and stop button while it runs. A dev run writes no report, since it ships nothing. ([8f793d4](https://github.com/MoonHug-Editor/moonhug/commit/8f793d46dd0b3de19947d565df01d991727ede36))

### Bug Fixes

* **build:** a build shows its progress and its result, and a web build does not start without its tools. The Build Profiles window shows the phase, the seconds and the last line of a running build, then how long it took or a failure with a Show Output button. A finished or failed build is a Console line too. The window asks once whether a web build can link here: when not, it says why and disables the web rows, and the toolbar's Play puts the reason in the Console. ([6ddece1](https://github.com/MoonHug-Editor/moonhug/commit/6ddece13b3bf9e9e231e5568133d1cc3ad000e46))
* **build:** Build & Run keeps the plugins of the open scene. A build that takes the game's whole list dropped what its other scenes need, so the demo's own config with a sample's scene open left the sample out and the game stopped on its component. The game's list and the scenes' plugins join into one set. ([e073d62](https://github.com/MoonHug-Editor/moonhug/commit/e073d62b8838255f8557fa48d00ebd614dca894f))
* **build:** the External Tools emsdk setting wins over EMSDK. The setting is the developer's choice for the project, the variable is machine wide, so the setting is read first and the variable only when the field is empty. ([e08b6a4](https://github.com/MoonHug-Editor/moonhug/commit/e08b6a4eaf866f244a7a5b9ea4fe267d41b7fba6))
* **mhgui,text:** every build that holds the plugin ships what its code draws with. mhgui's white texture and shape material and the text plugin's default font and material are named by guid in code, so an export whose scenes did not name them left them out and an Image with no sprite drew nothing. They live under each plugin's resources folder, which every build of the plugin ships. ([4758228](https://github.com/MoonHug-Editor/moonhug/commit/4758228c520c58bc0b475235292bc18fa922f816))

### Performance Improvements

* **core:** type registration is a megabyte smaller. The generated list hands a row of typeids per type to one shared proc. A call that took the type at compile time made a copy of the registration code per type, 1.3 MB in a game with every plugin. ([37500a1](https://github.com/MoonHug-Editor/moonhug/commit/37500a1b01a85849597089b4fda190a7d74504cf))

## [0.193.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.192.0...v0.193.0) (2026-12-12)

### Features

* **hub:** the Engines page names its sections Hub Managed and Manually Managed. An engine row shows its folder and its tooltip the project that uses it, and a tooltip is as wide as its longest line. ([b36fc9e](https://github.com/MoonHug-Editor/moonhug/commit/b36fc9e35efc3f95368986ded28b7a2b3e1d5e41))
* **mh:** projects-config sets a project's engine. --engine takes a checkout or pinned and --version changes the named version, so the projects-engine command is gone. projects-new takes --version too. ([b01d8d4](https://github.com/MoonHug-Editor/moonhug/commit/b01d8d4d4b3c8024876bfe43d33d465f38e85740))

### Bug Fixes

* **web:** the page runs in desktop Safari, a relative EMSDK works, and the page opens in the default browser. The page no longer wraps an import that suspends the game: Safari makes one a plain function, so the wrapper took it and the first sleep failed. mh and the run config turn EMSDK into a full path. The system's opener shows the page, since emrun always starts Safari on macOS. A page that cannot run, or a game that stops, covers the page with a message. ([18ba562](https://github.com/MoonHug-Editor/moonhug/commit/18ba56232f309f0b7d96cd420e4ce44bd59ba26a))

## [0.192.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.191.1...v0.192.0) (2026-12-12)

### Features

* **export:** a run config names the render pipeline its export draws through. The export ships the pipeline and writes its guid into the exported catalog, and a game that runs from the export uses it in place of the project's Rendering setting. ([a4a5e36](https://github.com/MoonHug-Editor/moonhug/commit/a4a5e3625279e76aae631e1fd6f3735c396960d8))
* **shaders:** mh shaders writes WGSL for every built-in shader, the form SDL's WebGPU backend loads. A combined sampler becomes a texture and a sampler at the bindings that backend expects, and naga writes the result. shadow_pcf takes no sampler parameter. ([8980351](https://github.com/MoonHug-Editor/moonhug/commit/8980351c949101fcf3ec0d30b4fe0c7f19103cc5))
* **web:** a browser export ends with a size report. It lists the page files as they are and gzipped, and the largest data files with the asset each comes from. ([9d3a887](https://github.com/MoonHug-Editor/moonhug/commit/9d3a8876992569c95b81d03c6ca923a182211750))
* **web:** a browser export is checked in headless Chrome. mh play <package>:web --smoke fails when the page logs a warning or an error, draws nothing, or its frame is far from the image the run config names, which --smoke-write writes. The rendering sample ships its image. ([41fe426](https://github.com/MoonHug-Editor/moonhug/commit/41fe4265ddb96b1337d7389c1af94b4c08b77db7))
* **web:** a run config exports a game as a web page. rc.play_web compiles the game for wasm, exports the data, links the page with Emscripten and serves it, and mh web-libs builds SDL, SDL_mixer and Box2D for the browser into the engine store. The rendering sample ships a web run config. ([a02f886](https://github.com/MoonHug-Editor/moonhug/commit/a02f8860fb46d0b411d0d2eefaa2ef232a148b80))
* **web:** a script times a browser build's frame with render steps turned off or on. measure.mjs runs the page in headless Chrome with the frame rate uncapped and switches steps in the page's copy of the pipeline asset. ([8d37f09](https://github.com/MoonHug-Editor/moonhug/commit/8d37f093ac7ac1dbf8a0f14a45653f1912df637a))
* **web:** every sample ships a web run config. The timeline, blackboard, loading, input actions, mhgui, particles, rigging and tween samples get one beside their desktop config. ([96a104d](https://github.com/MoonHug-Editor/moonhug/commit/96a104d1481e143fbc2138b8467031522f24332a))
* **web:** mh check-web type-checks the game for the browser target. mh test runs it first, so code that uses the system outside what a browser build has fails there. ([618ab39](https://github.com/MoonHug-Editor/moonhug/commit/618ab39f5cfa9cc612467e92a1495781e1d71955))
* **web:** the browser canvas fills the page and saves are kept. The window fills the document and follows its size and pixel density, the page shows a download bar, and a run config can name the project's own page template. The user data folder is kept in the browser's storage, and the save sample ships a web run config. ([1a5e35b](https://github.com/MoonHug-Editor/moonhug/commit/1a5e35b61f777f7fdbbe8ed6f9deac0d33521d21))
* **web:** the demo game compiles for wasm and draws the rendering demo in a browser. Shader assets carry WGSL, which moonhug/libs/wgsl makes for the importer and for mh shaders. The generated run loop has start, frame and stop, and a browser build exports mh_web_start and mh_web_frame. On wasm gfx loads WGSL, compares shadow depth in the shader and takes the swapchain texture without waiting, and asset jobs run on the main thread. ([b38d8c4](https://github.com/MoonHug-Editor/moonhug/commit/b38d8c49b7a0f9d025544359795612e1437c2ef9))
* **web:** the page reads the game's memory. mhMemory() in the console gives the heap's size and the bytes in use, which fall when the game frees, so unloading can be checked in a browser. ([95d3a96](https://github.com/MoonHug-Editor/moonhug/commit/95d3a964d2c160efb1f82f352f5bb2c2a3c11ee3))

### Bug Fixes

* **export:** an export ships the default render pipeline and the assets the project settings name, so an exported game draws the full pipeline. The default pipeline and render layers are under a resources folder. On web, fullscreen shaders load their WGSL form and the SDL patch makes mipmaps for cube and array textures. ([b7b4488](https://github.com/MoonHug-Editor/moonhug/commit/b7b4488fc80ad7c972f691f1174554403c9a29c2))
* **export:** an exported hull file keeps its hulls. A MeshCollider names a whole hull file with local id -1, and the export ships every part of an asset a reference names that way. ([f5ef112](https://github.com/MoonHug-Editor/moonhug/commit/f5ef1127e3d444815f6ee784b2616638b290e3dc))
* **web:** a frame with skinning reaches the screen in a browser. The SDL patch lets the non-waiting acquire hand out a swapchain texture with command buffers pending. The animation, physics2d and physics3d samples ship a web run config, and the page records uncaught exceptions. The old paths of the default pipeline, render layers and SDL patch are removed. ([0e07c4b](https://github.com/MoonHug-Editor/moonhug/commit/0e07c4bcb83e743e9f43435e142433a700ae6290))
* **web:** a page takes less than half the memory. It starts at 32 MB in place of 256, and SDL's WebGPU backend frees the CPU copy of a released transfer buffer at once, so textures loaded in one frame no longer hold all their pixels together. That is the fifth part of the SDL patch. ([30f250d](https://github.com/MoonHug-Editor/moonhug/commit/30f250de6d11fe49aae974356ef5685469471e33))
* **web:** memory in use no longer grows every frame. SDL's WebGPU backend never freed the property set of a released texture, and it releases one on every mipmap generation. The fix is the fourth part of the SDL patch. ([54f2d82](https://github.com/MoonHug-Editor/moonhug/commit/54f2d82fdfaa33225f155c2143f5ac0a00c798df))
* **web:** shadow lookups filter in the shader in a browser. The WGSL form reads the 16 texels the nine taps cover and weights them as the comparison sampler does, where each tap was one unfiltered texel. ([8d59232](https://github.com/MoonHug-Editor/moonhug/commit/8d59232868107cbeef5c6f715bfe730777db2ad2))
* **web:** the browser build supplies the allocation names Emscripten's C library calls from inside itself, which linking SDL_mixer needs. ([6e2c842](https://github.com/MoonHug-Editor/moonhug/commit/6e2c842f22ee8b063befe61bfd89f6b339388309))
* **web:** the mouse position is right in a browser. The input library no longer replaces it with a screen position there, which a browser does not have. ([9548628](https://github.com/MoonHug-Editor/moonhug/commit/954862800b282106ccae516b8768e642c5343ae2))
* **web:** the smoke check no longer fails while removing Chrome's temporary profile. The removal retries, and a profile left behind is not a failure of the page. ([1169dee](https://github.com/MoonHug-Editor/moonhug/commit/1169dee29ead186a3d79c2dfe7fc9cea7156addc))

## [0.191.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.191.0...v0.191.1) (2026-12-11)

### Bug Fixes

* **editor:** Edit Script and the Console's source links find an engine file from a project outside the engine. An engine-relative source path is joined onto the engine folder, which assets.engine_root returns. ([1c0306d](https://github.com/MoonHug-Editor/moonhug/commit/1c0306d72c5ac579c4d30b747e8346b8232496ff))

## [0.191.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.190.1...v0.191.0) (2026-12-11)

### Features

* **hub:** mh-hub has a Projects page and an Engines page. The Engines page shows the engine store: installed engines, the engine checkouts projects use and the external dependencies, with sizes, and removes an unused one after asking. mh engines reports sizes and checkouts, prints --json and removes one item with --remove and --remove-external. A project's Makefile uses the install the store already has for its folder. ([b4c310f](https://github.com/MoonHug-Editor/moonhug/commit/b4c310f4d5ccc4452b3266b8ae89b4767116dde3))

## [0.190.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.190.0...v0.190.1) (2026-12-11)

### Bug Fixes

* **projects:** a project's engine.json gets a GitHub remote in its https form, so a clone installs the engine without an SSH key. ([e7935be](https://github.com/MoonHug-Editor/moonhug/commit/e7935be0eea7784548f2fdfe39c09384adec29dc))

## [0.190.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.189.0...v0.190.0) (2026-12-11)

### Features

* **hub:** mh hub builds mh-hub when its sources changed and starts it. mh hub-install adds a MoonHug Hub app with HubIcon.png that runs mh hub in this checkout through the login shell, and mh hub-remove takes it away. mh-hub shows a project's folder in Finder or Explorer, keeps actions out of the expanded line, and a project run in an external terminal opens one Terminal window. ([2a79689](https://github.com/MoonHug-Editor/moonhug/commit/2a7968973243856f79363af31ec8e5bd4be8f743))
* **hub:** mh-hub lists projects as a table of expandable lines, with an error or warning icon that explains the problem in a tooltip. mh projects reports a linked engine's target and whether the engine has its imgui library. ([b8cf7c9](https://github.com/MoonHug-Editor/moonhug/commit/b8cf7c9ff199328c28431de0cbd5ca1601f7d590))
* **hub:** mh-hub makes a project from a template, adds an existing folder, and takes a project off the list. ([7223344](https://github.com/MoonHug-Editor/moonhug/commit/7223344724f4ecd9759b3906ceb9bdb9113688fc))
* **hub:** mh-hub runs several projects at once, each with its own output tab and a Stop. Each project has a command line, make run by default, and a toggle to run it in an external terminal. Running lines are tinted blue and the output text can be selected and copied. ([b127d74](https://github.com/MoonHug-Editor/moonhug/commit/b127d74a6d76cd5445ffb4919833f18f9e27525d))
* **hub:** mh-hub uses the editor's Spectrum Dark colors, Material Symbols icons, a project sidebar with refresh in its header, a project card with Run and Remove beside the name, and a dialog for New and Add. ([bcc3d21](https://github.com/MoonHug-Editor/moonhug/commit/bcc3d215fde08c67cc44acbc327566af154fad12))
* **hub:** mh-hub, a window over mh built on raylib and raygui: the project list, Run, and each command's output. mh projects --json prints the list for it. ([25b7d88](https://github.com/MoonHug-Editor/moonhug/commit/25b7d882c453b6d18838d1a357fc807441886f55))
* **hub:** the MoonHug Hub app icon is the Logo3 raven on a light gray tile. ([4fb3de5](https://github.com/MoonHug-Editor/moonhug/commit/4fb3de59223c42f1f39fba677e27a8eead3aa633))
* **projects:** a project names its engine version in ProjectSettings/engine.json and holds no engine. The machine keeps one clone of the engine repo and one git worktree of it per project, and the project's engine entry is an ignored link to its worktree or to an engine checkout. mh projects-engine switches between them and changes the version, mh engines lists and prunes the installs, and a project's Makefile installs a missing engine. mh-hub shows the version, installs a missing engine on Run and switches the engine from the cog menu. The dev template is removed: engine work runs in a game with its engine pointed at the checkout. ([b5883e4](https://github.com/MoonHug-Editor/moonhug/commit/b5883e4cd918ab95d96f2b0859ebc53873796541))
* **projects:** new projects start from a 3d or 2d template: a lit cube, or a sprite under an orthographic camera. The editor opens that scene on a project's first open, games build into the project's own builds folder, and mh new copies the built imgui library so a fresh engine submodule compiles. ([ccc7b5c](https://github.com/MoonHug-Editor/moonhug/commit/ccc7b5c10ddfe0ffd0d97548d8882bcead9715ac))
* **projects:** project commands share the projects- prefix: projects-new, projects-add, projects-remove, projects-config and projects-open. Each project keeps its command and terminal toggle in projects.json. mh projects shows the engine's version tag when its commit has one, and mh-hub marks a linked engine with a link icon. ([b102ead](https://github.com/MoonHug-Editor/moonhug/commit/b102ead7f6325cb8b3a56195a55d2b9d5805cecf))
* **projects:** the demo game moves to its own repo, made with mh new. The dev template links every plugin and sample and has a small game package, so Play works in any sample scene. ([696e17c](https://github.com/MoonHug-Editor/moonhug/commit/696e17cf69ebc2a4b69bae262a5a192de55a17f6))
* **projects:** the engine repo holds no project. moonhug/packages is an ignored link to the active project's packages. mh new, add, remove, projects and open manage projects. templates/dev holds the engine's own project, templates/empty a starting game. Generated code compiles for a game with no components. ([383c7dc](https://github.com/MoonHug-Editor/moonhug/commit/383c7dc3f4c20dc78da1d8629a531531cec98e6b))
* **projects:** the engine's external dependencies are downloaded and built once per machine. The engine store keeps one git repo per dependency and one folder per built dependency, named by its commit and the platform, and every engine folder uses them: a submodule is a local clone, the imgui library and the CoACD tool are links, the Tracy client a copy. mh setup --coacd builds in the store and removes its build tree. mh engines lists the cache, and --prune-external removes unused built dependencies. A moved project is picked up by its next mh command. mh setup knows box2d's library name in Odin 2026-12, mh clean removes the project's builds, a failed mh projects-new removes its folder, and projects.json has a lock. ([0d51a14](https://github.com/MoonHug-Editor/moonhug/commit/0d51a14ab3f3242c4a28ba5f63a1475cb7b7c4d0))

### Bug Fixes

* **docs:** make docs works again: odin doc defines MH_DOCS, which the editor's library-only check accepts. ([96d8d34](https://github.com/MoonHug-Editor/moonhug/commit/96d8d34599dd90f75f381479f5881c1e09ec0d67))
* **hub:** a command started from mh-hub keeps running when the hub closes: its output goes through a file under builds/tools/hub-logs, which the hub follows, not a pipe. Remove from list names the project by its folder. make setup in a checkout with no project says so without an error. The Makefile, .gitignore, install and mhgui texts name the current commands and the demo game's own repo. ([5547241](https://github.com/MoonHug-Editor/moonhug/commit/5547241a00083abe9bdcfe1fd59b4ebca0d7fd29))
* **hub:** mh-hub centers each button's icon and label on the middle of the label's capitals. ([b3d2cd3](https://github.com/MoonHug-Editor/moonhug/commit/b3d2cd3309978e608a4481fba81ae64905f123db))
* **physics3d_sample:** the water in the canal and the pool is 1 cm smaller on every side than the space between the walls, so no face of the water lies on a wall's face and the surfaces no longer flicker. The buoyancy areas keep their full size. ([281c8bc](https://github.com/MoonHug-Editor/moonhug/commit/281c8bcb8868d689d9478e79cddcf9c4616abfd0))
* **projects:** document the one-time Dear ImGui build in the install steps. mh new copies only the imgui library, and warns only when the new engine has none. ([536b369](https://github.com/MoonHug-Editor/moonhug/commit/536b369b9bd3daf7106ea474e3eec2caaac20ec8))
* **projects:** mh setup builds the imgui library when the machine has none, shares it through the engine store and removes what the build downloaded. Only this platform's imgui library counts as built. An engine install fetches the tracy submodule only when a profiling build needs it. ([796fc3e](https://github.com/MoonHug-Editor/moonhug/commit/796fc3eff97873dfae12982723dbef79f421d004))
* **projects:** project ignore files skip generated code and match the editor's folders only at the project root. ([3ca1c59](https://github.com/MoonHug-Editor/moonhug/commit/3ca1c59a3abbefc23296a83ccde8c5e062a5e769))
* **projects:** the dev template's sample links point straight at the engine's plugins. ([605ad92](https://github.com/MoonHug-Editor/moonhug/commit/605ad9248cb9853f9f7f71cccc8bdad802f77206))

## [0.189.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.188.0...v0.189.0) (2026-12-08)

### Features

* **editor:** the toolbar's game dropdown is labelled Main:, The Build & Run tooltip names the run config it uses on a line of its own. ([bb2aaca](https://github.com/MoonHug-Editor/moonhug/commit/bb2aaca052b764854494929e033ba50cf748f5ad))
* **mh:** make run NOPLUGINS=1 and make debug NOPLUGINS=1 open the editor with no plugin in its scratch project, make build NOPLUGINS=1 only builds, and the run stays in check-noplugins. Relaunch finds the repository from the library the loader runs, so an editor started with --project rebuilds too, and the no-plugins editor relaunches as itself, debug included. The Console detail pane is one selectable text with the message, the source line and the call stack in their own colours, and a file:line in a row or the detail opens in the script editor on Ctrl+click (Cmd+click on macOS), underlined only while the key is held over it ([10000f5](https://github.com/MoonHug-Editor/moonhug/commit/10000f572be699904d92fd146eb50c4bb6ef1532))
* **physics:** game code reacts when a joint breaks, with @(comp_on_joint_break) ([502542c](https://github.com/MoonHug-Editor/moonhug/commit/502542cb4eff29c0f558f9f33dffafe48aa08fe0))
* **recorder:** every change in the Recorder window is an undo step, a shared setting, a recorder's setting, and a recorder added, removed, moved, turned on or turned off. The window draws under one undo owner, the recording's settings, the way the Settings window draws a settings struct. The take number is outside that owner, so Undo never moves it back onto a take that is already written. A recording works on its own copy of each recorder's settings, so an edit or an undo step while it runs changes the list and not the recording. A scenario adds a recorder from the Add menu, undoes and redoes it, changes a setting, undoes it, and checks the list saved at exit. ([a1fdd29](https://github.com/MoonHug-Editor/moonhug/commit/a1fdd299399575b5a89716b5b5f9c188aef97fac))
* **recorder:** the Recorder window records the running game with a list of recorders, Movie, Image Sequence and Audio, and a package adds its own kind of recorder with @(recorder). Game time moves by exactly one frame per recorded frame, so no frame is dropped or repeated however slow the machine is. The sound is mixed at game time on a mixer the speakers do not play, so it stays in sync with the picture and has no gaps. While a recording runs the Game window shows the recorded picture at the recording's size. ([010e2a5](https://github.com/MoonHug-Editor/moonhug/commit/010e2a598f68856b5e3c674aa1fa77b4f40294b0))

### Bug Fixes

* **prebuild:** two types with @(typ_guid) and the same name in different packages stop the build with an error that names both files. A type's name is its key in core.TypeKey, one list for every package, and before this one of the two was dropped without a word. The check runs while the types are gathered, before the naming check, so a clash is not reported as a lifecycle proc in the wrong file. One package declaring a type in a file per platform is not a clash, and neither is a generated union and its generated declaration. ([96a74ee](https://github.com/MoonHug-Editor/moonhug/commit/96a74eefe5aacf49007b2df85814aaee4b46a707))
* **recorder:** Movie quality runs 0 to 100 and higher is better, 100 is lossless and the default 90 looks lossless, the same output as the old default. A recorder row measures its buttons, so the Remove button ends where the window's content ends at any font size and no longer reaches past it. ([e48e98b](https://github.com/MoonHug-Editor/moonhug/commit/e48e98bf319084967c22cda2a57ac97d841d5085))

## [0.188.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.187.0...v0.188.0) (2026-12-06)

### Features

* **physics2d:** the physics2d sample shows buoyancy and one-way platforms. Beside the machine, a pool with a BuoyancyEffector2D floats a light and a heavy crate at their own depths, sinks a stone and floats a raft flat, and a click lifts a body. A hopper box hops up through two one-way ledges with PlatformEffector2D, lands on each, slides off the icy top ledge and back to its start. The physics2d docs describe both and no longer list buoyancy and one-way platforms as missing. ([ec1eff1](https://github.com/MoonHug-Editor/moonhug/commit/ec1eff132e82b1a74616e6b4773dde8b35e93274))
* **physics3d:** a convex MeshCollider can take any mesh as its hulls. Pick a mesh in the Hulls list, or a part dropped on the row, makes one part of any model one hull, so a low-poly collision mesh beside the visible one is enough and no file needs computing. A whole model still gives one hull per mesh. The editor's list of hull files reads every model's .meta once and then only the .meta of a model that changes, arrives or goes, and a model change drops only its own meshes' cached hashes, so a reimport no longer rereads the whole project. ([fa468cc](https://github.com/MoonHug-Editor/moonhug/commit/fa468cc946157e6748133cee9c572176653e3870))
* **physics3d:** hulls are ordinary mesh files. A convex MeshCollider takes a hull file, a .glb beside the model with one mesh per convex hull, so a Rigidbody carries a concave mesh and a clone or a game reads the hulls without CoACD. The collider's Hulls list offers the hull files computed from its mesh and Compute, which runs CoACD in the background, writes <model>_hulls.glb and points the collider at it. A hand-made model dropped on the Hulls row works the same way, one hull per mesh. The hull file's .meta keeps its source mesh, its CoACD settings and a hash of the mesh, so its inspector shows where it came from and whether it is stale, with Recompute, and the model's inspector lists its hull files. mh setup builds CoACD only with --coacd, since only computing hull files needs it. Hull sets, their copies in model metas and the pause of physics while a set computed are removed. The demo_prefabs helmet collider uses DamagedHelmet_hulls.glb, computed with the settings its set had. ([7e291fa](https://github.com/MoonHug-Editor/moonhug/commit/7e291fad8bf35fbbfb2aa948002c107a0995cb5b))
* **physics3d:** the physics3d sample is a ball machine with one station per 3D physics feature, and floor exhibits for the rest. The ball goes down an ice chute, bounces on a trampoline, drops through a mesh funnel, is thrown on by a motor drum, opens a trapdoor, breaks a bridge, is kicked by a walker, floats down a canal, and rides an elevator that a cannon and a bell start. A pool, a magnet, two bullet lanes and a shapes ramp show buoyancy, the point effector, continuous collision and the collider shapes, and a click pushes a body. The 3D joints are in the Physics menu with the other physics components. The physics3d docs describe the sample and no longer list buoyancy as missing. ([aa6852e](https://github.com/MoonHug-Editor/moonhug/commit/aa6852e5aaa99f933469415d199f2219e67c0ea7))
* **physics3d:** without CoACD, Compute and Recompute open a dialog that says how to build it, with a Copy Command button for make setup COACD=1, in place of disabled buttons and an inline note. The MH_COACD environment variable names another CoACD tool for the editor, so a scenario runs the editor without CoACD and checks the dialog. The CoACD build instructions live in the physics3d plugin's Hull files doc, since only that plugin uses CoACD, and the install guide points there. ([0dde7a6](https://github.com/MoonHug-Editor/moonhug/commit/0dde7a67134e318cd37cfa7a3ec8449fc4c6ea34))
* **physics:** physics2d gets one-way platforms with PlatformEffector2D. A body passes up through the platform's colliders and lands on top, by a pre-solve rule on the contact normal, the depth and the body's motion against the platform. physics2d and physics3d get BuoyancyEffector2D and BuoyancyEffector, a box of fluid that lifts each collider by the weight of the fluid it pushes aside, at the middle of its part under the surface, so floating bodies turn upright. Drag and flow slow the bodies and carry them along the fluid. ([b206dc6](https://github.com/MoonHug-Editor/moonhug/commit/b206dc6ed9c522ad36c59a77f5409acbd66deacc))
* **physics:** sliders, wheels, ball joints, live collider edits, and the 2D controller on one-way platforms. physics2d adds SliderJoint2D and WheelJoint2D. physics3d adds SliderJoint, WheelJoint, which also steers, and BallJoint, with cone and twist limits. Each joint has a gizmo, a docs page and tests. Both samples have a car on wheel joints that drives over bumps between two bumpers on slider springs, and the 3D car's antenna stands on a ball-joint spring. A collider whose fields, offset or scale change builds its shape again on the next step, a disabled collider has no shape, and a collider with no Rigidbody carries its static body along when its object moves. CharacterController2D jumps up through a PlatformEffector2D platform and lands on it. Destroying a body removes its shapes from the shape map, so a later step never reaches a shape that is gone. ([99c39b7](https://github.com/MoonHug-Editor/moonhug/commit/99c39b7ea54fc88d7191e5b93510c610713106dc))

## [0.187.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.186.0...v0.187.0) (2026-12-06)

### Features

* **mh:** make test-scenarios runs four scenarios at once, and JOBS=<n> sets how many ([10de492](https://github.com/MoonHug-Editor/moonhug/commit/10de4922c66e5e48887a70e67b346a63b40d0022))
* **physics2d:** the fan in the physics2d sample pushes with an AreaEffector2D ([5d81c38](https://github.com/MoonHug-Editor/moonhug/commit/5d81c3857c2f36ebf3b05c360932d1e4d4bedad3))

## [0.186.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.185.0...v0.186.0) (2026-12-06)

### Features

* **input_actions:** a control held at a context push or pop presses no button action until it is up ([983f5fb](https://github.com/MoonHug-Editor/moonhug/commit/983f5fb2b9e2d0eebe9cce8b76e4162a5c4758f3))
* **input_actions:** control schemes name the device in use, and a sample scene shows actions, prompts and rebinding ([6f9fd6a](https://github.com/MoonHug-Editor/moonhug/commit/6f9fd6ae17d71752d846e9323b210cabbab94843))
* **input_actions:** hold and tap triggers, generated action names, and on-screen touch controls ([10a93bc](https://github.com/MoonHug-Editor/moonhug/commit/10a93bce1aa473b6026f87b1d46d0f79f66db581))
* **input_actions:** several players read actions from their own devices, and the input library reads four gamepads ([74910c3](https://github.com/MoonHug-Editor/moonhug/commit/74910c3e2a5c16ba655c4a1add13f68edb9a3afe))
* **input_actions:** the player rebinds a mapping at run time, and the rebinds are kept in a user file ([7b2b340](https://github.com/MoonHug-Editor/moonhug/commit/7b2b340670a0b8100df938a7cfbeea84ee433038))
* **input_actions:** the sample's controls screen is a settings panel with device tabs, mouse support and a swap on conflict ([df33249](https://github.com/MoonHug-Editor/moonhug/commit/df332491156915fdbeb4278eb5e06c679c42d7ad))
* **physics:** area and point effectors in physics2d and physics3d ([7b51c37](https://github.com/MoonHug-Editor/moonhug/commit/7b51c37cece7e864dca6aae268e591a2dfad9deb))

### Bug Fixes

* **input:** the pad left moves into gamepad slot 0 when slot 0's pad disconnects, while one player plays ([e9fb2b2](https://github.com/MoonHug-Editor/moonhug/commit/e9fb2b2cab0d55bc579a76c948f78bdabd310de0))
* **scene:** the fly speed readout in the Scene window has white text on its dark plate in every theme ([d0865af](https://github.com/MoonHug-Editor/moonhug/commit/d0865af74df198605fe7135aeec44911e3999b2d))

## [0.185.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.184.0...v0.185.0) (2026-12-05)

### Features

* **editor:** the --owner-pid argument makes the editor quit when the process that started it is gone ([9028b1b](https://github.com/MoonHug-Editor/moonhug/commit/9028b1b668dda4bf98279541490ce22fc01b354c))
* **mcp:** a reply for an unknown command or window names the tool that lists them ([b3bd337](https://github.com/MoonHug-Editor/moonhug/commit/b3bd33726a31abf6aa397f72a6c390827d06b6c0))

### Bug Fixes

* **hierarchy:** a quit from inside a prefab frees the list of scenes to go back to ([21c5a66](https://github.com/MoonHug-Editor/moonhug/commit/21c5a66ab8e328fa313061d68e9c2f2e0bdd72ac))

## [0.184.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.183.2...v0.184.0) (2026-12-05)

### Features

* **editor:** Console source locations open in the script editor, theme colours ([504933f](https://github.com/MoonHug-Editor/moonhug/commit/504933f3c7a05c787e8e5023dd855959e2210e4f))

## [0.183.2](https://github.com/MoonHug-Editor/moonhug/compare/v0.183.1...v0.183.2) (2026-12-05)

### Bug Fixes

* **log:** a call stack ends at the thread start and leaves out unnamed frames ([209d1da](https://github.com/MoonHug-Editor/moonhug/commit/209d1dadd421e2474d075460a30d4f5dfdb0e1b1))

## [0.183.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.183.0...v0.183.1) (2026-12-05)

### Bug Fixes

* **log:** a debug editor's Console shows call stacks on every platform ([f07c46b](https://github.com/MoonHug-Editor/moonhug/commit/f07c46bb8cdc870171c3742b93126c373fbd284e))

## [0.183.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.182.1...v0.183.0) (2026-12-05)

### Features

* **editor:** a reload keeps the old frame on screen while the new session starts ([905156c](https://github.com/MoonHug-Editor/moonhug/commit/905156cf323f57fe0d8d740606fde71b87833b87))
* **editor:** a reload starts a new process every 40 sessions ([cc9ee28](https://github.com/MoonHug-Editor/moonhug/commit/cc9ee28f24b93778e54280de234d0b8c9862aeac))
* **editor:** a user setting makes a reload restart the process ([058f0f3](https://github.com/MoonHug-Editor/moonhug/commit/058f0f3e0788ff6100bdeabfa6323b9990336f69))
* **editor:** Alt on a Relaunch button does the opposite of the Reload setting ([e30c12f](https://github.com/MoonHug-Editor/moonhug/commit/e30c12f88617a0b5ba66859df17946d2fc5bc803))
* **editor:** reload the editor inside one process ([d271598](https://github.com/MoonHug-Editor/moonhug/commit/d271598afb70562f62ac2565e8d6c21a539d62f6))
* **editor:** the MCP tool reload replaces File/Reload, a session logs a reload report ([a7c90f9](https://github.com/MoonHug-Editor/moonhug/commit/a7c90f9db7474f67296fb78a580e57ae275b2310))
* **editor:** the reload report is one Console entry ([a702093](https://github.com/MoonHug-Editor/moonhug/commit/a702093d7323aa7e88a7e042cc8371196ec3da93))
* **host:** a debug editor's loader makes an ended session's library copy inaccessible ([020cba5](https://github.com/MoonHug-Editor/moonhug/commit/020cba5ac3e0b94616f8197b37029cae7f994c89))
* **windows:** the editor runs and reloads under the loader on Windows ([26cf744](https://github.com/MoonHug-Editor/moonhug/commit/26cf744dbf1f1fd9749d16daa2dfabe5f2092271))

### Bug Fixes

* **editor:** a hidden editor keeps every window inside its main window ([2f395bf](https://github.com/MoonHug-Editor/moonhug/commit/2f395bfe147baa9e7b7fbf783c1b6d8a4a65ab64))
* **editor:** a screenshot of the editor or one window answers in a hidden editor on Windows ([f9781cc](https://github.com/MoonHug-Editor/moonhug/commit/f9781ccd8cebdc87343173624d10550a006f7a47))
* **editor:** a session runs its library's @(fini) procs when it ends ([2773c87](https://github.com/MoonHug-Editor/moonhug/commit/2773c877a7523c2642d325002edb3daec0e2b048))
* **editor:** asset paths the Project window and file operations build use / on Windows ([e9553b2](https://github.com/MoonHug-Editor/moonhug/commit/e9553b20bec1bf36de4ab246dd6f9c3350c348b1))
* **editor:** Relaunch builds through the mh make uses ([3797b89](https://github.com/MoonHug-Editor/moonhug/commit/3797b895a08317a5ba9e772dd6e874fa89959302))
* **gfx:** a fullscreen shader keeps the pipeline its registration builds ([7c2cc55](https://github.com/MoonHug-Editor/moonhug/commit/7c2cc55ec0683503aa050293bc53eb3c08c0bf4a))
* **scenarios:** three scenarios pass on Windows, and a missing plugin skips ([036d38a](https://github.com/MoonHug-Editor/moonhug/commit/036d38a5eff95ed369a9ded7ca95e475d046a97f))
* **tween:** free the node registry and pools in @(fini) ([24bc038](https://github.com/MoonHug-Editor/moonhug/commit/24bc03836d84acacf1c253d2cd68c726e143a342))

## [0.182.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.182.0...v0.182.1) (2026-12-05)

### Bug Fixes

* **engine:** the missing shader tool message names where the tools come from on each platform ([0273e4a](https://github.com/MoonHug-Editor/moonhug/commit/0273e4af9a93a8846944f570be212a11153f7fd1))
* **gfx:** on Vulkan a mip chain stops where the shorter side reaches 1 pixel ([57219c0](https://github.com/MoonHug-Editor/moonhug/commit/57219c0fe43ab80c804d65a78b38dc572f2bf320))
* **mcp:** the shim says at once when the editor is gone, and a second mh mcp starts on Windows ([8a7995d](https://github.com/MoonHug-Editor/moonhug/commit/8a7995d7427571604ae8931c38ba68300dba34a1))

## [0.182.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.181.2...v0.182.0) (2026-12-04)

### Features

* **editor:** a GPU Debug user setting turns GPU validation off in a debug editor ([625fa9f](https://github.com/MoonHug-Editor/moonhug/commit/625fa9fba87fd578c19870dbca5731b0adf059f5))

### Bug Fixes

* **docs:** make docs builds on Windows and on current Hugo ([01bcacb](https://github.com/MoonHug-Editor/moonhug/commit/01bcacbfbd8f7f31e7bd5d8e88767ee4380623a7))

## [0.181.2](https://github.com/MoonHug-Editor/moonhug/compare/v0.181.1...v0.181.2) (2026-12-04)

### Bug Fixes

* meta ([3cfface](https://github.com/MoonHug-Editor/moonhug/commit/3cffacee00c8ddd61cafb8ac0b08f2c56c35f58b))

## [0.181.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.181.0...v0.181.1) (2026-12-04)

### Bug Fixes

* **physics3d:** hull hashes match across platforms, CoACD progress shows on Windows ([a60e4cc](https://github.com/MoonHug-Editor/moonhug/commit/a60e4cc395cdf8d824fd9aeb936c6cec72522845))
* **windows:** make runs on Windows and the editor links without icu.lib ([28f182a](https://github.com/MoonHug-Editor/moonhug/commit/28f182a4cd25e70c28834b1205cbd7d7e33c23f1))

## [0.181.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.180.1...v0.181.0) (2026-12-04)

### Features

* **windows:** add Windows support across editor and tooling ([e84aecf](https://github.com/MoonHug-Editor/moonhug/commit/e84aecfd2342db169709757b00e497fca3210e3e))
* **windows:** implement project file operations ([77d48ff](https://github.com/MoonHug-Editor/moonhug/commit/77d48ffc1820d15d5374308c0b887a7a0c226c71))

### Bug Fixes

* **build:** improve platform-aware initialization diagnostics ([c8ce8f1](https://github.com/MoonHug-Editor/moonhug/commit/c8ce8f1c9387e7cefd92fa9e6c8e9706b5977e93))
* **build:** restore editor shell compilation with current Odin ([2c70edf](https://github.com/MoonHug-Editor/moonhug/commit/2c70edfb2e09fd55b21ff2b97a8b0f1ab4bf67ed))
* **editor:** harden multi-viewport GPU resource initialization ([29c7db7](https://github.com/MoonHug-Editor/moonhug/commit/29c7db7109c9e63f82068e0143fc9ba0e3cb1d79))
* **log:** format timestamps in the local timezone ([ef68996](https://github.com/MoonHug-Editor/moonhug/commit/ef689964eca9e0fb80e32963461f774dfcb7d991))
* **mh:** detect prebuilt Windows Box2D library ([a0a78ec](https://github.com/MoonHug-Editor/moonhug/commit/a0a78ecc23f0545c1cba436d00c5da7bf5278e90))
* **mh:** restore compatibility with current Odin compiler ([40ab83c](https://github.com/MoonHug-Editor/moonhug/commit/40ab83c2ff01d3b697efc898d7ed136e32235fb9))
* **mh:** stage SDL3 runtime beside Windows binaries ([ca4e5a1](https://github.com/MoonHug-Editor/moonhug/commit/ca4e5a160e43ea247450d88c0bd0d08866fae732))
* **mh:** stage SDL3_mixer runtime dependencies on Windows ([aa35f50](https://github.com/MoonHug-Editor/moonhug/commit/aa35f5035879374cef26460c28767badaee990cd))
* **odin:** migrate Type_Info variants to pointer cases ([489db55](https://github.com/MoonHug-Editor/moonhug/commit/489db5581c9c1e927b0ddf1bd9d9814e98672ed3))
* **physics3d:** add Windows CoACD build support ([a996165](https://github.com/MoonHug-Editor/moonhug/commit/a99616556c613dd7e1c18e891d9e729f6be8dded))
* **plugins:** enable postfx package ([132a8cb](https://github.com/MoonHug-Editor/moonhug/commit/132a8cb87f3b417aafcd2f042123f68ce2fd5f69))

## [0.180.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.180.0...v0.180.1) (2026-12-04)

### Bug Fixes

* a model with per-clip import settings no longer reimports after most editor rebuilds, the settings hash writes map keys sorted so it is the same on every build and machine ([8b96821](https://github.com/MoonHug-Editor/moonhug/commit/8b968213b5395b343eefde5de1ec818f902b63df))

## [0.180.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.179.0...v0.180.0) (2026-12-04)

### Features

* a folded object row in the Animation window shows a glyph for each of Position, Rotation and Scale it animates ([2fba801](https://github.com/MoonHug-Editor/moonhug/commit/2fba8014d490556d1bcff5e88016e34119999a54))

### Performance Improvements

* an optimized build compiles a module per package and takes 10 s where it took 105 s, and the prebuild reads a folder's imports once and parses packages on threads, 0.8 s where it took 1.7 s ([7d78faf](https://github.com/MoonHug-Editor/moonhug/commit/7d78faf0ca3f57821cf5641e018319d8a76ad29d))
* sorts that run rarely or over a few items use the small cold sort, so the editor binary is 3 MB smaller and compiles faster ([084c1b1](https://github.com/MoonHug-Editor/moonhug/commit/084c1b15c706558a15989c5b54a9405954e58b7d))
* the prebuild scans the plugins' dependencies once for the manifest sync and the dependency table, so it takes 1.7 s where it took 2.6 s ([1b333db](https://github.com/MoonHug-Editor/moonhug/commit/1b333db09a1330405dab86b58f771c3c4230f464))

## [0.179.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.178.0...v0.179.0) (2026-12-03)

### Features

* the editor builds on Odin dev-2026-12, saved assets write an empty array as [], a short lanes array keeps the other lanes on, and a failed asset load frees the error's field name ([d7bf22f](https://github.com/MoonHug-Editor/moonhug/commit/d7bf22f6550331697beb8c2cf65d78d9360a7187))

### Bug Fixes

* the Lazy override test removes the material it writes, so it leaves no folder behind ([52c1d07](https://github.com/MoonHug-Editor/moonhug/commit/52c1d07f31c35170c65f0668221f1ceaceb9a24a))

## [0.178.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.177.0...v0.178.0) (2026-12-01)

### Features

* Lazy fields name assets the export ships but scenes do not load, code loads them in the background or at once and releases them, and the loading sample's wardrobe shows skins loading and leaving memory on a status line ([b35b782](https://github.com/MoonHug-Editor/moonhug/commit/b35b782cd6b48036f92ab57d6a6c52d99770dcac))
* the package inspector shows a padded header and three tabs, Description, Dependencies with Needs and Used by foldouts, and Samples, every plugin has a short description, and the content roadmap parks milestones 3 and 4 ([0a686fa](https://github.com/MoonHug-Editor/moonhug/commit/0a686faf7b97159859571b9f6088d62bb422f70a))

### Bug Fixes

* a Lazy field is written under the key $lazy, which no field can be named, and its picker offers no embedded asset and no sub-asset ([5822fa8](https://github.com/MoonHug-Editor/moonhug/commit/5822fa8c8cc1fd01f2057c714c9d615454d07689))
* asset_load_now and asset_loading cover the files an asset names, and tests cover undo and prefab overrides of a Lazy field ([56ca0c0](https://github.com/MoonHug-Editor/moonhug/commit/56ca0c0832daa432de38e8310ea4dde0f21e99e7))
* ols.json defines the moonhug collection, so go to definition resolves moonhug: imports ([63eaadd](https://github.com/MoonHug-Editor/moonhug/commit/63eaadd1047082c9f75e3e462218b8c65e763fa3))
* Stop restores the scene Play started from when the game loaded another in its place, the loading sample's scenes are named demo_loading and demo_loading_autoplay, and each level starts with one enemy ([2691e09](https://github.com/MoonHug-Editor/moonhug/commit/2691e09ed70ffc1b17ec7944c06e7ac1e16789c2))
* the essentials plugin keeps only the default pipeline and render layers loaded, and a game frees primitive meshes and the default material with the scenes that use them ([ed9ed4b](https://github.com/MoonHug-Editor/moonhug/commit/ed9ed4b8384f4fb7b52b44f52412f7c483a2fb23))
* the package inspector's tabs draw no background behind their content ([9ee2c50](https://github.com/MoonHug-Editor/moonhug/commit/9ee2c5015024683b2831377cebd91f407d842a57))

## [0.177.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.176.0...v0.177.0) (2026-12-01)

### Features

* a game frees every asset type at count 0, prefab files with their own materials, mixers and hull sets included, while resources folders and the defaults plugins use from code stay loaded ([9c47ded](https://github.com/MoonHug-Editor/moonhug/commit/9c47dedf40d40d06e9d297c8be8a271cd7296c72))
* a game frees the textures, models and audio clips whose count reaches 0 at the end of the frame, and unloading a clip stops only its own one-shots ([536d010](https://github.com/MoonHug-Editor/moonhug/commit/536d010dd046753837740d70242ef0d9236b5828))
* a Loaded Assets window and a loaded_assets MCP tool show every loaded file with its size and count, and a loading sample with a scenario proves levels and spawned prefabs free their assets and memory comes back ([9a7edc0](https://github.com/MoonHug-Editor/moonhug/commit/9a7edc03aab77bbc49034bec34f591a292997ea6))
* a scene still loading holds the assets its load asks for, and the assets a load proc asks for are recorded as references; docs: the content roadmap counts per scene instance and frees an asset at count 0 ([6402063](https://github.com/MoonHug-Editor/moonhug/commit/64020636caff15d742d223ac876bc846796b8d3d))
* an asset manager in libs/assets keeps a table of the loaded asset files with their type, size and references, and every runtime cache reports what it loads and drops ([d4cc664](https://github.com/MoonHug-Editor/moonhug/commit/d4cc664ee7d886573412b0cbb626471309f97423))
* an image inside a model has texture settings of its own, edited under the model's import settings ([a0eae59](https://github.com/MoonHug-Editor/moonhug/commit/a0eae593e4150055b305ad3c5eb79334dd14e47a))
* asset types declare @(asset_load) and @(asset_unload) procs, owned by the asset manager, and an asset changed in the editor goes through its unload procs ([266192f](https://github.com/MoonHug-Editor/moonhug/commit/266192f01184fc6af52b584f75641769608ed0e7))
* every loaded asset file has a count, a level keeps one of its scene file and a spawned prefab one per instance, and a game logs the files whose count reaches 0 ([5db914f](https://github.com/MoonHug-Editor/moonhug/commit/5db914fec77dd44070827506bef0f452452fafd0))
* physics materials, hull sets and audio mixers load with the scene that names them, and a docs page tells game code when to load and release assets itself ([4f1b67d](https://github.com/MoonHug-Editor/moonhug/commit/4f1b67d4eb431278b0055341185d30fac538cc55))
* Play mode counts and frees assets the way a game does, while the assets loaded when Play starts stay loaded through the run and Stop ([81cd895](https://github.com/MoonHug-Editor/moonhug/commit/81cd895de0c6e128e84f320e92c467e7d504575a))
* prefs and user files in the user data folder, and a save plugin for game save slots ([6046819](https://github.com/MoonHug-Editor/moonhug/commit/60468191db95b57bdfe36b6fab5b560c85a5880e))
* save_sample, a capsule on a grid whose cells change when stepped on, saved and loaded per actor, with the keys and a status line on a canvas, and function keys reach a game through the MCP input tool ([3801b7a](https://github.com/MoonHug-Editor/moonhug/commit/3801b7a954ea656dfb791e8dcaa2f4beb43b8c61))
* Skeleton's show_bones draws its bones in the Scene view ([f07d36a](https://github.com/MoonHug-Editor/moonhug/commit/f07d36a3ab90307eac9762c06124f2c455b1ac78))

### Bug Fixes

* a failed Play start returns to edit mode, a file's wait at count 0 restarts each time it reaches 0, files that name each other load once and both reach 0, and the loading sample's autoplay waits for the project's unload delay ([cafb758](https://github.com/MoonHug-Editor/moonhug/commit/cafb758c537eb47271cd57bc98eb8249d0a3eff7))
* an asset waits the Assets unload_delay (5 s) at count 0 before a game frees it, plugin defaults are kept with what they name, Play fires ExitingEditMode once, unknown scenes give their counts back, and reference bookkeeping takes one lookup per reference; a loading sample autoplay run checks a real build ([c45f58d](https://github.com/MoonHug-Editor/moonhug/commit/c45f58d1b60604275a52d1595d2ac7f7a6e9947b))
* objects on bones follow a pose written after the frame's update, so in play mode they follow the Animation window's preview ([6afadff](https://github.com/MoonHug-Editor/moonhug/commit/6afadff50fba7b0c48fe4319e63c3a6f4ef8ba57))
* the rigging demo's characters draw with the model's own materials and hold no props from the animation demo ([d856604](https://github.com/MoonHug-Editor/moonhug/commit/d856604e20e261dce808bceae280eefda4924502))

## [0.176.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.175.0...v0.176.0) (2026-11-29)

### Features

* a bone name field is a dropdown of the bones of the skeleton its component works on ([496d70b](https://github.com/MoonHug-Editor/moonhug/commit/496d70b1c55ec50a9b01ba6a428a7cda0efcb9ea))
* a clip row names a bone after a ¤ mark so an object of the same name is its own row, and a model's import strips a namespace from its bone names by default ([786f692](https://github.com/MoonHug-Editor/moonhug/commit/786f69220c34feb060e68c1891e12a02c183f80a))
* a dropped model is the object extraction writes on the model's sub-assets, Duplicate copies a sub-asset into a file of its own (a model's clip included), and BoneAttachment gets a bone glyph ([da5950e](https://github.com/MoonHug-Editor/moonhug/commit/da5950e3f4d595c98ce7e6c0a296b8386628fde0))
* a model clip leaves out rows that rest for the whole clip, key reduction is a clip import setting, and a skinned renderer and the Animation window survive a reimport of their model ([e509420](https://github.com/MoonHug-Editor/moonhug/commit/e5094207c1084983bb346c97499bc2e6dd587d30))
* a model's glTF materials and the images it holds are sub-assets of the model, a dropped model draws with them, and an export ships what a shipped sub-asset file names ([6507513](https://github.com/MoonHug-Editor/moonhug/commit/6507513d310123e58316a0d8b6c886557d13f0f1))
* a model's preview in the Project Inspector draws with the model's own materials ([8c1e4db](https://github.com/MoonHug-Editor/moonhug/commit/8c1e4db4b8354f4dae75beff6494799c0f8e93c2))
* a model's Skeleton sits on its root object, the nodes above the bones fold into the top bone, and a clip names a bone by its name ([37537b7](https://github.com/MoonHug-Editor/moonhug/commit/37537b77dca7ef1c4248e07c3c9279ed8a97e62a))
* a Skeleton component holds a character's bones as one list, a BoneAttachment ties an object to a bone, and a skinned model imports with no object per joint ([a702f92](https://github.com/MoonHug-Editor/moonhug/commit/a702f92198c49d79d05b3b4986d40e5734958c2b))
* a skinned model keeps its bones as a skeleton sub-asset, TwoBoneIK and SpringBones work on a skeleton's bones, and humanoid roles find a limb from bone names ([ad5b2eb](https://github.com/MoonHug-Editor/moonhug/commit/ad5b2ebe788a4ced2fe5e606d5fbb99b83306f31))
* object rows in the Animation window alternate between two band shades ([8fe3fa1](https://github.com/MoonHug-Editor/moonhug/commit/8fe3fa105440a9fbe9b6c92bee9e8870658e686d))
* the Animation window orders and indents its rows by the hierarchy, marks object rows as headers, and shows a glyph for each row and for what an object animates ([a2918fd](https://github.com/MoonHug-Editor/moonhug/commit/a2918fd72724b62b0df313825b7ce9df11ae9a58))

### Bug Fixes

* a thumbnail is redrawn when its asset's import changes, not only its file, so a model's thumbnail shows the materials its import makes ([8b5d2b4](https://github.com/MoonHug-Editor/moonhug/commit/8b5d2b40fb0a71c6b813659050c13ed982904118))
* inspectors UX ([b851117](https://github.com/MoonHug-Editor/moonhug/commit/b851117d98e548b0f894f2bf0cfa83dae748ca10))
* menus and popups get their own roomier padding while windows keep theirs, and a Hierarchy row's lock shows only over its column ([ce0de9c](https://github.com/MoonHug-Editor/moonhug/commit/ce0de9c500b40ed692fdd616dd6bdf669fb9ce00))

### Performance Improvements

* a canvas is checked and built once a frame at the frame's build point, and canvas_rebuild asks for one in the same frame ([b55cd4f](https://github.com/MoonHug-Editor/moonhug/commit/b55cd4f232549ab7661ddf9cb71a091452b73c15))
* a playing clip samples its rows with a key cursor and a direct rotation blend, and reading a row's keys no longer builds an error message every call ([0007819](https://github.com/MoonHug-Editor/moonhug/commit/0007819d9d9f056910651508b0a06afca53f9b6b))

## [0.175.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.174.0...v0.175.0) (2026-11-26)

### Features

* Inspector rows start under the header's fold arrow, a foldout's arrow sits left of its label, and a per-axis bool field is one row of X Y Z checkboxes ([9762b00](https://github.com/MoonHug-Editor/moonhug/commit/9762b0001d62de5f5180e4b34727e3786aa1f5af))

## [0.174.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.173.1...v0.174.0) (2026-11-26)

### Features

* a color row in the Inspector is one wide swatch that opens the picker ([90098ab](https://github.com/MoonHug-Editor/moonhug/commit/90098abb6ab465a6f197e5652913532108963026))
* asset preview gets studio light with a sky and a shadow, a shader ball as the default material shape, a light that turns with Shift+drag, texture channels and mips, an info line under the picture, and the material preview for a scene's sub-asset materials ([4f139b4](https://github.com/MoonHug-Editor/moonhug/commit/4f139b4f90f81f21a46efd8d2141435411b53919))
* Inspector show_if field tag,  @(component={icon=...}), list's row shows its length ([069cbf0](https://github.com/MoonHug-Editor/moonhug/commit/069cbf0370c5daa14387c26bb5125f3d40891ecb))
* the Inspector draws its rows in Roboto Light and its header names in Medium ([baf8e26](https://github.com/MoonHug-Editor/moonhug/commit/baf8e26acae3b4430044ce5cdc1fb49b40aae806))
* the Inspector shows field names as words and packs its rows closer ([e10ec80](https://github.com/MoonHug-Editor/moonhug/commit/e10ec801f0cb41ca24914d8e0809665cbde931f0))

### Bug Fixes

* a list's length shows in brackets, and the Scale link button sits at the label column's end ([281ac19](https://github.com/MoonHug-Editor/moonhug/commit/281ac191ff7b0b48fcc445cd50d3090cff0567c4))
* Alt held on a handle drag no longer moves the Scene camera, and the Handles tool's tooltip is its name ([782bb15](https://github.com/MoonHug-Editor/moonhug/commit/782bb15ee5ad761c8f7f13e0ff12500794af4dd9))

## [0.173.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.173.0...v0.173.1) (2026-11-25)

### Bug Fixes

* the debug editor exits with no leaks and reports each one by place, stack traces only with MH_LEAK_TRACE=1 ([a602d74](https://github.com/MoonHug-Editor/moonhug/commit/a602d74f2b19da8254da5f7ef02821d6b8f86e55))

## [0.173.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.172.0...v0.173.0) (2026-11-25)

### Features

* OPT=speed builds the editor or a game optimized, and fix build warnings ([ffb0100](https://github.com/MoonHug-Editor/moonhug/commit/ffb01000aaadfb616d3c25f68e28c56081f2bcf7))
* raycasters are declared with @(pointer_raycaster), and the physics2d sample's balloons take the pointer ([5dcddab](https://github.com/MoonHug-Editor/moonhug/commit/5dcddabbd73f0d49480cebfc6c3e2d3d344bbd04))
* the compiler reports unknown attributes, from the prebuild's list of declared ones ([449b1de](https://github.com/MoonHug-Editor/moonhug/commit/449b1de6ab39d8def547042325c925792517603f))
* the physics2d sample is a machine a marble goes around ([1c0a0d2](https://github.com/MoonHug-Editor/moonhug/commit/1c0a0d26377796fe2e476d80fe9b94bd158d7482))

### Bug Fixes

* make no longer rebuilds its build tool on every command, and a build prints how long it took ([02a60a3](https://github.com/MoonHug-Editor/moonhug/commit/02a60a3738431e323ff6cd9c89922e637ae99f28))
* tests and linker warnings ([409a425](https://github.com/MoonHug-Editor/moonhug/commit/409a4258167dccbd1915bc310017901a0c8bc5a4))
* the debug editor exits with no leaks, and its report names one repo line per leak ([41378ed](https://github.com/MoonHug-Editor/moonhug/commit/41378edc99f451d2f57437b40db525c588034612))

## [0.172.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.171.0...v0.172.0) (2026-11-24)

### Features

* Cut, Copy, Paste, Duplicate and Delete act on the whole selection in the Hierarchy and the Project window on one key each, and a move onto a taken name asks first ([612be0a](https://github.com/MoonHug-Editor/moonhug/commit/612be0ab3bed23f9017005fbd829688372ca39e3))
* files dragged in from the OS file browser are copied into the Project folder under the pointer ([09b6e59](https://github.com/MoonHug-Editor/moonhug/commit/09b6e59673bdec935f54d823a5be40bad27c469e))
* the Project window draws only its visible rows, moves files and folders by drag, and selects cells with a band ([82994b6](https://github.com/MoonHug-Editor/moonhug/commit/82994b66cb5ac3a17ba67adab33e7a7b42d770d3))
* the Project window has a one-column layout, a material shows on a sphere in its thumbnail and its preview, and the Console draws only its visible rows ([cee9fed](https://github.com/MoonHug-Editor/moonhug/commit/cee9fed054ee4276534fa15fd8fa13dc21eef7f0))
* the Project window pins folders, filters in place with the search words, shows a thumbnail for a model, and a move or a rename is an undo step ([1e3a59f](https://github.com/MoonHug-Editor/moonhug/commit/1e3a59fbc87545bd0f92bbd0600bd39ae982a0e3))

### Bug Fixes

* Escape closes the innermost open menu or popup ([69bb79f](https://github.com/MoonHug-Editor/moonhug/commit/69bb79f525f9de561aefde8a235f09e91cae0eff))
* lock tooltip ([8f3a366](https://github.com/MoonHug-Editor/moonhug/commit/8f3a366e95c305445403f6b2525062ea52ba8b33))

### Performance Improvements

* a bound clip's rows are slot numbers in a running game, with no path lookup per row per frame ([6563efa](https://github.com/MoonHug-Editor/moonhug/commit/6563efad8422ac1c91421d7a1d085b0b7410174f))
* an animation output binds once in a running game, a skeleton's joints are computed in one pass, and the sprite collector skips a scene with no sprites ([253f202](https://github.com/MoonHug-Editor/moonhug/commit/253f202fbcc278e6d9a5b25f963b5cd7b01f224e))

## [0.171.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.170.0...v0.171.0) (2026-11-23)

### Features

* a UiMask cuts with a radius per corner and every mask above a node keeps its own shape, shaders get the clip by themselves or by hand as the project's UiMask setting says ([3818309](https://github.com/MoonHug-Editor/moonhug/commit/38183099fad67e84ffecb2de941d0adc6e6bef5c))
* LayoutElement and expand for LayoutGroup, ContentSizeFitter, AspectRatioFitter and CanvasGroup ([d28571e](https://github.com/MoonHug-Editor/moonhug/commit/d28571e1bb36940fd77d73e06ebd78ecca4c2d92))
* mhgui InputField and Dropdown, and the bridge's keys and text reach a game in Play ([2577ee4](https://github.com/MoonHug-Editor/moonhug/commit/2577ee4dcbf615c5d5924ae847beb4293ece4fad))
* mhgui RawImage, a grid's start corner and axis, and UiPolygon points dragged in the Scene window ([426eb2f](https://github.com/MoonHug-Editor/moonhug/commit/426eb2f73066fd34242c75af92ab4e3585824a86))
* mhgui ScrollRect and Scrollbar, with a Scroll View menu item and a scroll view in the sample scene ([b0f0801](https://github.com/MoonHug-Editor/moonhug/commit/b0f080160f59de20700871586870d354799cbd34))
* mhgui Shape draws a rounded rectangle with a border, a gradient and shadows with no sprite, a UI quad carries its own shader values and equal ones share a draw call, and a mhgui sample scene ([f0d7af4](https://github.com/MoonHug-Editor/moonhug/commit/f0d7af484ed6c57486b5edde71620896e775c895))
* mhgui Toggle, ToggleGroup and Slider, and Button shares one Selectable part with them ([25e1a64](https://github.com/MoonHug-Editor/moonhug/commit/25e1a64e602ed7d191a9ad070bf9cdf7ab50e5e5))
* one comp_on_pointer proc for UI nodes and for colliders, found by a raycaster on a camera ([e6fe1b0](https://github.com/MoonHug-Editor/moonhug/commit/e6fe1b095e8a41b4b55221d31b4cf5f2edf0928d))
* rich text tags on a Text: bold, italic, underline, strikethrough, colour and size for parts of one string ([7a75ff1](https://github.com/MoonHug-Editor/moonhug/commit/7a75ff1c58892a3e3639fe39c2aaf261c9f9c745))
* the Hierarchy draws only its visible rows, with a lock gutter, scene header rows, override marks and drop lines that show depth ([38b5149](https://github.com/MoonHug-Editor/moonhug/commit/38b5149b6b146bfd67256da255583013d5e7f66f))
* the pointer hits UI by shape and by a sprite's alpha, and each finger on a touch screen is a pointer ([bf9a51c](https://github.com/MoonHug-Editor/moonhug/commit/bf9a51c87f8ea14ccba50fa086a8def127b9c88f))
* the Scene view zooms toward the pointer, with the wheel and with the zoom drag ([190e7ae](https://github.com/MoonHug-Editor/moonhug/commit/190e7ae8844dffa309c8486c7a834c600d9fcadf))
* Tracy profiling behind a build switch, PROF=none, zones or all ([ea5f36d](https://github.com/MoonHug-Editor/moonhug/commit/ea5f36d25202541306bab1d104fa8a831f68ae47))
* UI pointer events for any component with comp_on_pointer_ui, HitArea, Button written with them, a Button tints its whole Shape, and the bridge's mouse input reaches the game in Play ([3e03663](https://github.com/MoonHug-Editor/moonhug/commit/3e03663cb882999d061f3139044445a1b184b0f1))
* UI quads take free corners and a colour per corner, with a Filled Image, UiPolygon and gradient, shadow and outline effects ([c50cdb5](https://github.com/MoonHug-Editor/moonhug/commit/c50cdb5e9d10cb01279a49b65c641830286dc5d7))
* UiMask clips by a sprite's alpha, and controls name their navigation neighbours ([577fa6b](https://github.com/MoonHug-Editor/moonhug/commit/577fa6bdfdfee7389bd36a74c7699834dc29adc5))
* UiMask clips the UI nodes under it in the shader with no extra draw call, mhgui Shape is UiShape, a Button dragged off while pressed looks released, the bridge keeps the mouse position between input scripts ([c1d3507](https://github.com/MoonHug-Editor/moonhug/commit/c1d3507c27c66302b0df6cf78f2fde21437b4ca1))
* UiMask has round corners with a choice of corners and a soft edge, and a node is cut by every mask above it ([902c869](https://github.com/MoonHug-Editor/moonhug/commit/902c86970c0cb696c66368e6f45f9e3925425488))
* UiShape draws an ellipse, a polygon or a star, and controls show their state by a sprite swap or an animation ([cce290e](https://github.com/MoonHug-Editor/moonhug/commit/cce290e80a610ec462c4d27518814f49fd640d41))

### Bug Fixes

* performance fixes ([a135653](https://github.com/MoonHug-Editor/moonhug/commit/a1356535726f8716ce096910ce0fab88a84a1ec1))
* the slot row names the transform type through core, so the shell builds with no plugins ([0fe9d62](https://github.com/MoonHug-Editor/moonhug/commit/0fe9d621de7cebedbf389d920e5049d74913e7e6))

### Performance Improvements

* a canvas keeps its rects and quads until something under it changes ([ec2b7a1](https://github.com/MoonHug-Editor/moonhug/commit/ec2b7a1c6481934d417b49d07b17b93a93e4b749))
* profiler zones from the generators and plots of the render counters, and a pool walks only its slots in use ([04b92e0](https://github.com/MoonHug-Editor/moonhug/commit/04b92e06dea52e6dd0907f0879bc48c9c157e371))

## [0.170.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.169.0...v0.170.0) (2026-11-19)

### Features

* arrow keys nudge the selection in 2D and orthographic Scene views, overlap and shape cast queries in physics3d and physics2d, a change of render layers asks whether the children take them too ([0226dab](https://github.com/MoonHug-Editor/moonhug/commit/0226dab67216862bc0a45c52277aec7dc57c9131))
* Console row menu copies entries, the move handle shows the distance moved, mouse side buttons, transform_find by path and by name, the editor's state is saved every few seconds while it runs. Scenarios drive the debug editor, so a free through the wrong allocator fails them ([5713a1e](https://github.com/MoonHug-Editor/moonhug/commit/5713a1e187141f3726171cb1a38bef6a1fe941f4))
* Scale row link keeps proportions, objects made from the Scene view's menu land where it was opened, Hierarchy locks objects against picking, Scene camera preferences with saved fly speed ([407c009](https://github.com/MoonHug-Editor/moonhug/commit/407c0095d67e18f266aa94c0e1017e64b2f7a1fa))

### Bug Fixes

* damaged shader artifact counts are refused, unloading the active scene activates another, MCP shim watcher frees its memory, waveform and clip remap list edge cases. feat: AudioSource rolloff modes, mp3 and ogg kept compressed at import, input action dead zone ramps from zero ([c70e7c0](https://github.com/MoonHug-Editor/moonhug/commit/c70e7c033ae949c3e2d432a0e63dc624a1316b99))

## [0.169.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.168.0...v0.169.0) (2026-11-18)

### Features

* Audio Mixer asset with groups, volumes and low pass, high pass and duck effects, per-source filter components, AudioOcclusion behind walls, looping sources loop ([e205ead](https://github.com/MoonHug-Editor/moonhug/commit/e205ead17fb948255e4b8ef63fe86d81739367d6))
* CharacterController and CharacterController2D move objects by code along walls, up slopes and steps, and say when they stand on the ground ([d655fb9](https://github.com/MoonHug-Editor/moonhug/commit/d655fb9d62f4299d43b8ef2e0b9e50a6a24fa010))
* Measure tool (M) in the Scene view measures between two points, in pixels on a UI canvas ([e63ec13](https://github.com/MoonHug-Editor/moonhug/commit/e63ec1311a8e3ecc6c32f69eb912f774308a4fe9))
* RectTransform z_index sets draw and hit order in a canvas, Buttons take arrow keys, d-pad and stick to move the selection and Enter, Space and the gamepad to click ([ca3e8ce](https://github.com/MoonHug-Editor/moonhug/commit/ca3e8cec2506d87a14a56e537f989892413ee34d))
* rigging plugin with TwoBoneIK, SpringBones and SpringBoneCollider, and a sample scene showing each next to the same setup without it ([4313b60](https://github.com/MoonHug-Editor/moonhug/commit/4313b60e89d44d5384c4bc251cd8430cda20cce7))

### Bug Fixes

* item_rect finds text in a window whose title changed and gives a match its own rectangle, checks that an exported game ships and loads its audio mixer ([902f0b4](https://github.com/MoonHug-Editor/moonhug/commit/902f0b45993a06a39c2cb2c00c7484bc4190f402))

### Performance Improvements

* skinned meshes posed in a frame are sent to the GPU in one submit ([87c82ff](https://github.com/MoonHug-Editor/moonhug/commit/87c82ffcc5e1f08a44ecba6d21874c6fcbf509fa))

## [0.168.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.167.0...v0.168.0) (2026-11-17)

### Features

* assets dragged into the Scene window or the Hierarchy become objects, @(asset_on_drop) ([8048db8](https://github.com/MoonHug-Editor/moonhug/commit/8048db86563c08f1d00900a736a2a057788d16da))
* bloom spreads through a chain of ever smaller images, scatter sets how far ([4c3bd0a](https://github.com/MoonHug-Editor/moonhug/commit/4c3bd0a2e8f8a024ff952fa592313c2be34be037))
* drag and drop is one payload and @(drop) rules per place, objects dropped on a Project folder become prefabs ([fc44c34](https://github.com/MoonHug-Editor/moonhug/commit/fc44c3483a0d5203c01a7d552cb02c1c7e45760f))
* GameObject > Create Prefab, the selected objects become prefab files and their instances take their place ([9c8b3be](https://github.com/MoonHug-Editor/moonhug/commit/9c8b3becb7249000e107047a6e7f2db3e186b3d3))
* hinge, distance and fixed joints for physics2d and physics3d ([7a0a619](https://github.com/MoonHug-Editor/moonhug/commit/7a0a619ee11dc503778b08164967d88c85fd998b))
* node canvas box select, collapsed nodes, and a link dropped on empty canvas offers nodes to connect ([3f9f6eb](https://github.com/MoonHug-Editor/moonhug/commit/3f9f6eb02f1b85d9a712f4d00503afe52711fcd5))
* the Hierarchy's open rows and the Scene camera are kept per scene, searches ignore underscores, hyphens and spaces ([6323fa4](https://github.com/MoonHug-Editor/moonhug/commit/6323fa416c9004c2d01eb2ec078ae30ad5090c56))

### Bug Fixes

* no lid collision warning when a redone prefab instance meets ids its undone content left behind ([34d70fa](https://github.com/MoonHug-Editor/moonhug/commit/34d70fa392efe92480c7a3c8f3da568207421708))

## [0.167.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.166.0...v0.167.0) (2026-11-16)

### Features

* a Blackboard entry holds a Blackboard_Value union, other plugins add value types ([6bb9495](https://github.com/MoonHug-Editor/moonhug/commit/6bb94950722530187d260128be23bdd422f05eac))
* a connected slot shows the entry's value and where it comes from, inline arrays have no foldout ([e2ffecd](https://github.com/MoonHug-Editor/moonhug/commit/e2ffecd82e51e5142ea85e418b772920540855a6))
* a slot's origin pings the object that holds the entry, a double click selects it ([d072f59](https://github.com/MoonHug-Editor/moonhug/commit/d072f596f47c8b2dfab6dd35d027543f715ea984))
* animation events, named moments of a clip that components on the playing object act on ([733ec2a](https://github.com/MoonHug-Editor/moonhug/commit/733ec2ad2df21a978e146e744291a501d48e0228))
* blackboard entries are connected by a stable id, a rename breaks no connection ([1ebf741](https://github.com/MoonHug-Editor/moonhug/commit/1ebf74194fa3155831a6b5355b1df54c746deb11))
* blackboard plugin, named values authored on a component for the slots under it ([4217289](https://github.com/MoonHug-Editor/moonhug/commit/42172897ec777af67338555c6154108342778552))
* one-shots share a pool of tracks and play at most 64 at once, physics3d.raycast ([81c9347](https://github.com/MoonHug-Editor/moonhug/commit/81c93476412c6c12ca73b26f0fb373fb872fbbca))
* slots demo scene, cubes reading inline values, the game's entries and Blackboards ([8b39273](https://github.com/MoonHug-Editor/moonhug/commit/8b39273f1db4ed0c0535655734f819f4fe25cc77))
* slots, a field that takes its value inline or from a dictionary the game fills ([9fca88b](https://github.com/MoonHug-Editor/moonhug/commit/9fca88b23f19370b9991071dce739f2ba24b1dc5))
* slots.write sets the entry a slot is connected to for every reader of it, blackboard.get reads an entry by name ([8443378](https://github.com/MoonHug-Editor/moonhug/commit/8443378567a7a22ae2b3f9ba7688c4fedd9bc940))
* streamed audio clips, orthographic Camera, physics2d.raycast ([bc9a07a](https://github.com/MoonHug-Editor/moonhug/commit/bc9a07a85655512a7bc71b5445832eaa3cdaab0e))
* union variants can be literal types, saved by their text ([f7330a0](https://github.com/MoonHug-Editor/moonhug/commit/f7330a0c0563ee666d1277178ae3610b906d1acd))

### Bug Fixes

* a connected slot's label is drawn as any row's, only its value is dimmed ([2d8ce8e](https://github.com/MoonHug-Editor/moonhug/commit/2d8ce8e16a7e95da69a68ece65a1aead968c0155))
* bug fixes ([5278b30](https://github.com/MoonHug-Editor/moonhug/commit/5278b3084a833e2ed40c6e64b8e19602e7b4f773))
* imgui commands that draw nothing are dropped before the GPU, Metal stopped the editor on them ([8069e4c](https://github.com/MoonHug-Editor/moonhug/commit/8069e4c553cc6d7f8ebae64d3075075948b88673))
* slots review, a write makes no entry, the link button reverts a connection override ([df279d0](https://github.com/MoonHug-Editor/moonhug/commit/df279d08832baadd02d3e86cd8b9487f19cd6a33))
* spawned prefabs keep the references between their own objects, override capture indexes the prefab once ([a534366](https://github.com/MoonHug-Editor/moonhug/commit/a534366e03fc7e35fc812ad335a6c69073cd6ca0))

## [0.166.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.165.0...v0.166.0) (2026-11-15)

### Features

* Tween Graph follows the selection, locks per copy and saves its pick ([08558fd](https://github.com/MoonHug-Editor/moonhug/commit/08558fdfc6c443d26d85755efe9aa5fc9d2f212d))

## [0.165.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.164.0...v0.165.0) (2026-11-15)

### Features

* one shared node canvas with a mini-map, Tween Graph panes ([4a58761](https://github.com/MoonHug-Editor/moonhug/commit/4a58761eb26acc470284aae07636788196c20fb3))
* time package, tween targets, node subject overrides the run's ([e4881f2](https://github.com/MoonHug-Editor/moonhug/commit/e4881f2e08a927cda7e86ebc6a7f6bf5c26a1274))
* tween graph nodes show each fact on its own row, skipped nodes faded ([0d6298e](https://github.com/MoonHug-Editor/moonhug/commit/0d6298e3a095bea95fce2604f65bffdcadbfe68b))
* tween runs have a handle, easing, cycles and clocks, engine time with one time scale ([5be10fb](https://github.com/MoonHug-Editor/moonhug/commit/5be10fb0729b034c92726c7984018cb23077a510))
* tween settings as an inspector field, tween demo scene ([86223c0](https://github.com/MoonHug-Editor/moonhug/commit/86223c007ef5ae0d1c62a7baa531a23a58eb91f6))
* tween_sample, authored shake, field and event nodes, preview and the Tweens window ([a87685f](https://github.com/MoonHug-Editor/moonhug/commit/a87685f71ab2a8665b4f00c7218f31d45b9cb7f3))

### Bug Fixes

* a tween preview poses the world only for the render, and no-plugins build ([c43ec1e](https://github.com/MoonHug-Editor/moonhug/commit/c43ec1ee93cc9f94c5f5a2a5290ebd699788709f))
* tween node subject shows its object, reference fields accept a dropped object ([ee68999](https://github.com/MoonHug-Editor/moonhug/commit/ee689991e22932b17cff298d11e92ceec28edcb1))

## [0.164.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.163.1...v0.164.0) (2026-11-13)

### Features

* async scene loading, a scene load preloads the scene's assets, fix: an untouched prefab instance saves no override for the prefab's own sub-asset ([f6fd1d2](https://github.com/MoonHug-Editor/moonhug/commit/f6fd1d2581b6ca72cb2a150510e5ca4617989bf2))
* async scene loading, assets load on worker threads ([7c0104d](https://github.com/MoonHug-Editor/moonhug/commit/7c0104d35ffbfd4d89e63a1e2be3d0be4675a94d))
* every sub-asset is a search result, Project window keys ([42fddb0](https://github.com/MoonHug-Editor/moonhug/commit/42fddb0aa5a969ea949fb684d122c07c954d3f70))
* Hierarchy filter finds objects by component, startup opens in the theme's colours ([a3e5cca](https://github.com/MoonHug-Editor/moonhug/commit/a3e5cca504583d977ec2957d2c1ec73881b95262))
* one asset finder and one object filter for the search fields and the command palette ([45c4c0c](https://github.com/MoonHug-Editor/moonhug/commit/45c4c0cd060207c4fd2b296aedc154957b824daa))
* Project search results are a grid when the zoom slider is on the grid ([d80e87d](https://github.com/MoonHug-Editor/moonhug/commit/d80e87d8d3f600c9ba883c4ffde1f693d397b198))
* run configs name the boot scene by asset guid, the audio playback device opens at engine start ([c2b0f50](https://github.com/MoonHug-Editor/moonhug/commit/c2b0f50f886ffb42c2db358d575eb57000a23455))

### Bug Fixes

* "$" ends "t:" type name in the Hierarchy filter, part of a name is the default ([2f760d8](https://github.com/MoonHug-Editor/moonhug/commit/2f760d85778b65c578cb0f27a9c3798db124267e))
* the debug editor no longer panics at quit freeing meshes, probe lanes and fonts ([2a010a3](https://github.com/MoonHug-Editor/moonhug/commit/2a010a307a90078a3a01640353a09ea499eac971))
* thumbnails cached before the preview world fix render again ([f21108f](https://github.com/MoonHug-Editor/moonhug/commit/f21108fb0fc6c9268256039cc5020f364676b0ed))

### Performance Improvements

* scene files parse on worker threads, a load waits only for its own asset jobs ([4f2f305](https://github.com/MoonHug-Editor/moonhug/commit/4f2f30526cf4411682864f112b1c3b323b79ff36))
* the editor opens the audio device at Play, a built game at engine start ([79cd359](https://github.com/MoonHug-Editor/moonhug/commit/79cd35919e0c76451330a80eef3b9ca326379433))

## [0.163.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.163.0...v0.163.1) (2026-11-11)

### Bug Fixes

* embedded assets mark their holder edited and keep their id through undo ([cf3e53a](https://github.com/MoonHug-Editor/moonhug/commit/cf3e53afaa5357f30abe080b31c19000f73a6ac0))
* nested variants keep their base's sub-assets, Play keeps embedded assets, only types without an importer can be sub-assets or embedded assets ([fcc9373](https://github.com/MoonHug-Editor/moonhug/commit/fcc9373cedfee8ed46968e1e1c77f7f0ee900715))

## [0.163.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.162.0...v0.163.0) (2026-11-11)

### Features

* embedded assets ([e5e366b](https://github.com/MoonHug-Editor/moonhug/commit/e5e366bae352e138bc3e95436c7c30e42910b5a0))
* sub-assets in scene files ([6648d25](https://github.com/MoonHug-Editor/moonhug/commit/6648d25954b9209f2aec833479de7d4b2e8fc09e))

## [0.162.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.161.0...v0.162.0) (2026-11-10)

### Features

* editor scenario tests that drive the real editor through the bridge ([5870d34](https://github.com/MoonHug-Editor/moonhug/commit/5870d34c1c4938338128bbe506ee3c9a3b194ae0))
* window copies get unique keys, frame window locks live in the workspace ([b01703a](https://github.com/MoonHug-Editor/moonhug/commit/b01703a613582fae2fa0d69d29d0df5fa9a0b6f7))
* windows save their state, one record per window in settings and workspaces ([03a98d9](https://github.com/MoonHug-Editor/moonhug/commit/03a98d977553d76e0b00459979b6935688790908))

### Bug Fixes

* game window is a registered window now ([1f96fce](https://github.com/MoonHug-Editor/moonhug/commit/1f96fceabfa9d1fa5680ab82aca0d7b076d92e20))
* the Input Debug window is a registered window ([9dac6ca](https://github.com/MoonHug-Editor/moonhug/commit/9dac6cacee865564b073226753eefbecd8ec0be1))

## [0.161.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.160.0...v0.161.0) (2026-11-09)

### Features

* texture max_size, filter and wrap apply, texture type ([640b921](https://github.com/MoonHug-Editor/moonhug/commit/640b921a4806878bf24a87d0751dc88b7ad2c7f6))

### Bug Fixes

* locked window reopen restores its locked ref ([97d029d](https://github.com/MoonHug-Editor/moonhug/commit/97d029d41651ff4f8c60ac88d8c9047026662c0c))

## [0.160.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.159.0...v0.160.0) (2026-11-09)

### Features

* breaking. term rename view->window ([41bb1ff](https://github.com/MoonHug-Editor/moonhug/commit/41bb1ff17ca6109d983407beb5958101241f8b2a))
* scene_overlay Pivot serialized in UserSettings ([ced7666](https://github.com/MoonHug-Editor/moonhug/commit/ced7666cf1d4a719b4916dc8b03d3fc8d3d34e44))

## [0.159.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.158.1...v0.159.0) (2026-11-09)

### Features

* commands with arguments popup. fix: duplicating a prefab instance keeps its content, undo of a deleted instance restores its content once ([618a292](https://github.com/MoonHug-Editor/moonhug/commit/618a292cae5d06034fbe06ef2decb8c04c98ca15))

### Bug Fixes

* the instance records of a deleted or undone prefab instance leave the scene with it and come back with undo, so copies, undo and the hierarchy no longer slow down with each duplicate and undo cycle. The settings panel's reset is an icon in its title bar ([c8a8570](https://github.com/MoonHug-Editor/moonhug/commit/c8a8570d36b66ebaa65280792ca3463dd9514301))

## [0.158.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.158.0...v0.158.1) (2026-11-08)

### Bug Fixes

* clip settings use the import settings document's allocator (bad free after long undo/redo in a debug build), the preview world keeps one instance between frames so a clip rig or scene no longer draws into another preview ([546aed4](https://github.com/MoonHug-Editor/moonhug/commit/546aed438b72569b2a572c5798f4f3ec678dce71))

## [0.158.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.157.0...v0.158.0) (2026-11-08)

### Features

* a tool's keymap shows its keys in the status bar, @(system_settings) ([7604111](https://github.com/MoonHug-Editor/moonhug/commit/76041116b59de70e40e8814af21bddde2d6e33c6))
* command palette modes ([99a9c62](https://github.com/MoonHug-Editor/moonhug/commit/99a9c62568264691f4b5b94c5cc970a8dbc5bf7d))
* command palette ranks rows by word-start matches and recent use, commands carry help and a reason when disabled, Reset All asks first ([ddd7809](https://github.com/MoonHug-Editor/moonhug/commit/ddd7809507393047ed8e630cfbe4b51bcb7e95cc))
* ctrl+shift+t restore closed tab ([898d231](https://github.com/MoonHug-Editor/moonhug/commit/898d23147b4d0e165e12d6c9a8be355b5f309866))
* **editor:** command palette on Ctrl+Shift+A, button tooltips show the live chord, the gizmo drag is a modal keymap with Escape to cancel and Ctrl to snap ([0dcf601](https://github.com/MoonHug-Editor/moonhug/commit/0dcf60192b29b8d4b24a34c887f45711b99863a8))
* **editor:** command-first Shortcuts page with context picker, stable command ids, commands and run_command bridge tools, mac chords as binding data, conflicts logged, Maximize and the view keys as commands ([275ae60](https://github.com/MoonHug-Editor/moonhug/commit/275ae60dec757ee6b4a1ef14d857e37caf637336))
* **editor:** commands and keymaps resolve every key once per frame, declared with @(command) and @(keymap), menu shortcuts, scene tools and the flythrough converted ([0796b3b](https://github.com/MoonHug-Editor/moonhug/commit/0796b3bd60ae90a42b3ebe95add8adcb180b2e8d))
* **editor:** every view's keys are commands in keymaps, Ctrl+W closes the focused view, plain keys stay text while typing ([7fb07c0](https://github.com/MoonHug-Editor/moonhug/commit/7fb07c0fcb9112825d9c5a4d743d4d9e83497044))
* **editor:** Shortcuts preferences tab with per-developer overrides, live menu labels, conflicts shown ([c47e5b8](https://github.com/MoonHug-Editor/moonhug/commit/c47e5b8a878130a8a55de8962178e0de2f3d8a22))
* **editor:** shortcuts.json moves to the OS user's config folder, Commands reference page of every command id and keymap ([759fd79](https://github.com/MoonHug-Editor/moonhug/commit/759fd79f78d276a159711612a1a86eb9d1d29a5f))
* Quick Help is its own settings tab with a checkbox per tool ([f930fa2](https://github.com/MoonHug-Editor/moonhug/commit/f930fa2c4735c49e27dc4ccf7bed21347c54a8b6))

### Bug Fixes

* a view reopened into a Workspace goes back to the frame it left last, the workspace drops frame records for views the reopen list no longer holds, and a new window starts with no tab place to restore ([1f6fab4](https://github.com/MoonHug-Editor/moonhug/commit/1f6fab4ae05ff47bc80580481f456a60265f42c9))
* docs regex ([72448e5](https://github.com/MoonHug-Editor/moonhug/commit/72448e5ba9d1d7d00c5b9f3c2ee3c0494aacc37b))
* **editor:** audio source and light handles drag in the Handles tool only ([18d52ce](https://github.com/MoonHug-Editor/moonhug/commit/18d52ce64b8352ea89e77a26f71a5bdc8a3e639a))
* reset bindings restores defaults, hashed lookups and pointer compares, capture held per frame, Snap is one command for every handle, plain keys go to the running game, duplicate command names panic ([0635bbe](https://github.com/MoonHug-Editor/moonhug/commit/0635bbe6c3c0eb37110d4758432e6663e6555b3b))
* the Commands page links each command and keymap to its declaration, like the other reference pages ([84500c1](https://github.com/MoonHug-Editor/moonhug/commit/84500c1395cbe410590db6362786a215e84a52f8))

## [0.157.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.156.0...v0.157.0) (2026-11-03)

### Features

* **mcp:** undo_history tool lists the recorded steps and the undo cursor ([8c39f6c](https://github.com/MoonHug-Editor/moonhug/commit/8c39f6cac6288cd394f806264d3a843f85e1203e))

### Bug Fixes

* gizmo skips preview driven lanes, the preview rebinds when the shown clip's rows or lanes change ([d5100a2](https://github.com/MoonHug-Editor/moonhug/commit/d5100a28ab3b1a6c6e895702fb59900583f17927))

## [0.156.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.155.0...v0.156.0) (2026-11-03)

### Features

* **editor:** the window title and the macOS app menu title carry the version ([4910873](https://github.com/MoonHug-Editor/moonhug/commit/49108739128de31b3063994f75d39fca850cdb81))
* mcp input. version in title ([d7d597b](https://github.com/MoonHug-Editor/moonhug/commit/d7d597b6826c5eac3db133a7bb93e4a7f2e52793))
* **mcp:** input and item_rect tools drive real imgui widgets through the bridge, one step per frame, rows found by field name and text by draw data ([e183f16](https://github.com/MoonHug-Editor/moonhug/commit/e183f16cabf7b74bee291ff52b77d1e6b9350df6))

### Bug Fixes

* **inspector:** a row drawn by a decorator opens no group, so its boxes' gesture reaches the edit again ([7ff96b0](https://github.com/MoonHug-Editor/moonhug/commit/7ff96b0ba4d24d9d1512f08ba2810b2de610e593))
* **inspector:** array rebases zero the base offset without peers too, drop the dead edit pair on the vec3 pointer drawer, is_row_kind wording ([02cca7f](https://github.com/MoonHug-Editor/moonhug/commit/02cca7ffaab4e1959a1a7f7d593ad9e3ea7aad07))
* **inspector:** drawer edits open only on a row, leaf vs container decides the row edit, chain end draws every kind's row, working missing-edit check ([93ff60c](https://github.com/MoonHug-Editor/moonhug/commit/93ff60c41577ebefc7b888f614cab840ee2466e9))
* **inspector:** the inspector records the edit for every row, a provisional edit on containers with steps drops itself when inner rows record, drawers call nothing ([08365c1](https://github.com/MoonHug-Editor/moonhug/commit/08365c101fbaffabf7ab056f7fed8d801a51fc29))
* **inspector:** the row clicked when a popup opened owns it and records its writes, row harness drawer stops marking changed ([a29a177](https://github.com/MoonHug-Editor/moonhug/commit/a29a17767fe0a3997280eaff9570f43914c115d7))
* **inspector:** the row edit raises the changed flag when the value moved, drawers call nothing, 40 marks removed ([ff1e963](https://github.com/MoonHug-Editor/moonhug/commit/ff1e963081cc1f759c40db1a8c85782c8d4c87ac))
* **mh:** the MCP shim build ignores unknown attributes like every other build, so the server starts again ([39f9aab](https://github.com/MoonHug-Editor/moonhug/commit/39f9aab6cabeca75bd74f7fd0c89f24e7af7075f))

## [0.155.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.154.0...v0.155.0) (2026-11-02)

### Features

* @(asset_doc) attaches on_changed and on_saved to an asset type's document, chrome moves to inspector wrappers ([6313438](https://github.com/MoonHug-Editor/moonhug/commit/6313438b1b41af39106858ce779d80ce293b656f))
* @(canvas_graphic) and @(canvas_layout) attrs on procs ([4692a71](https://github.com/MoonHug-Editor/moonhug/commit/4692a7172cce547235501d852f7a6fa21aa2990f))
* @(importer) declares asset importers, register_importers generated into registration ([e1c5b31](https://github.com/MoonHug-Editor/moonhug/commit/e1c5b31573e9c559a27e26d65e594247b9f3c809))
* @(render_collector) declares collectors, the engine's own three included, quads_only replaces the meshes parameter ([70f916d](https://github.com/MoonHug-Editor/moonhug/commit/70f916dcf5ebce945a904fd68f2000623fbf9d85))
* **editor:** --user-dir keeps a run's layout and settings apart, the no-plugins smoke uses its own ([84564d0](https://github.com/MoonHug-Editor/moonhug/commit/84564d0c3620ec48694d36616a4f31b7656b93fa))
* **mh:** check-noplugins ignores the packages folder through prebuild --no-packages, nothing moves on disk ([d130248](https://github.com/MoonHug-Editor/moonhug/commit/d13024858824eba2cc7519ce63edd599f527a12b))
* order among hooks of one change, importer and document hook conflicts warn and pick one ([810baef](https://github.com/MoonHug-Editor/moonhug/commit/810baef910e76c10c743d976d6148c93ce8c1362))

### Bug Fixes

* docs server ignores test temporary folders, view lock docs show a plugin example ([b39727e](https://github.com/MoonHug-Editor/moonhug/commit/b39727ed2c6cc71b4b69bf805eeb3a8daa2818c8))
* the editor builds with no plugins, empty generated registrations import nothing, typed asset load requires its imports, runs the no-plugins editor for five seconds and closes it( skipped while an editor is open) ([6fe3f74](https://github.com/MoonHug-Editor/moonhug/commit/6fe3f748ad08daa1b3b593ec0d9f01afbd37c7e4))

## [0.154.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.153.0...v0.154.0) (2026-11-01)

### Features

* axis colour stripe on every vector component field, one shared helper ([4acd68c](https://github.com/MoonHug-Editor/moonhug/commit/4acd68c07264baf2af674be01a34c49cce26565c))
* **dialog:** keyboard focus with Tab and arrows, the open dialog owns the keyboard ([8d14ece](https://github.com/MoonHug-Editor/moonhug/commit/8d14ece8a05099dffb613e81f6d248313f8ff202))
* selection and view locks survive a restart, Animation window lock ([d298522](https://github.com/MoonHug-Editor/moonhug/commit/d298522e510de3f26853981b4119cd7eb6242d54))
* stack gutter bars, show override and animation driven markers at once ([a9b413e](https://github.com/MoonHug-Editor/moonhug/commit/a9b413e6c92c52ffb0a5e8e32a84023d8fcab331))

## [0.153.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.152.0...v0.153.0) (2026-11-01)

### Features

* allow disable vector lanes ([d6d39ac](https://github.com/MoonHug-Editor/moonhug/commit/d6d39ace0941bab0feee148b4c05bc045639f0db))
* animation tangents ([f519ee6](https://github.com/MoonHug-Editor/moonhug/commit/f519ee6a0ae99dca41ff1d4da7d07d98899638d3))
* animation view grouping properties per transform ([540356f](https://github.com/MoonHug-Editor/moonhug/commit/540356f74e22e473432fde32c7ab1552fd398068))
* **animation:** record keys any animatable field through undo ([ebba171](https://github.com/MoonHug-Editor/moonhug/commit/ebba17184dff002cc43c0c93445c6ac2974a25e0))
* **animation:** split lanes with own key times, Euler rotation rows, object row ping and select ([5fac4be](https://github.com/MoonHug-Editor/moonhug/commit/5fac4be4d2de1e8c937759fc2cd0ccaf5818f6d0))
* euler rows play as quaternions, Convert to Euler, lanes menu crash fix ([1d58942](https://github.com/MoonHug-Editor/moonhug/commit/1d58942896dc41de7631fc3d67dfb88726d04329))
* exact Join Lane Keys with shared modes, dialog when a hold would become a ramp ([65a311c](https://github.com/MoonHug-Editor/moonhug/commit/65a311c233c4201d80dd9b6e7451cd15b2f40b8d))
* lanes a clip does not animate show as the object's own value and edit it in preview ([b3ceee2](https://github.com/MoonHug-Editor/moonhug/commit/b3ceee250410d3e636aeeb871c0f524cbfe2be8c))
* ruler with frame marks ([5e90be8](https://github.com/MoonHug-Editor/moonhug/commit/5e90be8c001f6f41d914f3d7fac0e0fb3fbd8232))

### Bug Fixes

* **animation:** rebuild sheet rows after a lanes menu edit, Split/Join Lane Keys shown only when they apply ([fd4cc8c](https://github.com/MoonHug-Editor/moonhug/commit/fd4cc8c885aa6ce7b8dbab22fbdb3d3fb8dffa24))
* bool field width, click threshold draw, per-window driven slot, Convert to Euler modes, clip cache frees its own entries ([6f82bc7](https://github.com/MoonHug-Editor/moonhug/commit/6f82bc71eb419cc35ec15129a4f238a493cdc00a))
* clip load checks malformed rows and unknown components, every document edit counts, one euler unwind ([48ff86a](https://github.com/MoonHug-Editor/moonhug/commit/48ff86a1ebc404f2873b96683018fa9fcb1ba0c6))
* review fixes across runtime, record, window, inspector and undo, docs and tests ([ba9cfd7](https://github.com/MoonHug-Editor/moonhug/commit/ba9cfd713b1e5a3f89b9afaaa1674086964ca6b5))

## [0.152.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.151.0...v0.152.0) (2026-10-28)

### Features

* workspace no parent depth limit, set parent menu as tree ([64b10ab](https://github.com/MoonHug-Editor/moonhug/commit/64b10ab38a0341e74bbe60154ad764d79a08da07))

## [0.151.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.150.1...v0.151.0) (2026-10-27)

### Features

* **workspace:** loaded workspaces keep their views and documents until an explicit unload, one question for unapplied changes ([475e9fe](https://github.com/MoonHug-Editor/moonhug/commit/475e9fe779c669eefdc719e99b83778a6eff03d8))

## [0.150.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.150.0...v0.150.1) (2026-10-27)

### Bug Fixes

* workspace hosting rule, tab selection and saves, export fails on a missing sub-asset file, no id reuse, per-window sprite editor state ([23ad0d0](https://github.com/MoonHug-Editor/moonhug/commit/23ad0d03ebf9f0b005e0c885cce51c294a26ca25))

## [0.150.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.149.0...v0.150.0) (2026-10-27)

### Features

* **animation:** playback toggle in Animation window (once, loop, clip wrap), ship only the model clips a scene references ([e964a6f](https://github.com/MoonHug-Editor/moonhug/commit/e964a6fe7a92a2f347bf147107f8dd0fb3664e6c))
* **assets:** one artifact read path for every loader, missing files reported once and export-aware ([fb3443a](https://github.com/MoonHug-Editor/moonhug/commit/fb3443a56b0748d218cbe2eb15ad82c562c7a08d))
* **export:** sub-asset files named by local id, an export ships only the ones scenes reference ([d6e9805](https://github.com/MoonHug-Editor/moonhug/commit/d6e9805a4f094a822fce7622c6bbfd39f2b741f4))
* **runtime:** a missing mesh part or clip file logs once in a game build instead of failing silently ([25e0ab2](https://github.com/MoonHug-Editor/moonhug/commit/25e0ab2b04c9457a1e2496e2d60a4e21532038ea))

## [0.149.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.148.0...v0.149.0) (2026-10-26)

### Features

* **animation:** UAL1 demo character, model clips read-only in Animation window ([1dd9ccb](https://github.com/MoonHug-Editor/moonhug/commit/1dd9ccb9f00ff024601743c53b232baff5400640))
* Maximize in view_menu, workspace "save in" setting, frame view keep tab order ([756d166](https://github.com/MoonHug-Editor/moonhug/commit/756d1665001bcd207edf3c7d061fef442ffd71a7))

## [0.148.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.147.0...v0.148.0) (2026-10-26)

### Features

* a Workspace view lays out views in frames on a canvas you pan, each frame with its views' tab bar and menu, and workspaces come from providers (user and project settings built in) by unique id ([89b29ab](https://github.com/MoonHug-Editor/moonhug/commit/89b29ab03df394c77b4ed04afe1a7ea80fdbd7e1))
* child frames reorder with up and down arrows beside their grip, Shift+click to the top or the bottom ([57814d3](https://github.com/MoonHug-Editor/moonhug/commit/57814d39e3f50e9ede480248e886e2e7d552dddf))
* one Workspace view shows a workspace at a time, and Maximize View works for floating views and for a single view in a workspace frame ([796eae8](https://github.com/MoonHug-Editor/moonhug/commit/796eae8daf39ab612e9b5ac8807f95d4e6d43264))
* Shift+Space (Window/Maximize View) maximizes the view under the mouse ([3603346](https://github.com/MoonHug-Editor/moonhug/commit/3603346015a67e8c56ee08a27c5ee1078ceeafb6))
* sprite editor zoom, improve UX ([81857aa](https://github.com/MoonHug-Editor/moonhug/commit/81857aa965289696d649a185077765486e50f67e))
* workspace minimap ([feab58a](https://github.com/MoonHug-Editor/moonhug/commit/feab58a78abc341c41619bd8c54f762230d61243))
* workspace parenting and layout ([0994b40](https://github.com/MoonHug-Editor/moonhug/commit/0994b40db8c19c3120e6695db72caf2ac853aff9))
* workspace tabs drag between frames and onto the canvas, and a Scene view in a frame renders inside the animation preview pose ([c4224b7](https://github.com/MoonHug-Editor/moonhug/commit/c4224b750362aab73c770141e7e1258c5c873b4b))

## [0.147.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.146.0...v0.147.0) (2026-10-25)

### Features

* each Scene copy draws its own outline and gizmos, and the handles run in the copy under the pointer, pinned while a drag lasts ([cc47c18](https://github.com/MoonHug-Editor/moonhug/commit/cc47c18ecb7135659f29f04d28aeaf3ac3f6f607))
* editor windows open as instances, one per asset, each with its own state, dock place and tab name, and the Shader Graph and Render Pipeline windows edit several assets side by side ([f87000d](https://github.com/MoonHug-Editor/moonhug/commit/f87000d917851f2fcd1f17e8570e7b44b5326a3a))
* every view but Game opens as copies with their own state, and Add Tab always opens a new view ([99ad3e6](https://github.com/MoonHug-Editor/moonhug/commit/99ad3e63117f3932bc0d4f8bba138517d0c069f9))
* the inspectors open as instances, each with its own lock, and the tab menu's Add Tab opens any view in that dock node ([fb19cb6](https://github.com/MoonHug-Editor/moonhug/commit/fb19cb67d40ffa99883e6ae7df26116117dcb5c7))
* the selection outline draws in its own channel under the gizmos, so a collider wire shows over it and handles over both ([136925d](https://github.com/MoonHug-Editor/moonhug/commit/136925d0ad38f6411fa397c5874110bdf086b17c))
* the Sprite Editor edits a working copy of the texture's import settings, applied only on Apply, and asks before closing with unapplied edits ([593764d](https://github.com/MoonHug-Editor/moonhug/commit/593764d90c2b881b1b7a552780570cbfdeff73b0))
* the Sprite Editor lists its slices in a pane with Add and remove, and the list and canvas share the selection ([f0ca310](https://github.com/MoonHug-Editor/moonhug/commit/f0ca310b75a0bee488e5ea61e5234accdb8fa24e))
* view attribute procs receive view ([67b826b](https://github.com/MoonHug-Editor/moonhug/commit/67b826b1f7815be40bde2dd01bc2c5e8758ad7a5))

### Bug Fixes

* bad free ([00f8484](https://github.com/MoonHug-Editor/moonhug/commit/00f84841c8fe906079844d3dedb28b32c1c25134))
* docs ordering fixes ([8ba8f06](https://github.com/MoonHug-Editor/moonhug/commit/8ba8f06f4c6cadb312db4459f7be7f499e64c0de))
* project view search filters in memory and draws only visible rows, and a refresh no longer treats every folder as modified ([445ef50](https://github.com/MoonHug-Editor/moonhug/commit/445ef50c4f1dc5e6ffe22a4d88fbc2803ad83171))

## [0.146.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.145.0...v0.146.0) (2026-10-25)

### Features

* @(view_document) names the asset a view edits, and Views.md documents every view attribute in one place ([e4fb279](https://github.com/MoonHug-Editor/moonhug/commit/e4fb279de16c52f1c1657f03a12df821367a4e07))
* a test whose optional tool is missing skips, and mh test lists the skips under the summary ([9de6afa](https://github.com/MoonHug-Editor/moonhug/commit/9de6afa74e5aa80176119d48342a1c21373a9a70))
* Save and Discard in a view's tab menu, a star on dirty tabs and project files, File/Save covers every open file, and quitting with unsaved files asks first ([4ec2bd8](https://github.com/MoonHug-Editor/moonhug/commit/4ec2bd8559f5f9356e4ef374f2f4a071f2a2867c))

## [0.145.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.144.0...v0.145.0) (2026-10-24)

### Features

* mh test-asan runs the suite under AddressSanitizer, and the release workflow runs it on a Mac before the version bump ([6dc93a2](https://github.com/MoonHug-Editor/moonhug/commit/6dc93a25ec8a7f8d7ead96a5bd5a6f142040b744))

### Bug Fixes

* restore previous workflows for simplicity ([b6af719](https://github.com/MoonHug-Editor/moonhug/commit/b6af7192b42a12587b409acc1ff999d60662bb7c))

## [0.144.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.143.0...v0.144.0) (2026-10-24)

### Features

* Background Tasks is a popup panel over the status bar, shown and hidden by a tasks button that is always there ([80be153](https://github.com/MoonHug-Editor/moonhug/commit/80be1532a9a8a41b375d93d66af094eec21b1c3e))
* EdgeCollider2D's two_sided option, on by default: each edge a segment shape that stops a body from either side ([34061bf](https://github.com/MoonHug-Editor/moonhug/commit/34061bf7442fd08950a4c03495cbb5441538f84d))

### Bug Fixes

* a physics material edit reaches MeshColliders while the simulation runs ([7a0b013](https://github.com/MoonHug-Editor/moonhug/commit/7a0b0131a91d671a0cf9651ad5f2491bc0242da0))
* the crash journal keeps a thread's existing alternate signal stack and its tests skip installing signal handlers, so the test runner keeps its own and the suite runs clean under AddressSanitizer ([78c2e7f](https://github.com/MoonHug-Editor/moonhug/commit/78c2e7ffc9500f1a7ce2f5e792ab57b34b30ca31))
* the editor's refresh treats an asset's .meta as part of it and reimports changed assets, so a git checkout or an edit elsewhere reaches the editor without a restart ([ebb1098](https://github.com/MoonHug-Editor/moonhug/commit/ebb10986a3c841a12fe248c16374627d3df0c0d0))
* the engine's mesh cache is created with the default allocator and cleared on shutdown ([0c7ccca](https://github.com/MoonHug-Editor/moonhug/commit/0c7cccae82aaf3c4758be5ecb5e7b19fcaf563ba))

## [0.143.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.142.0...v0.143.0) (2026-10-23)

### Features

* log entries carry the items,  audio clips serialized fix ([e424229](https://github.com/MoonHug-Editor/moonhug/commit/e424229590d1206b6ade5aa28f037996cefc42d5))

### Bug Fixes

* the mesh import tests write their artifacts into a temp folder they remove, so part files no longer pile up beside the fixtures ([48582ae](https://github.com/MoonHug-Editor/moonhug/commit/48582ae958da1eaa598538bcc705d4697a3ef889))

## [0.142.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.141.1...v0.142.0) (2026-10-23)

### Features

* a PolygonCollider2D added to a sprite starts as the outline of its opaque pixels, through the physics2d/sprites integration subpackage ([9cc93b3](https://github.com/MoonHug-Editor/moonhug/commit/9cc93b302bfdf44b024519d23a6dbed56d9b665d))
* Background Tasks window ([e863215](https://github.com/MoonHug-Editor/moonhug/commit/e863215428f022a618fcd3b90d0d6319e953d912))
* convex decompositions as model import settings, computed by the CoACD tool in a child process after Apply, with status bar progress and cancel, only changed sets recomputed, and a MeshCollider Hulls dropdown so a Rigidbody carries a concave mesh ([ffcdc83](https://github.com/MoonHug-Editor/moonhug/commit/ffcdc831f26e14efc470463836d04e8327f4b7a7))
* MeshCollider, the convex hull of a mesh on any body or its triangles on a static body, with the mesh's geometry cached on the CPU ([816a428](https://github.com/MoonHug-Editor/moonhug/commit/816a4287db173ba20c71946366d762cf86fc4685))
* N convex decompositions run at once ([a15c355](https://github.com/MoonHug-Editor/moonhug/commit/a15c3558207f6affd1c7ec704d7820952260ab4f))
* point handles for PolygonCollider2D and EdgeCollider2D, drag, insert on an edge, Alt+click delete, one undo step each ([cf96ff9](https://github.com/MoonHug-Editor/moonhug/commit/cf96ff9040fec2f8014cfccbb348ab5152ee70f7))
* PolygonCollider2D, any simple polygon partitioned into convex pieces for box2d, and EdgeCollider2D as a one-sided chain ([50c56ca](https://github.com/MoonHug-Editor/moonhug/commit/50c56ca7d15a6bb586590bc3a3a94a2a1790c550))
* Remesh Resolution per convex decomposition, the grid CoACD rebuilds an open mesh on, part of the set's hash so a change recomputes only that set ([f4c00cf](https://github.com/MoonHug-Editor/moonhug/commit/f4c00cf305f1fb6f9093af9fa76da48a71f6143e))
* scene files write vectors and references on one line and instance records with their payload inline, through json marshaler hooks ([bc7b8ee](https://github.com/MoonHug-Editor/moonhug/commit/bc7b8ee54d7cd1d0cd46eac4723cf523ad91d36f))

### Bug Fixes

* a dense MeshCollider is a compound of mesh chunks of at most 128 triangles, since box3d keeps 256 triangles per contact and drops the rest ([4cee68b](https://github.com/MoonHug-Editor/moonhug/commit/4cee68bdf8f2448e358b70886a68762b14f36bb2))
* decorators which hid by clearing is_visible ([ffa051f](https://github.com/MoonHug-Editor/moonhug/commit/ffa051fd9c59ca57071e9a4dd7c0f5713757cb2b))
* MeshCollider hulls keep 44 vertices, the most box3d's edge limit holds, so a dense mesh builds a hull ([25d108e](https://github.com/MoonHug-Editor/moonhug/commit/25d108e9a1aaed1d952fd61a184b4eb9027514fb))

## [0.141.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.141.0...v0.141.1) (2026-10-22)

### Bug Fixes

* a component added to a prefab instance's host is saved once, and an addition survives a save of the reloaded scene ([2c68fff](https://github.com/MoonHug-Editor/moonhug/commit/2c68fff724fc635cefa7f8d8c625efe589a195cf))
* decorator generator qualifies every generated identifier and import with a path-derived package alias, so two packages may declare a type of the same name ([c5f3e97](https://github.com/MoonHug-Editor/moonhug/commit/c5f3e971ef1ff382c26b7556b1df4bf7eed94436))
* docs server ignores asset saves through ignoreFiles, a mount negation made the change-time sync an error the site showed ([4d5ad0d](https://github.com/MoonHug-Editor/moonhug/commit/4d5ad0d7cc32ff3d617537c61a0afe5a9178df02))
* docs server ignores asset saves, the source mount negates every asset type since the server honors only negations on change events ([55654aa](https://github.com/MoonHug-Editor/moonhug/commit/55654aa1f41c579f00057824ea5e935bffa65b47))
* the artifact library root is settable, tests keep their cache under builds/test-library instead of the repo root ([9422851](https://github.com/MoonHug-Editor/moonhug/commit/9422851e3cf9af3a9b0756528c9ba15af0ce15a9))

## [0.141.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.140.0...v0.141.0) (2026-10-20)

### Features

* explicit Rigidbody.mass (3D) and Rigidbody2D.mass with use_auto_mass (2D) ([ac6b7b0](https://github.com/MoonHug-Editor/moonhug/commit/ac6b7b0b08e800ac4cf7c1f29c935bf9a4949a07))
* make check-noplugins command to check no plugins build ([130898c](https://github.com/MoonHug-Editor/moonhug/commit/130898cba1eea7e6c024b7e3e83dd6244de6343c))
* PhysicsMaterial and PhysicsMaterial2D assets ([7be6366](https://github.com/MoonHug-Editor/moonhug/commit/7be6366d6c9834e9c2353804a6c54835d723b4fc))

## [0.140.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.139.0...v0.140.0) (2026-10-20)

### Features

* faster update docs on file saved ([cbdc738](https://github.com/MoonHug-Editor/moonhug/commit/cbdc73894bac320858d54a38213e8db24af79f93))

## [0.139.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.138.0...v0.139.0) (2026-10-20)

### Features

* groups feature ([fcaf081](https://github.com/MoonHug-Editor/moonhug/commit/fcaf08152a980edd1c5dbd9aaa32c59ab284b009))
* input actions feature plugin ([c05e113](https://github.com/MoonHug-Editor/moonhug/commit/c05e11365cdf68f35bd9684f860d434165e52a1a))

### Bug Fixes

* prefab-instance content gets the same searchable Add Component popup as plain objects ([bb716ad](https://github.com/MoonHug-Editor/moonhug/commit/bb716addc1bff1b4c59e12e4401ff58e4b0bde0c))

## [0.138.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.137.0...v0.138.0) (2026-10-19)

### Features

* game view stats panel toggle ([01b0c0b](https://github.com/MoonHug-Editor/moonhug/commit/01b0c0b0c8596332a2ec1bfe7fd95d96f148688a))

## [0.137.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.136.0...v0.137.0) (2026-10-19)

### Features

* comp_on_enable, comp_on_disable ([01f04cd](https://github.com/MoonHug-Editor/moonhug/commit/01f04cd70e9cf556e7ddfb067b97064a22c9b0ce))
* physics contact hooks comp_on_collision_enter/exit and comp_on_trigger_enter/exit, dispatched by physics2d/3d after the step in the same fixed tick ([fc02310](https://github.com/MoonHug-Editor/moonhug/commit/fc02310f997cdaaf77230bf33f971a2e67d60884))

## [0.136.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.135.0...v0.136.0) (2026-10-19)

### Features

* comp_awake, comp_on_destroy (playmode only), old on_destroy release procs removed (cleanup_T releases) ([bf3443e](https://github.com/MoonHug-Editor/moonhug/commit/bf3443eb4cbbcc953bf3e87e0a31589c6ee0eaf2))
* rename comp related attributes ([827e93d](https://github.com/MoonHug-Editor/moonhug/commit/827e93d80eaa323b54c3eb90f2b24f8ed5063901))

### Bug Fixes

* gizmo flickering fix ([618ad8c](https://github.com/MoonHug-Editor/moonhug/commit/618ad8c1adcaf425eebb25308c7a15a6fc3a6741))
* plugins can declare serialization hooks, array Add and Remove work in asset inspectors, Assets > Create refreshes, selects and never overwrites, plugin_example adds a Spawn Table asset showing both hooks ([17a02c0](https://github.com/MoonHug-Editor/moonhug/commit/17a02c0c3cb764a88bb6a4c9c46af15af9fc729d))

## [0.135.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.134.2...v0.135.0) (2026-10-18)

### Features

* physics2d and physics3d own their collision layers (names and collision matrix in one asset, layer overrides on colliders and rigidbodies), engine keeps render layers, object inspector shows render layers in the header under the name ([c628341](https://github.com/MoonHug-Editor/moonhug/commit/c628341f116f5b926b72a2272c982782d59f8624))

## [0.134.2](https://github.com/MoonHug-Editor/moonhug/compare/v0.134.1...v0.134.2) (2026-10-18)

### Bug Fixes

* floating windows draw every frame (wait for the swapchain image, SDL 3.4.14 Metal fence query is inverted) ([11dbc85](https://github.com/MoonHug-Editor/moonhug/commit/11dbc85f86aefe706ef85678bcee53531edab92d))

## [0.134.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.134.0...v0.134.1) (2026-10-18)

### Bug Fixes

* floating views keep the tab bar and its menu button, window_list includes them ([6a0c699](https://github.com/MoonHug-Editor/moonhug/commit/6a0c6997a22ccb8f73e81ee0dd46a34a953bac1e))

## [0.134.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.133.0...v0.134.0) (2026-10-18)

### Features

* views float in their own OS windows when dragged outside the editor (imgui multi-viewports) ([5463667](https://github.com/MoonHug-Editor/moonhug/commit/54636677c3b8b3eca98910f7e8c592485f248d42))

## [0.133.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.132.0...v0.133.0) (2026-10-18)

### Features

* layers per domain (Render Layers and Physics Layers assets, picker, renderer pass flags, light masks, collider layer and mask), typed asset refs ([fe2367c](https://github.com/MoonHug-Editor/moonhug/commit/fe2367c1ac6116c927afa51a3fc86f5dc15645bd))
* missing fields load as the type's reset defaults (Serialization project setting, on by default) ([7684b58](https://github.com/MoonHug-Editor/moonhug/commit/7684b58d6ac305154e428b0bf42a0a88a779592c))
* reflection probe blending (blend_distance, second probe per draw), gizmo shows the fade box ([b12f88a](https://github.com/MoonHug-Editor/moonhug/commit/b12f88a39d51d4338665e8bd466f00f9a85bff03))
* reflection probes light diffusely (irradiance from the capture), captures skip other probes ([3ef30dd](https://github.com/MoonHug-Editor/moonhug/commit/3ef30dd0ae770f6525626c20cb97525ef60d0e6d))
* refraction fallback reads the probe box projected ([c4698c9](https://github.com/MoonHug-Editor/moonhug/commit/c4698c9619f44274b7810acb6cd04eec0cac749c))
* SSR back-face depth so rays inside closed meshes hit them (back_faces setting) ([9e02ebf](https://github.com/MoonHug-Editor/moonhug/commit/9e02ebf09745507fbd45da5695042c2498ec4545))

### Bug Fixes

* clear clipboard completely on each copy call ([c64362e](https://github.com/MoonHug-Editor/moonhug/commit/c64362eb9076ecede9efe3e12b7d832a761fb15f))
* reflection probe culling mask, demo chrome ball no longer reflects itself ([405e8fc](https://github.com/MoonHug-Editor/moonhug/commit/405e8fcc16b232ee800bf7505c5a52ae80e9ebe8))
* refracting materials keep full highlights and reflections, transmission replaces diffuse only (clear watch glass) ([b58a51a](https://github.com/MoonHug-Editor/moonhug/commit/b58a51a873f5ee3797e0fe3d237b328681608bca))

## [0.132.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.131.0...v0.132.0) (2026-10-17)

### Features

* Alpha clipping, depth-only rendering, depth prepass ([a0a0556](https://github.com/MoonHug-Editor/moonhug/commit/a0a0556dfec568c4b014a09d4cfe7c50acfad36d))
* auto exposure (centre-weighted, adaptive) and colour grading with lookup textures ([350417b](https://github.com/MoonHug-Editor/moonhug/commit/350417b3c12f8669ac062396aa0db828596f0fc9))
* back-face culling, TAA motion vectors, SSAO ([7f5e9d4](https://github.com/MoonHug-Editor/moonhug/commit/7f5e9d48dee79e931feca528cef4194857308d2e))
* ChronographWatch sample, lit uv transform and clamp, glTF transmission as glass ([38c036b](https://github.com/MoonHug-Editor/moonhug/commit/38c036b1422c62dd813de9499f33137f4d2100dd))
* depth of field (postfx_dof) ([7142ccf](https://github.com/MoonHug-Editor/moonhug/commit/7142ccf272ef70574fb58d98a0c0a4a14afde94c))
* fog (distance and height, on the Environment), transparent materials ([bf8db23](https://github.com/MoonHug-Editor/moonhug/commit/bf8db235e4bfc0381aa54774e2e042e7e29ee23e))
* frustum culling, count: draw calls, instances, triangles, passes, CPU time and GPU wait per frame. instancing ([eff3654](https://github.com/MoonHug-Editor/moonhug/commit/eff365478e225b98e7c12f1c0ccd784f76377d20))
* histogram metering for the auto exposure ([226a1b3](https://github.com/MoonHug-Editor/moonhug/commit/226a1b355aa1209b4df2650b46335e2cc508c575))
* MCP view tools (window_list, window_place, window_resize, editor_size, window screenshots), smooth flythrough start ([681a475](https://github.com/MoonHug-Editor/moonhug/commit/681a475877c8e1677da51a41859e93dfeff243bb))
* motion blur (postfx_motion_blur), motion vectors run without TAA ([e9147fb](https://github.com/MoonHug-Editor/moonhug/commit/e9147fb24f7e972e98931b1c5463e138e9d244e2))
* optional step reads, steady pre-TAA inspection ([f962545](https://github.com/MoonHug-Editor/moonhug/commit/f962545485dd882b83019488a56c6ca0f632aed8))
* reflection probes (component, capture step, box-projected per-draw cubes) ([678befc](https://github.com/MoonHug-Editor/moonhug/commit/678befc4b859cab905b75d89a44b60868c16be35))
* reflections use the materials' normal maps (normals pass flag) ([6bb1358](https://github.com/MoonHug-Editor/moonhug/commit/6bb1358d947c1c1c9d82678e879cd8879360e529))
* refraction (no flicker without TAA) ([1e010ed](https://github.com/MoonHug-Editor/moonhug/commit/1e010ed45c3ca924a598775a8735ec5bf32f12b4))
* refraction falls back to the environment beyond the screen edge ([035480d](https://github.com/MoonHug-Editor/moonhug/commit/035480ddbdf635dc8b0b28ba813ea800a04f3478))
* render pipeline and shader graph ([0317dc4](https://github.com/MoonHug-Editor/moonhug/commit/0317dc4aed7fa3d159b1eedf795eea52ad476742))
* screen-space reflections (scene_ssr step), demo fog off ([b12a6a4](https://github.com/MoonHug-Editor/moonhug/commit/b12a6a4bab56fddafd88268175b834c39f901aae))
* second uv set on meshes, per-map uv set on Lit materials, Extract reports missing images ([93175b8](https://github.com/MoonHug-Editor/moonhug/commit/93175b84a1a0f6123c2c0ca12cc363819edf8d08))
* shadow_cascades, shadow_atlas ([d1d72a5](https://github.com/MoonHug-Editor/moonhug/commit/d1d72a5a9ff7ef81c0424dab6b0fada8bf21302f))
* sky ([196dfbe](https://github.com/MoonHug-Editor/moonhug/commit/196dfbed7d293cfc8eec108de1ffe0081aeb9d13))
* tangents and normal maps, physically based lit ([7aff7c6](https://github.com/MoonHug-Editor/moonhug/commit/7aff7c615b5aa632d6b19274df37270d4bcce999))
* volumes (per-place render step settings, blended by camera position) ([08abe2d](https://github.com/MoonHug-Editor/moonhug/commit/08abe2d7f828edd6268787cf332f2d92c552f118))

### Bug Fixes

* don't redraw preview each frame ([3c25c47](https://github.com/MoonHug-Editor/moonhug/commit/3c25c47044ad60978d4d9672ceb55d5cea6c4456))
* highlights, mip levels, specular anti-aliasing ([4b3db15](https://github.com/MoonHug-Editor/moonhug/commit/4b3db15da7e9bc62fef485caef7efc9b0ff235ee))

## [0.131.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.130.0...v0.131.0) (2026-10-12)

### Features

* gpu skinning ([870c209](https://github.com/MoonHug-Editor/moonhug/commit/870c209940f8481d0960e7549e587dd9ab48c23f))

## [0.130.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.129.0...v0.130.0) (2026-10-12)

### Features

* move tests ([776ec2a](https://github.com/MoonHug-Editor/moonhug/commit/776ec2a76f4063a257b340df872a793a29a7a213))
* up docs, add button in header to open doc file with external editor or preview as source ([36ec0c6](https://github.com/MoonHug-Editor/moonhug/commit/36ec0c60d66598d921b88f692df4ff56c5d0cbb6))

## [0.129.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.128.0...v0.129.0) (2026-10-12)

### Features

* frame drop for less cpu usage, performance settings, skinnedMeshRenderer optimization ([616295e](https://github.com/MoonHug-Editor/moonhug/commit/616295e32207b59ddc7f0ef7f9c3608c903deda7))

## [0.128.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.127.0...v0.128.0) (2026-10-11)

### Features

* move tests, up docs ([8630ec4](https://github.com/MoonHug-Editor/moonhug/commit/8630ec4631ab22da408bd297de8c1306b773c40e))
* up docs, add rebuild docs button ([4688ab4](https://github.com/MoonHug-Editor/moonhug/commit/4688ab4ec11c13c007749d689aa8b1e26b65a2f0))

### Bug Fixes

* current scene state build assets and build button ([ec2bdf7](https://github.com/MoonHug-Editor/moonhug/commit/ec2bdf762a9544afc33aec5497e480b638311bc2))

## [0.127.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.126.0...v0.127.0) (2026-10-09)

### Features

* docs preview local odin files instead of github ([a6790f4](https://github.com/MoonHug-Editor/moonhug/commit/a6790f466b2d3bf331fc358b40df6e8f4472d554))

## [0.126.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.125.0...v0.126.0) (2026-10-09)

### Features

* doc tables sortable by column ([e85d161](https://github.com/MoonHug-Editor/moonhug/commit/e85d161a7dba5ace873e3304bb8f6d599d7e8121))

## [0.125.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.124.0...v0.125.0) (2026-10-09)

### Features

* move context_menu attr to editor, improve phase docs and url opening on github or local by app ([8184c95](https://github.com/MoonHug-Editor/moonhug/commit/8184c9594cad68475b2b1a57103d5c1b70d20b6f))

### Bug Fixes

* lines order in phases_generated ([c6d8020](https://github.com/MoonHug-Editor/moonhug/commit/c6d8020d2b851d9b525566a6b4fda1d1cd58cfbd))

## [0.124.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.123.0...v0.124.0) (2026-10-09)

### Features

* add more runtime phases ([9adcc75](https://github.com/MoonHug-Editor/moonhug/commit/9adcc75e692d955def114f59cb37069ea2820d31))
* late_update, engine.Tick_Hooks ([569277f](https://github.com/MoonHug-Editor/moonhug/commit/569277f0d312d4d8ed8e43129e8d2c0d39def180))

## [0.123.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.122.0...v0.123.0) (2026-10-08)

### Features

* add @(update={component=* syntax sugar for update and fixed_update attributes per component or poolable ([40a46dc](https://github.com/MoonHug-Editor/moonhug/commit/40a46dc79fbabaa674508131753d30d5c9967838))

### Bug Fixes

* improve Uses(N) order in docs for update attributes, minor renames, move code ([136f7c9](https://github.com/MoonHug-Editor/moonhug/commit/136f7c91e73ef3f7474962d0cbdb38c98b66a825))

## [0.122.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.121.0...v0.122.0) (2026-10-07)

### Features

* add doc for field tags and special proc naming ([96797b2](https://github.com/MoonHug-Editor/moonhug/commit/96797b255c8b87fe6636729ff58ecabe2ae36cc0))
* don't regenerate files with same contents, reserved attr, better prebuild failed handling ([753c8cf](https://github.com/MoonHug-Editor/moonhug/commit/753c8cf5a2ce50861659b811d84baec455d856db))
* Edit Script menu item in components menu, decorator_help, help_box ([8f65b65](https://github.com/MoonHug-Editor/moonhug/commit/8f65b6502786d0fc4d4dc39a8309b33a00f8507e))
* generate reference section docs only on make docs ([428468c](https://github.com/MoonHug-Editor/moonhug/commit/428468cb7c3b025917e466519b6bb2db2297c546))
* improve docs Packages section ([45dffa6](https://github.com/MoonHug-Editor/moonhug/commit/45dffa636547e0e798f4b6a4552daa34502a5032))

### Bug Fixes

* fix build for odin version dev-2026-10:84bc3fc21 ([08b2a8e](https://github.com/MoonHug-Editor/moonhug/commit/08b2a8e07652af594dbc45485e024381ed7ee462))

## [0.121.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.120.0...v0.121.0) (2026-10-06)

### Features

* add make(mh) play command ([d22537f](https://github.com/MoonHug-Editor/moonhug/commit/d22537fc31f4319a6f345c90ae3432f4b736e554))
* engine as plugin ([913628e](https://github.com/MoonHug-Editor/moonhug/commit/913628e3854ff3854920f6158c9c0f1657675dff))
* improve docs, split viewport package ([ef116ef](https://github.com/MoonHug-Editor/moonhug/commit/ef116ef08b37a2ef0ad0bb2d1161a038fa22c51a))
* mh build noplugins=1,  @(provider_install) attr ([51ce0e3](https://github.com/MoonHug-Editor/moonhug/commit/51ce0e398a1e1cdcf640445023f1879aa99023a2))

## [0.120.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.119.1...v0.120.0) (2026-10-04)

### Features

* improved attributes doc ([c217894](https://github.com/MoonHug-Editor/moonhug/commit/c2178946ace8499f37bcf129b699f5a27f1a387e))

## [0.119.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.119.0...v0.119.1) (2026-10-04)

### Bug Fixes

* amend ([63dc03e](https://github.com/MoonHug-Editor/moonhug/commit/63dc03e82bcd3b122e1def0771e1a733914dbead))

## [0.119.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.118.0...v0.119.0) (2026-10-04)

### Features

* docs generation via hugo ([0c91de1](https://github.com/MoonHug-Editor/moonhug/commit/0c91de1171050abbc87ebe1b45acaee81d9424a1))

## [0.118.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.117.0...v0.118.0) (2026-10-01)

### Features

* revert button for material and other assets. fix keys in tick_player demo tweens ([b80ae53](https://github.com/MoonHug-Editor/moonhug/commit/b80ae534b949035882c639344958c302b9414c41))

## [0.117.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.116.0...v0.117.0) (2026-10-01)

### Features

* auto dependencies refresh on rebuild, dependencies_custom stay ([3206951](https://github.com/MoonHug-Editor/moonhug/commit/3206951fd331cdf2d5201a790930ad51bd1e049b))
* reuse tools builds to save ~2s compilation time ([a9f07c1](https://github.com/MoonHug-Editor/moonhug/commit/a9f07c14bbbf6d58594bfbb32987c327c22d2083))

### Bug Fixes

* allocation fixes ([568d733](https://github.com/MoonHug-Editor/moonhug/commit/568d733656b092ef4b6befed880c138d16bd50aa))

## [0.116.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.115.0...v0.116.0) (2026-09-29)

### Features

* improve plugin inspector, show dependencies and used by ([df764c9](https://github.com/MoonHug-Editor/moonhug/commit/df764c9075db8644208b224148d2794934add598))
* plugin types guid to name for better logs ([852eb53](https://github.com/MoonHug-Editor/moonhug/commit/852eb53ae33dbe73cab23ae8cd15807ed73f598d))

### Bug Fixes

* type instance lifetime proc fixes ([1ec3720](https://github.com/MoonHug-Editor/moonhug/commit/1ec37209ea1a55feedd594d2a94b8bd6e943065e))

## [0.115.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.114.0...v0.115.0) (2026-09-28)

### Features

* typ_guid cleanup_*, reset_*, on_validate_* , right click menu in scene view ([2c13cb0](https://github.com/MoonHug-Editor/moonhug/commit/2c13cb0d91543add29f7d0c16e2aa38c6086059b))

## [0.114.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.113.0...v0.114.0) (2026-09-28)

### Features

* mh_plugin.json ([dcfdfe2](https://github.com/MoonHug-Editor/moonhug/commit/dcfdfe20590fa159d75c0c25fba70023be9866d6))

## [0.113.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.112.1...v0.113.0) (2026-09-27)

### Features

* plugins import dependencies check before build ([e1b3f87](https://github.com/MoonHug-Editor/moonhug/commit/e1b3f874fcb1b60296d4ffd03bb00d13ce9d8df3))

## [0.112.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.112.0...v0.112.1) (2026-09-27)

### Bug Fixes

* game view gizmos don't rely on scene view ([94f237f](https://github.com/MoonHug-Editor/moonhug/commit/94f237f35bf05e80b5b0e161a1ddd85a7fed3d8d))

## [0.112.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.111.0...v0.112.0) (2026-09-27)

### Features

* gizmo labels visible in game view ([8f539f6](https://github.com/MoonHug-Editor/moonhug/commit/8f539f6e5967e5a91d9860629e3c585e040617f5))

## [0.111.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.110.0...v0.111.0) (2026-09-27)

### Features

* gizmo menu, lifetimes ([f7be1a0](https://github.com/MoonHug-Editor/moonhug/commit/f7be1a0797b56f64ef2dbfd1921a36226d252106))

## [0.110.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.109.1...v0.110.0) (2026-09-27)

### Features

* gizmo handles icons ([71f3bc2](https://github.com/MoonHug-Editor/moonhug/commit/71f3bc2d2fb462a567582874b7339cc97402ff3d))
* light and particles reuse handles ([cf6cf59](https://github.com/MoonHug-Editor/moonhug/commit/cf6cf59b3f3dee5f8315a8ebce36b152aa230706))

### Bug Fixes

* gizmo icon box-selection ([507a6b4](https://github.com/MoonHug-Editor/moonhug/commit/507a6b480b4e0576b4ac58f87fb56e793e1cd748))
* sdl.SetGPUAllowedFramesInFlight(_gfx.device, 1) ([acbee58](https://github.com/MoonHug-Editor/moonhug/commit/acbee58f762611899f3e70301de6c6ec6be75430))

## [0.109.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.109.0...v0.109.1) (2026-09-27)

### Bug Fixes

* pick handle on same frame ([73e9c82](https://github.com/MoonHug-Editor/moonhug/commit/73e9c82b7ccc2176302fc6ce4238f42e19ff3ba5))

## [0.109.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.108.0...v0.109.0) (2026-09-26)

### Features

* add handles to colliders ([5cd634d](https://github.com/MoonHug-Editor/moonhug/commit/5cd634d01cce67b25e92270131a07f52153fa79c))
* improve gizmo and handles ([a23410b](https://github.com/MoonHug-Editor/moonhug/commit/a23410b8a380c24ecfa2b1a44f58e560159a1fb9))
* undo for import settings ([f8cdf1f](https://github.com/MoonHug-Editor/moonhug/commit/f8cdf1fd0f812e9395e3da7553d4437122b6302d))

### Bug Fixes

* handles snap, game view gizmos not rely on scene view ([22455c5](https://github.com/MoonHug-Editor/moonhug/commit/22455c52b8807a9663065b1048e28145ebc7d4e7))

## [0.108.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.107.0...v0.108.0) (2026-09-26)

### Features

* apply prefab undoable ([bd7a779](https://github.com/MoonHug-Editor/moonhug/commit/bd7a779cf6aa20ff932858ffac679decff8caa79))
* undo in playmode ([03cc192](https://github.com/MoonHug-Editor/moonhug/commit/03cc192f7fe7200f8f398b3ad3a57c8127bc4610))

### Bug Fixes

* remove undos for deleted asset ([a853750](https://github.com/MoonHug-Editor/moonhug/commit/a853750a831492402776652348beb6562ec62468))
* tests pass when run alone ([4ab7434](https://github.com/MoonHug-Editor/moonhug/commit/4ab7434670f704bf10076aed8f07c85312ed734b))

## [0.107.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.106.0...v0.107.0) (2026-09-24)

### Features

* add dialog widget ([93e2104](https://github.com/MoonHug-Editor/moonhug/commit/93e210490c49913338b46a768111fbd303e5c30b))
* improve selection UX ([cf27101](https://github.com/MoonHug-Editor/moonhug/commit/cf27101835af89777e321d88c116194cef53f723))

## [0.106.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.105.0...v0.106.0) (2026-09-24)

### Features

* add UAL mannequins and animations ([cde34a0](https://github.com/MoonHug-Editor/moonhug/commit/cde34a0e3f5a498649addabda294d3be515ab52b))

### Bug Fixes

* mesh cache ([d269133](https://github.com/MoonHug-Editor/moonhug/commit/d2691337874e16707ff7623822b8c21be2e99cfc))
* preview glb animations ([0834435](https://github.com/MoonHug-Editor/moonhug/commit/083443584a9b849132d8f17365fbc97c03a8b0e7))

## [0.105.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.104.0...v0.105.0) (2026-09-22)

### Features

* preview scene asset ([58eb4ee](https://github.com/MoonHug-Editor/moonhug/commit/58eb4ee57fbd21f2134280576f22a0ed8ed6d0be))

### Bug Fixes

* don't show saved message in project inspector, minor ([469dc27](https://github.com/MoonHug-Editor/moonhug/commit/469dc2719a19fa0311be3ada92b97c26a7b8a0f5))
* minor, padding, filename only in project inspector view ([0e9a854](https://github.com/MoonHug-Editor/moonhug/commit/0e9a854523eee01b11c8b9b8639803697f7beb86))

## [0.104.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.103.0...v0.104.0) (2026-09-22)

### Features

* add expand field tag for asset preview in inspector, scene dirtying and save all to clear dirty ([14bb5df](https://github.com/MoonHug-Editor/moonhug/commit/14bb5df9f617afc65c29ff06071dc8cce825c1b3))
* menu_dynamic for recent scenes ([7b4c5c1](https://github.com/MoonHug-Editor/moonhug/commit/7b4c5c1d43b2d330e46fb04f0558df4e26468fd4))

### Bug Fixes

* export artifacts ([26f7573](https://github.com/MoonHug-Editor/moonhug/commit/26f75730b924e2d9117a233d13ac05b6494c46d5))

## [0.103.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.102.0...v0.103.0) (2026-09-21)

### Features

* @(toolbar attr ([9fdf4ef](https://github.com/MoonHug-Editor/moonhug/commit/9fdf4efb9001aff1fc92afd03ef8998807fbd2bd))
* debug tooltips ([6826826](https://github.com/MoonHug-Editor/moonhug/commit/682682690036f017384cb07d4fd33f1de62d02d9))
* export build with its used assets catalog ([c50f595](https://github.com/MoonHug-Editor/moonhug/commit/c50f5955357ffac6e435a7a74eff2b86b89ee5cf))

### Bug Fixes

* clear on play by simulate ([27e123f](https://github.com/MoonHug-Editor/moonhug/commit/27e123f15fb8b04b6980fedce5817dc2f5a654a3))

## [0.102.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.101.0...v0.102.0) (2026-09-20)

### Features

* add view_menu attr, animation play ends on last frame example ([03bbc2c](https://github.com/MoonHug-Editor/moonhug/commit/03bbc2c9b5c5f6b6f0b279dc611a4f2b3a894e5f))
* view_tab_bar attribute ([74fd46f](https://github.com/MoonHug-Editor/moonhug/commit/74fd46f0db1a82d0fbb18cebd230f632faaba4e9))

### Bug Fixes

* ui spacing minor ([f557758](https://github.com/MoonHug-Editor/moonhug/commit/f5577580cba99032154c6492ee4cb0b6ee6baeea))

## [0.101.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.100.0...v0.101.0) (2026-09-19)

### Features

* mcp describe type procs ([0fece0f](https://github.com/MoonHug-Editor/moonhug/commit/0fece0febcd5047e8f3a1d02a55f0974a3ef636a))
* mcp list_objects filter by comp ([e657d2d](https://github.com/MoonHug-Editor/moonhug/commit/e657d2df7f6fa0c9f5a3d5864309f90ecb03ccef))
* timeline_animator edit mode preview ([82766b8](https://github.com/MoonHug-Editor/moonhug/commit/82766b80d5bcbb6734e106fe379c2ed60b096202))
* unify menu_items with toggle, add TODOs ([f460e6e](https://github.com/MoonHug-Editor/moonhug/commit/f460e6e968c8769ed78e145ad23027dbd391051f))

### Bug Fixes

* allow mcp trigger menu toggles ([41d7103](https://github.com/MoonHug-Editor/moonhug/commit/41d7103bad1f25e0393e06d3ff6fd982856dc509))

## [0.100.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.99.0...v0.100.0) (2026-09-19)

### Features

* improve mcp tools ([0decfd1](https://github.com/MoonHug-Editor/moonhug/commit/0decfd1ec6c2763420cbefbd457ae31405fe3d4a))
* mcp get set property value ([0689676](https://github.com/MoonHug-Editor/moonhug/commit/068967614044bbc418645e76ec3be6763af67aaa))

### Bug Fixes

* allow revert proxy field ([c75d810](https://github.com/MoonHug-Editor/moonhug/commit/c75d8104fdfbfe27334e582e36e59fe95368e407))

## [0.99.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.98.0...v0.99.0) (2026-09-18)

### Features

* add ref_tags feature ([340e105](https://github.com/MoonHug-Editor/moonhug/commit/340e105ef5074f9596eca4eb8232faab715a2765))
* remove outputs from timeline_animator, show outputs in its states ([3d3106c](https://github.com/MoonHug-Editor/moonhug/commit/3d3106cc508c4087632fb1b7815509e7f4bff0ad))

## [0.98.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.97.2...v0.98.0) (2026-09-16)

### Features

* improve timeline_animator inspector ([99d34d5](https://github.com/MoonHug-Editor/moonhug/commit/99d34d5f21014c73ab2474cabe5de4324822762c))

### Bug Fixes

* collapse/expand all by hold Alt in animation inspector ([a0df848](https://github.com/MoonHug-Editor/moonhug/commit/a0df848ee61a6ccb1731d518e6eb58fd72c72c6d))

## [0.97.2](https://github.com/MoonHug-Editor/moonhug/compare/v0.97.1...v0.97.2) (2026-09-15)

### Bug Fixes

* first animation preview in scene stuck when playable graph visible ([b04ba79](https://github.com/MoonHug-Editor/moonhug/commit/b04ba7913a72754f26927dc32e729507706ded90))
* improve playable graph colors and layout ([d6a0cd1](https://github.com/MoonHug-Editor/moonhug/commit/d6a0cd1311e2142d5c65104e730c8a5fca606549))
* scene pick SkinnedMeshRenderer ([b6be1b1](https://github.com/MoonHug-Editor/moonhug/commit/b6be1b1245b5bd575af8d15fb11c9c612ff829e2))

## [0.97.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.97.0...v0.97.1) (2026-09-15)

### Bug Fixes

* animation component undo fixes and UX ([d28c5d2](https://github.com/MoonHug-Editor/moonhug/commit/d28c5d2e9f830998a39b986e28c1de8b9dcb5e5d))

## [0.97.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.96.0...v0.97.0) (2026-09-14)

### Features

* animation importer with extra settings in meta ([a960f78](https://github.com/MoonHug-Editor/moonhug/commit/a960f7810fbbdcbcd80e8ea7d635e7f8c3039967))
* sequencer UX ([d40da76](https://github.com/MoonHug-Editor/moonhug/commit/d40da76b0521274fb8db8a9308af0e802d777e1d))

### Bug Fixes

* animation view play loop or once by clip wrap mode ([6579139](https://github.com/MoonHug-Editor/moonhug/commit/6579139e207706a731d0065bef010be401e567fa))
* animation view UX ([0b730a8](https://github.com/MoonHug-Editor/moonhug/commit/0b730a89c19cb76517824e70cc29117182e45e6c))
* audio test ([0f22e17](https://github.com/MoonHug-Editor/moonhug/commit/0f22e17909d634124582be9df01064d97f85355c))

## [0.96.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.95.0...v0.96.0) (2026-09-13)

### Features

* animation component UX ([d33e72e](https://github.com/MoonHug-Editor/moonhug/commit/d33e72ef931c4669549201d97c6b88f31afa6ed8))
* animation sample ([b87f450](https://github.com/MoonHug-Editor/moonhug/commit/b87f4505429cba8cfcb140a80f6c9316d93a4aeb))
* playable graph now has multiple outputs ([f622fd1](https://github.com/MoonHug-Editor/moonhug/commit/f622fd16363f3d4f77c60428a485a440385ff949))
* scene discard ([cc88022](https://github.com/MoonHug-Editor/moonhug/commit/cc88022d61b95efcdb47f080aaf287f8f5db9afc))

### Bug Fixes

* improve sequencer UX ([1b79daf](https://github.com/MoonHug-Editor/moonhug/commit/1b79daff5bf7036906327642b584f5edf10579e6))

## [0.95.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.94.0...v0.95.0) (2026-09-10)

### Features

* animation view box select ([ddeff5b](https://github.com/MoonHug-Editor/moonhug/commit/ddeff5b205150d7ef42337df17c2285a9e5cc711))
* animation view UX ([2440859](https://github.com/MoonHug-Editor/moonhug/commit/24408597846e8488278da07cab0abe70310c8ad5))
* improve animation view ([2bd310e](https://github.com/MoonHug-Editor/moonhug/commit/2bd310ede622e16ebd9df3bf338578f369d69353))

### Bug Fixes

* scene overlays allow overflow view's right side ([40c4b64](https://github.com/MoonHug-Editor/moonhug/commit/40c4b64896cddc7122d35332566bf89119554105))

## [0.94.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.93.1...v0.94.0) (2026-09-08)

### Features

* path bar in project view ([246c62d](https://github.com/MoonHug-Editor/moonhug/commit/246c62dfdbf2e209f32eae3abfe43a3fdef511e3))
* slider widget in editor ([095b1bd](https://github.com/MoonHug-Editor/moonhug/commit/095b1bd05883b23f89af62aacd867ea30d2dc3ee))

## [0.93.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.93.0...v0.93.1) (2026-09-08)

### Bug Fixes

* add settings hotkey, move component menus, remove unused Script component ([1ab2f62](https://github.com/MoonHug-Editor/moonhug/commit/1ab2f625a5a2d53a3924848e915eeeacbdd24191))

## [0.93.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.92.0...v0.93.0) (2026-09-08)

### Features

* relaunch editor button ([0705a89](https://github.com/MoonHug-Editor/moonhug/commit/0705a89c18a6e7f44d4c2bd27f162561355fdebd))

### Bug Fixes

* color undo, minor game view bg color change ([1d81bc2](https://github.com/MoonHug-Editor/moonhug/commit/1d81bc23fba2418524b57b48e111ab58db31e473))

## [0.92.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.91.0...v0.92.0) (2026-09-06)

### Features

* draw tab menu button instead of close all tabs ([1dacf30](https://github.com/MoonHug-Editor/moonhug/commit/1dacf3075194585ff4e7f134af9099d69cd04c29))
* scene view toolbars, game view toolbar ([0687b96](https://github.com/MoonHug-Editor/moonhug/commit/0687b9654154fc82385926c474667c77c1e2c5a6))

## [0.91.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.90.0...v0.91.0) (2026-09-06)

### Features

* 9-slice and tiled image sprites ([d221f1b](https://github.com/MoonHug-Editor/moonhug/commit/d221f1b72a2fbead493cd1f5394403e144984821))
* add icons to views' tab labels ([b989cfc](https://github.com/MoonHug-Editor/moonhug/commit/b989cfccc121f99f1f31c50cb7a80d84ecea12c8))
* box select mhgui, text support non-latin glyphs ([6a18160](https://github.com/MoonHug-Editor/moonhug/commit/6a181603cf42f5e98019a313d83225c14c0f50ab))
* rect handles UX ([470eea1](https://github.com/MoonHug-Editor/moonhug/commit/470eea1acc142c089902be06618fdd339c7a8914))
* search with spaces support ([4800e0f](https://github.com/MoonHug-Editor/moonhug/commit/4800e0f3d8c8062d9bcb18630b695094a1153fe4))

## [0.90.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.89.0...v0.90.0) (2026-09-06)

### Features

* canvas mode ScreenSpaceCamera, WorldSpace ([bed2778](https://github.com/MoonHug-Editor/moonhug/commit/bed2778b02bf65bede823682f411c2c57bbc9785))
* component names match code, add component popup with search ([0b43bc8](https://github.com/MoonHug-Editor/moonhug/commit/0b43bc8e973aa80d9639d694c945b90f577fa11c))
* organize add component menu ([4e46a4d](https://github.com/MoonHug-Editor/moonhug/commit/4e46a4dd1da84da8f59dc6e143e5d8b8562a3924))

### Bug Fixes

* remove additive scenes on stop simulate ([3a6ed6a](https://github.com/MoonHug-Editor/moonhug/commit/3a6ed6a89cab73bfcf47c147ac73a1ca05acf90d))

## [0.89.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.88.0...v0.89.0) (2026-09-06)

### Features

* multi-edit rect transform inspector ([213ec16](https://github.com/MoonHug-Editor/moonhug/commit/213ec16f335bcdcb141a597f08b651fda1c8b9be))
* multi-edit rect transform inspector, improve demo menu.scene ([8da1f81](https://github.com/MoonHug-Editor/moonhug/commit/8da1f81dd0343e75d08d1e04dc8465ee3107737d))

### Bug Fixes

* simulation and build input focusing and reacting ([e90c8f6](https://github.com/MoonHug-Editor/moonhug/commit/e90c8f68d0497f45dafaf7e68b5473548e2fa4c3))

## [0.88.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.87.0...v0.88.0) (2026-09-06)

### Features

* rect transform inspector UX ([4d69c93](https://github.com/MoonHug-Editor/moonhug/commit/4d69c93bd0da7dde510a67e270f4a76ac82d0756))

## [0.87.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.86.0...v0.87.0) (2026-09-06)

### Features

* add mhgui plugin ([53c6087](https://github.com/MoonHug-Editor/moonhug/commit/53c6087dc08b13cfa6a9ac6287b5bc40d0c92f9d))
* mhgui Canvas, RectTransform, Image ([3152504](https://github.com/MoonHug-Editor/moonhug/commit/3152504ef582c191da66af4a4ab02d7e1c86447b))
* more text settings ([74af28e](https://github.com/MoonHug-Editor/moonhug/commit/74af28e81e3a152c80bff2b16ba05d9a6be01e35))
* orientation scene overlay, 2d scene camera mode for better mhgui UX ([b0bfbd4](https://github.com/MoonHug-Editor/moonhug/commit/b0bfbd41c740a7689dec10267a047aec3fbb9b9e))

### Bug Fixes

* enum undo fix ([1ac095a](https://github.com/MoonHug-Editor/moonhug/commit/1ac095aaeda4641abbdcc1b9fed971f0c56b6cae))
* escape text input unfocus without revert, label unlabeled undo steps ([a3ad550](https://github.com/MoonHug-Editor/moonhug/commit/a3ad55028dfcd29de750e7fb1554561b00aab31a))
* prevent scene overlay flickering ([5926837](https://github.com/MoonHug-Editor/moonhug/commit/59268370c3c5b0774b72520927b21196b561883e))
* tank demo ([f133b0c](https://github.com/MoonHug-Editor/moonhug/commit/f133b0c448642702d3d6172770a00cf029581f35))

## [0.86.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.85.0...v0.86.0) (2026-09-04)

### Features

* up themes, use roboto-medium font ([05753d2](https://github.com/MoonHug-Editor/moonhug/commit/05753d291112f0aea4d8dda3ae5b81df3fdea9e8))

### Bug Fixes

* improve pane splitter visuals ([55f351f](https://github.com/MoonHug-Editor/moonhug/commit/55f351f4ae7ace7c31f099b0d8054ce881aeffc1))

## [0.85.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.84.0...v0.85.0) (2026-09-02)

### Features

* license ([d587724](https://github.com/MoonHug-Editor/moonhug/commit/d587724337d1ab4ed073eac47bb45f4e300d9f2c))

## [0.84.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.83.1...v0.84.0) (2026-09-02)

### Features

* audio mix fade in timeline ([f4c759f](https://github.com/MoonHug-Editor/moonhug/commit/f4c759f86a6d7ccfc97554fa5653bd88cbb59760))
* undo API unification and cleanup ([8edfe6e](https://github.com/MoonHug-Editor/moonhug/commit/8edfe6eeb7a01866d4bb5baaa2bbc10cb70e3ddf))

## [0.83.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.83.0...v0.83.1) (2026-09-01)

### Bug Fixes

* no_nil unions ([2d9abe6](https://github.com/MoonHug-Editor/moonhug/commit/2d9abe69e4eb3ac8cf8a365596cc2ece941680e5))

## [0.83.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.82.1...v0.83.0) (2026-08-31)

### Features

* add script_gen and tween_gen for plugins ([d8ec840](https://github.com/MoonHug-Editor/moonhug/commit/d8ec840b9eaac2a8a29132c872cf35ec21d387fa))
* log time into terminal too ([ff5cb43](https://github.com/MoonHug-Editor/moonhug/commit/ff5cb437a36ebaa931e4cb03b74139a742d2dece))
* script track and clip ([b74905c](https://github.com/MoonHug-Editor/moonhug/commit/b74905ca7d5f2347c3d773fa61eb8184d36ce70a))
* tween track ([b9ae230](https://github.com/MoonHug-Editor/moonhug/commit/b9ae230858b397a2f34066ded475f98e2a98868e))

### Bug Fixes

* rename ([9451be0](https://github.com/MoonHug-Editor/moonhug/commit/9451be0e55a6faa4b1f862559b8d71819cd418c2))

## [0.82.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.82.0...v0.82.1) (2026-08-30)

### Bug Fixes

* -vet-unused, timeline clear particle on clip end ([ba02037](https://github.com/MoonHug-Editor/moonhug/commit/ba02037704520afa49b21e6b03270f227874b50d))
* editor frame capture ([97a9488](https://github.com/MoonHug-Editor/moonhug/commit/97a94881747ecc178db7ccc99e6b527a23065a5a))

## [0.82.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.81.0...v0.82.0) (2026-08-28)

### Features

* locate the project root by directory content ([0bcbdd6](https://github.com/MoonHug-Editor/moonhug/commit/0bcbdd6396298680d093ffbec415940a54fb80c5))
* move editor settings to UserSettings, gitignore ([0aa2b41](https://github.com/MoonHug-Editor/moonhug/commit/0aa2b4152c907eb8b04785c40ffae48205197188))
* replace the build scripts with tools/mh ([07454e7](https://github.com/MoonHug-Editor/moonhug/commit/07454e786859f33c75e29546fd029ff2c517fbb4))

### Bug Fixes

* anchor the editor and app with project_chdir_root ([11c940c](https://github.com/MoonHug-Editor/moonhug/commit/11c940c4c8432de032ab6c607c360f8fe17ae113))
* build prebuild scan paths with forward slashes ([ed31b25](https://github.com/MoonHug-Editor/moonhug/commit/ed31b25667c3f2d33d3e61f4a863169dfd622262))
* scene fix ([1823bd5](https://github.com/MoonHug-Editor/moonhug/commit/1823bd5c3367b619a4c010af8a2e490403377f4f))
* skip shaders whose source has not changed ([7d92b5c](https://github.com/MoonHug-Editor/moonhug/commit/7d92b5c419424ea7c4654c3d92d75daf7acd7934))
* split the crash journal ucontext read per platform ([781d66f](https://github.com/MoonHug-Editor/moonhug/commit/781d66f2263b21b507653c18152fe8c8b271f993))

## [0.81.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.80.0...v0.81.0) (2026-08-28)

### Features

* nested timelines ([972e2c6](https://github.com/MoonHug-Editor/moonhug/commit/972e2c665c2fb2f7636fdbe0f03f165786af4d46))

## [0.80.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.79.0...v0.80.0) (2026-08-27)

### Features

* animation properties ([e33f670](https://github.com/MoonHug-Editor/moonhug/commit/e33f6701bb1423d808943f7358e65745c838753e))
* sequencer ([a40af4d](https://github.com/MoonHug-Editor/moonhug/commit/a40af4d0c421ab53e141c6da5a710029d9df745c))
* view_sequencer and sample scene ([e6d90fd](https://github.com/MoonHug-Editor/moonhug/commit/e6d90fdb94bd4f835eddc3ae9b8dda8f39f4f3d5))

### Bug Fixes

* audio preview play ([3e42d3c](https://github.com/MoonHug-Editor/moonhug/commit/3e42d3ced8dd58383d7b87312e5490008ccf1ee3))
* leftover transforms after ping current scene ([618ed04](https://github.com/MoonHug-Editor/moonhug/commit/618ed04436651d7333db70b184c908838319e601))
* uaf ([111187e](https://github.com/MoonHug-Editor/moonhug/commit/111187ea8e3a007807edb4309e26eeca5af9b0ef))

## [0.79.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.78.0...v0.79.0) (2026-08-25)

### Features

* initial particles. preview fixes ([cfd1703](https://github.com/MoonHug-Editor/moonhug/commit/cfd1703b3c9e1c287c0e92a3ac91d2719344abd4))
* minMaxCurve ([c7cdd93](https://github.com/MoonHug-Editor/moonhug/commit/c7cdd93c850047b1269e126c49e0f582c24d0ff6))
* particle system random seed ([6082e82](https://github.com/MoonHug-Editor/moonhug/commit/6082e82db0f6d09e5278cebcdcac23c208e13915))
* particle trails ([ec0928b](https://github.com/MoonHug-Editor/moonhug/commit/ec0928b1edb7461f82d4b01eb5e5a7a2de15fabc))
* particles gizmo ([c998dea](https://github.com/MoonHug-Editor/moonhug/commit/c998dea202fedc79d012a6749cc711eb849a8e02))
* particles preview world, particle related improvements ([2770a39](https://github.com/MoonHug-Editor/moonhug/commit/2770a3940626b6c87757a53ab2056c1960b6d19b))
* particles_samples.scene ([f743517](https://github.com/MoonHug-Editor/moonhug/commit/f743517df6d0a2198a7ec2dd6bddfceef1accc5a))
* particleSystem types and inspector improvement ([f2c24c3](https://github.com/MoonHug-Editor/moonhug/commit/f2c24c310e218067bc1a58d5dc8ea15e747eef4c))
* sub-emitters ([1c6ef0b](https://github.com/MoonHug-Editor/moonhug/commit/1c6ef0b1c094db450ab074ea4c18a25a7e073158))

### Bug Fixes

* memory fixes ([02ca39e](https://github.com/MoonHug-Editor/moonhug/commit/02ca39e09ad1f06769c1689d664b94a37a0bbf5d))

## [0.78.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.77.0...v0.78.0) (2026-08-25)

### Features

* asset preview ([e8d464e](https://github.com/MoonHug-Editor/moonhug/commit/e8d464ef0d28994f243b10ab15bb94647e170557))
* use PPtr for mesh in MeshFilter ([bec4572](https://github.com/MoonHug-Editor/moonhug/commit/bec4572e3477fec432eea2b5fb620f24a8a50cab))

## [0.77.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.76.0...v0.77.0) (2026-08-23)

### Features

* add sprite-editor window ([7a76087](https://github.com/MoonHug-Editor/moonhug/commit/7a76087de2d55abab659abb81aae3fd6c69dc99c))
* extract sprites ([040513c](https://github.com/MoonHug-Editor/moonhug/commit/040513cc0774895df4031f4d5faae08eee7a61ae))
* Render_Collector seam ([77b924d](https://github.com/MoonHug-Editor/moonhug/commit/77b924db009e79b8f5141531664803e9e2551014))
* sub-assets preview in project and select in PPtr fields ([a1fa116](https://github.com/MoonHug-Editor/moonhug/commit/a1fa1168f635b46e7aec87274778a0e9a18a0e3d))
* texture with N sprites ([3727310](https://github.com/MoonHug-Editor/moonhug/commit/37273107df659303080009bf7a1846aa41abc0d3))
* use sub-asset ref for sprites ([42c5cca](https://github.com/MoonHug-Editor/moonhug/commit/42c5ccac58b7fe7160d9930e8160a0865395cd5b))

## [0.76.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.75.0...v0.76.0) (2026-08-23)

### Features

* asset catalog for build export ([9ab60fb](https://github.com/MoonHug-Editor/moonhug/commit/9ab60fb445297caa4c64eea807753b8e9532b613))

## [0.75.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.74.0...v0.75.0) (2026-08-22)

### Features

* extract animation ([7610e8a](https://github.com/MoonHug-Editor/moonhug/commit/7610e8af75c40ff66f6cec2c8d2d966a0251415a))

### Bug Fixes

* component lookup ([64a26a3](https://github.com/MoonHug-Editor/moonhug/commit/64a26a3dfcd08796f0d82887d880a491d60f4b05))

## [0.74.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.73.1...v0.74.0) (2026-08-22)

### Features

* add progress overlay ([553e747](https://github.com/MoonHug-Editor/moonhug/commit/553e74751efd0f1dab3cf910e02e8334d96d68dd))

## [0.73.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.73.0...v0.73.1) (2026-08-20)

### Bug Fixes

* ignore /logs/ ([48e0f3b](https://github.com/MoonHug-Editor/moonhug/commit/48e0f3b9a2c8f29c483d74ae0f5c216ee7c7a646))

## [0.73.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.72.0...v0.73.0) (2026-08-20)

### Features

* inspector drawers funnel ([cf47dc9](https://github.com/MoonHug-Editor/moonhug/commit/cf47dc9b923fded1e9cf52dff49920ee74ba9e5e))

### Bug Fixes

* remove _generated files, gitignore them ([305047b](https://github.com/MoonHug-Editor/moonhug/commit/305047b03f302b9a7e07d3f31624a94849f7b643))
* tweens retype memory owner fix ([a98c880](https://github.com/MoonHug-Editor/moonhug/commit/a98c88075c1b47c78b15e817525b1069ad966035))

## [0.72.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.71.0...v0.72.0) (2026-08-20)

### Features

* improve crash log (time, version) ([87cf97a](https://github.com/MoonHug-Editor/moonhug/commit/87cf97ad9a46ca4df578b2741b9d541059f08968))
* one-shot audio, fade ([7a14582](https://github.com/MoonHug-Editor/moonhug/commit/7a145825a609b326c54a0d1998562b229bb1eb73))

## [0.71.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.70.0...v0.71.0) (2026-08-20)

### Features

* add audio, AudioSource, playback ([1aa7a14](https://github.com/MoonHug-Editor/moonhug/commit/1aa7a146828f666dbbecbac630582af2d89e13af))
* add AudioListener, pitch, mute, normalize ([89b5f4c](https://github.com/MoonHug-Editor/moonhug/commit/89b5f4c9adbec4a320049216a3e6cee80ce07526))

## [0.70.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.69.0...v0.70.0) (2026-08-20)

### Features

* tweens rewrite for modularity ([7cd20a7](https://github.com/MoonHug-Editor/moonhug/commit/7cd20a7cad3f46e88801d28487b3ab21816af77a))

## [0.69.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.68.0...v0.69.0) (2026-08-13)

### Features

* add Phase.SerializationInit to help decoupling ([510ef40](https://github.com/MoonHug-Editor/moonhug/commit/510ef404672f36e315396fb2df7a33fb1f7a4dc0))
* amend extract tween package ([4ab8f32](https://github.com/MoonHug-Editor/moonhug/commit/4ab8f324941e3a4f893806f92ba76e9eab1d81fc))
* extract audio importer ([ca88c7a](https://github.com/MoonHug-Editor/moonhug/commit/ca88c7a85bb6542b261f6d37230778fc509cbd17))
* extract core package for easier decoupling ([b939298](https://github.com/MoonHug-Editor/moonhug/commit/b93929894d8050ea664968a736db1f427b0f6132))
* gen folder for plugin packages ([081ca2b](https://github.com/MoonHug-Editor/moonhug/commit/081ca2b9314a597b0062b3befcbf0edc0b065bc2))
* make gen special folder ([fac97f1](https://github.com/MoonHug-Editor/moonhug/commit/fac97f1663b5312fe9fa92818ef76848188f0415))
* move Phases to core package ([2f3cfbe](https://github.com/MoonHug-Editor/moonhug/commit/2f3cfbeb47de5848046c551aba007ea8c14a0727))
* tween core to allow extending ([9604faa](https://github.com/MoonHug-Editor/moonhug/commit/9604faa4aa410032fd989af50e10f99777eafbd7))

## [0.68.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.67.0...v0.68.0) (2026-08-11)

### Features

* animation interpolation test assets ([89e8fb9](https://github.com/MoonHug-Editor/moonhug/commit/89e8fb935c6582eb9a5dabd913a07c87d8437bf1))
* extract tween package ([36b433f](https://github.com/MoonHug-Editor/moonhug/commit/36b433ffb1dc48cf5d03b251009ea41ae2003c8f))
* inspector multiedit over the whole selection ([66e9144](https://github.com/MoonHug-Editor/moonhug/commit/66e914497bdeb3f1f3a6266fd5da71045c571a7b))
* MCP multiselect and whole-editor screenshots ([e56118d](https://github.com/MoonHug-Editor/moonhug/commit/e56118de9b0f6e3a00034a08044424a2f8d0abc6))
* node graph package ([af95a75](https://github.com/MoonHug-Editor/moonhug/commit/af95a750881a59afb4ff27fd6f0f5088c2a52311))
* selectable history detail pane ([a2dd3fe](https://github.com/MoonHug-Editor/moonhug/commit/a2dd3feaa7675d61e92f3b55df41ecfb40cf663f))
* tween graph view ([033ae03](https://github.com/MoonHug-Editor/moonhug/commit/033ae0331477b0e675ab925355937235418ee69a))
* undo edit sessions, one transaction for value edits ([43711ed](https://github.com/MoonHug-Editor/moonhug/commit/43711ed900b361face31430e1050df4cfc7c330b))

### Bug Fixes

* ASCII dashes in UI strings, the font atlas has no em dash ([b1681cc](https://github.com/MoonHug-Editor/moonhug/commit/b1681cc12500b018168b1cd14631099a73fa8b8f))
* free Animation and ButtonsExample heap fields on destroy ([f169411](https://github.com/MoonHug-Editor/moonhug/commit/f169411437a0082807caa258e7120a87cfae8d54))
* keep euler angles in the human-readable spelling through gimbal ([58ec861](https://github.com/MoonHug-Editor/moonhug/commit/58ec8616fd6fe0fb85759e64eae8332ac187eada))
* skip re-import of meshes that already failed to import ([955b111](https://github.com/MoonHug-Editor/moonhug/commit/955b1110a6dd9a4a854c5b113f3f673142e8bff6))

## [0.67.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.66.1...v0.67.0) (2026-08-08)

### Features

* crash_journal ([9ab7ebe](https://github.com/MoonHug-Editor/moonhug/commit/9ab7ebeb3a0403deedb867583054bdc882dea1c9))

## [0.66.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.66.0...v0.66.1) (2026-08-08)

### Bug Fixes

* move, rename, docs ([00a39a4](https://github.com/MoonHug-Editor/moonhug/commit/00a39a4e1c543619b2ce7aacefe6037e0a528789))

## [0.66.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.65.0...v0.66.0) (2026-08-08)

### Features

* mcp ([c7ccb26](https://github.com/MoonHug-Editor/moonhug/commit/c7ccb26c548a167b5ad42556b9f9699d1ed4ee83))
* mcp improvements, settings.enabled, generator ([f8c7bbb](https://github.com/MoonHug-Editor/moonhug/commit/f8c7bbbb47d8be61b43ffcda779401d5fd9b39de))

### Bug Fixes

* generated sort order ([133e7e3](https://github.com/MoonHug-Editor/moonhug/commit/133e7e3ef1882e8908e02a7c137aaad49ed9b3cb))

## [0.65.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.64.0...v0.65.0) (2026-08-07)

### Features

* pool_next components iteration ([392007e](https://github.com/MoonHug-Editor/moonhug/commit/392007eeffb2be0b75d7fdc6a7d2e10d65ac6d4f))
* shader compile failure fallback to older artifact ([ff4268d](https://github.com/MoonHug-Editor/moonhug/commit/ff4268da4999fecbe1a729582ac67a4680e29aab))

## [0.64.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.63.0...v0.64.0) (2026-08-07)

### Features

* library folder rework, cache thumbnails ([7961536](https://github.com/MoonHug-Editor/moonhug/commit/7961536e17bf2fe5c6332d9eeebc142547ee8cc1))
* project_view thumbnails ([50ee18a](https://github.com/MoonHug-Editor/moonhug/commit/50ee18a91cb01be4efba77189fda10c77184d1ff))

## [0.63.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.62.0...v0.63.0) (2026-08-06)

### Features

* apply overrides, project_settings feature ([4e60308](https://github.com/MoonHug-Editor/moonhug/commit/4e6030860b810eb1b27b86b9a9fd6259947133fc))

## [0.62.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.61.0...v0.62.0) (2026-08-04)

### Features

* editor_window feature ([72d59ce](https://github.com/MoonHug-Editor/moonhug/commit/72d59ce746c2cde550ad0741b57d6d5a40ab0caa))
* up to 8 lights rendering ([7d995a3](https://github.com/MoonHug-Editor/moonhug/commit/7d995a3ed6b63554e8ee8f21160ee56b50e3d7a2))

## [0.61.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.60.0...v0.61.0) (2026-08-04)

### Features

* reorder collection elements in inspector by drag ([faed162](https://github.com/MoonHug-Editor/moonhug/commit/faed162dc214904569acc8933a1fb5833479ae15))

## [0.60.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.59.1...v0.60.0) (2026-08-04)

### Features

* simulate playmode in editor ([49a615d](https://github.com/MoonHug-Editor/moonhug/commit/49a615d9f744bfe0b54d356f13963c53ff7b87a2))

### Bug Fixes

* sim_host phase_run ([1089991](https://github.com/MoonHug-Editor/moonhug/commit/1089991a85a29ccbc3558ad815b939684f1ea8bc))

## [0.59.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.59.0...v0.59.1) (2026-08-02)

### Bug Fixes

* inspector UX ([ee359e7](https://github.com/MoonHug-Editor/moonhug/commit/ee359e7adbee3a5baa1ca2f06b18311c5a18312e))

## [0.59.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.58.0...v0.59.0) (2026-08-01)

### Features

* add PrefabsSpec.md ([a447d0f](https://github.com/MoonHug-Editor/moonhug/commit/a447d0ffe43ebe2af2192d9303aac4c677d92602))
* overrides list ([b925bd5](https://github.com/MoonHug-Editor/moonhug/commit/b925bd52d5c3f4211da24ed0ffc60aa5cee9b5d7))

## [0.58.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.57.0...v0.58.0) (2026-08-01)

### Features

* add/remove component on nested scene ([d0fd9c0](https://github.com/MoonHug-Editor/moonhug/commit/d0fd9c0c4820e624282d77f0592c3d606238aef7))
* immediate overrides, rename fixes ([a87a680](https://github.com/MoonHug-Editor/moonhug/commit/a87a680bb557e54eb68116a97b4edf539ed136bd))

### Bug Fixes

* make Ref field open picker on press None ([42b7f10](https://github.com/MoonHug-Editor/moonhug/commit/42b7f10a9d941851b3f712f2aba57c7fb0810c5b))
* menu fix ([30846d5](https://github.com/MoonHug-Editor/moonhug/commit/30846d51a951237065d5eb60b21090bcf9898012))
* revert and reset override fixes ([5ca565d](https://github.com/MoonHug-Editor/moonhug/commit/5ca565d400a7d849e8f05eb147786c703eaf501e))

## [0.57.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.56.0...v0.57.0) (2026-07-30)

### Features

* add physics3d_sample sample package ([8f56faa](https://github.com/MoonHug-Editor/moonhug/commit/8f56faaf53cb68d541b7331f39cd04542f69136e))
* package folder inspector ([8af3c5d](https://github.com/MoonHug-Editor/moonhug/commit/8af3c5dd5ea0070c64d8029d2809e981ea73c7d3))

## [0.56.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.55.0...v0.56.0) (2026-07-30)

### Features

* texture pixels per unit, physics2d_sample package ([5946487](https://github.com/MoonHug-Editor/moonhug/commit/5946487d77ae7eca6da8193a75f0e9fd44a5c7fe))

## [0.55.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.54.0...v0.55.0) (2026-07-29)

### Features

* add view_playable_graph ([64e5d59](https://github.com/MoonHug-Editor/moonhug/commit/64e5d5945f58bdefbc309e33e1f1ad8237cca747))
* change View menu to Window, add shortcuts ([eac9195](https://github.com/MoonHug-Editor/moonhug/commit/eac9195d51920932cce35931aad9dbac3bf8019d))

## [0.54.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.53.0...v0.54.0) (2026-07-28)

### Features

* view_animation tracks and key frames ([b870b33](https://github.com/MoonHug-Editor/moonhug/commit/b870b33a95948ae5e1a55274717f8bf53c9bce0b))

## [0.53.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.52.0...v0.53.0) (2026-07-28)

### Features

* playable graph ([81095d1](https://github.com/MoonHug-Editor/moonhug/commit/81095d181d35c09c479b173a9b6ac479a3219aab))
* view_animation, scrub preview ([a8cd619](https://github.com/MoonHug-Editor/moonhug/commit/a8cd619c0eab1cf49688c08fd0731a7f2e86c1fd))

## [0.52.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.51.0...v0.52.0) (2026-07-25)

### Features

* use *.odin files for run configs ([7ad4b7c](https://github.com/MoonHug-Editor/moonhug/commit/7ad4b7cb5bc85edaf81bd1d45e09376a9c6890ff))

## [0.51.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.50.0...v0.51.0) (2026-07-25)

### Features

* add spectrum theme ([e61c00c](https://github.com/MoonHug-Editor/moonhug/commit/e61c00c97bc6dd5bcde83a7b86cca31c74a60052))
* left aligned input fields ([b911297](https://github.com/MoonHug-Editor/moonhug/commit/b91129718a0fb32cf13d8da10e1aa9e0289fec7a))

### Bug Fixes

* checkmark visible color ([c33663e](https://github.com/MoonHug-Editor/moonhug/commit/c33663ecb4b2f39fdcb744c10b76598b40c7ffe6))
* field label and value size UX ([632275c](https://github.com/MoonHug-Editor/moonhug/commit/632275ce8a2793cfe7dd0eba26fce793846abb14))
* text color in history view ([604c0d2](https://github.com/MoonHug-Editor/moonhug/commit/604c0d29bb29c26713dd339a0dc3b8f933993161))

## [0.50.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.49.0...v0.50.0) (2026-07-25)

### Features

* add decorator_button ([cc38ada](https://github.com/MoonHug-Editor/moonhug/commit/cc38ada652c6476c3cb7fd40cd3db2c6dd702002))
* inspector button improvements ([4cdb8a1](https://github.com/MoonHug-Editor/moonhug/commit/4cdb8a12415172a7f4328137fc30c46589d074d5))

## [0.49.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.48.1...v0.49.0) (2026-07-24)

### Features

* drop incremental local_id in favour of random for better support of merging ([ec8ec30](https://github.com/MoonHug-Editor/moonhug/commit/ec8ec30fb8b1b5c310afb243fad969b7ec95ff39))
* missing components support in inspector ([f77b69e](https://github.com/MoonHug-Editor/moonhug/commit/f77b69e8d7ce7bd945d0d4e166f9d6e5caca360e))

### Bug Fixes

* drop legacy save data, save floats without trailing 0 ([d95d983](https://github.com/MoonHug-Editor/moonhug/commit/d95d983564cda400a5faff214fcd697f101aa67e))
* file_next_local_id grows only for unique local_ids ([30560c1](https://github.com/MoonHug-Editor/moonhug/commit/30560c105756f99ba8d9b9bdea360ede478cf882))
* rebind deleted object id when undo delete ([6c110ec](https://github.com/MoonHug-Editor/moonhug/commit/6c110ec7b3e531940a40b074528c3a21b349970a))
* resolve refs to non-saved objects ([0b3a174](https://github.com/MoonHug-Editor/moonhug/commit/0b3a174a7e7f6e5a11b6a1f1bfe8c455b8be8862))
* unresolved ref fix ([d6b4754](https://github.com/MoonHug-Editor/moonhug/commit/d6b4754f112ee399ddf556f75620006cb9220a70))

## [0.48.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.48.0...v0.48.1) (2026-07-22)

### Bug Fixes

* change import collection ([8b6ad5b](https://github.com/MoonHug-Editor/moonhug/commit/8b6ad5be2c60d1e46fb75d6e906106361c1ecd99))

## [0.48.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.47.1...v0.48.0) (2026-07-22)

### Features

* Animation, AnimationClip.anim, prewired scene extraction from gltf ([2c9694a](https://github.com/MoonHug-Editor/moonhug/commit/2c9694a17432450432f7d15a33ba4b61537b42aa))
* app as package ([78b157d](https://github.com/MoonHug-Editor/moonhug/commit/78b157d848a0e85d2a0f3e91a285bce881613d72))
* scene view flythrough smoothing ([3333a8d](https://github.com/MoonHug-Editor/moonhug/commit/3333a8d58b35259abd7f5bef82d68ec92d49410c))

## [0.47.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.47.0...v0.47.1) (2026-07-20)

### Bug Fixes

* improve grid and snap scene overlay buttons ([e0939ee](https://github.com/MoonHug-Editor/moonhug/commit/e0939ee62b37101b107a6e4fc8ebb237d668be9a))
* use odin build -out instead of odin run to prevent odin process in memory ([930ced8](https://github.com/MoonHug-Editor/moonhug/commit/930ced8ef7fce752dfd26eefe629e8543644b4ca))

## [0.47.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.46.1...v0.47.0) (2026-07-20)

### Features

* wrap input into package ([78327fe](https://github.com/MoonHug-Editor/moonhug/commit/78327fe0fa517d931b9185e14f535805d447db03))

## [0.46.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.46.0...v0.46.1) (2026-07-20)

### Bug Fixes

* make phase Phases work across plugins, replace debug_draw with phase ([34a0299](https://github.com/MoonHug-Editor/moonhug/commit/34a02991046349fb39dd4988295aaf15fcbf643c))

## [0.46.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.45.0...v0.46.0) (2026-07-19)

### Features

* f3 in app to debug draw physics gizmos ([396918b](https://github.com/MoonHug-Editor/moonhug/commit/396918b7761c654e2c8f21781dcc45c753716e33))

### Bug Fixes

* improve scene camera fly-through ([7c49a1c](https://github.com/MoonHug-Editor/moonhug/commit/7c49a1cd59d6142b756efce63c690be8a267afa2))

## [0.45.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.44.0...v0.45.0) (2026-07-19)

### Features

* improve assets menu ([b800d10](https://github.com/MoonHug-Editor/moonhug/commit/b800d10911a0e28a5a8f9110a312bff211e79415))
* plugin tests now are imported to main tests suite, generated by separate prebuild call ([18c0634](https://github.com/MoonHug-Editor/moonhug/commit/18c0634e30a621befc448cb11cfbe782e4bde4ac))

### Bug Fixes

* kinematic and dynamic bodies collision during sync ([016da09](https://github.com/MoonHug-Editor/moonhug/commit/016da095f1b685b12e47c9b02f1208aba715dacb))

## [0.44.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.43.0...v0.44.0) (2026-07-19)

### Features

* add 3D Object menus, scale collider with transform ([1f27645](https://github.com/MoonHug-Editor/moonhug/commit/1f276451e3dba390486da26d2670c8229eaeb201))
* add essentials plugin with meshes, shaders, materials ([fadfa2c](https://github.com/MoonHug-Editor/moonhug/commit/fadfa2c223eef11b68652d77f51fd97309c8403e))
* improve menus ([0e2bc50](https://github.com/MoonHug-Editor/moonhug/commit/0e2bc5035524487f16f054119dacee685de66fc0))

## [0.43.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.42.0...v0.43.0) (2026-07-19)

### Features

* add physics(3d) plugin ([f27ef3a](https://github.com/MoonHug-Editor/moonhug/commit/f27ef3a454a0b311d3e20b445c79b1adbd22da74))
* add physics2d plugin, fixed tick ([97143e9](https://github.com/MoonHug-Editor/moonhug/commit/97143e9eabc6e66c8554df17ea544a254d169a26))
* add plugins feature ([c684149](https://github.com/MoonHug-Editor/moonhug/commit/c6841493a1823cbce9af535d55b039c152380f1d))
* on_draw_gizmos attributes ([627be40](https://github.com/MoonHug-Editor/moonhug/commit/627be40c20f2b618bc992915eec08ba1f8e5a718))
* tests per plugin ([07358ab](https://github.com/MoonHug-Editor/moonhug/commit/07358ab8fe7e5bf884e73c5805b7c0247d67a690))

### Bug Fixes

* cache project dirs for performance ([3d30999](https://github.com/MoonHug-Editor/moonhug/commit/3d309995fd786fbcb024b21a124c8d2b5e521a25))
* compilation fix after odin update ([e0a2e94](https://github.com/MoonHug-Editor/moonhug/commit/e0a2e9490830552b3103adaa8d13e1b8a2363929))

## [0.42.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.41.0...v0.42.0) (2026-07-17)

### Features

* more context menu items in project ([890a9be](https://github.com/MoonHug-Editor/moonhug/commit/890a9be73e3a0cae485e5bcc7a89c07c9ddabd7b))
* multi move and rubber-band select ([6991f02](https://github.com/MoonHug-Editor/moonhug/commit/6991f029064df3c57330c9ec35d41a3d3b788fb3))

## [0.41.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.40.0...v0.41.0) (2026-07-16)

### Features

* input_debug window, apply icon fix ([00409f7](https://github.com/MoonHug-Editor/moonhug/commit/00409f7e625622de556608a05d78cc861a512c87))
* multiselection ([ce14843](https://github.com/MoonHug-Editor/moonhug/commit/ce14843f345d03449435ea4eb7f5e8e5ce911f05))

### Bug Fixes

* improve gizmo ([51b22fe](https://github.com/MoonHug-Editor/moonhug/commit/51b22fe3b02cc9d78962f3631306148440c0fc20))
* make undo work for assets and selection ([eb6c6fb](https://github.com/MoonHug-Editor/moonhug/commit/eb6c6fb5b0a31c8fed634945558776b6b0003c49))

## [0.40.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.39.0...v0.40.0) (2026-07-14)

### Features

* add image based lighting for environment ([6be09e3](https://github.com/MoonHug-Editor/moonhug/commit/6be09e3a62e98f0b90401656606670dfe276fe6a))
* glb extract textures and auto-create .mat ([9130c3e](https://github.com/MoonHug-Editor/moonhug/commit/9130c3e8a7cfade75db82fe93dea0d2cfd2ade13))
* pbr, specular shaders ([10ef134](https://github.com/MoonHug-Editor/moonhug/commit/10ef134f49771d85011f2400d862a12c380f9472))

## [0.39.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.38.0...v0.39.0) (2026-07-14)

### Features

* material in SpriteRenderer ([8671344](https://github.com/MoonHug-Editor/moonhug/commit/86713449a2c2a64ba90baca71a899aa7912c4206))

## [0.38.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.37.0...v0.38.0) (2026-07-13)

### Features

* add directional Light component ([0e6fe16](https://github.com/MoonHug-Editor/moonhug/commit/0e6fe16379cfbf7b533add9e15914136e54359dc))
* custom shaders, material properties ([3d516e5](https://github.com/MoonHug-Editor/moonhug/commit/3d516e5b7f39d7ccf27c312b19b138a789a0df0b))

## [0.37.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.36.0...v0.37.0) (2026-07-13)

### Features

* add material and shader ([284a91a](https://github.com/MoonHug-Editor/moonhug/commit/284a91a00bd8d06738f2210ef18723c7e12e22be))

## [0.36.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.35.0...v0.36.0) (2026-07-13)

### Features

* add snap toolbar ([8906540](https://github.com/MoonHug-Editor/moonhug/commit/890654065aee1575588d2ec8c689bdad0bb02551))
* add sprite sorting group ([30dad9f](https://github.com/MoonHug-Editor/moonhug/commit/30dad9f20293f2fe5f16c07e66ca6a3edcc30a0f))

## [0.35.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.34.0...v0.35.0) (2026-07-12)

### Features

* grid scene toolbar ([cb7c35a](https://github.com/MoonHug-Editor/moonhug/commit/cb7c35a9f957eb3c487cbabcbe170d86c8f8a44e))

## [0.34.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.33.0...v0.34.0) (2026-07-11)

### Features

* added @(scene_toolbar={id="", order=N}) extensibility ([9bf72fb](https://github.com/MoonHug-Editor/moonhug/commit/9bf72fb8f38ae47260cefc79fe0fffe604669fc4))

## [0.33.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.32.0...v0.33.0) (2026-07-11)

### Features

* dock toolbar in scene view ([9a28875](https://github.com/MoonHug-Editor/moonhug/commit/9a28875e5ff35a57e8e4c17aa3e500ee7657ae9e))

### Bug Fixes

* improve gizmo looks ([c10c19e](https://github.com/MoonHug-Editor/moonhug/commit/c10c19eebff5763b5b4c77c9ada334c0a6a26d02))

## [0.32.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.31.0...v0.32.0) (2026-07-11)

### Features

* add glb, gltf mesh import ([5ded605](https://github.com/MoonHug-Editor/moonhug/commit/5ded605dced702570536090588306226b179cd62))
* add MeshRenderer, MeshFilter, cube.glb, ext: extension field tag ([6611216](https://github.com/MoonHug-Editor/moonhug/commit/661121627024c8a9e8be6f8de67b99ac0d22cb45))
* replace raylib with sdl3 ([5f772bf](https://github.com/MoonHug-Editor/moonhug/commit/5f772bf3a593a3d08f41e3217c36147be367090c))
* rotate, scale gizmos ([2c6cd7d](https://github.com/MoonHug-Editor/moonhug/commit/2c6cd7d4537b3b6ffa000724180f52156b9ac7e9))
* scene picking ([b4dc8f1](https://github.com/MoonHug-Editor/moonhug/commit/b4dc8f1f7fa79afc33f2b18c11463b74ea508498))

## [0.31.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.30.0...v0.31.0) (2026-07-10)

### Features

* run app with current open scene state ([da67963](https://github.com/MoonHug-Editor/moonhug/commit/da67963c83b9d859bfe9d8ebeb5a0d5ae838446f))

## [0.30.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.29.0...v0.30.0) (2026-07-10)

### Features

* asset_db auto refresh ([f22a99f](https://github.com/MoonHug-Editor/moonhug/commit/f22a99ff2013cc94b9d16fd355311d827411e78e))
* ref object picker ([15a2b6f](https://github.com/MoonHug-Editor/moonhug/commit/15a2b6f5f0337a18a84dfb1ae8ac8d8dda298550))

### Bug Fixes

* scene variant icon, resizable console subview ([459d4d2](https://github.com/MoonHug-Editor/moonhug/commit/459d4d26ff1349a48ac12643c83fe026176a8453))
* variant overrides regression ([64f44fd](https://github.com/MoonHug-Editor/moonhug/commit/64f44fd53ae7c08f7956e2467c8c6d8f0686ebf5))

## [0.29.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.28.0...v0.29.0) (2026-07-08)

### Features

* console improve ([fa6e9e2](https://github.com/MoonHug-Editor/moonhug/commit/fa6e9e251ea510a1c9de0bae58f1137cc7f1fbb0))

## [0.28.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.27.0...v0.28.0) (2026-07-08)

### Features

* project, hierarchy improvements ([5af7793](https://github.com/MoonHug-Editor/moonhug/commit/5af7793cbdfb57f2013345611226c9fb7325f52e))

### Bug Fixes

* more icons ([26b0bb3](https://github.com/MoonHug-Editor/moonhug/commit/26b0bb3bca0a1d166f81f705ed6c446c846b6161))
* nested scene hash collision protection ([12e44d7](https://github.com/MoonHug-Editor/moonhug/commit/12e44d7ff9ec77a49ef1d0e60958a77fad958e46))

## [0.27.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.26.0...v0.27.0) (2026-07-07)

### Features

* allow components outside engine package ([e1445aa](https://github.com/MoonHug-Editor/moonhug/commit/e1445aad6c1aa193519a1dfa4e106aa76e9f0655))
* project window improvements ([3dc1aeb](https://github.com/MoonHug-Editor/moonhug/commit/3dc1aeb1af5a24bb834fe0aa1c44f672177e7e3f))

## [0.26.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.25.0...v0.26.0) (2026-07-06)

### Features

* add macOS editor icon ([0b0dc04](https://github.com/MoonHug-Editor/moonhug/commit/0b0dc04bafa7de16b1b6cd150e8e9da3903318f0))

## [0.25.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.24.0...v0.25.0) (2026-07-06)

### Features

* add demo menu scene, move files ([8428a1f](https://github.com/MoonHug-Editor/moonhug/commit/8428a1f8835393dff52f13be03435c233abb409b))

## [0.24.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.23.0...v0.24.0) (2026-07-02)

### Features

* improve console messages - add time, code line, icon ([0a7fc62](https://github.com/MoonHug-Editor/moonhug/commit/0a7fc62074e84343fb35885b64acc3c4aa80b3d5))

## [0.23.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.22.0...v0.23.0) (2026-07-01)

### Features

* add Material font icons ([ea9a58f](https://github.com/MoonHug-Editor/moonhug/commit/ea9a58fe3858552c7b21f0f158de2df887967b7f))

## [0.22.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.21.1...v0.22.0) (2026-06-30)

### Features

* up odin-imgui ([69a0ec9](https://github.com/MoonHug-Editor/moonhug/commit/69a0ec96897af3788832e8dc0df425978ec3170e))

## [0.21.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.21.0...v0.21.1) (2026-06-30)

### Bug Fixes

* override/revert in variants ([aedaf2c](https://github.com/MoonHug-Editor/moonhug/commit/aedaf2c8423c2c5bf6e7e53a563083ce72199b15))

## [0.21.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.20.0...v0.21.0) (2026-06-29)

### Features

* prefab variants ([44c621d](https://github.com/MoonHug-Editor/moonhug/commit/44c621da3dbb9c90441077bd3d94c6e99fff7ffe))

## [0.20.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.19.0...v0.20.0) (2026-06-28)

### Features

* apply override to immediate-parent prefab ([ac9246e](https://github.com/MoonHug-Editor/moonhug/commit/ac9246e834220d899fc6d4f60559b86588e62a79))

## [0.19.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.18.0...v0.19.0) (2026-06-21)

### Features

* Ref_Local inspector UX, up readme ([7e03e1e](https://github.com/MoonHug-Editor/moonhug/commit/7e03e1ed71dbadfc02e960cfe04c98359c864e97))
* rewrite prebuild generator ([ac3298b](https://github.com/MoonHug-Editor/moonhug/commit/ac3298bf94408cf26bfaa284e21179b250d38263))

## [0.18.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.17.0...v0.18.0) (2026-05-10)

### Features

* add @(cleanup) attr for external types cleanup ([bc9d31d](https://github.com/MoonHug-Editor/moonhug/commit/bc9d31dcc785d347063f201ee20c140576a20c41))
* deep nested prefabs ([1dac6f5](https://github.com/MoonHug-Editor/moonhug/commit/1dac6f5dab9a206e20f8c3af90f1070af133fc2d))
* squash commit. nested_patch_live_field of target, relies on correct cleanup_T. many fixes ([c7ffab7](https://github.com/MoonHug-Editor/moonhug/commit/c7ffab77e4868eb08137123d05ae708d7cc66242))

## [0.17.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.16.1...v0.17.0) (2026-04-26)

### Features

* nested scene overrides wip ([c291f5e](https://github.com/MoonHug-Editor/moonhug/commit/c291f5e3c6fb918148e0dfca8464d2157cb4e827))

## [0.16.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.16.0...v0.16.1) (2026-04-22)

### Bug Fixes

* cleanup at shutdown to track leaks better ([3104367](https://github.com/MoonHug-Editor/moonhug/commit/310436719ef488f46c3df11c894dc4664d65d1c4))

## [0.16.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.15.0...v0.16.0) (2026-04-22)

### Features

* add "No cameras rendering" message to view_game ([7589bf1](https://github.com/MoonHug-Editor/moonhug/commit/7589bf11b7a29cd4d011dae1f35d195b794dd3cd))
* add run_debug.sh with tracking allocator in main ([cd7e024](https://github.com/MoonHug-Editor/moonhug/commit/cd7e024a59cd907d563882e1c59338145d7470da))
* improve history view UX, up/down/enter keys, drag split ([453237b](https://github.com/MoonHug-Editor/moonhug/commit/453237b3ef18a2b62fdbd40d797e427c23856775))

### Bug Fixes

* fix some leaks ([dc5ad8a](https://github.com/MoonHug-Editor/moonhug/commit/dc5ad8a095995f266f70b3185663493d929a153e))

## [0.15.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.14.2...v0.15.0) (2026-04-22)

### Features

* hierarchy alt+shift+A to toggle transform.active, render active only ([e6b7c73](https://github.com/MoonHug-Editor/moonhug/commit/e6b7c731f68ef80d3749b28406e8e1cd3e12b789))

## [0.14.2](https://github.com/MoonHug-Editor/moonhug/compare/v0.14.1...v0.14.2) (2026-04-21)

### Bug Fixes

* use comp_zero instead of p^={} for zeroing component ([b2ffaba](https://github.com/MoonHug-Editor/moonhug/commit/b2ffabafa84d4a0aa1bd11baf61cf0b93a5582f1))

## [0.14.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.14.0...v0.14.1) (2026-04-19)

### Bug Fixes

* undo reparent when nested scene has same local_id transform ([e345e1a](https://github.com/MoonHug-Editor/moonhug/commit/e345e1a16139b05f5068e1d768eda820d06e2fb6))

## [0.14.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.13.0...v0.14.0) (2026-04-19)

### Features

* add undo feature ([5b2835f](https://github.com/MoonHug-Editor/moonhug/commit/5b2835f4ed1d717ba613dcc48d358538f0916e85))
* save views on/off ([9f99b3b](https://github.com/MoonHug-Editor/moonhug/commit/9f99b3bc08ce0b54f3a3a69600685a6c9560451a))

### Bug Fixes

* zero transform when destroying ([a161982](https://github.com/MoonHug-Editor/moonhug/commit/a161982b01e690fd1c7d5b2c34fc5eeac9fc69b9))

## [0.13.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.12.0...v0.13.0) (2026-04-16)

### Features

* opaque nested scene wip ([a0c94b3](https://github.com/MoonHug-Editor/moonhug/commit/a0c94b3946bc31660a0df479052a715208f13255))

### Bug Fixes

* minor, remove TypeKey value for better git diff ([feb0609](https://github.com/MoonHug-Editor/moonhug/commit/feb0609f88b0127cf84789900480aa6d00c0f8b5))

## [0.12.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.11.0...v0.12.0) (2026-04-16)

### Features

* add reset context menu item to some scalar fields ([c5aca93](https://github.com/MoonHug-Editor/moonhug/commit/c5aca93ac126e829cf384defefc0d40bce8b30e3))

### Bug Fixes

* use core json package ([fb4e873](https://github.com/MoonHug-Editor/moonhug/commit/fb4e8737c6aa58dbeb9f83c44c4919c815de6594))

## [0.11.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.10.0...v0.11.0) (2026-04-15)

### Features

* copy core/json package for customization ([0407546](https://github.com/MoonHug-Editor/moonhug/commit/0407546f922b2ff42826395eba1b20df930dad74))
* improve type_reset, add type_cleanup feature ([b74cd6b](https://github.com/MoonHug-Editor/moonhug/commit/b74cd6b04f9c2fc2b687b07ee91373fc17f0259f))

## [0.10.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.9.1...v0.10.0) (2026-04-13)

### Features

* phase add mode (All,Editor, App) ([9eb1726](https://github.com/MoonHug-Editor/moonhug/commit/9eb17268080d832814de3e6ad6faf3095c03426b))

## [0.9.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.9.0...v0.9.1) (2026-04-10)

### Bug Fixes

* memory fixes, add memory guide wip ([9818bd2](https://github.com/MoonHug-Editor/moonhug/commit/9818bd2568efda6bc98e2e8628ace6f0913541ae))

## [0.9.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.8.0...v0.9.0) (2026-04-07)

### Features

* arrow keys to walk hierarchy scene tree ([5bf03dc](https://github.com/MoonHug-Editor/moonhug/commit/5bf03dc166655e04f8d2bd935a22afc93a35b579))
* hierarchy hold alt to expand/collapse subtree ([67b6631](https://github.com/MoonHug-Editor/moonhug/commit/67b663108dcef6bb29fc2102e804ecf5b48cf93c))

### Bug Fixes

* hierarchy rename context menu item ([3e68f1c](https://github.com/MoonHug-Editor/moonhug/commit/3e68f1c3931aeb10dbba9bd48a1353291a772138))

## [0.8.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.7.0...v0.8.0) (2026-04-06)

### Features

* support on_validate_* proc in same file as component struct ([7bb17a7](https://github.com/MoonHug-Editor/moonhug/commit/7bb17a793178f0585cb6980d1142f6b6f84e72a2))

## [0.7.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.6.0...v0.7.0) (2026-04-03)

### Features

* copy/paste fields ([893bfe9](https://github.com/MoonHug-Editor/moonhug/commit/893bfe96fbfa8d4210c9e8a7cae5e3fe728841d5))

### Bug Fixes

* component fields copy/paste ([f617ccc](https://github.com/MoonHug-Editor/moonhug/commit/f617ccce1d28261e978e8db8b3558911e5f70ad8))

## [0.6.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.5.0...v0.6.0) (2026-04-01)

### Features

* add buggy copy/paste/duplicate subtree procs ([55bcbec](https://github.com/MoonHug-Editor/moonhug/commit/55bcbec18cef1932dbe6b849be155596dcf3cc32))
* add more component context menu items ([032f603](https://github.com/MoonHug-Editor/moonhug/commit/032f603ec2a28d589a39d2af337dadf6982c3681))

## [0.5.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.4.0...v0.5.0) (2026-04-01)

### Features

* add reset_* proc feature for components ([38dac20](https://github.com/MoonHug-Editor/moonhug/commit/38dac203241ffff9fdf596850c9cc5324fdca9a8))

## [0.4.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.3.0...v0.4.0) (2026-03-31)

### Features

* add hierarchy context menu actions ([4f8db88](https://github.com/MoonHug-Editor/moonhug/commit/4f8db8886c481e5d3b6d19033b26c9076ec003b0))

## [0.3.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.2.1...v0.3.0) (2026-03-31)

### Features

* add Lifetime component and Transform.destroy field ([47e9af2](https://github.com/MoonHug-Editor/moonhug/commit/47e9af2ca973794c5a0d60b9824328cce068411a))
* add max to poolable and component to limit count in pools ([fd7cf31](https://github.com/MoonHug-Editor/moonhug/commit/fd7cf311e2105ab3081ea07c49d9937a6958c69a))

## [0.2.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.2.0...v0.2.1) (2026-03-30)

### Bug Fixes

* package name collision ([5f26c3c](https://github.com/MoonHug-Editor/moonhug/commit/5f26c3c69b4c9c05b886c68151a1375dbbfd1a79))

## [0.2.0](https://github.com/MoonHug-Editor/moonhug/compare/v0.1.1...v0.2.0) (2026-03-28)

### Features

* add inline field tag to inline structs and unions ([418a7d3](https://github.com/MoonHug-Editor/moonhug/commit/418a7d32ec7f72014c517c0df63e7bb3e2728b20))
* skip tweens with base.skip=true ([1046b77](https://github.com/MoonHug-Editor/moonhug/commit/1046b7730833968b6b191c8985d3c6af36f404e4))

## [0.1.1](https://github.com/MoonHug-Editor/moonhug/compare/v0.1.0...v0.1.1) (2026-03-28)

### Bug Fixes

* test semantic versioning ([3ec4864](https://github.com/MoonHug-Editor/moonhug/commit/3ec4864a65643db686144e6da22f4679ca8d9acd))
