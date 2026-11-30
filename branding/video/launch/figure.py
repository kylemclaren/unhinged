"""FIG. 1's walker: a wooden artist's lay figure built in Blender, with a natural walk.

It is built at human size (metres, 1.75 m tall) and scaled down as a whole. Every joint is
an object whose children are the next piece of the body, so posing is one rotation per joint.
The walk follows the usual shape of human gait curves (hip, knee and ankle angles over one
stride), and each frame the pelvis is placed so that the lower foot is on the floor: it walks
on the spot, like a figure on a treadmill. Its arms are set to carry a laptop flat at the waist.

  build(collection, ivory, ink)  -> rig (a dict of joints)
  pose(rig, frame)               sets every joint for that frame
  CYCLE                          frames per stride (two steps)
"""
import math

import bpy
from mathutils import Vector

HEIGHT = 1.75
CYCLE = 34                       # frames per stride at 30 fps: about 105 steps a minute, a brisk walk

# Lengths in metres, from the usual proportions of an adult.
PELVIS_Z = 0.93                  # hip joints above the soles, standing
THIGH, SHIN, ANKLE_H, FOOT = 0.43, 0.42, 0.08, 0.25
HIP_W, SHOULDER_W = 0.09, 0.19
SPINE, CHEST, NECK = 0.12, 0.30, 0.09
UPPER_ARM, FOREARM, HAND = 0.29, 0.26, 0.17
SHOULDER_Z = 0.46                # shoulders above the hip joints

# How it holds the laptop: upper arms a little forward, forearms level, palms up.
SHOULDER_DEG, ELBOW_DEG = -14.0, -76.0


def _obj(name, mesh_op, loc, scale, mat, parent, rot=(0, 0, 0)):
    mesh_op(location=(0, 0, 0))
    o = bpy.context.object
    o.name = name
    o.scale = scale
    o.rotation_euler = rot
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    o.location = loc
    bpy.ops.object.shade_smooth()
    o.data.materials.append(mat)
    o.parent = parent
    return o


def _joint(name, loc, parent, coll):
    e = bpy.data.objects.new(name, None)
    e.empty_display_size = 0.02
    e.location = loc
    e.parent = parent
    coll.objects.link(e)
    return e


def _ball(name, r, loc, mat, parent):
    return _obj(name, lambda location: bpy.ops.mesh.primitive_uv_sphere_add(radius=1, segments=32, ring_count=16, location=location),
                loc, (r, r, r), mat, parent)


def _limb(name, length, r0, r1, mat, parent):
    """A tapered piece hanging straight down from its joint, length `length`."""
    bpy.ops.mesh.primitive_cone_add(vertices=32, radius1=r1, radius2=r0, depth=length, location=(0, 0, 0))
    o = bpy.context.object
    o.name = name
    o.location = (0, 0, -length / 2)
    bpy.ops.object.shade_smooth()
    bev = o.modifiers.new("round", "BEVEL")
    bev.width, bev.segments = min(r0, r1) * 0.6, 4
    o.data.materials.append(mat)
    o.parent = parent
    return o


def _egg(name, size, loc, mat, parent, rot=(0, 0, 0)):
    return _obj(name, lambda location: bpy.ops.mesh.primitive_uv_sphere_add(radius=1, segments=40, ring_count=20, location=location),
                loc, size, mat, parent, rot)


