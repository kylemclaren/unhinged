#!/usr/bin/env python3
"""Draws the flat artwork for the launch video storyboard and renders it to PNG.

  plate.png        the wide patent sheet on the wall (opaque paper): title block,
                   the lid's arc, the dashed route to the sandbox, leaders, numerals
  crab.png         the Claude Code mascot, its pixel shape kept exactly, engraved in orange
  detail-home.png  Detail A: the menu bar mark     detail-away.png  the same, with its dot
  cap1..4.png      figure captions (ink only)
  sheet-done.png   a finished sheet of work
  mannequin.png    FIG. 1, cut out from ../../gen/r7/mannequin.png
  cloud.png        FIG. 3, cut out from ../../gen/r7/cloud.png

  lid.png, base.png  the laptop's two moving pieces, recut from lid-src.png and base-src.png

lid-src.png, base-src.png and sheet.png are copied from ../../test02/art.
Rendered by headless Chrome, so Baskerville comes from this Mac.  Run: python3 make_art.py
"""
import math
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import layout as L  # noqa: E402

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
GEN = os.path.join(HERE, "..", "..", "..", "gen", "r7")
INK = "#2E2016"
IVORY = "#F2E4C7"
ORANGE_LIGHT = "#F2C4A8"         # what shows between its engraved lines
ORANGE = "#D77757"               # the mascot's body colour as shipped in the CLI (community-extracted)
SERIF = "Baskerville, 'Hoefler Text', Georgia, serif"
GLYPH = ["M4.25 4.25v12.5a3 3 0 0 0 3 3h12.5", "M4.25 10.356h.394a9 9 0 0 1 9 9v.394"]   # ProIcons "angle", MIT


def f(n):
    return f"{n:.2f}".rstrip("0").rstrip(".")


def render(name, svg, w, h, transparent=True, scale=2):
    with tempfile.TemporaryDirectory() as tmp:
        html = os.path.join(tmp, "a.html")
        bg = "transparent" if transparent else IVORY
        open(html, "w").write(f'<!doctype html><meta charset="utf-8"><style>html,body{{margin:0;background:{bg}}}svg{{display:block}}</style>{svg}')
        cmd = [CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", f"--force-device-scale-factor={scale}",
               f"--user-data-dir={tmp}/profile", f"--window-size={w},{h}", f"--screenshot={os.path.join(HERE, name)}"]
        if transparent:
            cmd.append("--default-background-color=00000000")
        subprocess.run(cmd + ["file://" + html], check=True, capture_output=True)
    print("wrote", name)


# ---- the plate ---------------------------------------------------------------------
S = L.PLATE_PX_PER_M


def P(x, z):
    return (x - L.PLATE_X0) * S, (L.PLATE_Z1 - z) * S


def pt(x, z):
    px, py = P(x, z)
    return f"{f(px)} {f(py)}"


def text(x, z, s, size_m, style="italic", weight="400", spacing=0, anchor="middle"):
    px, py = P(x, z)
    return (f'<text x="{f(px)}" y="{f(py)}" text-anchor="{anchor}" font-family="{SERIF}" font-style="{style}" '
            f'font-weight="{weight}" font-size="{f(size_m * S)}" letter-spacing="{spacing}" fill="{INK}">{s}</text>')


def leader(x0, z0, x1, z1, bend=0.02):
    """A patent leader: a gently curved hairline from a numeral to the part."""
    mx, mz = (x0 + x1) / 2 + bend, (z0 + z1) / 2 + bend
    return f'<path d="M{pt(x0, z0)}Q{pt(mx, mz)} {pt(x1, z1)}" fill="none" stroke="{INK}" stroke-width="1.3"/>'


def arrow_head(x, z, dx, dz, size=0.022):
    """A filled head at (x, z) pointing along (dx, dz), in world metres."""
    n = math.hypot(dx, dz)
    dx, dz = dx / n, dz / n
    nx, nz = -dz, dx
    back = (x - dx * size, z - dz * size)
    notch = (x - dx * size * 0.72, z - dz * size * 0.72)
    hw = size * 0.4
    return (f'<path d="M{pt(x, z)}L{pt(back[0] + nx * hw, back[1] + nz * hw)}L{pt(*notch)}'
            f'L{pt(back[0] - nx * hw, back[1] - nz * hw)}Z" fill="{INK}"/>')


