#!/usr/bin/env python3
"""The real interface, engraved, for the launch video.

  ui/pop-home-NNN.png    the Unhinged popover, "Ready for liftoff", lid at NNN degrees
  ui/pop-hand-NNN.png    "Handing over to the sandbox…", as the lid finishes closing
  ui/pop-away.png        "Working in the cloud"
  ui/pop-back-NNN.png    "Bringing the work back…", as the lid opens
  ui/menubar.png         a strip of macOS menu bar with the Unhinged mark (the spinner is a separate card)
  ui/term-N.png          the Claude Code session on FIG. 2's screen, one image per step

The popovers come from the app itself (`Unhinged render-menu --demo`), so their layout and
words are the real ones. Each is turned into ink on ivory: dark parts become ink, mid tones
become diagonal hatching, and the edges of every shape are drawn as fine lines.

Run: python3 make_ui.py   (needs the app built: swift build -c release, from the repo root)
"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", "..", ".."))
APP = os.path.join(REPO, ".build", "release", "Unhinged")
OUT = os.path.join(HERE, "ui")
INK, IVORY, ORANGE = "#2E2016", "#F2E4C7", "#D77757"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
SESSION = "checkout-4b"


def run(*cmd):
    subprocess.run(cmd, check=True, capture_output=True)


def engrave(src, dst, hatch_gap=9):
    """A light-mode screenshot -> ink on ivory, with hatching for mid tones and drawn edges."""
    with tempfile.TemporaryDirectory() as t:
        g = os.path.join(t, "g.png")
        run("magick", src, "-background", "white", "-alpha", "remove", "-colorspace", "Gray", g)
        w, h = (int(v) for v in subprocess.run(["magick", "identify", "-format", "%w %h", g], capture_output=True, text=True, check=True).stdout.split())
        ink = os.path.join(t, "ink.png")       # white where there is solid ink
        run("magick", g, "-threshold", "60%", "-negate", ink)
        mid = os.path.join(t, "mid.png")       # white where the tone should be hatched
        run("magick", g, "-threshold", "88%", "-negate", "(", ink, "-negate", ")", "-compose", "Multiply", "-composite", mid)
        lines = os.path.join(t, "lines.png")   # diagonal hatching over the whole image
        draw = " ".join(f"line {x},0 {x - h},{h}" for x in range(0, w + h, hatch_gap))
        run("magick", "-size", f"{w}x{h}", "xc:black", "-stroke", "white", "-strokewidth", "1.7", "-draw", draw, lines)
        hatch = os.path.join(t, "hatch.png")
        run("magick", mid, lines, "-compose", "Multiply", "-composite", hatch)
        edges = os.path.join(t, "edges.png")
        run("magick", g, "-blur", "0x1.2", "-canny", "0x1.2+10%+25%", edges)
        mask = os.path.join(t, "mask.png")
        run("magick", ink, hatch, "-compose", "Lighten", "-composite", edges, "-compose", "Lighten", "-composite", "-blur", "0x0.5", mask)
        run("magick", "-size", f"{w}x{h}", f"xc:{IVORY}", "(", "-size", f"{w}x{h}", f"xc:{INK}", mask, "-alpha", "off",
            "-compose", "CopyOpacity", "-composite", ")", "-compose", "Over", "-composite",
            "(", src, "-alpha", "extract", ")", "-alpha", "off", "-compose", "CopyOpacity", "-composite", dst)


def popover(name, *flags):
    raw = os.path.join(OUT, "raw", name + ".png")
    run(APP, "render-menu", raw, "--demo", "--light", "--scale", "3", "--title", SESSION, *flags)
    engrave(raw, os.path.join(OUT, name + ".png"))
    print("wrote", name)


def svg_png(name, svg, w, h, scale=2):
    with tempfile.TemporaryDirectory() as tmp:
        html = os.path.join(tmp, "a.html")
        open(html, "w").write(f'<!doctype html><meta charset="utf-8"><style>html,body{{margin:0;background:transparent}}svg{{display:block}}</style>{svg}')
        run(CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", f"--force-device-scale-factor={scale}",
            f"--user-data-dir={tmp}/p", f"--window-size={w},{h}", "--default-background-color=00000000",
            f"--screenshot={os.path.join(OUT, name)}", "file://" + html)
    print("wrote", name)


GLYPH = ["M4.25 4.25v12.5a3 3 0 0 0 3 3h12.5", "M4.25 10.356h.394a9 9 0 0 1 9 9v.394"]


def menubar():
    """A short stretch of the menu bar: Unhinged's mark, then the usual system icons and the clock."""
    w, h = 620, 34
    g = "".join(f'<path d="{d}"/>' for d in GLYPH)
    hatch = "".join(f'<path d="M{x} 0l-34 34"/>' for x in range(0, w + 40, 6))
    return w, h, f"""<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">
  <defs><clipPath id="bar"><rect width="{w}" height="{h}"/></clipPath></defs>
  <rect width="{w}" height="{h}" fill="{IVORY}"/>
  <g clip-path="url(#bar)" stroke="{INK}" stroke-width="0.8" opacity="0.35">{hatch}</g>
  <path d="M0 {h - 1}H{w}" stroke="{INK}" stroke-width="2"/>
  <g transform="translate(150 5) scale(1.0)" fill="none" stroke="{INK}" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">{g}</g>
  <g fill="none" stroke="{INK}" stroke-width="1.6" stroke-linecap="round">
    <path d="M236 21a10 10 0 0 1 16 0M240 17a16 16 0 0 1 24-2" transform="translate(-4 2)"/><circle cx="244" cy="23" r="1.6" fill="{INK}"/>
    <rect x="280" y="11" width="24" height="12" rx="3"/><path d="M306 15v4"/><rect x="283" y="14" width="15" height="6" fill="{INK}" stroke="none"/>
    <circle cx="331" cy="15" r="6"/><path d="M335 19l5 5"/>
  </g>
  <text x="{w - 18}" y="23" text-anchor="end" font-family="'SF Pro Text', 'Helvetica Neue', Helvetica, sans-serif" font-size="15" font-weight="500" fill="{INK}">Mon 30 Nov  9:41</text>
</svg>"""