def build(coll, wood):
    """Builds the figure into `coll`, standing with its hip joints at the root's origin."""
    before = set(bpy.data.objects)
    R = {}
    root = _joint("figure", (0, 0, 0), None, coll)
    R["root"] = root
    pelvis = _joint("pelvis", (0, 0, 0), root, coll)
    R["pelvis"] = pelvis
    _egg("hips", (0.10, 0.155, 0.09), (0, 0, 0.02), wood, pelvis)

    # Legs. "n" is the near side (towards the camera, -y), "f" the far side.
    for side, y in (("n", -HIP_W), ("f", HIP_W)):
        hip = _joint(f"hip {side}", (0, y, 0), pelvis, coll)
        _ball(f"hip ball {side}", 0.052, (0, 0, 0), wood, hip)
        _limb(f"thigh {side}", THIGH - 0.06, 0.058, 0.040, wood, hip).location.z -= 0.03
        knee = _joint(f"knee {side}", (0, 0, -THIGH), hip, coll)
        _ball(f"knee ball {side}", 0.040, (0, 0, 0), wood, knee)
        _limb(f"shin {side}", SHIN - 0.06, 0.040, 0.028, wood, knee).location.z -= 0.03
        ankle = _joint(f"ankle {side}", (0, 0, -SHIN), knee, coll)
        _ball(f"ankle ball {side}", 0.028, (0, 0, 0), wood, ankle)
        _egg(f"foot {side}", (FOOT * 0.50, 0.040, 0.028), (FOOT * 0.30, 0, -ANKLE_H + 0.028), wood, ankle)
        R[f"hip {side}"], R[f"knee {side}"], R[f"ankle {side}"] = hip, knee, ankle

    # Body.
    spine = _joint("spine", (0, 0, SPINE), pelvis, coll)
    _egg("waist", (0.075, 0.11, 0.07), (0, 0, 0.0), wood, spine)
    chest = _joint("chest", (0, 0, 0.06), spine, coll)
    _egg("ribs", (0.10, 0.15, 0.16), (0.01, 0, 0.17), wood, chest)
    neck = _joint("neck", (0.01, 0, CHEST + 0.04), chest, coll)
    _limb("neck piece", NECK, 0.03, 0.035, wood, neck).location.z = NECK / 2
    head = _joint("head", (0, 0, NECK), neck, coll)
    _egg("skull", (0.095, 0.08, 0.125), (0.015, 0, 0.11), wood, head, rot=(0, math.radians(-14), 0))
    R.update(spine=spine, chest=chest, neck=neck, head=head)

    # Arms, carrying.
    for side, y in (("n", -SHOULDER_W), ("f", SHOULDER_W)):
        sh = _joint(f"shoulder {side}", (0, y, SHOULDER_Z - SPINE - 0.06), chest, coll)
        _ball(f"shoulder ball {side}", 0.040, (0, 0, 0), wood, sh)
        _limb(f"upper arm {side}", UPPER_ARM - 0.05, 0.033, 0.025, wood, sh).location.z -= 0.025
        el = _joint(f"elbow {side}", (0, 0, -UPPER_ARM), sh, coll)
        _ball(f"elbow ball {side}", 0.027, (0, 0, 0), wood, el)
        _limb(f"forearm {side}", FOREARM - 0.04, 0.025, 0.019, wood, el).location.z -= 0.02
        wr = _joint(f"wrist {side}", (0, 0, -FOREARM), el, coll)
        _ball(f"wrist ball {side}", 0.017, (0, 0, 0), wood, wr)
        _egg(f"hand {side}", (0.019, 0.034, 0.060), (0, 0, -0.055), wood, wr)
        R[f"shoulder {side}"], R[f"elbow {side}"], R[f"wrist {side}"] = sh, el, wr

    for o in set(bpy.data.objects) - before:
        if o.name not in coll.objects:
            for c in o.users_collection:
                c.objects.unlink(o)
            coll.objects.link(o)
    return R


# ---- the walk ------------------------------------------------------------------------
def _bump(p, centre, width):
    d = (p - centre + 0.5) % 1.0 - 0.5
    return math.exp(-0.5 * (d / width) ** 2)


def leg_angles(p):
    """Hip flexion, knee flexion and ankle dorsiflexion in degrees at stride phase p
    (0 = this foot's heel strike). Shapes follow the textbook gait curves."""
    hip = 8.0 + 22.0 * math.cos(2 * math.pi * p) + 4.0 * _bump(p, 0.85, 0.08)
    knee = 4.0 + 14.0 * _bump(p, 0.15, 0.07) + 58.0 * _bump(p, 0.73, 0.11)
    ankle = 2.0 + 9.0 * _bump(p, 0.42, 0.10) - 17.0 * _bump(p, 0.62, 0.05) + 2.0 * _bump(p, 0.85, 0.08)
    return hip, knee, ankle


def _sole_drop(hip, knee, ankle):
    """How far below the hip joint the lowest point of the foot is, for these angles."""
    h, k, a = (math.radians(v) for v in (hip, knee, ankle))
    shin_dir = h - k                                # angle of the shin from straight down, forward positive
    ankle_x = THIGH * math.sin(h) + SHIN * math.sin(shin_dir)
    ankle_z = THIGH * math.cos(h) + SHIN * math.cos(shin_dir)
    foot = shin_dir + a                              # the foot's tilt: 0 = level
    heel = ankle_z + ANKLE_H * math.cos(foot) + 0.06 * math.sin(foot)
    toe = ankle_z + ANKLE_H * math.cos(foot) - (FOOT * 0.78) * math.sin(foot)
    return max(heel, toe)