def plate():
    w, h = (L.PLATE_X1 - L.PLATE_X0) * S, (L.PLATE_Z1 - L.PLATE_Z0) * S
    out = []
    # Title block: the end card.
    # (The app icon above the title is its own card in the scene, art/logo.png, sharp enough to fill the frame.)
    out.append(text(0, L.TITLE_Z, "Unhinged", 0.135, weight="600", spacing=-1))
    out.append(text(0, L.TAGLINE_Z, "A method for leaving work running.", 0.039))
    for dz, sw in ((0.030, 2.4), (0.0225, 1)):
        out.append(f'<path d="M{pt(-0.25, L.TAGLINE_Z - dz)}L{pt(0.25, L.TAGLINE_Z - dz)}" stroke="{INK}" stroke-width="{sw}"/>')

    # The route to the sandbox: a dashed ramp.
    (rx0, rz0), (rx1, rz1) = L.RAMP
    out.append(f'<path d="M{pt(rx0, rz0)}L{pt(rx1, rz1)}" fill="none" stroke="{INK}" stroke-width="3" stroke-dasharray="13 10" stroke-linecap="round"/>')
    out.append(arrow_head(rx1 + (rx1 - rx0) * 0.06, rz1 + (rz1 - rz0) * 0.06, rx1 - rx0, rz1 - rz0, 0.024))

    # Reference numerals, as on a patent sheet.
    for label, (nx, nz), (tx_, tz_), bend in (
        ("14", (L.CLOUD_X + 0.230, L.CLOUD_Z + 0.150), (L.CLOUD_X + 0.170, L.CLOUD_Z + 0.050), 0.012),
        ("16", (rx0 + 0.075, rz0 + 0.185), (rx0 + 0.120, rz0 + 0.090), 0.010),
        ("2", (L.MAN_X - 0.260, L.DESK_Z + 0.520), (L.MAN_X - 0.130, L.DESK_Z + 0.470), 0.012),
    ):
        out.append(leader(nx, nz, tx_, tz_, bend))
        anchor = "end" if nx < tx_ else "start"
        out.append(text(nx + (-0.006 if anchor == "end" else 0.006), nz - 0.006, label, 0.024, anchor=anchor))

    return w, h, f"""<svg xmlns="http://www.w3.org/2000/svg" width="{f(w)}" height="{f(h)}" viewBox="0 0 {f(w)} {f(h)}">
  <defs>
    <filter id="grain" x="0" y="0" width="100%" height="100%">
      <feTurbulence type="fractalNoise" baseFrequency="0.8" numOctaves="3" seed="5"/>
      <feColorMatrix type="matrix" values="0 0 0 0 0.25  0 0 0 0 0.18  0 0 0 0 0.12  0 0 0 0.55 0"/>
    </filter>
    <filter id="blotch" x="0" y="0" width="100%" height="100%">
      <feTurbulence type="fractalNoise" baseFrequency="0.004" numOctaves="2" seed="9"/>
      <feColorMatrix type="matrix" values="0 0 0 0 0.45  0 0 0 0 0.32  0 0 0 0 0.16  0 0 0 0.5 -0.12"/>
    </filter>
  </defs>
  <rect width="{f(w)}" height="{f(h)}" fill="{IVORY}"/>
  <rect width="{f(w)}" height="{f(h)}" filter="url(#blotch)" opacity="0.5"/>
  <rect width="{f(w)}" height="{f(h)}" filter="url(#grain)" opacity="0.22"/>
  <rect x="34" y="34" width="{f(w - 68)}" height="{f(h - 68)}" fill="none" stroke="{INK}" stroke-width="3"/>
  <rect x="45" y="45" width="{f(w - 90)}" height="{f(h - 90)}" fill="none" stroke="{INK}" stroke-width="1"/>
  {"".join(out)}
</svg>"""


