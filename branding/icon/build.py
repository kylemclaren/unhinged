#!/usr/bin/env python3
"""Builds the Unhinged "Fig. 1" icon set as SVG.

The laptop is drawn by an image model as strict black-on-white line art
(../gen/r5/*-solo.png), to the proportions of a real laptop, and traced to
vector paths with potrace (art/fine.svg, art/bold.svg). art/measure.py reads
the lid's hinge, angle and length off that art (art/geometry.json), and this
script draws the lid's earlier positions and the arrow from those numbers, so
every dashed lid is exactly the size of the real one and the arrow is a true
arc about the hinge. The tile is vector too; there is no bitmap.

  fig1.svg        full icon, fine engraving       256 px and up
  fig1-bold.svg   full icon, bold engraving       64 to 128 px
  fig1-small.svg  two strokes at the hinge        32 px and below
  glyph.svg       one-colour menu bar template glyph

Run: python3 build.py   (writes the files beside this script)
"""
import json
import math
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))

INK = "#35261B"
PAPER = "#F2E4C7"
PAPER_EDGE = "#D8C39B"
PAPER_LIGHT = "#F8EEDA"

# Where the engraving sits on the 1024 grid (the tile itself is 100..924).
ART_MAX_W, ART_MAX_H = 684.0, 652.0
ART_CX, ART_BOTTOM = 512.0, 846.0

GEOM = json.load(open(os.path.join(HERE, "art", "geometry.json")))
TRACE_SCALE = 3          # the art is upscaled 3x before tracing

TOP_ANGLE = 66.0         # the highest earlier position of the lid, in degrees above the base
GHOSTS = 3               # earlier positions, evenly spaced between the lid and TOP_ANGLE
# Line weights for the overlays, in pixels of the source art.
# "ink" thickens the traced lines a little (in traced units), so a thin laptop still reads.
WEIGHT = {"fine": {"dash": 4.6, "dashes": "15 12", "arrow": 11.0, "head": 60.0, "ink": 1.6},
          "bold": {"dash": 9.5, "dashes": "26 20", "arrow": 17.0, "head": 78.0, "ink": 3.0}}


def f(n):
    return f"{n:.4f}".rstrip("0").rstrip(".")


def overlays(name):
    """The lid's earlier positions and the arrow, in the source art's pixel space.
    Returns the SVG and the extra room they need above and around the art."""
    g, w = GEOM[name], WEIGHT[name]
    qx, qy = g["pivot"]
    phi, L, t = g["angle"], g["lid_length"], g["lid_thickness"]

    def at(deg, along, across=0.0):
        """A point `along` the lid from the pivot at `deg`, `across` toward its outer face."""
        a = math.radians(deg)
        return (qx - along * math.cos(a) + across * math.sin(a),
                qy - along * math.sin(a) - across * math.cos(a))

    pts = []
    out = [f'<g fill="none" stroke="{INK}" stroke-width="{f(w["dash"])}" stroke-linecap="round" '
           f'stroke-linejoin="round" stroke-dasharray="{w["dashes"]}">']
    step = (TOP_ANGLE - phi) / GHOSTS
    for k in range(1, GHOSTS + 1):
        deg = phi + k * step
        # Open at the hinge end, where the positions crowd together.
        start = L * (0.34 - 0.07 * k)
        corners = [at(deg, start, t / 2), at(deg, L, t / 2), at(deg, L, -t / 2), at(deg, start, -t / 2)]
        pts += corners
        out.append('<path d="M' + "L".join(f"{f(x)} {f(y)}" for x, y in corners) + '"/>')
    out.append("</g>")

    # The arrow: a circular arc about the pivot, just outside the lid's tip.
    r = L + t / 2 + w["head"] * 0.75
    a0, a1 = TOP_ANGLE - 2.5, phi + 5.0
    head = w["head"]
    end = math.radians(a1)
    tx, ty = -math.sin(end), math.cos(end)           # direction of travel at the end of the arc
    nx, ny = math.cos(end), math.sin(end)
    ex, ey = at(a1, r)
    tipx, tipy = ex + head * 0.55 * tx, ey + head * 0.55 * ty
    bx, by = tipx - head * tx, tipy - head * ty
    notchx, notchy = tipx - head * 0.72 * tx, tipy - head * 0.72 * ty
    half = head * 0.42
    sx, sy = at(a0, r)
    out.append(f'<path d="M{f(sx)} {f(sy)}A{f(r)} {f(r)} 0 0 0 {f(notchx)} {f(notchy)}" fill="none" '
               f'stroke="{INK}" stroke-width="{f(w["arrow"])}" stroke-linecap="round"/>')
    out.append(f'<path d="M{f(tipx)} {f(tipy)}L{f(bx + half * nx)} {f(by + half * ny)}L{f(notchx)} {f(notchy)}'
               f'L{f(bx - half * nx)} {f(by - half * ny)}Z" fill="{INK}" stroke="{INK}" '
               f'stroke-width="{f(w["arrow"] * 0.3)}" stroke-linejoin="round"/>')
    pts += [(sx, sy), (tipx, tipy), (bx + half * nx, by + half * ny), (bx - half * nx, by - half * ny),
            at((a0 + a1) / 2, r + w["arrow"])]
    pad = w["arrow"]
    box = (min(p[0] for p in pts) - pad, min(p[1] for p in pts) - pad,
           max(p[0] for p in pts) + pad, max(p[1] for p in pts) + pad)
    return "\n      ".join(out), box