def terminal(step):
    """FIG. 2's screen: a Claude Code session. `step` reveals it line by line; the last step is the return."""
    w, h = 1000, 680
    mono = "Menlo, 'SF Mono', Monaco, monospace"
    rows = [
        ("clawd", "", "Claude Code"),
        ("clawd", "", "~/Dev/checkout"),
        ("gap",),
        ("prompt", "> fix the flaky checkout test"),
        ("gap",),
        ("tool", "Read", "(checkout.test.ts)"),
        ("say", "It waits on a real timer."),
        ("tool", "Update", "(checkout.test.ts)"),
        ("tool", "Bash", "(npm test)"),
        ("work", "Running…"),
    ]
    shown = {0: 2, 1: 4, 2: 6, 3: 7, 4: 8, 5: 10}.get(step, 10)
    rows = rows[:shown]
    if step >= 6:
        rows = rows[:9] + [("out", "50 passed, 0 failed"),
                           ("say", "Done. The test is fixed."),
                           ("gap",), ("note", "Ran in the sandbox, lid shut.")]
    y, body = 100, []
    for r in rows:
        kind = r[0]
        if kind == "gap":
            y += 18
            continue
        if kind == "clawd":
            body.append(f'<text x="190" y="{y}" font-family="{mono}" font-size="34" fill="{INK}" xml:space="preserve" font-weight="{700 if "Claude Code" in r[2] else 400}">{r[2]}</text>')
        elif kind == "prompt":
            body.append(f'<rect x="30" y="{y - 36}" width="{w - 110}" height="50" rx="6" fill="none" stroke="{INK}" stroke-width="1.6"/>'
                        f'<text x="44" y="{y}" font-family="{mono}" font-size="32" fill="{INK}" xml:space="preserve">{r[1]}</text>')
            y += 8
        elif kind == "tool":
            body.append(f'<circle cx="50" cy="{y - 11}" r="8" fill="{INK}"/><text x="72" y="{y}" font-family="{mono}" font-size="32" fill="{INK}" font-weight="700">{r[1]}'
                        f'<tspan font-weight="400">{r[2]}</tspan></text>')
        elif kind == "say":
            body.append(f'<circle cx="50" cy="{y - 11}" r="8" fill="none" stroke="{INK}" stroke-width="2.5"/><text x="72" y="{y}" font-family="{mono}" font-size="32" fill="{INK}">{r[1]}</text>')
        elif kind == "out":
            body.append(f'<text x="72" y="{y}" font-family="{mono}" font-size="30" fill="{INK}" opacity="0.8" xml:space="preserve">⎿  {r[1]}</text>')
        elif kind == "work":
            body.append(f'<text x="40" y="{y}" font-family="{mono}" font-size="32" fill="{ORANGE}">✻ <tspan fill="{INK}" font-style="italic">{r[1]}</tspan></text>')
        elif kind == "note":
            body.append(f'<text x="40" y="{y}" font-family="{mono}" font-size="28" fill="{INK}" font-style="italic" opacity="0.8">{r[1]}</text>')
        y += 52
    hatch = "".join(f'<path d="M{x} 0l-44 44"/>' for x in range(0, w + 50, 7))
    return w, h, f"""<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">
  <defs><clipPath id="t"><rect x="0" y="0" width="{w}" height="44"/></clipPath></defs>
  <rect x="3" y="3" width="{w - 6}" height="{h - 6}" rx="16" fill="{IVORY}" stroke="{INK}" stroke-width="5"/>
  <g clip-path="url(#t)" stroke="{INK}" stroke-width="1" opacity="0.3">{hatch}</g>
  <path d="M3 44H{w - 3}" stroke="{INK}" stroke-width="2.5"/>
  <g fill="none" stroke="{INK}" stroke-width="2"><circle cx="30" cy="23" r="8"/><circle cx="56" cy="23" r="8"/><circle cx="82" cy="23" r="8"/></g>
  <text x="{w / 2}" y="30" text-anchor="middle" font-family="{mono}" font-size="18" fill="{INK}">checkout — claude</text>
  <g transform="translate(46 0)">{clawd(34, 64, 7.6)}{"".join(body)}</g>
</svg>"""


