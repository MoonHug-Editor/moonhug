#!/usr/bin/env python3
"""Writes assets/demo_input.scene, the input actions sample's scene.

The scene: a camera, a sun, the sky, a floor, the capsule the player moves and
a second capsule, inactive until a second player joins, and one overlay
canvas laid out in a 1920 x 1080 reference space (a CanvasScaler that matches
the height). On the canvas: the prompts at the top left, the join line at the
top right, the on-screen stick and Jump button, and the controls screen, which
starts hidden: a dim rect, the panel (title, two tabs, a pool of 8 rows, the
status line, Reset all and Back, the listen box and the conflict box) and the
hint line under it.

The objects that were in the scene before it was generated keep their local
ids, so references to them still fit. New objects take ids from 300 up.
Component type guids are read from the sources by @(typ_guid), so a renamed
guid fails here. The scene's .meta is not touched: its guid stays.

Run from anywhere: python3 gen_demo_scene.py [repo-root]
"""
import copy, json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = sys.argv[1] if len(sys.argv) > 1 else os.path.abspath(os.path.join(HERE, "../../../../.."))
PKG = f"{REPO}/plugins/input_actions/samples/input_actions_sample"
OUT = f"{PKG}/assets/demo_input.scene"
NIL = "00000000-0000-0000-0000-000000000000"


def type_guid(path, name):
    src = open(f"{REPO}/{path}").read()
    m = re.search(r'@\(typ_guid=\{guid\s*=\s*"([0-9a-f-]+)"\}\)\s*\n' + name + r"\s*::", src)
    assert m, f"no typ_guid for {name} in {path}"
    return m.group(1)


UI = "plugins/engine/ui_canvas.odin"
SAMPLE = "plugins/input_actions/samples/input_actions_sample"
G_CAMERA = type_guid("plugins/engine/component_Camera.odin", "Camera")
G_LIGHT = type_guid("plugins/engine/component_Light.odin", "Light")
G_ENV = type_guid("plugins/engine/component_Environment.odin", "Environment")
G_MESH = type_guid("plugins/engine/component_MeshFilter.odin", "MeshFilter")
G_MESH_RENDERER = type_guid("plugins/engine/component_MeshRenderer.odin", "MeshRenderer")
G_CANVAS = type_guid(UI, "Canvas")
G_RECT = type_guid(UI, "RectTransform")
G_RENDERER = type_guid(UI, "CanvasRenderer")
G_RAYCASTER = type_guid("plugins/mhgui/raycast.odin", "GraphicRaycaster")
G_SCALER = type_guid("plugins/mhgui/component_CanvasScaler.odin", "CanvasScaler")
G_SHAPE = type_guid("plugins/mhgui/component_UiShape.odin", "UiShape")
G_TEXT = type_guid("plugins/text/component_Text.odin", "Text")
G_STICK = type_guid("plugins/input_actions/mhgui/on_screen_controls.odin", "OnScreenStick")
G_PAD_BUTTON = type_guid("plugins/input_actions/mhgui/on_screen_controls.odin", "OnScreenButton")
G_ACTIONS = type_guid(f"{SAMPLE}/input_demo.odin", "InputDemoActions")
G_PLAYER = type_guid(f"{SAMPLE}/input_demo.odin", "InputDemoPlayer")
CONTROLS = f"{SAMPLE}/input_demo_controls.odin"
G_SCREEN = type_guid(CONTROLS, "InputDemoScreen")
G_TAB = type_guid(CONTROLS, "InputDemoTab")
G_ROW = type_guid(CONTROLS, "InputDemoRow")
G_BUTTON = type_guid(CONTROLS, "InputDemoButton")
G_LISTEN = type_guid(CONTROLS, "InputDemoListen")
G_CONFLICT = type_guid(CONTROLS, "InputDemoConflict")
G_HINT = type_guid(CONTROLS, "InputDemoHint")
G_JOIN = type_guid(f"{SAMPLE}/input_demo_join.odin", "InputDemoJoin")