# ---- FIG. 2's markings, drawn on a clear card in front of the 3D laptop ----------------------
def annotations():
    """The lid's earlier positions, the arc its tip travels, Detail A's leader, and numerals 10 and 12,
    drawn in the Y_ANN plane so they line up with the 3D laptop's near side (see layout.py)."""
    SC = L.ANN_PX_PER_M
    w, h = (L.ANN_X1 - L.ANN_X0) * SC, (L.ANN_Z1 - L.ANN_Z0) * SC

    def Q(x, z):
        return f"{f((x - L.ANN_X0) * SC)} {f((L.ANN_Z1 - z) * SC)}"

    def ann_text(x, z, s_, size, anchor="middle"):
        return (f'<text x="{f((x - L.ANN_X0) * SC)}" y="{f((L.ANN_Z1 - z) * SC)}" text-anchor="{anchor}" font-family="{SERIF}" '
                f'font-style="italic" font-size="{f(size * SC)}" fill="{INK}">{s_}</text>')

    hx, hz = L.HINGE
    out = []

    def lid_at(deg, a, b):
        """A point on the lid's side when it is open `deg` degrees: `a` along it from the hinge, `b` off its inner face."""
        t = math.radians(deg)
        return hx + a * math.cos(t) - b * math.sin(t), hz + a * math.sin(t) + b * math.cos(t)

    for deg in (78.0, 52.0, 27.0):
        corners = [lid_at(deg, a, b) for a, b in ((0, 0), (L.LID2_LEN, 0), (L.LID2_LEN, L.LID2_T), (0, L.LID2_T))]
        out.append(f'<path d="M{"L".join(Q(*c) for c in corners)}Z" fill="none" stroke="{INK}" stroke-width="2" stroke-dasharray="9 7" stroke-linejoin="round"/>')
    r = L.LID2_LEN + 0.035
    a0, a1 = math.radians(L.OPEN_DEG - 6), math.radians(15)
    head = 0.024
    ex, ez = hx + r * math.cos(a1), hz + r * math.sin(a1)
    tx, tz = math.sin(a1), -math.cos(a1)
    out.append(f'<path d="M{Q(hx + r * math.cos(a0), hz + r * math.sin(a0))}A{f(r * SC)} {f(r * SC)} 0 0 1 {Q(ex - tx * head * 0.3, ez - tz * head * 0.3)}" '
               f'fill="none" stroke="{INK}" stroke-width="4.5" stroke-linecap="round"/>')
    n = math.hypot(tx, tz)
    dx_, dz_ = tx / n, tz / n
    px_, pz_ = -dz_, dx_
    tipx, tipz = ex + tx * head * 0.5, ez + tz * head * 0.5
    bx, bz = tipx - dx_ * head, tipz - dz_ * head
    nx_, nz_ = tipx - dx_ * head * 0.72, tipz - dz_ * head * 0.72
    hw = head * 0.4
    out.append(f'<path d="M{Q(tipx, tipz)}L{Q(bx + px_ * hw, bz + pz_ * hw)}L{Q(nx_, nz_)}L{Q(bx - px_ * hw, bz - pz_ * hw)}Z" fill="{INK}"/>')
    # Detail A: a lettered circle on the open lid, and a leader to the detail.
    ax, az = lid_at(L.OPEN_DEG, 0.27, L.LID2_T + 0.004)
    dx, dz = L.DETAIL2
    out.append(f'<path d="M{Q(ax, az)}L{Q(dx - L.DETAIL_R, dz)}" stroke="{INK}" stroke-width="1.6"/>')
    out.append(f'<circle cx="{f((ax - L.ANN_X0) * SC)}" cy="{f((L.ANN_Z1 - az) * SC)}" r="14" fill="{IVORY}" stroke="{INK}" stroke-width="1.8"/>')
    out.append(ann_text(ax, az - 0.006, "A", 0.016))
    # Reference numerals.
    for label, (lx_, lz_), (tx_, tz_) in (("10", lid_at(L.OPEN_DEG, 0.36, 0.0), lid_at(L.OPEN_DEG, 0.33, L.LID2_T)),
                                         ("12", (L.BASE2_X1 + 0.045, L.DESK_Z + 0.10), (L.BASE2_X1 - 0.02, L.BASE2_TOP - 0.006))):
        lx_ += -0.07 if label == "10" else 0.0
        out.append(f'<path d="M{Q(lx_, lz_)}Q{Q((lx_ + tx_) / 2 + 0.012, (lz_ + tz_) / 2 + 0.012)} {Q(tx_, tz_)}" fill="none" stroke="{INK}" stroke-width="1.6"/>')
        out.append(ann_text(lx_ + (-0.006 if label == "10" else 0.004), lz_ - 0.005, label, 0.024, "end" if label == "10" else "start"))
    return w, h, f'''<svg xmlns="http://www.w3.org/2000/svg" width="{f(w)}" height="{f(h)}" viewBox="0 0 {f(w)} {f(h)}">{"".join(out)}</svg>'''