def traced(name):
    """The traced laptop with its overlays, scaled and placed, as one <g>."""
    svg = open(os.path.join(HERE, "art", f"{name}.svg")).read()
    paths = "".join(re.findall(r"<path[^>]*/>", svg, flags=re.S))
    paths = re.sub(r"\s*\n\s*", " ", paths)
    g = GEOM[name]
    over, box = overlays(name)
    x0 = min(g["bbox"][0], box[0]); y0 = min(g["bbox"][1], box[1])
    x1 = max(g["bbox"][2], box[2]); y1 = max(g["bbox"][3], box[3])
    s = min(ART_MAX_W / (x1 - x0), ART_MAX_H / (y1 - y0))
    tx = ART_CX - (x0 + x1) / 2 * s
    ty = ART_BOTTOM - y1 * s
    canvas = g["size"] * TRACE_SCALE
    # potrace draws with y up from the bottom of its canvas; flip it back.
    return (f'<g transform="translate({f(tx)} {f(ty)}) scale({f(s)})">\n'
            f'    <g transform="scale({f(1 / TRACE_SCALE)}) translate(0 {canvas}) scale(1 -1)" fill="{INK}" stroke="{INK}" stroke-width="{f(WEIGHT[name]["ink"])}" stroke-linejoin="round">{paths}</g>\n'
            f'    <g>\n      {over}\n    </g>\n  </g>')


def tile():
    return f"""  <defs>
    <filter id="shadow" x="-15%" y="-15%" width="130%" height="140%">
      <feDropShadow dx="0" dy="14" stdDeviation="16" flood-color="#35261B" flood-opacity="0.28"/>
    </filter>
    <filter id="grain" x="0" y="0" width="100%" height="100%">
      <feTurbulence type="fractalNoise" baseFrequency="0.9" numOctaves="2" seed="7" stitchTiles="stitch"/>
      <feColorMatrix type="matrix" values="0 0 0 0 0.21  0 0 0 0 0.15  0 0 0 0 0.11  0 0 0 0.5 0"/>
    </filter>
    <clipPath id="tile"><rect x="100" y="100" width="824" height="824" rx="186"/></clipPath>
  </defs>
  <g filter="url(#shadow)">
    <rect x="100" y="100" width="824" height="824" rx="186" fill="{PAPER_EDGE}"/>
    <rect x="106" y="105" width="812" height="812" rx="181" fill="{PAPER}"/>
    <rect x="114" y="112" width="796" height="796" rx="174" fill="none" stroke="{PAPER_LIGHT}" stroke-width="5" opacity="0.8"/>
  </g>
  <rect x="100" y="100" width="824" height="824" rx="186" filter="url(#grain)" opacity="0.16" clip-path="url(#tile)"/>"""


def full(name):
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024" role="img" aria-label="Unhinged app icon: an engraved laptop, lid closing">
{tile()}
  {traced(name)}
</svg>
"""


def small():
    """Two strokes meeting at the hinge: all that survives at 16 px."""
    hx, hy = 772.0, 668.0
    a = math.radians(30)
    tx, ty = hx - 520 * math.cos(a), hy - 520 * math.sin(a)
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024" role="img" aria-label="Unhinged mark: a closing lid">
{tile()}
  <g stroke="{INK}" stroke-width="58" stroke-linecap="round" fill="none">
    <path d="M252 {f(hy)}H{f(hx)}"/>
    <path d="M{f(hx)} {f(hy)}L{f(tx)} {f(ty)}"/>
  </g>
</svg>
"""


def glyph():
    """Menu bar template image. One colour; the hinge dot is solid."""
    return """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" role="img" aria-label="Unhinged">
  <path d="M3 17.5h13.6"/>
  <path d="M17.2 16.4 5.4 9.6"/>
  <circle cx="18.6" cy="17.5" r="2.3" fill="currentColor" stroke="none"/>
</svg>
"""


for name, svg in (("fig1.svg", full("fine")), ("fig1-bold.svg", full("bold")),
                  ("fig1-small.svg", small()), ("glyph.svg", glyph())):
    with open(os.path.join(HERE, name), "w") as fh:
        fh.write(svg)
    print(name, len(svg), "bytes")
