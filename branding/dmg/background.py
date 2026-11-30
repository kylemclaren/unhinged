#!/usr/bin/env python3
"""Draws the DMG window background for Unhinged, in the engraved "Fig. 1" style.

The window is 660 x 440 points. Finder puts the app icon at (170, 270) and the
Applications folder at (490, 270), each 128 points, so the drawing leaves those
two places clear and joins them with an engraved arrow.

Everything that matters sits in the top 400 points: a Finder that shows its tab
bar hides the bottom 40 or so.

Writes background.svg beside this script. background.sh renders it.
"""
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "icon"))
import build as art   # the traced laptop engraving and its exact overlays

W, H = 660, 440
APP = (170, 270)
APPS = (490, 270)

INK = art.INK
PAPER = art.PAPER
SERIF = "Baskerville, 'Baskerville Old Face', 'Hoefler Text', Georgia, serif"


def f(n):
    return f"{n:.2f}".rstrip("0").rstrip(".")


def figure():
    """The closing-lid engraving, top right."""
    art.ART_MAX_W, art.ART_MAX_H = 236.0, 138.0
    art.ART_CX, art.ART_BOTTOM = 500.0, 156.0
    return art.traced("fine")


def arrow():
    """An engraved arrow from the app to the Applications folder, with a hatched shadow."""
    y = APP[1] - 4
    x0, x1 = APP[0] + 92, APPS[0] - 92
    head = 22.0
    parts = [f'<path d="M{f(x0)} {f(y)}H{f(x1 - head * 0.7)}" stroke="{INK}" stroke-width="2.6" stroke-linecap="round"/>',
             f'<path d="M{f(x1)} {f(y)}L{f(x1 - head)} {f(y - head * 0.42)}L{f(x1 - head * 0.72)} {f(y)}'
             f'L{f(x1 - head)} {f(y + head * 0.42)}Z" fill="{INK}" stroke="{INK}" stroke-width="1" stroke-linejoin="round"/>']
    # Short hatch strokes under the shaft, as an engraver would shade it.
    hatch = []
    x = x0 + 6
    n = 0
    while x < x1 - head - 4:
        t = (x - x0) / (x1 - x0)
        length = 4 + 5 * math.sin(math.pi * t)
        if n % 3 != 1:
            hatch.append(f'<path d="M{f(x)} {f(y + 5)}l{f(-length * 0.5)} {f(length)}"/>')
        x += 4.2
        n += 1
    parts.append(f'<g stroke="{INK}" stroke-width="0.8" stroke-linecap="round" opacity="0.85">{"".join(hatch)}</g>')
    return "\n  ".join(parts)


def svg():
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}">
  <defs>
    <filter id="grain" x="0" y="0" width="100%" height="100%">
      <feTurbulence type="fractalNoise" baseFrequency="0.9" numOctaves="2" seed="11" stitchTiles="stitch"/>
      <feColorMatrix type="matrix" values="0 0 0 0 0.21  0 0 0 0 0.15  0 0 0 0 0.11  0 0 0 0.5 0"/>
    </filter>
    <radialGradient id="edge" cx="50%" cy="46%" r="75%">
      <stop offset="60%" stop-color="#8A6A3A" stop-opacity="0"/>
      <stop offset="100%" stop-color="#8A6A3A" stop-opacity="0.16"/>
    </radialGradient>
  </defs>
  <rect width="{W}" height="{H}" fill="{PAPER}"/>
  <rect width="{W}" height="{H}" fill="url(#edge)"/>
  <rect width="{W}" height="{H}" filter="url(#grain)" opacity="0.2"/>

  <!-- title -->
  <text x="40" y="70" font-family="{SERIF}" font-style="italic" font-weight="600" font-size="54" fill="{INK}" letter-spacing="-0.5">Unhinged</text>
  <text x="42" y="99" font-family="{SERIF}" font-style="italic" font-size="16.5" fill="{INK}">A method for leaving work running.</text>
  <path d="M42 116H272" stroke="{INK}" stroke-width="0.9"/>
  <path d="M42 119.5H272" stroke="{INK}" stroke-width="0.4"/>

  <!-- Fig. 1 -->
  {figure()}
  <text x="500" y="177" text-anchor="middle" font-family="{SERIF}" font-style="italic" font-size="10.5" fill="{INK}" letter-spacing="1.6">FIG. 1 — LID, CLOSING</text>

  <!-- Fig. 2: the installation -->
  {arrow()}
  <text x="{W / 2}" y="386" text-anchor="middle" font-family="{SERIF}" font-style="italic" font-size="10.5" fill="{INK}" letter-spacing="1.6">FIG. 2 — INSTALLATION: DRAG TO APPLICATIONS</text>
</svg>
"""


with open(os.path.join(HERE, "background.svg"), "w") as fh:
    fh.write(svg())
print("wrote background.svg")
