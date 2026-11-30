#!/usr/bin/env python3
"""Synthesises the launch video's sound effects and lays them on the picture's timeline.

Every sound is made here from noise and tones, so there is nothing to license. The cue
frames come from the beats in ../scene.py (30 fps). Writes sfx.wav (48 kHz, stereo, 20 s).

Run: python3 sfx.py
"""
import array
import math
import os
import random
import sys
import wave

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))

SR = 48000
FPS = 30
from beats import *  # noqa: E402,F403  (the picture's beats, in frames)
LENGTH = LAST / FPS
rng = random.Random(7)


# ---- building blocks ------------------------------------------------------------------
def noise(n):
    return [rng.uniform(-1, 1) for _ in range(n)]


def biquad(x, kind, f, q=0.7):
    """RBJ cookbook filter, one pass."""
    w = 2 * math.pi * f / SR
    a = math.sin(w) / (2 * q)
    c = math.cos(w)
    if kind == "bp":
        b0, b1, b2 = a, 0, -a
    elif kind == "lp":
        b0, b1, b2 = (1 - c) / 2, 1 - c, (1 - c) / 2
    else:  # hp
        b0, b1, b2 = (1 + c) / 2, -(1 + c), (1 + c) / 2
    a0, a1, a2 = 1 + a, -2 * c, 1 - a
    b0, b1, b2, a1, a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
    y, x1, x2, y1, y2 = [], 0.0, 0.0, 0.0, 0.0
    for s in x:
        o = b0 * s + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, s, y1, o
        y.append(o)
    return y


def env(n, attack, decay):
    """Attack in seconds, then exponential decay with time constant `decay`."""
    na = max(1, int(attack * SR))
    return [(i / na) if i < na else math.exp(-(i - na) / (decay * SR)) for i in range(n)]


def mul(a, b):
    return [x * y for x, y in zip(a, b)]


def norm(x, peak):
    m = max(1e-9, max(abs(v) for v in x))
    return [v * peak / m for v in x]


def tone(n, freq, decay, partials=((1, 1.0),), glide=1.0):
    out = []
    ph = [0.0] * len(partials)
    for i in range(n):
        g = glide ** (i / SR)
        s = 0.0
        for k, (mult, amp) in enumerate(partials):
            ph[k] += 2 * math.pi * freq * mult * g / SR
            s += amp * math.sin(ph[k])
        out.append(s * math.exp(-i / (decay * SR)))
    return out


# ---- the sounds -----------------------------------------------------------------------
def footstep():
    n = int(0.12 * SR)
    body = mul(biquad(noise(n), "lp", 220), env(n, 0.002, 0.03))
    tick = mul(biquad(noise(n), "bp", 2400, 1.2), env(n, 0.0005, 0.006))
    return norm([a * 3 + b for a, b in zip(body, tick)], 1.0)


def key_click():
    n = int(0.03 * SR)
    c = mul(biquad(noise(n), "bp", rng.uniform(3000, 4500), 2.0), env(n, 0.0003, 0.004))
    return norm(c, 1.0)


def tap(bright=1.0):
    """A small crab foot on paper, wood or metal."""
    n = int(0.04 * SR)
    c = mul(biquad(noise(n), "bp", rng.uniform(1600, 2400) * bright, 2.5), env(n, 0.0003, 0.005))
    return norm(c, 1.0)


def hop():
    n = int(0.18 * SR)
    return norm(mul(biquad(noise(n), "bp", 900, 0.8), env(n, 0.04, 0.05)), 1.0)


def land():
    n = int(0.15 * SR)
    t = tone(n, 160, 0.04, ((1, 1.0), (2.1, 0.3)), glide=0.5)
    c = mul(biquad(noise(n), "bp", 1500, 1.0), env(n, 0.001, 0.01))
    return norm([a + 0.6 * b for a, b in zip(t, c)], 1.0)


def ting():
    """Brass pointer on aluminium."""
    n = int(0.9 * SR)
    t = tone(n, 2350, 0.25, ((1, 1.0), (2.76, 0.5), (5.4, 0.25), (8.9, 0.1)))
    return norm(t, 1.0)