FONT = "22073e17-4d3a-44ab-a230-03bea296e8b7"           # plugins/text/assets/resources/Roboto-Medium.ttf
TEXT_MATERIAL = "57209af0-8443-465e-ab7b-cd1deec09ec6"  # plugins/text/assets/resources/materials/TextSDF.mat
ACTIONS_ASSET = "fac7640b-8bb2-4ed4-be7a-980072d86bc7"  # assets/InputDemo.asset
CAPSULE = "6902c2a5-44a4-4a0e-b2f5-e2c65d22835f"        # plugins/essentials/assets/meshes/Capsule.glb
PLAYER_MATERIAL = "c53e0e16-b50b-4b0b-95e9-be4c0b555cd7"   # assets/materials/Player.mat
PLAYER2_MATERIAL = "34586a7f-e2df-4cf2-a22e-88e78c941d24"  # assets/materials/Player2.mat

# The canvas's reference space and colours. One accent marks the pick, the
# open tab and a changed control. input_demo_controls.odin recolours the
# parts at run time with the same values.
REF = (1920.0, 1080.0)
PANEL = (0.12, 0.13, 0.16, 0.98)
ROW = (0.19, 0.20, 0.24, 1)
BUTTON = (0.24, 0.26, 0.31, 1)
BOX = (0.09, 0.10, 0.12, 1)
KEY_BOX = (0.10, 0.11, 0.13, 1)
KEY_BORDER = (0.34, 0.36, 0.42, 1)
ACCENT = (1.0, 0.72, 0.25, 1)
TEXT = (0.92, 0.93, 0.95, 1)
TEXT_DIM = (0.60, 0.63, 0.70, 1)
STATUS = (1.0, 0.78, 0.35, 1)

scene = {"root": 1, "transforms": [], "nested_scenes": [], "breadcrumbs": [], "components": []}
_next = [299]


def new_id():
    _next[0] += 1
    return _next[0]


def obj(name, parent, comps=(), lid=None, active=True, pos=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0, 1.0), scale=(1.0, 1.0, 1.0)):
    """An object. `comps` are (record) or (local_id, record) pairs: a pair
    keeps a component's id from the scene before it was generated."""
    t = {"local_id": lid if lid is not None else new_id(), "name": name, "is_active": active,
         "position": [float(v) for v in pos], "rotation": [float(v) for v in rot], "scale": [float(v) for v in scale], "render_layer": 1,
         "parent": {"pptr": {"local_id": parent["local_id"] if parent else 0, "guid": NIL}}, "children": [], "components": []}
    if parent:
        parent["children"].append({"pptr": {"local_id": t["local_id"], "guid": NIL}})
    scene["transforms"].append(t)
    for c in comps:
        cid, c = c if isinstance(c, tuple) else (new_id(), c)
        c = copy.deepcopy(c)
        c["base"] = {"enabled": True, "local_id": cid}
        t["components"].append({"local_id": cid})
        scene["components"].append(c)
    return t


def ref(t):
    return {"local_id": t["local_id"]}


def rect(pos=(0, 0), size=(100, 100), anchor_min=(0.5, 0.5), anchor_max=(0.5, 0.5), pivot=(0.5, 0.5)):
    return {"__type": G_RECT, "anchor_min": [float(v) for v in anchor_min], "anchor_max": [float(v) for v in anchor_max],
            "anchored_position": [float(pos[0]), float(pos[1]), 0.0], "pivot": [float(v) for v in pivot],
            "size_delta": [float(v) for v in size], "z_index": 0}


def stretch(inset=0):
    """Fills the parent, `inset` units in from each edge."""
    return rect(size=(-2 * inset, -2 * inset), anchor_min=(0, 0), anchor_max=(1, 1))


def top(y, size, x=0):
    """Hangs from the parent's top edge, `y` units down (y <= 0)."""
    return rect(pos=(x, y), size=size, anchor_min=(0.5, 1), anchor_max=(0.5, 1), pivot=(0.5, 1))


RENDERER = {"__type": G_RENDERER}


def shadow(color=(0, 0, 0, 0), offset=(0, -4), blur=8, spread=0):
    return {"color": list(color), "offset": list(offset), "blur": float(blur), "spread": float(spread)}