# ---- the crab -----------------------------------------------------------------------
# Its shape on an 18 x 10 grid: each terminal quadrant-pixel is one unit wide and two tall.
CRAB_OUTLINE = [(3, 0), (15, 0), (15, 4), (17, 4), (17, 6), (15, 6), (15, 8), (14, 8), (14, 10), (13, 10), (13, 8), (12, 8),
                (12, 10), (11, 10), (11, 8), (7, 8), (7, 10), (6, 10), (6, 8), (5, 8), (5, 10), (4, 10), (4, 8), (3, 8),
                (3, 6), (1, 6), (1, 4), (3, 4)]
CRAB_EYES = [(5, 2), (12, 2)]    # each one unit wide, two tall


def crab():
    u = 50.0                     # CSS pixels per grid unit
    pad = 0.5
    w, h = (18 + 2 * pad) * u, (10 + 2 * pad) * u
    shape = "M" + "L".join(f"{f((x + pad) * u)} {f((y + pad) * u)}" for x, y in CRAB_OUTLINE) + "Z"

    def coverage(x, y):          # how much ink: lit from the upper left, darkest underneath
        t = 0.30 * (x / 18) + 0.70 * (y / 10)
        c = 0.70 + 0.27 * max(0.0, min(1.0, (t - 0.10) / 0.75))
        if y > 7.6:
            c = 0.96
        return c

    ang = math.radians(-34)
    dx, dy = math.cos(ang), math.sin(ang)
    nx, ny = -dy, dx
    sp = 0.40
    lines = []
    k = -40
    while k < 60:
        off = k * sp
        left, right = [], []
        t = -24.0
        while t <= 24.0:
            x, y = 9 + dx * t + nx * off, 5 + dy * t + ny * off
            hw = sp / 2 * coverage(x, y)
            left.append(f"{f((x + nx * hw + pad) * u)} {f((y + ny * hw + pad) * u)}")
            right.append(f"{f((x - nx * hw + pad) * u)} {f((y - ny * hw + pad) * u)}")
            t += 0.5
        lines.append("M" + "L".join(left) + "L" + "L".join(reversed(right)) + "Z")
        k += 1
    eyes = "".join(f'<rect x="{f((x + pad) * u)}" y="{f((y + pad) * u)}" width="{f(u)}" height="{f(2 * u)}" fill="{INK}"/>' for x, y in CRAB_EYES)
    return w, h, f"""<svg xmlns="http://www.w3.org/2000/svg" width="{f(w)}" height="{f(h)}" viewBox="0 0 {f(w)} {f(h)}">
  <defs><clipPath id="body"><path d="{shape}"/></clipPath></defs>
  <path d="{shape}" fill="{ORANGE_LIGHT}"/>
  <g clip-path="url(#body)" fill="{ORANGE}"><path d="{"".join(lines)}"/></g>
  {eyes}
  <path d="{shape}" fill="none" stroke="{ORANGE}" stroke-width="{f(u * 0.22)}" stroke-linejoin="miter"/>
</svg>"""


