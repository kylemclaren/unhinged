#!/usr/bin/env python3
"""Measures a laptop-only engraving so build.py can draw exact overlays on it.

Finds the base's top edge, the lid's top and bottom edges (as straight lines),
the lid's pivot at its hinge end, its angle, length and thickness, the base's length, and the art's bounding box. Writes geometry.json beside this script.

usage: measure.py NAME=path/to/art.png [NAME=path ...]     (needs ImageMagick)
"""
import json
import math
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def load(path):
    raw = subprocess.run(["magick", path, "-colorspace", "Gray", "-depth", "8", "pgm:-"],
                         capture_output=True, check=True).stdout
    parts = raw.split(None, 4)
    w, h = int(parts[1]), int(parts[2])
    px = parts[4][-w * h:]
    return w, h, [[px[y * w + x] < 128 for x in range(w)] for y in range(h)]


def fit(points):
    n = len(points)
    sx = sum(p[0] for p in points); sy = sum(p[1] for p in points)
    sxx = sum(p[0] ** 2 for p in points); sxy = sum(p[0] * p[1] for p in points)
    m = (n * sxy - sx * sy) / (n * sxx - sx * sx)
    return m, (sy - m * sx) / n


def measure(path):
    w, h, dark = load(path)
    cols = [x for x in range(w) if any(dark[y][x] for y in range(h))]
    rows = [y for y in range(h) if any(dark[y])]
    x0, x1, y0, y1 = cols[0], cols[-1], rows[0], rows[-1]
    top = {x: next(y for y in range(h) if dark[y][x]) for x in cols}

    # The base's top edge: the most common "first ink" row among the left-hand columns,
    # which the lid does not reach.
    left = [top[x] for x in cols if x < x0 + (x1 - x0) * 0.06 + 12]
    base_top = max(set(left), key=left.count)
    base_left = next(x for x in cols if abs(top[x] - base_top) <= 3)

    # Columns where the first ink is well above the base belong to the lid.
    lid_cols = [x for x in cols if top[x] < base_top - 24]
    tip_x, hinge_x = lid_cols[0], lid_cols[-1]
    span = hinge_x - tip_x
    mid = [x for x in lid_cols if tip_x + span * 0.12 < x < tip_x + span * 0.8]
    m_top, c_top = fit([(x, top[x]) for x in mid])

    # The lid's underside: first ink met going up from just above the base.
    under = []
    for x in mid:
        y = base_top - 6
        while y > 0 and not dark[y][x]:
            y -= 1
        if y > top[x] + 4:
            under.append((x, y))
    m_bot, c_bot = fit(under)
    m = (m_top + m_bot) / 2                      # the two edges of a rigid slab are parallel
    c_bot = sum(y - m * x for x, y in under) / len(under)
    c_top = sum(top[x] - m * x for x in mid) / len(mid)

    phi = math.atan(m)                           # positive: rising toward the left
    thickness = (c_bot - c_top) * math.cos(phi)
    c_mid = (c_top + c_bot) / 2
    # The pivot for the overlays: on the lid's centre line, at its hinge end. Rotating the
    # drawn lid about this point gives its earlier positions, so they match it exactly.
    qx = hinge_x - thickness / 2
    qy = m * qx + c_mid
    # The lid's leftmost ink is its lower tip corner; work back to its length along the axis.
    length = (qx - tip_x - thickness / 2 * math.sin(phi)) / math.cos(phi)
    base_right = max(x for x in cols if any(dark[y][x] for y in range(base_top, min(h, base_top + 30))))
    return {
        "size": w, "bbox": [x0, y0, x1, y1],
        "pivot": [round(qx, 1), round(qy, 1)], "angle": round(math.degrees(phi), 2),
        "lid_length": round(length, 1), "lid_thickness": round(thickness, 1),
        "base_length": base_right - base_left, "base_top": base_top,
    }


out_path = os.path.join(HERE, "geometry.json")
out = json.load(open(out_path)) if os.path.exists(out_path) else {}
for arg in sys.argv[1:]:
    name, path = arg.split("=", 1)
    out[name] = measure(path)
    print(name, out[name])
json.dump(out, open(out_path, "w"), indent=2)