def shape(color, radius=8, border=0, border_color=(0, 0, 0, 1), kind=0, raycast=True, drop=None):
    """kind: 0 rect, 1 ellipse."""
    return {"__type": G_SHAPE, "graphic": {"color": list(color), "material": {"guid": NIL, "local_id": 0}, "raycast_target": raycast},
            "kind": kind, "sides": 5, "star_inner": 0.5, "point_rounding": 0.0, "corner_radius": [float(radius)] * 4,
            "border_width": float(border), "border_color": list(border_color), "gradient": False, "gradient_color": [1.0, 1.0, 1.0, 1.0],
            "gradient_angle": 90.0, "shadow": drop or shadow(), "inner_shadow": shadow(offset=(0, -2), blur=4)}


def text(s, size, color=TEXT, align=1, valign=1):
    """align: 0 left, 1 centre. valign: 0 top, 1 middle."""
    return {"__type": G_TEXT, "auto_size": False, "auto_size_max": 72.0, "auto_size_min": 18.0, "character_spacing": 0.0,
            "font": FONT, "font_size": float(size), "font_style": 0,
            "graphic": {"color": list(color), "material": TEXT_MATERIAL, "raycast_target": False},
            "horizontal_alignment": align, "kerning": True, "line_spacing": 0.0, "margins": [0.0, 0.0, 0.0, 0.0], "overflow": 0,
            "paragraph_spacing": 0.0, "parse_escape_characters": False, "rich_text": False, "text": s, "vertical_alignment": valign,
            "word_spacing": 0.0, "wrap": True}


# --- The world -------------------------------------------------------------------

root = obj("InputDemo", None, [(130, {"__type": G_ACTIONS, "actions": ACTIONS_ASSET})], lid=1)
obj("Camera", root, [(3, {"__type": G_CAMERA, "clear_color": [0.1, 0.1, 0.12, 1.0], "far_clip": 500.0, "fov": 60.0, "near_clip": 0.1,
                         "order": 0, "orthographic_size": 5.0, "projection": 0, "render_layer_mask": 4294967295, "slot": ""})],
    lid=2, pos=(0.0, 6.4, 7.4), rot=(-0.43837115, 0.0, 0.0, 0.89879405))
obj("Sun", root, [(5, {"__type": G_LIGHT, "ambient": 0.25, "color": [1.0, 0.97, 0.9, 1.0], "culling_mask": 4294967295,
                      "inner_spot_angle": 21.8, "intensity": 1.4, "range": 10.0, "shadow_caster_mask": 4294967295, "shadows": 0,
                      "spot_angle": 30.0, "type": 0})],
    lid=4, pos=(2.0, 10.0, 6.0), rot=(-0.4082179, 0.23456971, 0.10938165, 0.8754261))
obj("Environment", root, [(7, {"__type": G_ENV, "ambient_intensity": 1.0, "draw_sky": True, "exposure": 1.0,
                              "fog": {"color": [0.7, 0.75, 0.8, 1.0], "density": 0.02, "end": 100.0, "height": 0.0, "height_falloff": 0.0,
                                      "mode": 0, "sky": 0.5, "start": 10.0},
                              "ground": [0.35, 0.32, 0.3, 1.0], "panorama": {"guid": NIL, "local_id": 0}, "panorama_rotation": 0.0,
                              "reflection_intensity": 1.0, "sky": 0, "sky_horizon": [0.75, 0.82, 0.9, 1.0], "sky_top": [0.35, 0.55, 0.85, 1.0],
                              "sun_size": 1.0})], lid=6)
obj("Floor", root, [(9, {"__type": G_MESH, "mesh": "9b978885-12f8-4d30-be4d-d9c2c2074477"}),
                    (10, {"__type": G_MESH_RENDERER, "cast_shadows": 0, "materials": ["ff0d9376-c0f5-4937-bfd7-6f69f45166cc"], "reflections": 0})],
    lid=8, pos=(0.0, -0.15, 0.0), scale=(7.5, 0.1, 7.5))
