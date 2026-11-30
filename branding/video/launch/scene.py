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
from beats import *  # noqa: E402,F401,F403  (every beat, in frames)

PLATE_Y, FIG_Y, CRAB_Y = 0.030, 0.016, -0.012
U = L.CRAB_U
FIG_DEPTH = -0.062               # the lay figure's middle, in front of the sheet
PRIOR_AT = [(0.0, 0.0, 0.0)]     # where the crab sits in FIG. 1 this frame (set in pose)
CAM_AZ = [0.0]                   # the camera's swing this frame, degrees (set in pose)

# FIG. 1: the walking lay figure (figure.py), built at human size and scaled down.
FIG_S = L.MAN_H / figure.HEIGHT
CARRY_DEG = 40.0                                           # how far its lid is held open
CRAB_PRIOR_SIZE = 0.30                                     # FIG. 1 is drawn to a smaller scale, so the crab fits inside it
CRAB_IN_CARRY = (0.16, figure.FEET + figure.BASE_T)       # where the crab sits on the carried keyboard (carrier space, human metres)
CC = (L.MAN_X + 0.33 * FIG_S, L.DESK_Z + 1.16 * FIG_S)     # the middle of the carried laptop, roughly

# FIG. 2: a 3D laptop standing out from the sheet (layout.py has its size and place).
YN, FY2, YA = L.Y_NEAR, L.FIG2_Y, L.Y_ANN
CRAB_Y2 = YN - 0.012                                       # the crab in front of FIG. 2's near side
REST_L, REST_R = -0.335, 0.215                             # where it stands beside the laptop
KEYS = (L.FIG2_X + 0.11, L.BASE2_TOP, FY2 + 0.10)          # on the keyboard, in front of the screen (x, z, y)
SX = L.FIG2_X - 0.03                                       # the screen's middle, open
DET_Y = YA - 0.002

# camera: (frame, target x, target z, distance, comes to rest here?, target depth, swing in degrees)
CAM = [(1, CC[0], CC[1], 0.42, True, FIG_DEPTH, 0), (28, CC[0] + 0.005, CC[1], 0.39, True, FIG_DEPTH, 0),   # tight on the carried laptop
       (72, -0.66, 1.10, 1.18, True, FIG_DEPTH, 0), (90, -0.65, 1.10, 1.15, True, FIG_DEPTH, 0),            # out to the whole figure
       (150, -0.16, 0.95, 0.90, True, YN, 0), (174, -0.15, 0.95, 0.84, True, YN, 0),                        # FIG. 2, presented
       (206, SX, 0.97, 0.80, True, FY2 - 0.02, 58), (290, SX, 0.97, 0.74, True, FY2 - 0.02, 58),                          # round to the screen
       (322, -0.05, 0.98, 0.95, True, YN, 0),                                                               # back to the side
       (350, 0.43, 0.995, 0.52, True, YA, 0), (380, 0.43, 0.995, 0.50, True, YA, 0),                          # Detail A opens: the menu bar
       (402, 0.15, 0.99, 1.42, True, YN, 0), (436, 0.15, 0.99, 1.38, True, YN, 0),                          # the lid shuts, the gauge falls
       (454, 0.43, 0.995, 0.52, True, YA, 0), (470, 0.43, 0.995, 0.50, True, YA, 0),                          # "Working in the cloud"
       (494, -0.08, 0.86, 0.60, False, CRAB_Y2, 0), (514, 0.10, 0.85, 0.58, False, CRAB_Y2, 0),             # low along the lid
       (544, 0.40, 0.94, 0.95, False, 0.0, 0), (568, 0.72, 1.08, 1.02, True, FIG_Y, 0),                     # up the route
       (598, 0.73, 1.10, 0.62, True, CRAB_Y, 0), (645, 0.73, 1.10, 0.58, True, CRAB_Y, 0),                  # in on the work
       (672, 0.40, 0.95, 1.00, False, 0.0, 0), (698, 0.15, 0.99, 1.42, True, YN, 0), (740, 0.15, 0.99, 1.38, True, YN, 0),  # the return
       (776, SX, 0.97, 0.80, True, FY2 - 0.02, 58), (796, SX, 0.97, 0.76, True, FY2 - 0.02, 58),                          # round to the finished session
       (826, 0.0, 1.22, 1.90, True, FIG_Y, 0), (LOGO[0], 0.0, 1.22, 1.86, True, FIG_Y, 0),
       (LOGO[1], 0.0, L.SEAL_Z, 0.185, True, PLATE_Y, 0), (LAST, 0.0, L.SEAL_Z, 0.178, True, PLATE_Y, 0)]   # in on the icon                     # end card