def creak(seconds, f0, f1):
    """A hinge: stick-slip pulses at a rising or falling rate, through a body resonance."""
    n = int(seconds * SR)
    x, phase = [], 0.0
    for i in range(n):
        t = i / n
        f = f0 + (f1 - f0) * t + rng.uniform(-6, 6)
        phase += f / SR
        if phase >= 1.0:
            phase -= 1.0
            x.append(rng.uniform(0.6, 1.0))
        else:
            x.append(0.0)
    y = biquad(biquad(x, "bp", 1250, 6.0), "bp", 2600, 3.0)
    shape = [math.sin(math.pi * i / n) ** 0.6 for i in range(n)]
    return norm(mul(y, shape), 1.0)


def air(seconds):
    """The lid moving air as it falls: a swell that peaks just before it lands."""
    n = int(seconds * SR)
    x = biquad(noise(n), "bp", 700, 0.6)
    shape = [(i / n) ** 2.5 for i in range(n)]
    return norm(mul(x, shape), 1.0)


def thud():
    n = int(0.45 * SR)
    t = tone(n, 95, 0.09, ((1, 1.0), (1.5, 0.35)), glide=0.6)
    c = mul(biquad(noise(n), "lp", 900), env(n, 0.001, 0.015))
    return norm([a + 0.8 * b for a, b in zip(t, c)], 1.0)


def switch():
    """Detail A changing state: a crisp two-part click."""
    n = int(0.08 * SR)
    a = mul(biquad(noise(n), "bp", 5200, 3.0), env(n, 0.0002, 0.003))
    b = [0.0] * int(0.022 * SR) + mul(biquad(noise(n), "bp", 3200, 3.0), env(n, 0.0002, 0.004))
    b = b[:n]
    return norm([x + 0.8 * y for x, y in zip(a, b)], 1.0)


def pen(seconds):
    """A nib writing: high scratch, in strokes."""
    n = int(seconds * SR)
    x = biquad(biquad(noise(n), "hp", 2500), "bp", 5200, 0.9)
    strokes, phase, rate = [], 0.0, 9.0
    for i in range(n):
        if i % 2400 == 0:
            rate = rng.uniform(6, 13)
        phase += rate / SR
        strokes.append(max(0.0, math.sin(2 * math.pi * phase)) ** 1.5)
    fade = [min(1.0, i / (0.03 * SR), (n - i) / (0.05 * SR)) for i in range(n)]
    return norm(mul(mul(x, strokes), fade), 1.0)


def rustle(seconds):
    n = int(seconds * SR)
    x = biquad(noise(n), "bp", 2200, 0.7)
    crackle, level = [], 0.0
    for i in range(n):
        if rng.random() < 0.004:
            level = rng.uniform(0.4, 1.0)
        level *= 0.9993
        crackle.append(level)
    shape = [math.sin(math.pi * i / n) for i in range(n)]
    return norm(mul(mul(x, crackle), shape), 1.0)


def stamp():
    n = int(0.3 * SR)
    t = tone(n, 140, 0.05, ((1, 1.0), (2.3, 0.4)), glide=0.7)
    slap = mul(biquad(noise(n), "bp", 1800, 0.8), env(n, 0.0005, 0.02))
    return norm([a + 0.9 * b for a, b in zip(t, slap)], 1.0)


def pop():
    n = int(0.12 * SR)
    return norm(tone(n, 520, 0.03, ((1, 1.0), (2, 0.2)), glide=1.8), 1.0)


# ---- the timeline ---------------------------------------------------------------------
N = int(LENGTH * SR)
L, R = [0.0] * N, [0.0] * N


def at(frame, sound, gain, pan=0.0):
    """Mix `sound` in from `frame` at `gain` (dBFS), panned -1 (left) .. 1 (right)."""
    start = int(frame / FPS * SR)
    g = 10 ** (gain / 20)
    gl, gr = g * math.sqrt((1 - pan) / 2) * 1.414, g * math.sqrt((1 + pan) / 2) * 1.414
    for i, s in enumerate(sound):
        j = start + i
        if 0 <= j < N:
            L[j] += s * gl
            R[j] += s * gr


def pan_for(x):
    """Screen side from world x, roughly, for where the camera is at that point."""
    return max(-0.6, min(0.6, x))


# FIG. 1: footsteps (on the lay figure's heel strikes, twice a 34-frame stride) and the crab typing.
f = 0.0
while f < 150:
    fade = 1.0 if f < 90 else max(0.0, 1 - (f - 90) / 60)
    if fade > 0:
        at(f, footstep(), -24 + 20 * math.log10(max(fade, 1e-3)), -0.25)
    f += 17
f = 4.0
while f < B_PRIOR[1] - 2:
    at(f, key_click(), rng.uniform(-30, -26), 0.1)
    f += rng.uniform(2.2, 4.5)