obj("Player", root, [(113, {"__type": G_MESH, "mesh": CAPSULE}),
                     (114, {"__type": G_MESH_RENDERER, "cast_shadows": 0, "materials": [PLAYER_MATERIAL], "reflections": 0}),
                     (115, {"__type": G_PLAYER, "player": 0, "speed": 4.0, "jump_speed": 6.0, "gravity": 18.0, "reach": 3.4})],
    lid=112, pos=(0.0, 0.65, 0.0), scale=(0.6, 0.6, 0.6))
# The second player's capsule: InputDemoJoin activates it when a player joins.
player2 = obj("Player 2", root, [{"__type": G_MESH, "mesh": CAPSULE},
                                 {"__type": G_MESH_RENDERER, "cast_shadows": 0, "materials": [PLAYER2_MATERIAL], "reflections": 0},
                                 {"__type": G_PLAYER, "player": 1, "speed": 4.0, "jump_speed": 6.0, "gravity": 18.0, "reach": 3.4}],
              active=False, pos=(1.5, 0.65, 0.0), scale=(0.6, 0.6, 0.6))

# --- The canvas ------------------------------------------------------------------

# The screen component is added once the objects it names exist.
canvas = obj("Canvas", root, [(117, {"__type": G_CANVAS, "plane_distance": 100.0, "render_camera": {"local_id": 0}, "render_mode": 0, "sort_order": 0}),
                              (201, {"__type": G_RAYCASTER, "ignore_reversed_graphics": True}),
                              # Laid out for 1920 x 1080: the height always shows 1080 units.
                              {"__type": G_SCALER, "mode": 1, "scale_factor": 1.0, "reference_resolution": list(REF), "match": 1.0}],
             lid=116)
prompts = obj("Prompts", canvas, [(119, rect(pos=(44, -32), size=(1200, 220), anchor_min=(0, 1), anchor_max=(0, 1), pivot=(0, 1))),
                                  (120, RENDERER), (121, text("", 36, color=(1, 1, 1, 1), align=0, valign=0))], lid=118)
join = obj("Join Hint", canvas, [rect(pos=(-44, -32), size=(600, 100), anchor_min=(1, 1), anchor_max=(1, 1), pivot=(1, 1)), RENDERER,
                                 text("Press a button on another device to join", 36, color=(1, 1, 1, 1), align=2, valign=0)])
root["components"].append({"local_id": new_id()})
scene["components"].append({"__type": G_JOIN, "base": {"enabled": True, "local_id": root["components"][-1]["local_id"]},
                            "capsule": ref(player2), "hint": ref(join)})

# The on-screen stick and button: they drive the gamepad's left stick and
# south button. The stick's range is in canvas units.
stick = obj("Stick", canvas, [(203, rect(pos=(290, 320), size=(340, 340), anchor_min=(0, 0), anchor_max=(0, 0))), (204, RENDERER),
                              (205, shape((1, 1, 1, 0.12), kind=1, border=5, border_color=(1, 1, 1, 0.35)))], lid=202)
knob = obj("Knob", stick, [(207, rect(size=(150, 150))), (208, RENDERER),
                           (211, shape((1, 1, 1, 0.45), kind=1, border=5, border_color=(1, 1, 1, 0.7), raycast=False))], lid=206)
scene["components"].append({"__type": G_STICK, "base": {"enabled": True, "local_id": 209}, "key": "pad:LEFT_STICK", "range": 100.0, "knob": ref(knob)})
stick["components"].append({"local_id": 209})
jump = obj("Jump Button", canvas, [(212, rect(pos=(-270, 290), size=(220, 220), anchor_min=(1, 0), anchor_max=(1, 0))), (213, RENDERER),
                                   (215, shape((0.3, 0.75, 0.4, 0.55), kind=1, border=5, border_color=(1, 1, 1, 0.6))),
                                   (216, {"__type": G_PAD_BUTTON, "key": "pad:SOUTH"})], lid=210)
obj("Label", jump, [(217, stretch()), (218, RENDERER), (219, text("Jump", 44, color=(1, 1, 1, 1)))], lid=214)

# --- The controls screen -----------------------------------------------------------

PANEL_W, PANEL_H, PANEL_Y = 1040, 880, 30
ROW_W, ROW_H, ROW_STEP, ROWS = 980, 58, 64, 8