# The mascot as the terminal shows it, on its 18 x 10 grid (one cell = one quadrant pixel).
CLAWD = [(3, 0), (15, 0), (15, 4), (17, 4), (17, 6), (15, 6), (15, 8), (14, 8), (14, 10), (13, 10), (13, 8), (12, 8),
         (12, 10), (11, 10), (11, 8), (7, 8), (7, 10), (6, 10), (6, 8), (5, 8), (5, 10), (4, 10), (4, 8), (3, 8),
         (3, 6), (1, 6), (1, 4), (3, 4)]


def clawd(x, y, u):
    d = "M" + "L".join(f"{x + px * u:.1f} {y + py * u:.1f}" for px, py in CLAWD) + "Z"
    eyes = "".join(f'<rect x="{x + ex * u:.1f}" y="{y + 2 * u:.1f}" width="{u:.1f}" height="{2 * u:.1f}" fill="{INK}"/>' for ex in (5, 12))
    return f'<path d="{d}" fill="{ORANGE}"/>{eyes}'


if __name__ == "__main__":
    os.makedirs(os.path.join(OUT, "raw"), exist_ok=True)
    want = sys.argv[1:] or ["popovers", "menubar", "terminal"]
    if "popovers" in want:
        for a in range(100, 40, -5):
            popover(f"pop-home-{a:03d}", "--angle", str(a))
        for a in (40, 30, 20, 10, 0):
            popover(f"pop-hand-{a:03d}", "--angle", str(a), "--activity", "Handing over to the sandbox…")
        popover("pop-away", "--away", "--angle", "0", "--sent", "20")
        for a in range(10, 101, 10):
            popover(f"pop-back-{a:03d}", "--angle", str(a), "--activity", "Bringing the work back…")
    if "menubar" in want:
        w, h, svg = menubar()
        svg_png("menubar.png", svg, w, h, scale=3)
    if "terminal" in want:
        for s in range(7):
            w, h, svg = terminal(s)
            svg_png(f"term-{s}.png", svg, w, h)