# Out, along the desk and forward to FIG. 2.
at(B_HOP[0] - 2, hop(), -24)
at(B_HOP[1], land(), -20)
for f in range(B_ARRIVE[0] + 2, B_ARRIVE[1], 2):
    at(f, tap(1.0), -30 + rng.uniform(-2, 1), -0.1)

# Presenting, then at the keyboard: Claude Code at work on the screen.
at(B_ARRIVE[1] + 2, pop(), -30)
at(B_TAP[0], hop(), -27)
at(B_TAP[1], land(), -25)
at(B_ONTO[0], hop(), -26)
at(B_ONTO[1], land(), -24)
f = B_ONTO[1] + 4.0
while f < B_OFF[0] - 4:                         # the crab typing; louder bursts as each line arrives
    at(f, key_click(), rng.uniform(-26, -22), 0.15)
    f += rng.uniform(2.0, 3.6)
for t in TERM_STEPS[1:]:
    at(t, switch(), -30, 0.2)
at(B_OFF[0], hop(), -26)
at(B_OFF[1], land(), -24)

# Detail A opens into the menu bar; the lid shuts and the popover follows it.
at(DETAIL_OPEN[0], rustle(0.6), -26)
at(ANTICIPATE[0] - 2, creak(0.45, 22, 40), -22)
at(CLOSE[0], air(1.05), -26)
at(CLOSE[1] - 1, thud(), -12)
at(SETTLE[0] + 5, land(), -28)
at(AWAY[0] + 2, switch(), -18, 0.2)             # the spinner starts
at(POP_AWAY, switch(), -24, 0.2)                # "Working in the cloud"
at(CAP2[0], pen(0.55), -24)
at(DETAIL_CLOSE[0], rustle(0.5), -28)

# Collecting the work and leaving.
at(B_MOUNT[0], hop(), -26)
at(B_MOUNT[1], land(), -24)
at(B_MOUNT[0] + 6, rustle(0.45), -22)
for f in range(B_CROSS[0] + 2, B_CROSS[1], 2):
    at(f, tap(1.5), -28 + rng.uniform(-2, 1))   # on the aluminium lid
at(B_DOWN[0], hop(), -28)
at(B_DOWN[0] + 10, land(), -26)
for f in range(B_DOWN[0] + 12, B_DOWN[1], 2):
    at(f, tap(1.0), -30)
for k, f in enumerate(range(B_RAMP[0] + 2, B_RAMP[1], 2)):
    at(f, tap(1.0 + 0.04 * k), -29)             # climbing: a little higher each step
at(B_SHELF[0], hop(), -26)
at(B_SHELF[1], land(), -24)

# FIG. 3: at work.
for f in TICKS:
    at(f - 4, rustle(0.25), -30)
    at(f + 2, stamp(), -16)

# The return.
at(B_BACK[0], hop(), -27)
at(B_BACK[0] + 10, land(), -27)
for f in range(B_BACK[0] + 12, B_BACK[0] + 44, 2):
    at(f, tap(1.0), -30)
at(DETAIL_REOPEN[0], rustle(0.5), -28)
at(REOPEN[0], creak(0.9, 34, 18), -22)          # the lid opening, slowing
at(B_BACK[1] - 22, hop(), -27)
at(B_BACK[1], land(), -22)
at(AWAY[1], switch(), -20, 0.2)                 # the spinner stops: back on this Mac
at(B_BACK[1] + 4, rustle(0.35), -26)            # the work handed in
at(TERM_DONE + 2, switch(), -28, 0.2)
at(CAP4_AT, pen(0.55), -24)
at(BOW[0], pop(), -28)
at(LOGO[1] - 2, ting(), -24)                    # the icon, last

# Write it: a gentle limiter, 16-bit stereo.
peak = max(max(abs(v) for v in L), max(abs(v) for v in R))
scale = min(1.0, 0.89 / peak)
data = array.array("h")
for a, b in zip(L, R):
    data.append(int(max(-1, min(1, math.tanh(a * scale * 1.1))) * 32000))
    data.append(int(max(-1, min(1, math.tanh(b * scale * 1.1))) * 32000))
with wave.open(os.path.join(HERE, "sfx.wav"), "wb") as w:
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(SR)
    w.writeframes(data.tobytes())
print("wrote sfx.wav", round(LENGTH, 1), "s, peak before scaling", round(peak, 3))
