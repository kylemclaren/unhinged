"""Unhinged launch video, storyboard pass: one continuous take across a patent sheet.

The 2.5D technique in our own style. A wide engraved sheet hangs behind a desk. The
figures on it are paper cut-outs standing a little in front of the sheet: the prior
art (FIG. 1), the laptop (FIG. 2) and the sandbox, a cloud (FIG. 3). The Claude Code
crab, the only colour, goes from one to the next and the camera goes with it.

Run headless, from this folder:
  blender -b -P scene.py -- --out DIR [--frames 24,138] [--start 1 --end 600 --step 1]
                            [--samples 40] [--scale 100]

Nothing is keyframed: pose(frame) sets every moving thing directly.
"""
import math
import os
import sys

import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import layout as L  # noqa: E402
import figure  # noqa: E402

ART = os.path.join(HERE, "art")
FPS = 30
LAST = 600                       # 20 s

# ---- the beats, in frames --------------------------------------------------------
B_PRIOR = (1, 90)                # FIG. 1: the crab types inside the laptop that is being carried about
B_HOP = (90, 106)                # it hops out
B_ARRIVE = (106, 150)            # and scuttles to FIG. 2
B_TAP = (158, 176)               # pointer up, a tap on the lid
ANTICIPATE = (172, 182)
CLOSE = (182, 214)
SETTLE = (214, 224)
AWAY = (256, 500)                # Detail A shows the dot between these (the camera is on it when it appears)
CAP2 = (284, 300)                # FIG. 2 is written as the camera pulls back from Detail A
B_MOUNT = (296, 310)             # onto the shut lid; its work comes out to meet it
B_CROSS = (310, 340)
B_DOWN = (340, 350)
B_RAMP = (350, 372)              # up the dashed route
B_SHELF = (372, 386)
B_WORK = (386, 452)              # FIG. 3: at work in the sandbox
TICKS = (402, 418, 434)          # when each sheet comes back finished
B_BACK = (452, 510)              # the return
REOPEN = (476, 504)
RESETTLE = (504, 514)
CAP4_AT = 530
BOW = (550, 562)

PLATE_Y, FIG_Y, LAPTOP_Y, CRAB_Y = 0.030, 0.016, 0.0, -0.012
U = L.CRAB_U
FIG_DEPTH = -0.062               # the lay figure's middle, in front of the sheet
PRIOR_AT = [(0.0, 0.0, 0.0)]          # where the crab sits in FIG. 1 this frame (set in pose)

# FIG. 1: the walking lay figure (figure.py), built at human size and scaled down.
FIG_S = L.MAN_H / figure.HEIGHT
# What it carries: the same laptop, at a real 14-inch laptop's size (31 cm deep) for a person.
HK = 0.31 / (1155.0 - 121.0)                               # human-size metres per laptop-art pixel
CARRY_DEG = 40.0                                           # how far its lid is held open
CRAB_PRIOR_SIZE = 0.30                                     # FIG. 1 is drawn to a smaller scale, so the crab fits inside it
CRAB_IN_CARRY = (0.16, figure.FEET + figure.BASE_T)       # where the crab sits on the carried keyboard (carrier space, human metres)
CC = (L.MAN_X + 0.33 * FIG_S, L.DESK_Z + 1.16 * FIG_S)     # the middle of the carried laptop, roughly
DET_Y = FIG_Y + 0.004

