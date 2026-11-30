#!/usr/bin/env python3
"""Icon options built on the menu bar glyph (ProIcons "angle", MIT).

The glyph is an upright stroke, a base and a quarter arc: a laptop open at 90
degrees, seen side-on. Each option here is that same figure.

  opt-glyph.svg       the glyph itself, ink on the ivory tile   <- the app icon
  opt-glyph-small.svg the same, larger and heavier, for 32 px and below
  opt-glyph-dark.svg  the glyph, ivory on an ink tile
  opt-engraved.svg    an engraved laptop posed like the glyph (traced from
                      ../gen/r6/fine-flat.png), with the glyph's arc drawn over it

Run: python3 angle.py
"""
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))

INK = "#35261B"
PAPER = "#F2E4C7"
PAPER_EDGE = "#D8C39B"
PAPER_LIGHT = "#F8EEDA"
INK_EDGE = "#241810"
INK_LIGHT = "#4A382A"

# The glyph as published, on its 24-unit grid.
GLYPH = ["M4.25 4.25v12.5a3 3 0 0 0 3 3h12.5", "M4.25 10.356h.394a9 9 0 0 1 9 9v.394"]
GLYPH_ARM = 15.5          # length of each arm, in grid units
GLYPH_ARC = 9.0           # radius of the arc


def f(n):
    return f"{n:.3f}".rstrip("0").rstrip(".")


def tile(fill, edge, light, grain_opacity):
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
    <rect x="100" y="100" width="824" height="824" rx="186" fill="{edge}"/>
    <rect x="106" y="105" width="812" height="812" rx="181" fill="{fill}"/>
    <rect x="114" y="112" width="796" height="796" rx="174" fill="none" stroke="{light}" stroke-width="5" opacity="0.8"/>
  </g>
  <rect x="100" y="100" width="824" height="824" rx="186" filter="url(#grain)" opacity="{grain_opacity}" clip-path="url(#tile)"/>"""


def svg(body, label):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024" '
            f'role="img" aria-label="{label}">\n{body}\n</svg>\n')


def glyph_icon(dark=False, small=False):
    """The glyph, centred on the tile at the weight it has in the menu bar.
    `small` is the cut for 32 px and below: larger on the tile and heavier, so it survives."""
    scale = 36.0 if small else 31.0
    weight = 2.5 if small else 1.5
    # The figure spans 4.25..19.75 on both axes, so its centre is 12, 12.
    t = 512 - 12 * scale
    stroke = PAPER if dark else INK
    paths = "".join(f'<path d="{d}"/>' for d in GLYPH)
    body = (tile(INK, INK_EDGE, INK_LIGHT, 0.3) if dark else tile(PAPER, PAPER_EDGE, PAPER_LIGHT, 0.16))
    body += (f'\n  <g transform="translate({f(t)} {f(t)}) scale({f(scale)})" fill="none" stroke="{stroke}" '
             f'stroke-width="{f(weight)}" stroke-linecap="round" stroke-linejoin="round">{paths}</g>')
    return svg(body, "Unhinged app icon: the lid angle")


def engraved_icon():
    """The engraved laptop, upright like the glyph, with the glyph's arc over it."""
    g = json.load(open(os.path.join(HERE, "art", "upright.json")))["fine"]
    traced = open(os.path.join(HERE, "art", "up-fine.svg")).read()
    paths = re.sub(r"\s*\n\s*", " ", "".join(re.findall(r"<path[^>]*/>", traced, flags=re.S)))
    x0, y0, x1, y1 = g["bbox"]
    s = min(640 / (x1 - x0), 640 / (y1 - y0))
    tx = 512 - (x0 + x1) / 2 * s
    ty = 518 - (y0 + y1) / 2 * s
    canvas = g["size"] * 3
    # The arc: centred where the lid's inner face meets the base, in the glyph's own proportion.
    cx, cy = g["lid_inner_x"], g["base_top"]
    r = min(g["lid_height"], g["base_right"] - cx) * GLYPH_ARC / GLYPH_ARM
    arc = (f'<path d="M{f(cx)} {f(cy - r)}A{f(r)} {f(r)} 0 0 1 {f(cx + r)} {f(cy)}" fill="none" '
           f'stroke="{INK}" stroke-width="13" stroke-linecap="round"/>')
    body = tile(PAPER, PAPER_EDGE, PAPER_LIGHT, 0.16)
    body += (f'\n  <g transform="translate({f(tx)} {f(ty)}) scale({f(s)})">\n'
             f'    <g transform="scale({f(1 / 3)}) translate(0 {canvas}) scale(1 -1)" fill="{INK}" stroke="{INK}" '
             f'stroke-width="2" stroke-linejoin="round">{paths}</g>\n    {arc}\n  </g>')
    return svg(body, "Unhinged app icon: an engraved laptop, open at a right angle")


for name, text in (("opt-glyph.svg", glyph_icon()), ("opt-glyph-small.svg", glyph_icon(small=True)),
                   ("opt-glyph-dark.svg", glyph_icon(dark=True)),
                   ("opt-engraved.svg", engraved_icon())):
    with open(os.path.join(HERE, name), "w") as fh:
        fh.write(text)
    print(name, len(text), "bytes")