# ---- Detail A -----------------------------------------------------------------------
def detail(away):
    w = h = 400
    dot = ""                     # the away state is shown by a spinner card in the scene (spinner.png)
    k = 6.6
    return w, h, f"""<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">
  <defs><clipPath id="c"><circle cx="200" cy="200" r="186"/></clipPath></defs>
  <circle cx="200" cy="200" r="192" fill="{IVORY}" stroke="{INK}" stroke-width="6"/>
  <circle cx="200" cy="200" r="180" fill="none" stroke="{INK}" stroke-width="1.5"/>
  <g clip-path="url(#c)">
    <path d="M0 286H400" stroke="{INK}" stroke-width="4"/>
    <path d="M0 296H400" stroke="{INK}" stroke-width="1.2"/>
    <text x="200" y="345" text-anchor="middle" font-family="{SERIF}" font-style="italic" font-size="30" letter-spacing="6" fill="{INK}">DETAIL A</text>
    <g transform="translate({f(200 - 12 * k)} {f(186 - 12 * k)}) scale({k})" fill="none" stroke="{INK}" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">
      {"".join(f'<path d="{d}"/>' for d in GLYPH)}{dot}
    </g>
  </g>
</svg>"""


def spinner():
    """An activity spinner: eight spokes, fading round. The scene turns it in 45-degree steps."""
    w = h = 200
    spokes = []
    for i in range(8):
        a = math.radians(-90 + i * 45)
        op = 1.0 - i * 0.11
        x0, y0 = 100 + 44 * math.cos(a), 100 + 44 * math.sin(a)
        x1, y1 = 100 + 88 * math.cos(a), 100 + 88 * math.sin(a)
        spokes.append(f'<path d="M{f(x0)} {f(y0)}L{f(x1)} {f(y1)}" stroke="{INK}" stroke-width="22" stroke-linecap="round" opacity="{op:.2f}"/>')
    return w, h, f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">{"".join(spokes)}</svg>'


def caption(head, sub):
    w, h = 1100, 150
    return w, h, (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">'
                  f'<text x="{w / 2}" y="58" text-anchor="middle" font-family="{SERIF}" font-style="italic" font-weight="600" font-size="50" fill="{INK}" letter-spacing="6">{head}</text>'
                  f'<text x="{w / 2}" y="122" text-anchor="middle" font-family="{SERIF}" font-style="italic" font-weight="600" font-size="46" fill="{INK}">{sub}</text></svg>')


def sheet_done():
    w, h = 300, 390
    hatch = "".join(f'<path d="M{x} 366l-16 14" stroke="{INK}" stroke-width="3" stroke-linecap="round"/>' for x in range(64, 280, 13))
    return w, h, f"""<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">
  <path d="M22 18H232L278 64V352H22Z" fill="{IVORY}" stroke="{INK}" stroke-width="8" stroke-linejoin="round"/>
  <path d="M232 18V64H278" fill="none" stroke="{INK}" stroke-width="6" stroke-linejoin="round"/>
  <path d="M82 200l48 52 92-124" fill="none" stroke="{INK}" stroke-width="20" stroke-linecap="round" stroke-linejoin="round"/>{hatch}
</svg>"""


def laptop_parts():
    """Cut the laptop into the two pieces that move.

    lid-src.png (40 x 1000, art x 88..128, y 84..1084) is the lid above the base. base-src.png (1100 x 90,
    art x 84..1184, y 1074..1164) is the base, with the lid's foot still attached behind its back edge.
    lid.png gets the foot, and 8 px more in its plain middle so that it is as long as the base.
    base.png loses the foot, so that its back is clean when the lid lies on it."""
    lid_src, base_src = os.path.join(HERE, "lid-src.png"), os.path.join(HERE, "base-src.png")
    end, keep, foot = 100, 990, 50                 # rows: untouched tip, rows of lid-src used, rows of the foot
    middle = (keep - end) + 8
    subprocess.run(["magick", "(", lid_src, "-crop", f"40x{end}+0+0", "+repage", ")",
                    "(", lid_src, "-crop", f"40x{keep - end}+0+{end}", "+repage", "-resize", f"40x{middle}!", ")",
                    "(", base_src, "-crop", f"40x{foot}+4+0", "+repage",
                    "(", "+clone", "-alpha", "extract", "-fill", "black", "-draw", f"rectangle 33,0 39,{foot}", ")",
                    "-alpha", "off", "-compose", "CopyOpacity", "-composite", ")",
                    "-background", "none", "-append", os.path.join(HERE, "lid.png")], check=True)
    subprocess.run(["magick", base_src, "(", "+clone", "-alpha", "extract", "-fill", "black",
                    "-draw", "rectangle 0,0 38,7", "-draw", "rectangle 0,8 35,62", ")",
                    "-alpha", "off", "-compose", "CopyOpacity", "-composite", os.path.join(HERE, "base.png")], check=True)
    subprocess.run(["magick", os.path.join(HERE, "base.png"), "-crop", "1100x74+0+0", "+repage", os.path.join(HERE, "base-carry.png")], check=True)
    print("wrote lid.png", end + middle + foot, "px tall, base.png and base-carry.png (no ground shadow)")