# camera: (frame, target x, target z, distance, comes to rest here?, depth it focuses on)
CAM = [(1, CC[0], CC[1], 0.42, True, FIG_DEPTH), (28, CC[0] + 0.005, CC[1], 0.39, True, FIG_DEPTH),         # tight on the carried laptop
       (72, -0.66, 1.10, 1.18, True, FIG_DEPTH), (90, -0.65, 1.10, 1.15, True, FIG_DEPTH),                    # out to the whole figure
       (150, -0.10, 0.96, 1.30, True, 0.0), (178, -0.08, 0.95, 1.20, True, 0.0),                              # FIG. 2, presented
       (212, -0.03, 0.88, 0.80, True, 0.0), (226, -0.02, 0.87, 0.75, True, 0.0),                              # in on the lid as it shuts
       (254, L.DETAIL_X, L.DETAIL_Z, 0.42, True, DET_Y), (276, L.DETAIL_X, L.DETAIL_Z, 0.40, True, DET_Y),    # Detail A: the dot appears
       (296, -0.04, 1.00, 1.16, True, 0.0),                                                                    # back for the caption
       (328, -0.04, 0.88, 0.68, False, CRAB_Y), (344, 0.17, 0.86, 0.62, False, CRAB_Y),                       # low along the lid with the crab
       (372, 0.45, 0.94, 0.95, False, 0.0), (394, 0.72, 1.08, 1.02, True, FIG_Y),                             # up the route to the cloud
       (424, 0.73, 1.10, 0.62, True, CRAB_Y), (450, 0.73, 1.10, 0.58, True, CRAB_Y),                          # in on the work
       (472, 0.40, 0.95, 1.00, False, 0.0), (490, 0.02, 0.98, 0.92, True, 0.0), (512, 0.02, 0.98, 0.88, True, 0.0),  # the lid reopens
       (546, 0.0, 1.29, 1.62, True, FIG_Y), (LAST, 0.0, 1.29, 1.57, True, FIG_Y)]                              # end card

CLOUD_S = L.CLOUD_W / (L.CLOUD_PX["x1"] - L.CLOUD_PX["x0"])
PIVOT = Vector((L.PIVOT_X, 0.0, L.PIVOT_Z))
REST_L = -0.335                  # where the crab stands to present FIG. 2
HOME = (0.03, L.BASE_TOP_Z - 0.001)  # where it ends: back on the laptop, under the open lid


