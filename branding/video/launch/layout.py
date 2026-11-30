"""Where everything sits in the launch video's set. Shared by art/make_art.py (which
draws the patent sheet) and scene.py (which builds the set in Blender).

World units are metres: x to the right, z up, y away from the camera. The sheet hangs
on the wall behind a desk; cut-out figures stand a little in front of it.
"""
DESK_Z = 0.75

# The patent sheet on the wall.
PLATE_X0, PLATE_X1 = -1.15, 1.15
PLATE_Z0, PLATE_Z1 = 0.73, 1.93
PLATE_PX_PER_M = 1050            # CSS pixels; rendered at 2x

# FIG. 2: the engraved laptop (art pixels, see ../../icon/art/upright.json "fine").
K = 0.00042                      # metres per laptop-art pixel
ART_FLOOR = 1148.0
X_REF = -0.22                    # world x of art x = 120


def lx(ax):
    return X_REF + (ax - 120.0) * K


def lz(ay):
    return DESK_Z + (ART_FLOOR - ay) * K


# In the art the base body runs from x = 121 to 1155 with its top at y = 1082, and the lid (x = 98..121)
# stands behind its back edge with its foot hanging down to y = 1118, as on a real laptop. The hinge axis
# is placed inside the base so that one rigid turn takes the lid from there to lying on the base, flush
# with it at the back and at the front. For that the lid must be as long as the base: 1034 px, so its
# plain middle is lengthened by 8 px and its tip stands at y = 84 (see art/make_art.py).
HINGE_AX, HINGE_AY = 139.0, 1100.0
PIVOT_X, PIVOT_Z = lx(HINGE_AX), lz(HINGE_AY)
LID_TIP_AY, LID_FOOT_AY = 84.0, 1118.0
LID_LEN = (HINGE_AY - LID_TIP_AY) * K                       # hinge axis to tip
LID_X0, LID_T = (98.0 - HINGE_AX) * K, 23.0 * K             # the lid's outer face relative to the axis, and its thickness
LID_CARD = ((88.0 - HINGE_AX) * K, (128.0 - HINGE_AX) * K,  # the lid cut-out relative to the axis: x0, x1,
            (HINGE_AY - 1124.0) * K, (HINGE_AY - 76.0) * K)  # z0, z1 (lid.png is 40 x 1048)
OPEN_DEG = 100.0
BASE_TOP_Z = lz(1082.0)
LID_TOP_CLOSED = lz(1059.0)      # where the crab's feet go when it walks over the shut lid
BASE_X1 = lx(1155.0)


def lid_point(h, deg=None):
    """A point on the centre line of the lid, h metres above the hinge axis, when it is open at `deg`."""
    import math
    lean = math.radians((OPEN_DEG if deg is None else deg) - 90.0)
    x = LID_X0 + LID_T / 2
    return PIVOT_X + x * math.cos(lean) - h * math.sin(lean), PIVOT_Z + x * math.sin(lean) + h * math.cos(lean)


# FIG. 1: the prior art.
MAN_X, MAN_H = -0.72, 0.62
MAN_PX = dict(w=1024, h=1536, body_x=400, head_y=85, feet_y=1440)   # in ../../gen/r7/mannequin.png

# FIG. 3: the sandbox.
CLOUD_X, CLOUD_Z, CLOUD_W = 0.74, 1.02, 0.56      # shelf centre x, shelf height, width of the whole cloud
CLOUD_PX = dict(w=1536, h=1024, x0=20, x1=1525, shelf_x=795, shelf_y=378)                         # in ../../gen/r7/cloud.png
RAMP = ((0.26, DESK_Z + 0.004), (0.47, 0.90))     # the dashed route up to it

# Detail A: the menu bar mark.
DETAIL_X, DETAIL_Z, DETAIL_R = 0.20, 1.17, 0.075

# Captions (centre x, centre z).
CAP_W = 0.76
CAPS = {1: (MAN_X - 0.02, 1.445), 2: (0.0, 1.308), 3: (CLOUD_X, 1.250), 4: (0.0, 1.308)}

# Title block, centred on x = 0: the end card.
TITLE_Z, TAGLINE_Z, FOR_Z, SEAL_Z, SEAL_SIZE = 1.648, 1.585, 1.520, 1.810, 0.070   # the icon sits well clear of the title

CRAB_W = 0.130                   # across the arms
CRAB_U = CRAB_W / 16.0           # one of its pixels
CRAB_H = 10 * CRAB_U

# ---- 30-second cut: FIG. 2 as a 3D laptop standing out from the sheet -----------------------
# figure.build_laptop() at FIG2_S times human size, its hinge end at FIG2_X, its back face just in
# front of the sheet. Its near side (the one the camera sees side-on) is the plane Y_NEAR.
FIG2_S = 1.5
LAP_D, LAP_W = 0.248, 0.356                          # keep in step with figure.LAP_D / LAP_W
LAP_FEET, LAP_BASE_T, LAP_LID_T = 0.0018, 0.0112, 0.0052
FIG2_X = -0.22                                       # the hinge end of the base
FIG2_Y = 0.018 - FIG2_S * LAP_W / 2                  # the laptop's middle, in depth
Y_NEAR = FIG2_Y - FIG2_S * LAP_W / 2                 # its near side
Y_ANN = Y_NEAR - 0.004                               # the drawn markings for FIG. 2, just in front of it
HINGE = (FIG2_X, DESK_Z + FIG2_S * (LAP_FEET + LAP_BASE_T))          # the lid's hinge axis (x, z)
LID2_LEN, LID2_T = FIG2_S * LAP_D, FIG2_S * LAP_LID_T
BASE2_TOP = HINGE[1]
LID2_TOP_CLOSED = BASE2_TOP + LID2_T
BASE2_X1 = FIG2_X + FIG2_S * LAP_D
# The markings card (art/ann.png) covers this window of the Y_ANN plane.
ANN_X0, ANN_X1, ANN_Z0, ANN_Z1 = -0.70, 0.45, 0.74, 1.30
ANN_PX_PER_M = 1400
# Detail A, the menu bar strip and the popover, in the Y_ANN plane.
DETAIL2 = (0.30, 1.08)
POP_C, POP_W = (0.43, 0.975), 0.26
BAR_X0, BAR_W, BAR_Z = 0.300, 0.30, 1.142