CLOUD_S = L.CLOUD_W / (L.CLOUD_PX["x1"] - L.CLOUD_PX["x0"])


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


def screen_plane(hinge, image):
    """The screen's picture on the underside of a build_laptop() lid (hinge space: x from the hinge to the
    lid's tip, y across, z = 0 its inner face). It glows a little, as a screen does."""
    w = figure.LAP_W / 2 - 0.007
    x0, x1, z = 0.007, figure.LAP_D - 0.007, -0.0004
    mesh = bpy.data.meshes.new("screen picture")
    mesh.from_pydata([(x0, -w, z), (x0, w, z), (x1, w, z), (x1, -w, z)], [], [(0, 1, 2, 3)])
    uv = mesh.uv_layers.new(name="uv")
    for loop, co in zip(mesh.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
        uv.data[loop.index].uv = co
    mesh.update()
    o = bpy.data.objects.new("screen picture", mesh)
    o.parent = hinge
    bpy.context.collection.objects.link(o)
    m = bpy.data.materials.new("screen")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    b.inputs["Roughness"].default_value = 0.3
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.name = "picture"
    tex.image = image
    nt.links.new(tex.outputs["Color"], b.inputs["Base Color"])
    nt.links.new(tex.outputs["Color"], b.inputs["Emission Color"])
    b.inputs["Emission Strength"].default_value = 0.55
    o.data.materials.append(m)
    o.visible_shadow = False
    return o


def set_image(obj, image):
    for n in obj.data.materials[0].node_tree.nodes:
        if n.type == "TEX_IMAGE":
            n.image = image
            return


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
    for x, y in ((0.36, -0.66), (0.98, -0.25)):
        cyl("ink bottle", 0.030, 0.050, (x, y, D + 0.025), glass)
        cyl("ink cap", 0.016, 0.018, (x, y, D + 0.059), brass, verts=24)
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
    cap_h = L.CAP_W * 150 / 1100
    for n, (x, z) in L.CAPS.items():
        S[f"cap{n}"] = card(f"cap{n}", -L.CAP_W / 2, L.CAP_W / 2, -cap_h / 2, cap_h / 2, paper(f"cap{n}", f"cap{n}.png", written=n in (2, 4)),
                            y=PLATE_Y - 0.002, origin=Vector((x, 0, z)), shadow=False)

    ls_ = L.SEAL_SIZE * 1.35 * 1024 / 824                     # the icon's tile is 824 of the image's 1024
    card("logo", -ls_ / 2, ls_ / 2, -ls_ / 2, ls_ / 2, paper("logo", "logo.png"), y=PLATE_Y - 0.003,
         origin=Vector((0.0, 0, L.SEAL_Z)), shadow=False)

    # FIG. 2: a 3D laptop standing out from the sheet, with the Claude Code session on its screen.
    lap = bpy.data.objects.new("FIG. 2 laptop", None)
    lap.location = (L.FIG2_X, FY2, L.DESK_Z)
    lap.scale = (L.FIG2_S,) * 3
    fcoll.objects.link(lap)
    S["lid2"] = figure.build_laptop(lap, fcoll, aluminium_engraved(), principled("glass 2", (0.012, 0.010, 0.010), rough=0.25))
    S["term imgs"] = [bpy.data.images.load(os.path.join(ART, "ui", f"term-{i}.png")) for i in range(7)]
    S["term"] = screen_plane(S["lid2"], S["term imgs"][0])
    # Its markings (dashed earlier positions, the arc, Detail A's leader, numerals), on a clear card in front.
    S["ann"] = card("FIG. 2 markings", L.ANN_X0, L.ANN_X1, L.ANN_Z0, L.ANN_Z1, paper("ann", "ann.png", written=True), y=YA, shadow=False)
    # Detail A, which opens into the menu bar and the Unhinged popover.
    half = L.DETAIL_R * 200 / 192
    S["detail"] = card("detail A", -half, half, -half, half, paper("detail A", "detail-home.png"), y=DET_Y,
                       origin=Vector((L.DETAIL2[0], 0, L.DETAIL2[1])))
    mpp = L.DETAIL_R / 192.0
    sr = 24 * mpp
    S["spinner"] = card("spinner", -sr, sr, -sr, sr, paper("spinner", "spinner.png"), y=DET_Y - 0.0015,
                        origin=Vector((L.DETAIL2[0] + (238.3 - 200) * mpp, 0, L.DETAIL2[1] + (200 - 146.4) * mpp)), shadow=False)
    S["pop imgs"] = {os.path.splitext(n)[0]: bpy.data.images.load(os.path.join(ART, "ui", n))
                     for n in sorted(os.listdir(os.path.join(ART, "ui"))) if n.startswith("pop-")}
    pw, ph = S["pop imgs"]["pop-home-100"].size
    S["pop"] = card("popover", -L.POP_W / 2, L.POP_W / 2, -L.POP_W * ph / pw / 2, L.POP_W * ph / pw / 2,
                    paper("popover", os.path.join("ui", "pop-home-100.png")), y=DET_Y - 0.001)
    bar_h = L.BAR_W * 34 / 620
    S["bar"] = card("menu bar", -L.BAR_W / 2, L.BAR_W / 2, -bar_h / 2, bar_h / 2, paper("menu bar", os.path.join("ui", "menubar.png")), y=DET_Y - 0.002)
    bpp = L.BAR_W / 620                                      # metres per pixel of the menu bar strip
    bs = 4.2 * bpp
    S["bar spin"] = card("menu bar spinner", -bs, bs, -bs, bs, paper("bar spinner", "spinner.png"), y=DET_Y - 0.003, shadow=False)
    S["bar spin offset"] = ((167.6 - 310) * bpp, (17 - 11.2) * bpp)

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
    lid_top = L.LID2_TOP_CLOSED
    (rx0, rz0), (rx1, rz1) = L.RAMP
    slope = math.degrees(math.atan2(rz1 - rz0, rx1 - rx0))
    shelf = (L.CLOUD_X, L.CLOUD_Z)
    scuttle = 0.003 * abs(math.sin(f * 1.9))                       # the little bob of a walk
    if f <= B_PRIOR[1]:
        x, z, y = PRIOR_AT[0]
        return x, z + 0.0012 * abs(math.sin(f * 1.3)), y, 0       # typing, inside the carried laptop
    if f <= B_HOP[1]:
        x, z = hop(f, B_HOP, PRIOR_AT[0][:2], (-0.50, desk), 0.05)
        return x, z, lerp(PRIOR_AT[0][2], CRAB_Y, span(f, *B_HOP)), 0
    if f <= B_ARRIVE[1]:                                           # along the desk and forward, to FIG. 2
        t = ease(span(f, *B_ARRIVE))
        return lerp(-0.50, REST_L, t), desk + scuttle, lerp(CRAB_Y, CRAB_Y2, t), 0
    if f <= B_ONTO[0]:
        return REST_L, desk + 0.035 * math.sin(math.pi * span(f, *B_TAP)), CRAB_Y2, 0   # a little hop: "this one"
    if f <= B_ONTO[1]:                                             # up onto the keyboard
        x, z = hop(f, B_ONTO, (REST_L, desk), KEYS[:2], 0.08)
        return x, z, lerp(CRAB_Y2, KEYS[2], ease(span(f, *B_ONTO))), 0
    if f <= B_OFF[0]:
        return KEYS[0], KEYS[1] + 0.0015 * abs(math.sin(f * 1.6)), KEYS[2], 0   # typing
    if f <= B_OFF[1]:
        x, z = hop(f, B_OFF, KEYS[:2], (REST_L, desk), 0.07)
        return x, z, lerp(KEYS[2], CRAB_Y2, ease(span(f, *B_OFF))), 0
    if f <= B_MOUNT[0]:
        return REST_L, desk, CRAB_Y2, 0
    if f <= B_MOUNT[1]:
        x, z = hop(f, B_MOUNT, (REST_L, desk), (L.FIG2_X + 0.06, lid_top), 0.055)
        return x, z, CRAB_Y2, 0
    if f <= B_CROSS[1]:
        return lerp(L.FIG2_X + 0.06, L.BASE2_X1 - 0.04, span(f, *B_CROSS)), lid_top + scuttle, CRAB_Y2, 0
    mid = B_DOWN[0] + 10
    if f <= mid:
        x, z = hop(f, (B_DOWN[0], mid), (L.BASE2_X1 - 0.04, lid_top), (REST_R, desk), 0.03)
        return x, z, CRAB_Y2, 0
    if f <= B_DOWN[1]:                                             # back across the desk to the sheet
        t = ease(span(f, mid, B_DOWN[1]))
        return lerp(REST_R, rx0, t), desk + scuttle, lerp(CRAB_Y2, CRAB_Y, t), slope * ease(span(f, B_DOWN[1] - 6, B_DOWN[1]))
    if f <= B_RAMP[1]:
        t = span(f, *B_RAMP)
        return lerp(rx0, rx1, t), lerp(rz0, rz1, t) + scuttle, CRAB_Y, slope
    if f <= B_SHELF[1]:
        x, z = hop(f, B_SHELF, (rx1, rz1), shelf, 0.07)
        return x, z, CRAB_Y, slope * (1 - ease(span(f, *B_SHELF)))
    if f <= B_WORK[1]:
        return shelf[0], shelf[1] + 0.002 * abs(math.sin(f * 1.1)), CRAB_Y, 0
    a, b, c, d = B_BACK[0], B_BACK[0] + 10, B_BACK[0] + 24, B_BACK[0] + 44
    if f <= b:
        x, z = hop(f, (a, b), shelf, (rx1, rz1), 0.05)
        return x, z, CRAB_Y, slope * ease(span(f, a, b))
    if f <= c:
        t = span(f, b, c)
        return lerp(rx1, rx0, t), lerp(rz1, rz0, t) + scuttle, CRAB_Y, slope * (1 - ease(span(f, c - 4, c)))
    if f <= d:                                                     # forward to the laptop
        t = ease(span(f, c, d))
        return lerp(rx0, REST_R, t), desk + scuttle, lerp(CRAB_Y, CRAB_Y2, t), 0
    if f <= B_BACK[1] - 22:
        return REST_R, desk, CRAB_Y2, 0
    if f <= B_BACK[1]:                                             # onto the keyboard, once the lid has swung clear
        x, z = hop(f, (B_BACK[1] - 22, B_BACK[1]), (REST_R, desk), KEYS[:2], 0.07)
        return x, z, lerp(CRAB_Y2, KEYS[2], ease(span(f, B_BACK[1] - 22, B_BACK[1]))), 0
    bow = 0.022 * math.sin(math.pi * span(f, *BOW))                # one small hop under the title
    return KEYS[0], KEYS[1] + bow, KEYS[2], 0


CHANNELS = (1, 2, 3, 5, 6)


def camera_at(f):
    """A smooth path through the camera keys: it stops at the ones marked as rests and glides through the others.
    Returns target x, target z, distance, target depth and swing."""
    def tangent(i, c):
        if CAM[i][4] or i in (0, len(CAM) - 1):
            return 0.0
        return (CAM[i + 1][c] - CAM[i - 1][c]) / (CAM[i + 1][0] - CAM[i - 1][0])

    for i in range(len(CAM) - 1):
        k0, k1 = CAM[i], CAM[i + 1]
        if f <= k1[0]:
            dt = k1[0] - k0[0]
            t = span(f, k0[0], k1[0])
            return tuple((2 * t ** 3 - 3 * t ** 2 + 1) * k0[c] + (t ** 3 - 2 * t ** 2 + t) * dt * tangent(i, c)
                         + (-2 * t ** 3 + 3 * t ** 2) * k1[c] + (t ** 3 - t ** 2) * dt * tangent(i + 1, c) for c in CHANNELS)
    return tuple(CAM[-1][c] for c in CHANNELS)


def popover_image(f):
    """Which engraved popover shows at frame f: it follows the real lid angle, as the app does."""
    a = lid_angle(f)
    if f < CLOSE[0]:
        return "pop-home-100"
    if f < SETTLE[1]:
        if a >= 45:
            return f"pop-home-{min(100, int(round(a / 5) * 5)):03d}"
        return f"pop-hand-{max(0, min(40, int(round(a / 10) * 10))):03d}"
    if f < POP_AWAY:
        return "pop-hand-000"
    if f < REOPEN[0]:
        return "pop-away"
    if f < POP_HOME:
        return f"pop-back-{max(10, min(100, int(round(a / 10) * 10))):03d}"
    return "pop-home-100"


def opened(f):
    """How far Detail A has opened into the menu bar and popover, 0 to 1."""
    if f <= DETAIL_CLOSE[1]:
        return ease(span(f, *DETAIL_OPEN)) * (1 - ease(span(f, *DETAIL_CLOSE)))
    return ease(span(f, *DETAIL_REOPEN)) * (1 - ease(span(f, *DETAIL_FOLD)))


def pose(f, S):
    tx, tz, dist, ty, az = camera_at(f)
    CAM_AZ[0] = az
    S["lid2"].rotation_euler = (0, math.radians(-lid_angle(f)), 0)
    step = sum(1 for t in TERM_STEPS if f >= t)
    set_image(S["term"], S["term imgs"][6 if f >= TERM_DONE else max(0, step - 1)])
    away = AWAY[0] <= f < AWAY[1]
    write(S["cap2"], span(f, *CAP2), 1 - span(f, CAP4_AT - 10, CAP4_AT))
    write(S["cap4"], span(f, CAP4_AT, CAP4_AT + 16))
    # FIG. 2's markings and Detail A give way while the camera is round at the screen.
    side = 1 - span(az, 8, 30)
    write(S["ann"], 1.0, side)
    o = opened(f)
    pop_at = Vector((L.POP_C[0], DET_Y - 0.001, L.POP_C[1]))
    det_at = Vector((L.DETAIL2[0], DET_Y, L.DETAIL2[1]))
    k = max(0.001, o)
    S["pop"].location = det_at.lerp(pop_at, o)
    S["pop"].scale = (k, k, k)
    S["pop"].hide_render = o < 0.02 or side < 0.5
    set_image(S["pop"], S["pop imgs"][popover_image(f)])
    bar_at = Vector((L.BAR_X0 + L.BAR_W / 2, DET_Y - 0.002, L.BAR_Z))
    S["bar"].location = det_at.lerp(bar_at, o)
    S["bar"].scale = (k, k, k)
    S["bar"].hide_render = S["pop"].hide_render
    d = max(0.001, 1 - o)
    S["detail"].scale = (d, d, d)
    S["detail"].hide_render = o > 0.98 or side < 0.5
    turn = (0, math.radians(-45 * (f // 3)), 0)
    S["spinner"].hide_render = not away or S["detail"].hide_render
    sp = Vector(S["spinner"]["home"]) if "home" in S["spinner"] else None
    if sp is None:
        S["spinner"]["home"] = list(S["spinner"].location)
        sp = Vector(S["spinner"]["home"])
    S["spinner"].location = det_at + (sp - det_at) * d
    S["spinner"].location.y = sp.y
    S["spinner"].scale = (d, d, d)
    S["spinner"].rotation_euler = turn
    ox, oz = S["bar spin offset"]
    S["bar spin"].location = (S["bar"].location.x + ox * k, DET_Y - 0.003, S["bar"].location.z + oz * k)
    S["bar spin"].scale = (k, k, k)
    S["bar spin"].hide_render = not away or S["bar"].hide_render
    S["bar spin"].rotation_euler = turn

    if "fig objs" not in S:
        S["fig objs"] = [S["fig"]["root"]] + list(S["fig"]["root"].children_recursive)
    gone = f >= B_ARRIVE[1]                                  # out of shot by now; it never comes back
    for o in S["fig objs"]:
        o.hide_render = gone
    figure.pose(S["fig"], f)
    # The carried lid jiggles with each step, and lifts a little when the crab jumps off.
    lift = 4.0 * math.sin(math.pi * span(f, B_HOP[0], B_HOP[0] + 10))
    stepping = math.sin(4 * math.pi * f / figure.CYCLE)
    S["carry lid"].rotation_euler = (0, math.radians(-(CARRY_DEG + 1.0 * stepping + lift)), 0)
    bpy.context.view_layer.update()
    w = S["carrier"].matrix_world @ Vector((CRAB_IN_CARRY[0], 0, CRAB_IN_CARRY[1]))
    PRIOR_AT[0] = (w.x, w.z, w.y - 0.002)                   # just in front of the carried base, behind its lid

    x, z, y, tilt = crab_at(f)
    yaw = math.radians(az)                                   # the crab is a flat figure: it turns to face the camera
    crab = S["crab"]
    crab.location = (x, y, z)
    crab.rotation_euler = (0, math.radians(-tilt), yaw)
    size = lerp(CRAB_PRIOR_SIZE, 1.0, ease(span(f, B_HOP[0] + 2, B_HOP[1] + 4)))   # it grows to FIG. 2's scale as it jumps down
    crab.scale = (size, size, size)

    # The pointer, held in its right arm while it presents FIG. 2.
    ptr = S["pointer"]
    shown = ease(span(f, B_ARRIVE[1] - 6, B_ARRIVE[1] + 1)) * (1 - ease(span(f, B_ONTO[0] - 6, B_ONTO[0])))
    ptr.hide_render = True                                   # no pointer: the crab presents with a hop
    ptr.scale = (shown, shown, shown)
    lean = 12 + 30 * ease(span(f, *B_TAP)) - 22 * ease(span(f, B_TAP[1] + 2, B_TAP[1] + 10))
    ptr.location = (x + 7.4 * U, y - 0.002, z + 5.0 * U)
    ptr.rotation_euler = (0, math.radians(lean), 0)

    # The work: out of the shut laptop and onto its back, finished one sheet at a time in the sandbox.
    carried = B_MOUNT[0] + 6 <= f
    for i in range(3):
        finished_at = TICKS[i]
        wk, dn = S["work"][i], S["done"][i]
        wk.hide_render = not carried or f >= finished_at
        dn.hide_render = not carried or f < finished_at
        rise = ease(span(f, B_MOUNT[0] + 6 + i * 3, B_MOUNT[1] + i * 3)) * (1 - ease(span(f, B_BACK[1] + 2 + i * 3, B_BACK[1] + 14 + i * 3)))   # handed in on the return
        flip = math.sin(math.pi * span(f, finished_at - 4, finished_at + 6))
        off = (i - 1) * 0.015
        for sheet in (wk, dn):
            sheet.location = (x + off * math.cos(yaw), y - 0.002 - 0.001 * i + off * math.sin(yaw),
                              z + (10.6 * U + 0.006 + 0.012 * flip) * rise + (1 - rise) * 2 * U)
            sheet.rotation_euler = (0, math.radians((i - 1) * 9 - tilt), yaw)
            sheet.scale = (rise, rise, rise)

    cam = S["cam"]
    a = math.radians(az)
    cam.location = (tx + dist * math.sin(a), ty - dist * math.cos(a), tz + 0.03 * min(1.0, dist))
    aim = Vector((tx, ty, tz))
    cam.rotation_euler = (aim - Vector(cam.location)).to_track_quat("-Z", "Y").to_euler()
    S["camdata"].dof.focus_distance = dist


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