def ease(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def span(frame, a, b):
    return 0.0 if frame <= a else 1.0 if frame >= b else (frame - a) / (b - a)


def lerp(a, b, t):
    return a + (b - a) * t


# ---- materials -----------------------------------------------------------------
def principled(name, color, rough=0.6, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    return m


def paper(name, image_file, written=False):
    """Printed paper: the image is the colour and its alpha is the cut-out shape. Lit by the set.
    With `written`, the ink can be made to appear from left to right, as if by a pen: see write()."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    b.inputs["Roughness"].default_value = 0.92
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(os.path.join(ART, image_file))
    tex.extension = "CLIP"
    nt.links.new(tex.outputs["Color"], b.inputs["Base Color"])
    if not written:
        nt.links.new(tex.outputs["Alpha"], b.inputs["Alpha"])
        return m
    coord = nt.nodes.new("ShaderNodeTexCoord")
    split = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(coord.outputs["UV"], split.inputs[0])
    edge = nt.nodes.new("ShaderNodeMath")              # how far the pen has got, minus where this point is
    edge.name, edge.operation = "pen", "SUBTRACT"
    nt.links.new(split.outputs["X"], edge.inputs[1])
    sharp = nt.nodes.new("ShaderNodeMath")
    sharp.operation, sharp.use_clamp = "MULTIPLY", True
    sharp.inputs[1].default_value = 30.0
    nt.links.new(edge.outputs[0], sharp.inputs[0])
    inked = nt.nodes.new("ShaderNodeMath")
    inked.operation = "MULTIPLY"
    nt.links.new(tex.outputs["Alpha"], inked.inputs[0])
    nt.links.new(sharp.outputs[0], inked.inputs[1])
    fade = nt.nodes.new("ShaderNodeMath")
    fade.name, fade.operation = "fade", "MULTIPLY"
    nt.links.new(inked.outputs[0], fade.inputs[0])
    nt.links.new(fade.outputs[0], b.inputs["Alpha"])
    return m


def wood_engraved():
    """The lay figure's surface: ivory, with fine engraving lines across it. Ink outlines come from setup_lines()."""
    m = bpy.data.materials.new("lay figure")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    b.inputs["Roughness"].default_value = 0.85
    coord = nt.nodes.new("ShaderNodeTexCoord")
    wave = nt.nodes.new("ShaderNodeTexWave")
    wave.wave_type, wave.bands_direction = "BANDS", "DIAGONAL"
    wave.inputs["Scale"].default_value = 210.0
    wave.inputs["Distortion"].default_value = 0.0
    wave.inputs["Detail"].default_value = 0.0
    nt.links.new(coord.outputs["Object"], wave.inputs["Vector"])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.0
    ramp.color_ramp.elements[0].color = (0.34, 0.27, 0.18, 1)
    ramp.color_ramp.elements[1].position = 0.24
    ramp.color_ramp.elements[1].color = (0.74, 0.63, 0.44, 1)
    nt.links.new(wave.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], b.inputs["Base Color"])
    return m


def aluminium_engraved():
    """The carried laptop's shell: pale aluminium with fine engraving lines, to sit beside the paper laptops."""
    m = wood_engraved()
    m.name = "aluminium"
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    b.inputs["Metallic"].default_value = 0.2
    b.inputs["Roughness"].default_value = 0.5
    ramp = [n for n in nt.nodes if n.type == "VALTORGB"][0]
    ramp.color_ramp.elements[0].color = (0.22, 0.19, 0.15, 1)
    ramp.color_ramp.elements[1].position = 0.30
    ramp.color_ramp.elements[1].color = (0.68, 0.62, 0.52, 1)
    [n for n in nt.nodes if n.type == "TEX_WAVE"][0].inputs["Scale"].default_value = 260.0
    return m


def setup_lines(scene, coll):
    """Ink outlines (Freestyle) on the 3D figure only; the paper cut-outs are already drawn."""
    scene.render.use_freestyle = True
    scene.render.line_thickness_mode = "RELATIVE"
    scene.render.line_thickness = 1.0
    vl = scene.view_layers[0]
    vl.use_freestyle = True
    fs = vl.freestyle_settings
    ls = fs.linesets[0] if len(fs.linesets) else fs.linesets.new("figure")
    ls.select_by_collection = True
    ls.collection = coll
    ls.select_by_visibility = True
    ls.select_silhouette, ls.select_border, ls.select_crease = True, True, True
    fs.crease_angle = math.radians(150)          # sharp edges (the laptop's keyboard, ports, screen); not the rounded wood
    ls.select_external_contour = True
    if ls.linestyle is None:
        ls.linestyle = bpy.data.linestyles.new("ink")
    ls.linestyle.color = (0.027, 0.014, 0.008)
    ls.linestyle.thickness = 1.9


def write(obj, amount, fade=1.0):
    """Show a written caption up to `amount` (0 = nothing, 1 = all of it), at strength `fade`."""
    nodes = obj.data.materials[0].node_tree.nodes
    nodes["pen"].inputs[0].default_value = 0.12 + 0.80 * amount if amount > 0 else -1.0
    nodes["fade"].inputs[1].default_value = fade
    obj.hide_render = amount <= 0 or fade <= 0


# ---- geometry helpers -------------------------------------------------------------
def box(name, size, loc, mat, bevel=0.0, rot_z=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    o = bpy.context.object
    o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    if bevel:
        mod = o.modifiers.new("bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 3
    o.rotation_euler.z = math.radians(rot_z)
    o.data.materials.append(mat)
    return o


def cyl(name, r, depth, loc, mat, verts=40):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=depth, location=loc, vertices=verts)
    o = bpy.context.object
    o.name = name
    o.data.materials.append(mat)
    bpy.ops.object.shade_smooth()
    return o


def card(name, x0, x1, z0, z1, mat, y=0.0, origin=None, shadow=True):
    """A flat upright rectangle facing the camera, with the image mapped across it.
    Its corners are given relative to `origin`, which becomes the object's location."""
    o = origin or Vector((0, 0, 0))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([(x0, 0, z0), (x1, 0, z0), (x1, 0, z1), (x0, 0, z1)], [], [(0, 1, 2, 3)])
    uv = mesh.uv_layers.new(name="uv")
    for loop, co in zip(mesh.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
        uv.data[loop.index].uv = co
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = (o.x, y, o.z)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    obj.visible_shadow = shadow
    return obj


# ---- build ----------------------------------------------------------------------
def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    S = {}

    walnut = principled("walnut", (0.105, 0.048, 0.022), rough=0.42)
    walnut_dark = principled("walnut dark", (0.045, 0.022, 0.012), rough=0.5)
    wall = principled("wall", (0.055, 0.040, 0.030), rough=0.9)
    brass = principled("brass", (0.78, 0.55, 0.22), rough=0.28, metal=1.0)
    glass = principled("ink glass", (0.012, 0.010, 0.012), rough=0.08)
    red = principled("pencil", (0.50, 0.12, 0.05), rough=0.5)
    blank = principled("blank paper", (0.46, 0.38, 0.26), rough=0.9)

    # The 3D set: a long writing desk against a dark wall, with real things along its front edge.
    D = L.DESK_Z
    box("wall", (5.0, 0.1, 3.4), (0, PLATE_Y + 0.095, 1.6), wall)
    box("desk top", (3.2, 0.86, 0.045), (0.0, -0.10, D - 0.0225), walnut, bevel=0.006)
    box("desk apron", (3.1, 0.03, 0.62), (0.0, -0.50, D - 0.36), walnut)
    for x in (-0.36, 0.98):
        cyl("ink bottle", 0.030, 0.050, (x, -0.25, D + 0.025), glass)
        cyl("ink cap", 0.016, 0.018, (x, -0.25, D + 0.059), brass, verts=24)
    box("ruler", (0.36, 0.030, 0.003), (0.10, -0.28, D + 0.0015), brass, bevel=0.0008, rot_z=7)
    for x, rot in ((-0.14, -24), (0.56, 14), (-0.98, 31)):
        p = cyl("pencil", 0.0042, 0.19, (x, -0.31, D + 0.0042), red, verts=6)
        p.rotation_euler = (0, math.radians(90), math.radians(rot))
    for i in range(4):
        box("blank sheets", (0.21, 0.15, 0.0012), (-0.66 + 0.004 * i, -0.29, D + 0.0008 + 0.0013 * i), blank, rot_z=-11 + 3 * i)

    # The sheet on the wall, and the figures that stand a little in front of it.
    card("plate", L.PLATE_X0, L.PLATE_X1, L.PLATE_Z0, L.PLATE_Z1, paper("plate", "plate.png"), y=PLATE_Y)
    # FIG. 1: the lay figure, walking on the spot, and the laptop it carries.
    fcoll = bpy.data.collections.new("figure")
    scene.collection.children.link(fcoll)
    S["fig"] = figure.build(fcoll, wood_engraved())
    root = S["fig"]["root"]
    root.location = (L.MAN_X, FIG_DEPTH, L.DESK_Z)           # far enough off the sheet that its far side clears it
    root.scale = (FIG_S, FIG_S, FIG_S)
    carrier = bpy.data.objects.new("carrier", None)          # on the forearms: x = 0 at the hinge end, z = 0 under its feet
    carrier.parent = S["fig"]["chest"]
    carrier.location = (0.19, 0.0, 0.027)
    carrier.rotation_euler = (0, math.radians(4.0), 0)        # level, against the figure's forward lean
    fcoll.objects.link(carrier)
    S["carrier"] = carrier
    S["carry lid"] = figure.build_laptop(carrier, fcoll, aluminium_engraved(), principled("glass", (0.012, 0.010, 0.010), rough=0.25))
    setup_lines(scene, fcoll)
    cx0 = L.CLOUD_X - L.CLOUD_PX["shelf_x"] * CLOUD_S
    cz1 = L.CLOUD_Z + L.CLOUD_PX["shelf_y"] * CLOUD_S
    S["cloud"] = card("cloud", 0, L.CLOUD_PX["w"] * CLOUD_S, -L.CLOUD_PX["h"] * CLOUD_S, 0, paper("cloud", "cloud.png"),
                      y=FIG_Y, origin=Vector((cx0, 0, cz1)))
    half = L.DETAIL_R * 200 / 192
    for key, image in (("home", "detail-home.png"), ("away", "detail-away.png")):
        S[key] = card("detail " + key, -half, half, -half, half, paper("detail " + key, image),
                      y=FIG_Y + 0.004, origin=Vector((L.DETAIL_X, 0, L.DETAIL_Z)))
    mpp = L.DETAIL_R / 192.0                                 # metres per pixel of the Detail A artwork
    sr = 24 * mpp
    S["spinner"] = card("spinner", -sr, sr, -sr, sr, paper("spinner", "spinner.png"), y=FIG_Y + 0.0025,
                        origin=Vector((L.DETAIL_X + (238.3 - 200) * mpp, 0, L.DETAIL_Z + (200 - 146.4) * mpp)), shadow=False)
    cap_h = L.CAP_W * 150 / 1100
    for n, (x, z) in L.CAPS.items():
        S[f"cap{n}"] = card(f"cap{n}", -L.CAP_W / 2, L.CAP_W / 2, -cap_h / 2, cap_h / 2, paper(f"cap{n}", f"cap{n}.png", written=n in (2, 4)),
                            y=PLATE_Y - 0.002, origin=Vector((x, 0, z)), shadow=False)

    # FIG. 2: the engraved laptop, as two paper cut-outs.
    card("base", L.lx(84), L.lx(1184), L.lz(1164), L.lz(1074), paper("base", "base.png"), y=LAPTOP_Y)
    S["lid"] = card("lid", *L.LID_CARD, paper("lid", "lid.png"), y=LAPTOP_Y - 0.004, origin=PIVOT)

    # The crab. Its origin is between its feet.
    S["crab"] = card("crab", -9.5 * U, 9.5 * U, -0.5 * U, 10.5 * U, paper("crab", "crab.png"))
    bpy.ops.mesh.primitive_cylinder_add(radius=0.0026, depth=0.21, location=(0, 0, 0.105), vertices=12)
    S["pointer"] = bpy.context.object
    bpy.ops.object.transform_apply(location=True)
    S["pointer"].data.materials.append(brass)

    # Its work: three sheets, and the same three when they are finished.
    work, done = paper("sheet", "sheet.png"), paper("sheet done", "sheet-done.png")
    S["work"] = [card(f"work {i}", -0.031, 0.031, 0, 0.0806, work) for i in range(3)]
    S["done"] = [card(f"done {i}", -0.031, 0.031, 0, 0.0806, done) for i in range(3)]

    # Light: warm lamps high on the right and left, a little cool fill from the far left.
    for name, loc, energy in (("lamp", (1.15, -1.75, 2.35), 215), ("lamp 2", (-1.05, -1.9, 2.3), 105)):
        key = bpy.data.lights.new(name, "POINT")
        key.energy = energy
        key.color = (1.0, 0.66, 0.36)
        key.shadow_soft_size = 0.11
        ko = bpy.data.objects.new(name, key)
        ko.location = loc
        bpy.context.collection.objects.link(ko)
    fill = bpy.data.lights.new("fill", "AREA")
    fill.energy = 26
    fill.color = (0.45, 0.60, 1.0)
    fill.shape = "RECTANGLE"
    fill.size, fill.size_y = 1.4, 1.8
    fo = bpy.data.objects.new("fill", fill)
    fo.location = (-2.3, -1.6, 1.9)
    fo.rotation_euler = (math.radians(62), 0, math.radians(-52))
    bpy.context.collection.objects.link(fo)
    world = bpy.data.worlds.new("world")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.006, 0.005, 0.006, 1)
    scene.world = world

    cam = bpy.data.cameras.new("camera")
    cam.lens = 50
    cam.sensor_fit = "VERTICAL"
    cam.sensor_height = 36
    cam.dof.use_dof = True
    cam.dof.aperture_fstop = 4.0
    co = bpy.data.objects.new("camera", cam)
    bpy.context.collection.objects.link(co)
    scene.camera = co
    S.update(cam=co, camdata=cam)
    return scene, S


# ---- pose one frame ------------------------------------------------------------
def lid_angle(f):
    O = L.OPEN_DEG
    if f <= ANTICIPATE[0]:
        return O
    if f <= ANTICIPATE[1]:
        return O + 3.0 * ease(span(f, *ANTICIPATE))
    if f <= CLOSE[1]:
        return (O + 3.0) * (1 - span(f, *CLOSE) ** 2.3)            # falling, faster and faster
    if f <= SETTLE[1]:
        t = span(f, *SETTLE)
        return 3.2 * math.sin(math.pi * t) * (1 - t)               # one small bounce
    if f <= REOPEN[0]:
        return 0.0
    if f <= REOPEN[1]:
        return (O + 4.0) * (1 - (1 - span(f, *REOPEN)) ** 2.4)     # swinging up, slowing as it arrives
    return O + 4.0 * (1 - ease(span(f, *RESETTLE)))


def hop(f, beat, a, b, height):
    t = span(f, *beat)
    e = ease(t)
    return lerp(a[0], b[0], e), lerp(a[1], b[1], e) + height * math.sin(math.pi * t)


def crab_at(f):
    """Where the crab's feet are: (x, z, y, tilt in degrees)."""
    desk = L.DESK_Z
    lid_top = L.LID_TOP_CLOSED
    (rx0, rz0), (rx1, rz1) = L.RAMP
    slope = math.degrees(math.atan2(rz1 - rz0, rx1 - rx0))
    shelf = (L.CLOUD_X, L.CLOUD_Z)
    scuttle = 0.003 * abs(math.sin(f * 1.9))                       # the little bob of a walk
    if f <= B_PRIOR[1]:
        x, z, y = PRIOR_AT[0]
        return x, z + 0.0012 * abs(math.sin(f * 1.3)), y, 0                    # typing, inside the carried laptop
    if f <= B_HOP[1]:
        x, z = hop(f, B_HOP, PRIOR_AT[0][:2], (-0.50, desk), 0.05)
        return x, z, lerp(PRIOR_AT[0][2], CRAB_Y, span(f, *B_HOP)), 0
    if f <= B_ARRIVE[1]:
        return lerp(-0.50, REST_L, ease(span(f, *B_ARRIVE))), desk + scuttle, CRAB_Y, 0
    if f <= B_MOUNT[0]:
        return REST_L, desk, CRAB_Y, 0
    if f <= B_MOUNT[1]:
        x, z = hop(f, B_MOUNT, (REST_L, desk), (-0.16, lid_top), 0.055)
        return x, z, CRAB_Y, 0
    if f <= B_CROSS[1]:
        return lerp(-0.16, 0.185, span(f, *B_CROSS)), lid_top + scuttle, CRAB_Y, 0
    if f <= B_DOWN[1]:
        x, z = hop(f, B_DOWN, (0.185, lid_top), (rx0, rz0), 0.03)
        return x, z, CRAB_Y, slope * ease(span(f, *B_DOWN))
    if f <= B_RAMP[1]:
        t = span(f, *B_RAMP)
        return lerp(rx0, rx1, t), lerp(rz0, rz1, t) + scuttle, CRAB_Y, slope
    if f <= B_SHELF[1]:
        x, z = hop(f, B_SHELF, (rx1, rz1), shelf, 0.07)
        return x, z, CRAB_Y, slope * (1 - ease(span(f, *B_SHELF)))
    if f <= B_WORK[1]:
        return shelf[0], shelf[1] + 0.002 * abs(math.sin(f * 1.1)), CRAB_Y, 0
    a, b, c = B_BACK[0], B_BACK[0] + 10, B_BACK[0] + 24             # down the route, then wait for the lid
    if f <= b:
        x, z = hop(f, (a, b), shelf, (rx1, rz1), 0.05)
        return x, z, CRAB_Y, slope * ease(span(f, a, b))
    if f <= c:
        t = span(f, b, c)
        return lerp(rx1, rx0, t), lerp(rz1, rz0, t) + scuttle, CRAB_Y, slope * (1 - ease(span(f, c - 4, c)))
    if f <= B_BACK[1]:                                             # onto the laptop, once the lid has swung clear
        x, z = hop(f, (c + 12, B_BACK[1]), (rx0, rz0), HOME, 0.06)
        return x, z, CRAB_Y, 0
    bow = 0.022 * math.sin(math.pi * span(f, *BOW))                # one small hop under the title
    return HOME[0], HOME[1] + bow, CRAB_Y, 0


def camera_at(f):
    """A smooth path through the camera keys: it stops at the ones marked as rests and glides through the others."""
    def tangent(i, c):
        if CAM[i][4] or i in (0, len(CAM) - 1):
            return 0.0
        return (CAM[i + 1][c] - CAM[i - 1][c]) / (CAM[i + 1][0] - CAM[i - 1][0])

    for i in range(len(CAM) - 1):
        k0, k1 = CAM[i], CAM[i + 1]
        if f <= k1[0]:
            dt = k1[0] - k0[0]
            t = span(f, k0[0], k1[0])
            out = []
            for c in (1, 2, 3, 5):
                out.append((2 * t ** 3 - 3 * t ** 2 + 1) * k0[c] + (t ** 3 - 2 * t ** 2 + t) * dt * tangent(i, c)
                           + (-2 * t ** 3 + 3 * t ** 2) * k1[c] + (t ** 3 - t ** 2) * dt * tangent(i + 1, c))
            return tuple(out)
    return CAM[-1][1], CAM[-1][2], CAM[-1][3], CAM[-1][5]


def pose(f, S):
    S["lid"].rotation_euler = (0, math.radians(90 - lid_angle(f)), 0)
    away = AWAY[0] <= f < AWAY[1]
    S["home"].hide_render, S["away"].hide_render = away, not away
    write(S["cap2"], span(f, *CAP2), 1 - span(f, CAP4_AT - 10, CAP4_AT))
    write(S["cap4"], span(f, CAP4_AT, CAP4_AT + 16))
    figure.pose(S["fig"], f)
    # The carried lid jiggles with each step, and lifts a little when the crab jumps off.
    lift = 4.0 * math.sin(math.pi * span(f, B_HOP[0], B_HOP[0] + 10))
    step = math.sin(4 * math.pi * f / figure.CYCLE)
    S["carry lid"].rotation_euler = (0, math.radians(-(CARRY_DEG + 1.0 * step + lift)), 0)
    bpy.context.view_layer.update()
    w = S["carrier"].matrix_world @ Vector((CRAB_IN_CARRY[0], 0, CRAB_IN_CARRY[1]))
    PRIOR_AT[0] = (w.x, w.z, w.y - 0.002)                   # just in front of the carried base, behind its lid
    # Detail A: a spinner while the work is away.
    spin = S["spinner"]
    spin.hide_render = not away
    spin.rotation_euler = (0, math.radians(-45 * (f // 3)), 0)

    x, z, y, tilt = crab_at(f)
    crab = S["crab"]
    crab.location = (x, y, z)
    crab.rotation_euler = (0, math.radians(-tilt), 0)
    size = lerp(CRAB_PRIOR_SIZE, 1.0, ease(span(f, B_HOP[0] + 2, B_HOP[1] + 4)))   # it grows to FIG. 2's scale as it jumps down
    crab.scale = (size, size, size)

    # The pointer, held in its right arm while it presents FIG. 2.
    ptr = S["pointer"]
    shown = ease(span(f, B_ARRIVE[1] + 2, B_ARRIVE[1] + 9)) * (1 - ease(span(f, B_MOUNT[0] - 8, B_MOUNT[0] - 1)))
    ptr.hide_render = shown <= 0
    ptr.scale = (shown, shown, shown)
    lean = 12 + 30 * ease(span(f, *B_TAP)) - 22 * ease(span(f, B_TAP[1] + 6, B_TAP[1] + 22))
    ptr.location = (x + 7.4 * U, y - 0.002, z + 5.0 * U)
    ptr.rotation_euler = (0, math.radians(lean), 0)

    # The work: out of the shut laptop and onto its back, finished one sheet at a time in the sandbox.
    carried = B_MOUNT[0] + 6 <= f
    for i in range(3):
        finished_at = TICKS[i]
        w, d = S["work"][i], S["done"][i]
        w.hide_render = not carried or f >= finished_at
        d.hide_render = f < finished_at
        rise = ease(span(f, B_MOUNT[0] + 6 + i * 3, B_MOUNT[1] + i * 3))
        flip = math.sin(math.pi * span(f, finished_at - 4, finished_at + 6))
        for sheet in (w, d):
            sheet.location = (x + (i - 1) * 0.015, y - 0.002 - 0.001 * i, z + (10.6 * U + 0.006 + 0.012 * flip) * rise + (1 - rise) * 2 * U)
            sheet.rotation_euler = (0, math.radians((i - 1) * 9 - tilt), 0)
            sheet.scale = (rise, rise, rise)

    tx, tz, dist, fy = camera_at(f)
    cam = S["cam"]
    cam.location = (tx, -dist, tz + 0.03 * min(1.0, dist))
    aim = Vector((tx, 0.012, tz))
    cam.rotation_euler = (aim - cam.location).to_track_quat("-Z", "Y").to_euler()
    S["camdata"].dof.focus_distance = dist + fy


# ---- render ---------------------------------------------------------------------
def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    opt = {"--out": "out", "--frames": "", "--start": "1", "--end": str(LAST), "--step": "1", "--samples": "40", "--scale": "100"}
    for i in range(0, len(argv) - 1, 2):
        opt[argv[i]] = argv[i + 1]

    scene, S = build()
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = int(opt["--samples"])
    scene.cycles.use_adaptive_sampling = True
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4
    scene.cycles.transparent_max_bounces = 8
    scene.render.resolution_x, scene.render.resolution_y = 1080, 1350
    scene.render.resolution_percentage = int(opt["--scale"])
    scene.render.fps = FPS
    scene.render.image_settings.file_format = "PNG"
    try:
        scene.view_settings.view_transform = "AgX"
        scene.view_settings.look = "AgX - Medium High Contrast"
        scene.view_settings.exposure = -0.35
    except Exception as err:                       # names differ between Blender versions
        print("view transform:", err)

    frames = [int(x) for x in opt["--frames"].split(",") if x] or list(range(int(opt["--start"]), int(opt["--end"]) + 1, int(opt["--step"])))
    os.makedirs(opt["--out"], exist_ok=True)
    for f in frames:
        path = os.path.join(opt["--out"], f"f{f:04d}.png")
        if os.path.exists(path):
            continue
        scene.frame_set(f)
        pose(f, S)
        scene.render.filepath = path
        bpy.ops.render.render(write_still=True)
        print(f"FRAME {f} done", flush=True)


main()