screen = obj("Controls Screen", canvas, [stretch()], active=False)
# The dim rect takes the pointer, so nothing behind the screen is clicked.
obj("Dim", screen, [stretch(), RENDERER, shape((0, 0, 0, 0.6), radius=0)])
panel = obj("Panel", screen, [rect(pos=(0, PANEL_Y), size=(PANEL_W, PANEL_H)), RENDERER,
                              shape(PANEL, radius=14, border=2, border_color=(0.26, 0.28, 0.33, 1), drop=shadow((0, 0, 0, 0.6), (0, -12), 36))])
obj("Title", panel, [top(-26, (PANEL_W - 60, 64)), RENDERER, text("Controls", 48, color=(1, 1, 1, 1))])


def label(parent, name, s, size, color=TEXT):
    return obj(name, parent, [stretch(), RENDERER, text(s, size, color=color)])


for tab, (name, x) in enumerate([("Keyboard and Mouse", -210), ("Gamepad", 210)]):
    t = obj(f"Tab {name}", panel, [top(-112, (400, 64), x=x), RENDERER, shape(ROW, radius=10)])
    lab = label(t, f"Tab {name} Label", name, 32)
    t["components"].append({"local_id": new_id()})
    scene["components"].append({"__type": G_TAB, "base": {"enabled": True, "local_id": t["components"][-1]["local_id"]}, "tab": tab, "label": ref(lab)})

rows = obj("Rows", panel, [top(-200, (ROW_W, ROWS * ROW_STEP))])
for i in range(ROWS):
    n = i + 1
    row = obj(f"Row {n}", rows, [top(-i * ROW_STEP, (ROW_W, ROW_H))])
    back = obj(f"Row {n} Back", row, [stretch(), RENDERER, shape(ROW, radius=8)])
    action = obj(f"Row {n} Action", row, [rect(pos=(28, 0), size=(480, 0), anchor_min=(0, 0), anchor_max=(0, 1), pivot=(0, 0.5)), RENDERER,
                                          text("", 32, align=0)])
    box = obj(f"Row {n} Key Box", row, [rect(pos=(-14, 0), size=(320, 46), anchor_min=(1, 0.5), anchor_max=(1, 0.5), pivot=(1, 0.5)), RENDERER,
                                        shape(KEY_BOX, radius=6, border=2, border_color=KEY_BORDER, raycast=False)])
    control = label(box, f"Row {n} Control", "", 30)
    reset = obj(f"Row {n} Reset", row, [rect(pos=(-350, 0), size=(120, 44), anchor_min=(1, 0.5), anchor_max=(1, 0.5), pivot=(1, 0.5)), RENDERER,
                                        shape(BUTTON, radius=6)])
    reset_label = label(reset, f"Row {n} Reset Label", "Reset", 26)
    reset["components"].append({"local_id": new_id()})
    scene["components"].append({"__type": G_BUTTON, "base": {"enabled": True, "local_id": reset["components"][-1]["local_id"]},
                                "action": 4, "label": ref(reset_label), "bar": {"local_id": 0}})
    row["components"].append({"local_id": new_id()})
    scene["components"].append({"__type": G_ROW, "base": {"enabled": True, "local_id": row["components"][-1]["local_id"]}, "index": i,
                                "back": ref(back), "action": ref(action), "key_box": ref(box), "control": ref(control), "reset": ref(reset)})

status = obj("Status", panel, [(123, top(-720, (PANEL_W - 80, 44))), (124, RENDERER), (125, text("", 30, color=STATUS))], lid=122)


def button(parent, name, s, action, rt, bar=False):
    b = obj(name, parent, [rt, RENDERER, shape(BUTTON, radius=10)])
    lab = label(b, f"{name} Label", s, 32)
    bar_ref = {"local_id": 0}
    if bar:
        # Fills from the left as the hold goes on: its width is set at run time.
        bar_ref = ref(obj(f"{name} Bar", b, [rect(size=(0, 8), anchor_min=(0, 0), anchor_max=(0, 0), pivot=(0, 0)), RENDERER,
                                             shape(ACCENT, radius=4, raycast=False)]))
    b["components"].append({"local_id": new_id()})
    scene["components"].append({"__type": G_BUTTON, "base": {"enabled": True, "local_id": b["components"][-1]["local_id"]},
                                "action": action, "label": ref(lab), "bar": bar_ref})
    return b