def pose(R, frame):
    p = (frame % CYCLE) / CYCLE
    drops = []
    for side, phase in (("n", p), ("f", (p + 0.5) % 1.0)):
        hip, knee, ankle = leg_angles(phase)
        R[f"hip {side}"].rotation_euler = (0, math.radians(-hip), 0)
        R[f"knee {side}"].rotation_euler = (0, math.radians(knee), 0)
        R[f"ankle {side}"].rotation_euler = (0, math.radians(-ankle), 0)
        drops.append(_sole_drop(hip, knee, ankle))
    R["pelvis"].location.z = max(drops)              # the lower foot is on the floor
    sway = math.sin(2 * math.pi * p)
    R["pelvis"].rotation_euler = (math.radians(1.5 * sway), 0, math.radians(3.0 * sway))
    R["spine"].rotation_euler = (math.radians(-1.5 * sway), math.radians(-4.0), math.radians(-4.0 * sway))   # leans a little into the walk
    R["head"].rotation_euler = (0, math.radians(4.0), 0)
    for side in ("n", "f"):
        yaw = 4.0 if side == "n" else -4.0               # hands in under the laptop's sides
        R[f"shoulder {side}"].rotation_euler = (0, math.radians(SHOULDER_DEG + 1.5 * sway), math.radians(yaw))
        R[f"elbow {side}"].rotation_euler = (0, math.radians(ELBOW_DEG), 0)
        R[f"wrist {side}"].rotation_euler = (0, math.radians(-90 - SHOULDER_DEG - ELBOW_DEG), 0)   # palms up, hands level


def hand_top(R):
    """Where the top of the near hand is, in the figure root's space, for placing what it carries."""
    bpy.context.view_layer.update()
    w = R["wrist n"].matrix_world
    inv = R["root"].matrix_world.inverted()
    return inv @ (w @ Vector((0, 0, 0)))


# ---- the laptop it carries --------------------------------------------------------------
# A 16-inch laptop, in metres: 35.6 cm wide, 24.8 cm deep, 1.68 cm thick shut. It is carried
# with its hinge towards the body, so from the side we see a 25 cm side with the ports on it.
LAP_D, LAP_W = 0.248, 0.356
BASE_T, LID_T, FEET = 0.0112, 0.0052, 0.0018


def _slab(name, x0, x1, y0, y1, z0, z1, mat, parent, bevel):
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 0, 0))
    o = bpy.context.object
    o.name = name
    o.scale = (x1 - x0, y1 - y0, z1 - z0)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    o.location = ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
    if bevel:
        m = o.modifiers.new("round", "BEVEL")
        m.width, m.segments, m.limit_method = bevel, 5, "ANGLE"
        bpy.ops.object.shade_smooth()
    o.data.materials.append(mat)
    o.parent = parent
    return o


# The keyboard of a 16-inch laptop, row by row, in key widths (1 = one 19 mm key pitch), back row first.
# Each row: (height in pitches, [widths]). "LUDR" is the inverted-T arrow cluster in one key's width each.
PITCH = 0.0191
ROWS = [
    (0.6, [1.5] + [1] * 12 + [1.5]),                     # esc, F1-F12, Touch ID
    (1.0, [1] * 13 + [2]),                               # ` 1 2 … = delete
    (1.0, [1.5] + [1] * 12 + [1.5]),                     # tab Q … ] \
    (1.0, [1.75] + [1] * 11 + [2.25]),                   # caps A … ' return
    (1.0, [2.25] + [1] * 10 + [2.75]),                   # shift Z … / shift
    (1.0, [1, 1, 1, 1.25, 5.5, 1.25, 1, "L", "UD", "R"]),  # fn control option command space command option arrows
]
KEYS_X0 = 0.040                                          # the back edge of the function row, from the hinge