def cutout(src, dst, level):
    """Generated black-on-white art -> an ink-on-ivory paper cut-out: everything outside the outline goes clear."""
    a, b = os.path.join(GEN, src), os.path.join(HERE, dst)
    with tempfile.TemporaryDirectory() as tmp:
        gray, mask = os.path.join(tmp, "g.png"), os.path.join(tmp, "m.png")
        subprocess.run(["magick", a, "-colorspace", "Gray", "-level", level, gray], check=True)
        w, h = (int(v) for v in subprocess.run(["magick", "identify", "-format", "%w %h", gray], check=True, capture_output=True, text=True).stdout.split())
        fills = sum((["-draw", f"color {x},{y} floodfill"] for x, y in ((1, 1), (w - 2, 1), (1, h - 2), (w - 2, h - 2), (w // 2, 1), (w // 2, h - 2))), [])
        subprocess.run(["magick", gray, "-colorspace", "sRGB", "-fuzz", "9%", "-fill", "#ff00ff", *fills,
                        "-fill", "white", "+opaque", "#ff00ff", "-fill", "black", "-opaque", "#ff00ff",
                        "-colorspace", "Gray", "-blur", "0x0.7", mask], check=True)
        subprocess.run(["magick", gray, "+level-colors", f"{INK},{IVORY}", mask, "-alpha", "off",
                        "-compose", "CopyOpacity", "-composite", b], check=True)
    print("wrote", dst)


if __name__ == "__main__":
    only = sys.argv[1:]
    def want(n):
        return not only or n in only
    if want("plate"):
        w, h, svg = plate()
        render("plate.png", svg, round(w), round(h), transparent=False)
    if want("crab"):
        w, h, svg = crab()
        render("crab.png", svg, round(w), round(h))
    if want("detail"):
        for name, away in (("detail-home.png", False), ("detail-away.png", True)):
            w, h, svg = detail(away)
            render(name, svg, w, h)
    if want("ann"):
        w, h, svg = annotations()
        render("ann.png", svg, round(w), round(h))
    if want("spinner"):
        w, h, svg = spinner()
        render("spinner.png", svg, w, h)
    if want("caps"):
        for n, (head, sub) in {1: ("FIG. 1 — PRIOR ART", "Lid held ajar, in transit."),
                               2: ("FIG. 2 — LID, CLOSED", "Claude Code, uninterrupted."),
                               3: ("FIG. 3 — A SANDBOX", "Claude Code, at work elsewhere."),
                               4: ("FIG. 4 — LID, REOPENED", "Work, finished. Operator, at lunch.")}.items():
            w, h, svg = caption(head, sub)
            render(f"cap{n}.png", svg, w, h)
    if want("sheet"):
        w, h, svg = sheet_done()
        render("sheet-done.png", svg, w, h, scale=1)
    if want("laptop"):
        laptop_parts()
    if want("cutouts"):
        cutout("mannequin-flat.png", "mannequin.png", "22%,94%")
        # Take out the laptop it was drawn with: everything above its palms, right of its wrist.
        # scene.py puts the real lid and base there instead.
        m = os.path.join(HERE, "mannequin.png")
        subprocess.run(["magick", m, "(", "+clone", "-alpha", "extract", "-fill", "black", "-draw", "rectangle 504,400 930,683", ")",
                        "-alpha", "off", "-compose", "CopyOpacity", "-composite", m], check=True)
        cutout("cloud-flat.png", "cloud.png", "10%,90%")
