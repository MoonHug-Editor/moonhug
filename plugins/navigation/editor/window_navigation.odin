package navigation_editor

// Navigation editor window (`Window -> Navigation`):
// - Surfaces & Bake: list all NavSurfaces in the active scene with Bake / Clear / Bake All + timing.
// - Areas / Tags:    edit the 32 navigation area tags (name, default penalty, overlay color).
// - Pipeline:        inspect active scene navigation counts and registered extension hooks.

import "core:fmt"
import "core:time"
import im "moonhug:external/odin-imgui"
import wnd "moonhug:editor/window"
import engine "moonhug:packages/engine"
import nav "moonhug:packages/navigation"
import rc "moonhug:packages/navigation/recast"

@(private = "file")
_last_bake_ms: f64

@(menu_item={path="Window/Navigation", shortcut="", help="Open the Navigation baking and areas window"})
navigation_window_menu :: proc() {
	wnd.open("navigation")
}

@(editor_window={id="navigation", title="Navigation", icon="MAP", width=500, height=560})
navigation_window_draw :: proc(win: ^wnd.Window) {
	_ = win
	w := engine.ctx_world()

	if im.BeginTabBar("NavWindowTabs") {
		if im.BeginTabItem("Surfaces & Bake") {
			_draw_surfaces_tab(w)
			im.EndTabItem()
		}
		if im.BeginTabItem("Areas / Tags") {
			_draw_areas_tab()
			im.EndTabItem()
		}
		if im.BeginTabItem("Pipeline") {
			_draw_pipeline_tab(w)
			im.EndTabItem()
		}
		im.EndTabBar()
	}
}

@(private = "file")
_draw_surfaces_tab :: proc(w: ^engine.World) {
	if w == nil {
		im.TextDisabled("No active scene.")
		return
	}
	pool := nav.pool_get_NavSurface(w)
	if pool == nil || pool.count == 0 {
		im.TextDisabled("No NavSurface components in the current scene.")
		return
	}

	if im.Button("Bake All") {
		t0 := time.now()
		it := engine.pool_iterator(pool)
		for s, _ in engine.pool_next(&it) {
			if s.enabled {
				nav.nav_surface_bake(s)
			}
		}
		_last_bake_ms = time.duration_milliseconds(time.since(t0))
	}
	im.SameLine()
	if im.Button("Clear All") {
		it := engine.pool_iterator(pool)
		for s, _ in engine.pool_next(&it) {
			nav.nav_surface_clear(s)
		}
	}
	if _last_bake_ms > 0 {
		im.SameLine()
		im.TextDisabled("Last bake: %.2f ms", _last_bake_ms)
	}
	im.Separator()

	it := engine.pool_iterator(pool)
	idx := 0
	for s, _ in engine.pool_next(&it) {
		im.PushIDInt(i32(idx))
		idx += 1

		tH := engine.Transform_Handle(s.owner)
		name := "NavSurface"
		if tr := engine.pool_get(&w.transforms, engine.Handle(tH)); tr != nil && tr.name != "" {
			name = tr.name
		}
		im.Text("%s", fmt.ctprintf("%s", name))
		im.SameLine()
		gkind := nav.nav_surface_graph_kind(s)
		im.TextDisabled("[%v]", gkind)

		if s.baked {
			if gkind == .Recast {
				im.TextDisabled("  %dx%d tiles, %d polys", s.navmesh.tiles_x, s.navmesh.tiles_z, rc.nav_mesh_poly_count(&s.navmesh))
			} else if gkind == .Point {
				edges := 0
				for &n in s.point.nodes do edges += len(n.edges)
				im.TextDisabled("  %d nodes, %d edges", len(s.point.nodes), edges / 2)
			} else {
				walkable, blocked := nav.grid_walkable_count(&s.grid)
				im.TextDisabled("  %dx%d %v (%d walkable, %d blocked)", s.grid.width, s.grid.height, s.grid.layout, walkable, blocked)
			}
		} else {
			im.TextDisabled("  Not baked")
		}

		if im.Button("Bake") {
			t0 := time.now()
			nav.nav_surface_bake(s)
			_last_bake_ms = time.duration_milliseconds(time.since(t0))
		}
		im.SameLine()
		if im.Button("Clear") {
			nav.nav_surface_clear(s)
		}
		im.Separator()
		im.PopID()
	}
}

@(private = "file")
_draw_areas_tab :: proc() {
	defs := nav.nav_tag_defs_ptr()
	if im.Button("Reset Defaults") {
		nav.nav_tags_reset_defaults()
	}
	im.SameLine()
	im.TextDisabled("Tags 0..31 used by NavModifierVolume, NavLink, and Path_Filter.")
	im.Separator()

	tbl_flags := im.TableFlags_BordersInnerH | im.TableFlags_RowBg | im.TableFlags_SizingStretchProp | im.TableFlags_ScrollY
	if im.BeginTable("NavTagsTable", 4, tbl_flags) {
		im.TableSetupColumn("ID", {.WidthFixed}, 32)
		im.TableSetupColumn("Color", {.WidthFixed}, 52)
		im.TableSetupColumn("Name", {.WidthStretch}, 1.5)
		im.TableSetupColumn("Default Cost", {.WidthFixed}, 100)
		im.TableHeadersRow()

		for i in 0 ..< nav.NAV_MAX_TAGS {
			im.TableNextRow()
			im.PushIDInt(i32(i))

			im.TableSetColumnIndex(0)
			im.Text("%d", i32(i))

			im.TableSetColumnIndex(1)
			col := defs[i].color
			if im.ColorEdit4("##col", &col, {.NoInputs, .NoLabel}) {
				defs[i].color = col
			}

			im.TableSetColumnIndex(2)
			im.SetNextItemWidth(-1)
			im.InputText("##name", cstring(&defs[i].name[0]), len(defs[i].name))

			im.TableSetColumnIndex(3)
			im.SetNextItemWidth(-1)
			pen := defs[i].default_penalty
			if im.DragFloat("##pen", &pen, 0.1, 0.0, 100.0, "%.1f") {
				defs[i].default_penalty = max(pen, f32(0))
			}

			im.PopID()
		}
		im.EndTable()
	}
}

@(private = "file")
_draw_pipeline_tab :: proc(w: ^engine.World) {
	im.Text("Registered Extension Points")
	im.Separator()
	im.BulletText("@(nav_geometry_collector): %d active", i32(nav.nav_collector_count()))
	im.BulletText("@(nav_path_modifier): %d active", i32(nav.nav_modifier_count()))

	im.Spacing()
	im.Text("Active Scene Components")
	im.Separator()
	if w == nil {
		im.TextDisabled("No active scene.")
		return
	}
	cnt :: proc(p: ^engine.Pool($T, $N)) -> i32 {
		return i32(p.count) if p != nil else 0
	}
	im.BulletText("NavSurface:        %d", cnt(nav.pool_get_NavSurface(w)))
	im.BulletText("NavAgent:          %d", cnt(nav.pool_get_NavAgent(w)))
	im.BulletText("NavObstacle:       %d", cnt(nav.pool_get_NavObstacle(w)))
	im.BulletText("NavLink:           %d", cnt(nav.pool_get_NavLink(w)))
	im.BulletText("NavModifierVolume: %d", cnt(nav.pool_get_NavModifierVolume(w)))
}