def _keyboard(carrier, top, mat):
    """The keyboard: a shallow dark well with every key as its own rounded cap, and a speaker grille
    either side, as on the real thing. One mesh, so a laptop costs one object for all its keys."""
    import bmesh
    from mathutils import Matrix
    bm = bmesh.new()
    gap, rise = 0.0028, 0.0007
    total = 15 * PITCH

    def cap(cx, cy, dx, dy):
        m = Matrix.Translation((cx, cy, top + rise / 2 - 0.0002)) @ Matrix.Diagonal((max(0.002, dx), max(0.002, dy), rise + 0.0004, 1))
        bmesh.ops.create_cube(bm, size=1, matrix=m)

    x = KEYS_X0
    for height, widths in ROWS:
        depth = height * PITCH
        y = -total / 2
        for w in widths:
            if w in ("L", "R"):                         # half-height arrows sit at the front of the row
                cap(x + depth * 0.75, y + PITCH / 2, depth / 2 - gap, PITCH - gap)
                y += PITCH
            elif w == "UD":
                cap(x + depth * 0.25, y + PITCH / 2, depth / 2 - gap, PITCH - gap)
                cap(x + depth * 0.75, y + PITCH / 2, depth / 2 - gap, PITCH - gap)
                y += PITCH
            else:
                cap(x + depth / 2, y + w * PITCH / 2, depth - gap, w * PITCH - gap)
                y += w * PITCH
        x += depth
    mesh = bpy.data.meshes.new("keys")
    bm.to_mesh(mesh)
    bm.free()
    keys = bpy.data.objects.new("keys", mesh)
    keys.parent = carrier
    bpy.context.collection.objects.link(keys)
    bev = keys.modifiers.new("round", "BEVEL")
    bev.width, bev.segments, bev.limit_method = 0.0009, 2, "ANGLE"
    keys.data.materials.append(mat)
    # The well the keys sit in, and the speaker grilles beside it.
    _slab("key well", KEYS_X0 - 0.002, x + 0.002, -total / 2 - 0.002, total / 2 + 0.002, top - 0.0004, top + 0.0001, mat, carrier, 0)
    for side in (-1, 1):
        y0 = side * (total / 2 + 0.008)
        y1 = side * (total / 2 + 0.024)
        _slab("speaker grille", KEYS_X0, x, min(y0, y1), max(y0, y1), top - 0.0002, top + 0.0001, mat, carrier, 0)
    return keys


def build_laptop(carrier, coll, shell, dark):
    """Builds the laptop on `carrier` (x = 0 at the hinge end, z = 0 under its feet, y = 0 its middle).
    Returns the lid's hinge: turn it about y (negative = open) to open the lid."""
    before = set(bpy.data.objects)
    w = LAP_W / 2
    zb = FEET
    _slab("laptop base", 0, LAP_D, -w, w, zb, zb + BASE_T, shell, carrier, 0.0035)
    _keyboard(carrier, zb + BASE_T, dark)
    _slab("trackpad", 0.170, 0.238, -0.085, 0.085, zb + BASE_T - 0.0003, zb + BASE_T + 0.0001, dark, carrier, 0)
    # Ports on the near side (-y): MagSafe, two USB-C, headphones.
    for x0, x1 in ((0.025, 0.045), (0.058, 0.068), (0.075, 0.085)):
        _slab("port", x0, x1, -w - 0.0006, -w + 0.0008, zb + 0.0035, zb + 0.0065, dark, carrier, 0.0008)
    bpy.ops.mesh.primitive_cylinder_add(radius=0.0018, depth=0.0016, location=(0.097, -w, zb + 0.0055), rotation=(math.radians(90), 0, 0))
    jack = bpy.context.object
    jack.data.materials.append(dark)
    jack.parent = carrier
    for x in (0.018, LAP_D - 0.018):
        for y in (-w + 0.03, w - 0.03):
            bpy.ops.mesh.primitive_cylinder_add(radius=0.006, depth=FEET, location=(x, y, FEET / 2))
            foot = bpy.context.object
            foot.data.materials.append(dark)
            foot.parent = carrier
    hinge = bpy.data.objects.new("laptop hinge", None)
    hinge.parent = carrier
    hinge.location = (0.0, 0.0, zb + BASE_T)
    coll.objects.link(hinge)
    _slab("laptop lid", 0, LAP_D, -w, w, 0.0002, LID_T, shell, hinge, 0.0025)
    _slab("screen", 0.006, LAP_D - 0.006, -w + 0.006, w - 0.006, -0.0001, 0.0003, dark, hinge, 0)
    for o in set(bpy.data.objects) - before:
        if o.name not in coll.objects:
            for c in o.users_collection:
                c.objects.unlink(o)
            coll.objects.link(o)
    return hinge