button(panel, "Reset All", "Reset all", 0, rect(pos=(34, 28), size=(420, 64), anchor_min=(0, 0), anchor_max=(0, 0), pivot=(0, 0)), bar=True)
button(panel, "Back", "Back", 1, rect(pos=(-34, 28), size=(250, 64), anchor_min=(1, 0), anchor_max=(1, 0), pivot=(1, 0)))


def modal(name, size):
    """A box over the panel, with a shade over the rest of it that takes the
    pointer. The component shows and hides the children."""
    m = obj(name, panel, [stretch()])
    obj(f"{name} Shade", m, [stretch(), RENDERER, shape((0, 0, 0, 0.55), radius=14)])
    obj(f"{name} Frame", m, [rect(size=size), RENDERER, shape(BOX, radius=12, border=3, border_color=ACCENT, drop=shadow((0, 0, 0, 0.7), (0, -10), 30))])
    return m


listen = modal("Listen", (700, 230))
message = obj("Listen Message", listen, [rect(pos=(0, 34), size=(660, 56)), RENDERER, text("", 40, color=(1, 1, 1, 1))])
hint = obj("Listen Hint", listen, [rect(pos=(0, -42), size=(660, 40)), RENDERER, text("", 28, color=TEXT_DIM)])
listen["components"].append({"local_id": new_id()})
scene["components"].append({"__type": G_LISTEN, "base": {"enabled": True, "local_id": listen["components"][-1]["local_id"]},
                            "message": ref(message), "hint": ref(hint)})

conflict = modal("Conflict", (780, 300))
message = obj("Conflict Message", conflict, [rect(pos=(0, 66), size=(740, 56)), RENDERER, text("", 40, color=(1, 1, 1, 1))])
button(conflict, "Swap", "Swap", 2, rect(pos=(-140, -62), size=(240, 64)))
button(conflict, "Cancel", "Cancel", 3, rect(pos=(140, -62), size=(240, 64)))
conflict["components"].append({"local_id": new_id()})
scene["components"].append({"__type": G_CONFLICT, "base": {"enabled": True, "local_id": conflict["components"][-1]["local_id"]}, "message": ref(message)})

hint_line = obj("Hint", screen, [rect(pos=(0, PANEL_Y - PANEL_H / 2 - 40), size=(1760, 44)), RENDERER, text("", 28, color=TEXT_DIM)])
hint_line["components"].append({"local_id": new_id()})
scene["components"].append({"__type": G_HINT, "base": {"enabled": True, "local_id": hint_line["components"][-1]["local_id"]}})

canvas["components"].insert(1, {"local_id": 131})
scene["components"].append({"__type": G_SCREEN, "base": {"enabled": True, "local_id": 131}, "prompts": ref(prompts), "status": ref(status),
                            "screen": ref(screen), "stick": ref(stick), "jump_button": ref(jump)})

# --- Checks ------------------------------------------------------------------------

ids = [t["local_id"] for t in scene["transforms"]] + [c["base"]["local_id"] for c in scene["components"]]
assert len(ids) == len(set(ids)), "duplicate local ids"
by_id = {t["local_id"]: t for t in scene["transforms"]}
for t in scene["transforms"]:
    for c in t["children"]:
        assert by_id[c["pptr"]["local_id"]]["parent"]["pptr"]["local_id"] == t["local_id"], f"{t['name']}: child list and parent disagree"
listed = sorted(c["local_id"] for t in scene["transforms"] for c in t["components"])
assert listed == sorted(c["base"]["local_id"] for c in scene["components"]), "component records and the transforms' lists disagree"
for c in scene["components"]:
    for v in c.values():
        if isinstance(v, dict) and set(v) == {"local_id"} and v["local_id"] != 0:
            assert v["local_id"] in by_id, f"a reference names no object: {v}"

with open(OUT, "w") as f:
    f.write(json.dumps(scene, indent=2) + "\n")
print(f"wrote {OUT}: {len(scene['transforms'])} objects, {len(scene['components'])} components")
