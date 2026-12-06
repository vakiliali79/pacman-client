#!/usr/bin/env python3
"""Phase 6 art generator: every image of the neon visual identity.

Original artwork for Pacman Arena (codename), drawn from geometry in this
file. No external images, no traced or copied artwork. Deterministic: the
same Pillow/numpy versions give the same bytes (random elements use fixed
seeds).

    python3 tools/art/gen_art.py            # writes assets/sprites, assets/env, assets/ui

Build-time only (Pillow, numpy); the game loads the committed PNGs.

Conventions
  * Sprites are drawn at SS x the frame size and box-downsampled with
    premultiplied alpha (clean edges, no dark fringes).
  * Glow is baked: a blurred copy of the shape's alpha under the shape.
  * Unit space: (0, 0) is the frame centre, +-1 the frame edge, x right,
    y down. Actors face right (+x); the game rotates them.
  * "Tint" sprites are white/grey: the game multiplies them by a colour
    (player slots, power aura, effects). Others are drawn in full colour.
"""
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))
SS = 4
F = 64            # frame size (px) in the actor atlas
COLS = 16

# Palette (mirrors src/view/palette.gd)
BG = (6, 7, 26)
NAVY = (12, 14, 44)
ELECTRIC = (61, 139, 255)
CYAN = (79, 214, 255)
PURPLE = (138, 92, 255)
MAGENTA = (255, 62, 165)
GOLD = (255, 201, 74)
WHITE = (255, 255, 255)
VISOR = (9, 11, 34)
FRIGHT = (43, 47, 160)
FRIGHT_RIM = (143, 155, 255)
ENEMY = [(255, 59, 107), (255, 62, 200), (61, 139, 255), (255, 183, 46)]
BONUS = [(255, 84, 112), (255, 209, 102), (6, 214, 160), (76, 201, 240),
         (199, 125, 255), (255, 159, 28), (128, 237, 153), (255, 255, 255)]


# ---------------------------------------------------------------- helpers

class Canvas:
    """An SS-scaled RGBA canvas addressed in unit coordinates."""

    def __init__(self, size=F):
        self.size = size
        self.px = size * SS
        self.img = Image.new("RGBA", (self.px, self.px), (0, 0, 0, 0))

    def p(self, x, y):
        h = self.px / 2.0
        return (h + x * h, h + y * h)

    def r(self, v):
        return v * self.px / 2.0

    def layer(self):
        return Image.new("RGBA", (self.px, self.px), (0, 0, 0, 0))

    def paste(self, lay):
        self.img = Image.alpha_composite(self.img, lay)

    def poly(self, pts, col, alpha=255, lay=None):
        target = lay if lay is not None else self.layer()
        ImageDraw.Draw(target).polygon([self.p(x, y) for x, y in pts], fill=tuple(col) + (alpha,))
        if lay is None:
            self.paste(target)

    def circle(self, cx, cy, rad, col, alpha=255, lay=None):
        target = lay if lay is not None else self.layer()
        x, y = self.p(cx, cy)
        rr = self.r(rad)
        ImageDraw.Draw(target).ellipse((x - rr, y - rr, x + rr, y + rr), fill=tuple(col) + (alpha,))
        if lay is None:
            self.paste(target)

    def ring(self, cx, cy, rad, width, col, alpha=255, start=0.0, end=360.0):
        lay = self.layer()
        x, y = self.p(cx, cy)
        rr = self.r(rad)
        ImageDraw.Draw(lay).arc((x - rr, y - rr, x + rr, y + rr), start, end,
                                fill=tuple(col) + (alpha,), width=max(1, int(self.r(width))))
        self.paste(lay)

    def line(self, pts, width, col, alpha=255):
        lay = self.layer()
        ImageDraw.Draw(lay).line([self.p(x, y) for x, y in pts], fill=tuple(col) + (alpha,),
                                 width=max(1, int(self.r(width))), joint="curve")
        self.paste(lay)

    def glow(self, col, radius, strength=1.0, source=None):
        """Blurred halo of the current (or given) alpha, placed underneath."""
        src = source if source is not None else self.img
        a = src.split()[3].filter(ImageFilter.GaussianBlur(self.r(radius)))
        a = a.point(lambda v: min(255, int(v * strength)))
        halo = Image.new("RGBA", src.size, tuple(col) + (0,))
        halo.putalpha(a)
        self.img = Image.alpha_composite(halo, self.img)

    def fade(self, k):
        a = self.img.split()[3].point(lambda v: int(v * k))
        self.img.putalpha(a)

    def result(self):
        return downsample(self.img, self.size)


def downsample(img, size):
    """Premultiplied box downsample (no dark fringes on glows)."""
    a = np.asarray(img, dtype=np.float32) / 255.0
    rgb = a[..., :3] * a[..., 3:4]
    n = img.size[0] // size
    h = size
    rgb = rgb.reshape(h, n, h, n, 3).mean(axis=(1, 3))
    al = a[..., 3].reshape(h, n, h, n).mean(axis=(1, 3))
    out = np.zeros((h, h, 4), dtype=np.float32)
    nz = al > 1e-6
    out[..., :3][nz] = rgb[nz] / al[nz][:, None]
    out[..., 3] = al
    return Image.fromarray(np.clip(out * 255.0 + 0.5, 0, 255).astype(np.uint8), "RGBA")


def rot(pts, ang, cx=0.0, cy=0.0):
    c, s = math.cos(ang), math.sin(ang)
    return [(cx + x * c - y * s, cy + x * s + y * c) for x, y in pts]


def regular(n, rad, ang0=0.0, cx=0.0, cy=0.0, sy=1.0):
    return [(cx + math.cos(ang0 + i * 2 * math.pi / n) * rad,
             cy + math.sin(ang0 + i * 2 * math.pi / n) * rad * sy) for i in range(n)]


def superellipse(rx, ry, n=3.2, steps=64, cx=0.0, cy=0.0):
    pts = []
    for i in range(steps):
        t = i * 2 * math.pi / steps
        c, s = math.cos(t), math.sin(t)
        x = rx * math.copysign(abs(c) ** (2.0 / n), c)
        y = ry * math.copysign(abs(s) ** (2.0 / n), s)
        pts.append((cx + x, cy + y))
    return pts


def mix(a, b, k):
    return tuple(int(a[i] + (b[i] - a[i]) * k) for i in range(3))


# ---------------------------------------------------------------- player
# "Volt" drone: a squared pod with a visor, two swept fins and a thruster.
# Body layers are white/grey (tinted per player slot), detail layers keep
# their colours (visor, eye, flame).

HULL = superellipse(0.40, 0.36, n=3.4, cx=0.02)


def _fins(c, k, col, alpha=255):
    sweep = 0.06 * math.sin(k * 2 * math.pi)
    for sy in (-1, 1):
        c.poly([(-0.18, sy * 0.30), (-0.54, sy * (0.50 + sweep)), (-0.40, sy * 0.20)], col, alpha)


def player_body(k):
    c = Canvas()
    _fins(c, k, (200, 200, 210))
    c.poly(HULL, (232, 232, 240))
    # shading: lower half darker, upper rim brighter
    lay = c.layer()
    c.poly([(x, y) for x, y in superellipse(0.36, 0.30, n=3.4, cx=0.03, cy=0.05)], (190, 190, 205), lay=lay)
    c.paste(lay)
    c.line([(-0.30, -0.27), (0.18, -0.27)], 0.035, WHITE, 230)
    # panel seam
    c.line([(-0.12, -0.20), (-0.12, 0.22)], 0.02, (150, 150, 170), 200)
    c.glow(WHITE, 0.16, 0.9)
    return c.result()


def player_detail(k, flame=True):
    c = Canvas()
    if flame:
        ln = 0.18 + 0.08 * (0.5 + 0.5 * math.sin(k * 2 * math.pi * 2))
        f = Canvas()
        f.poly([(-0.40, -0.10), (-0.40 - ln, 0.0), (-0.40, 0.10)], GOLD)
        f.poly([(-0.40, -0.05), (-0.40 - ln * 0.6, 0.0), (-0.40, 0.05)], WHITE)
        f.glow(GOLD, 0.10, 1.4)
        c.img = Image.alpha_composite(c.img, f.img)
    # visor band
    c.poly(superellipse(0.15, 0.21, n=2.6, cx=0.20, cy=0.0), VISOR)
    c.line([(0.12, -0.15), (0.26, -0.15)], 0.025, CYAN, 170)
    # eye core
    e = Canvas()
    e.circle(0.22, 0.0, 0.075, WHITE)
    e.glow(CYAN, 0.08, 1.6)
    c.img = Image.alpha_composite(c.img, e.img)
    return c.result()


def player_death(k):
    """k in [0,1): the pod splits into shards that fly out and fade."""
    c = Canvas()
    shards = 7
    for i in range(shards):
        a = i * 2 * math.pi / shards + 0.3
        d = 0.05 + 0.62 * k
        cx, cy = math.cos(a) * d, math.sin(a) * d
        sz = 0.16 * (1.0 - 0.5 * k)
        pts = rot([(sz, 0), (-sz * 0.6, sz * 0.7), (-sz * 0.6, -sz * 0.7)], a + k * 5.0 + i, cx, cy)
        c.poly(pts, (235, 235, 245))
    c.ring(0, 0, 0.15 + 0.7 * k, 0.05 * (1 - k) + 0.01, WHITE, int(220 * (1 - k)))
    if k < 0.35:
        c.circle(0, 0, 0.30 * (1 - k / 0.35), WHITE, int(255 * (1 - k / 0.35)))
    c.glow(WHITE, 0.14, 1.0)
    c.fade(1.0 - k * 0.75)
    return c.result()


def power_aura(k):
    c = Canvas()
    for i in range(3):
        a0 = (k * 120.0 + i * 120.0)
        c.ring(0, 0, 0.74, 0.06, WHITE, 255, a0, a0 + 70.0)
    c.ring(0, 0, 0.62, 0.02, WHITE, 120)
    c.glow(WHITE, 0.1, 1.2)
    return c.result()


# ---------------------------------------------------------------- enemies
# Four original designs, each with a dark socket where the game draws the
# eye. They loop in 6 frames through their own symmetry.

def _enemy_finish(c, col):
    c.glow(col, 0.16, 1.1)
    return c.result()


def spiker(k, col, fright=None):
    c = Canvas()
    n = 8
    ang = k * (2 * math.pi / n)
    pulse = 0.04 * math.sin(k * 2 * math.pi)
    pts = []
    for i in range(n * 2):
        a = ang + i * math.pi / n
        rr = (0.66 + pulse) if i % 2 == 0 else 0.40
        pts.append((math.cos(a) * rr, math.sin(a) * rr))
    body = fright[0] if fright else col
    c.poly(pts, body)
    c.poly(regular(16, 0.44), mix(body, (0, 0, 0), 0.35) if not fright else body)
    c.ring(0, 0, 0.44, 0.04, mix(body, WHITE, 0.45), 255)
    return _face(c, col, fright)


def prism(k, col, fright=None):
    c = Canvas()
    s = 1.0 + 0.05 * math.sin(k * 2 * math.pi)
    top, right, bot, left = (0, -0.66 * s), (0.54, 0), (0, 0.66 * s), (-0.54, 0)
    body = fright[0] if fright else col
    shades = [mix(body, WHITE, 0.35), mix(body, WHITE, 0.10), mix(body, (0, 0, 0), 0.25), mix(body, (0, 0, 0), 0.45)]
    sh = int(k * 4) % 4
    for i, tri in enumerate([(top, right), (right, bot), (bot, left), (left, top)]):
        c.poly([(0, 0), tri[0], tri[1]], shades[(i + sh) % 4] if not fright else body)
    c.line([top, right, bot, left, top], 0.035, mix(body, WHITE, 0.6), 255)
    c.circle(0, 0, 0.27, mix(body, (0, 0, 0), 0.55) if not fright else body)
    return _face(c, col, fright)


def orbiter(k, col, fright=None):
    c = Canvas()
    body = fright[0] if fright else col
    # back half of the ring, sphere, front half of the ring
    tilt = -0.45
    def ring_pts(a0, a1):
        out = []
        for i in range(25):
            t = a0 + (a1 - a0) * i / 24
            out.append(rot([(math.cos(t) * 0.70, math.sin(t) * 0.22)], tilt)[0])
        return out
    c.line(ring_pts(math.pi, 2 * math.pi), 0.06, mix(body, (0, 0, 0), 0.2), 255)
    c.circle(0, 0, 0.44, body)
    c.circle(-0.12, -0.14, 0.18, mix(body, WHITE, 0.45), 160)
    c.circle(0, 0, 0.27, mix(body, (0, 0, 0), 0.55) if not fright else body)
    c.line(ring_pts(0, math.pi), 0.06, mix(body, WHITE, 0.35), 255)
    for i in range(3):
        t = k * (2 * math.pi / 3) + i * 2 * math.pi / 3
        bx, by = rot([(math.cos(t) * 0.70, math.sin(t) * 0.22)], tilt)[0]
        if math.sin(t) > 0 or True:
            c.circle(bx, by, 0.075, mix(body, WHITE, 0.6))
    return _face(c, col, fright)


def hexer(k, col, fright=None):
    c = Canvas()
    body = fright[0] if fright else col
    c.poly(regular(6, 0.62, math.pi / 6), body)
    c.poly(regular(6, 0.50, math.pi / 6), mix(body, (0, 0, 0), 0.30) if not fright else body)
    ang = k * (2 * math.pi / 3) - math.pi / 2
    tri = regular(3, 0.46, ang)
    c.line(tri + [tri[0]], 0.05, mix(body, WHITE, 0.5), 255)
    c.circle(0, 0, 0.26, mix(body, (0, 0, 0), 0.55) if not fright else body)
    return _face(c, col, fright)


def _face(c, col, fright):
    if not fright:
        return _enemy_finish(c, col)
    body, mark = fright
    # frightened face: two dots and a zig-zag mouth, light rim
    c.circle(-0.14, -0.10, 0.06, mark)
    c.circle(0.14, -0.10, 0.06, mark)
    c.line([(-0.24, 0.14), (-0.12, 0.06), (0.0, 0.14), (0.12, 0.06), (0.24, 0.14)], 0.05, mark)
    return _enemy_finish(c, FRIGHT_RIM if body == FRIGHT else WHITE)


ENEMY_FNS = [spiker, prism, orbiter, hexer]


def eye_white():
    c = Canvas()
    c.circle(0, 0, 0.9, WHITE)
    return c.result()


def eye_pupil():
    c = Canvas()
    c.circle(0, 0, 0.9, VISOR)
    c.circle(-0.3, -0.3, 0.22, WHITE, 200)
    return c.result()


# ---------------------------------------------------------------- items

def pellet(size):
    c = Canvas(size)
    c.poly([(0, -0.34), (0.34, 0), (0, 0.34), (-0.34, 0)], (255, 236, 190))
    c.poly([(0, -0.16), (0.16, 0), (0, 0.16), (-0.16, 0)], WHITE)
    c.glow(GOLD, 0.30, 0.9)
    return c.result()


def power_orb(k):
    c = Canvas()
    c.circle(0, 0, 0.34, mix(PURPLE, WHITE, 0.3))
    c.circle(0, 0, 0.24, (255, 244, 214))
    c.circle(-0.08, -0.09, 0.08, WHITE)
    for i in range(3):
        a0 = k * 120.0 + i * 120.0
        c.ring(0, 0, 0.52, 0.06, CYAN, 255, a0, a0 + 60.0)
    c.glow(PURPLE, 0.22, 1.4)
    return c.result()


def bonus_gem(tier):
    col = BONUS[tier]
    c = Canvas()
    light, dark = mix(col, WHITE, 0.45), mix(col, (0, 0, 0), 0.35)
    if tier == 0:      # triangle gem
        pts = regular(3, 0.56, -math.pi / 2, cy=0.08)
    elif tier == 1:    # coin with a star
        pts = regular(24, 0.50)
    elif tier == 2:    # hexagon emerald
        pts = regular(6, 0.54)
    elif tier == 3:    # tall diamond
        pts = [(0, -0.62), (0.40, 0), (0, 0.62), (-0.40, 0)]
    elif tier == 4:    # octagon
        pts = regular(8, 0.54, math.pi / 8)
    elif tier == 5:    # pentagon
        pts = regular(5, 0.56, -math.pi / 2, cy=0.04)
    elif tier == 6:    # cross crystal
        a, b = 0.20, 0.56
        pts = [(-a, -b), (a, -b), (a, -a), (b, -a), (b, a), (a, a), (a, b), (-a, b), (-a, a), (-b, a), (-b, -a), (-a, -a)]
    else:              # star cut
        pts = []
        for i in range(10):
            rr = 0.60 if i % 2 == 0 else 0.28
            a = -math.pi / 2 + i * math.pi / 5
            pts.append((math.cos(a) * rr, math.sin(a) * rr))
    c.poly(pts, dark)
    inner = [(x * 0.72, y * 0.72 - 0.03) for x, y in pts]
    c.poly(inner, col)
    if tier == 1:
        star = []
        for i in range(10):
            rr = 0.26 if i % 2 == 0 else 0.11
            a = -math.pi / 2 + i * math.pi / 5
            star.append((math.cos(a) * rr, math.sin(a) * rr))
        c.poly(star, light)
    # facet glint
    c.poly([(-0.20, -0.26), (0.02, -0.30), (-0.10, -0.06)], WHITE, 200)
    c.line(pts + [pts[0]], 0.035, light, 255)
    c.glow(col, 0.2, 1.2)
    return c.result()


# ---------------------------------------------------------------- effects

def fx_glow():
    size = F
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    d = np.sqrt((x - size / 2 + 0.5) ** 2 + (y - size / 2 + 0.5) ** 2) / (size / 2)
    a = np.clip(1.0 - d, 0, 1) ** 2.2
    out = np.zeros((size, size, 4), np.uint8)
    out[..., :3] = 255
    out[..., 3] = (a * 255).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


def fx_spark():
    c = Canvas()
    c.poly([(0, -0.9), (0.12, -0.12), (0.9, 0), (0.12, 0.12), (0, 0.9), (-0.12, 0.12), (-0.9, 0), (-0.12, -0.12)], WHITE)
    c.glow(WHITE, 0.12, 1.0)
    return c.result()


def fx_ring():
    c = Canvas()
    c.ring(0, 0, 0.86, 0.07, WHITE)
    c.glow(WHITE, 0.06, 1.0)
    return c.result()


def fx_shard():
    c = Canvas()
    c.poly([(0.7, 0), (-0.5, 0.45), (-0.3, 0), (-0.5, -0.45)], WHITE)
    return c.result()


def fx_confetti():
    c = Canvas()
    c.poly([(-0.6, -0.3), (0.6, -0.3), (0.6, 0.3), (-0.6, 0.3)], WHITE)
    return c.result()


# ---------------------------------------------------------------- UI icons

def icon_crown():
    c = Canvas()
    pts = [(-0.62, 0.36), (-0.66, -0.30), (-0.32, 0.02), (0, -0.50), (0.32, 0.02), (0.66, -0.30), (0.62, 0.36)]
    c.poly(pts, mix(GOLD, (0, 0, 0), 0.2))
    c.poly([(x * 0.86, y * 0.86 + 0.02) for x, y in pts], GOLD)
    c.poly([(-0.62, 0.36), (0.62, 0.36), (0.58, 0.52), (-0.58, 0.52)], mix(GOLD, WHITE, 0.3))
    for x, y in [(-0.66, -0.30), (0, -0.50), (0.66, -0.30)]:
        c.circle(x, y - 0.06, 0.08, WHITE)
    c.circle(0, 0.18, 0.09, MAGENTA)
    c.glow(GOLD, 0.16, 1.2)
    return c.result()


def icon_broken():
    c = Canvas()
    hexa = regular(6, 0.60, math.pi / 6)
    left = [p for p in hexa if p[0] <= 0.01]
    c.poly([(0.02, -0.62), (-0.10, -0.2), (0.06, 0.05), (-0.06, 0.62)] + sorted(left, key=lambda p: -p[1]), MAGENTA)
    right = [p for p in hexa if p[0] >= -0.01]
    c.poly([(0.14, -0.62), (0.02, -0.2), (0.18, 0.05), (0.06, 0.62)] + sorted(right, key=lambda p: p[1]), mix(MAGENTA, (0, 0, 0), 0.25))
    c.circle(-0.18, 0.0, 0.12, VISOR)
    c.glow(MAGENTA, 0.16, 1.2)
    return c.result()


def icon_life():
    body = player_body(0.0)
    det = player_detail(0.0, flame=False)
    tint = Image.new("RGBA", body.size, CYAN + (255,))
    b = Image.fromarray((np.asarray(body, np.float32) * np.asarray(tint, np.float32) / 255.0).astype(np.uint8), "RGBA")
    return Image.alpha_composite(b, det)


# ---------------------------------------------------------------- environment tileset
T = 64


def env_floor(variant):
    """Near-black floor with a faint circuit grid; four variants."""
    rng = np.random.RandomState(100 + variant)
    c = Canvas(T)
    c.poly([(-1, -1), (1, -1), (1, 1), (-1, 1)], BG)
    c.line([(-1, -0.995), (1, -0.995)], 0.02, ELECTRIC, 22)
    c.line([(-0.995, -1), (-0.995, 1)], 0.02, ELECTRIC, 22)
    for (x, y) in [(-1, -1), (1, -1), (-1, 1), (1, 1)]:
        c.circle(x * 0.98, y * 0.98, 0.06, PURPLE, 70)
    if variant > 0:
        x = rng.choice([-0.62, 0.62])
        y = rng.choice([-0.62, 0.62])
        c.line([(x, -1), (x, y), (-x * 0.2, y)], 0.025, PURPLE if variant % 2 else ELECTRIC, 26)
        c.circle(-x * 0.2, y, 0.05, CYAN, 40)
    return c.result()


def env_wall_fill():
    """Tinted wall interior: dark core with diagonal hatching (white, tinted by the level colour)."""
    c = Canvas(T)
    c.poly([(-1, -1), (1, -1), (1, 1), (-1, 1)], (40, 40, 48))
    for i in range(-4, 5):
        o = i * 0.5
        c.line([(-1 + o, 1), (1 + o, -1)], 0.05, (90, 90, 104), 255)
    return c.result()


def env_gate():
    c = Canvas(T)
    c.poly([(-1, -0.16), (1, -0.16), (1, 0.16), (-1, 0.16)], MAGENTA)
    c.poly([(-1, -0.05), (1, -0.05), (1, 0.05), (-1, 0.05)], WHITE)
    c.glow(MAGENTA, 0.22, 1.4)
    return c.result()


def env_house():
    c = Canvas(T)
    c.poly([(-1, -1), (1, -1), (1, 1), (-1, 1)], (20, 12, 46))
    for hx in regular(6, 0.5, math.pi / 6):
        pass
    c.line(regular(6, 0.55, math.pi / 6) + [regular(6, 0.55, math.pi / 6)[0]], 0.03, MAGENTA, 50)
    return c.result()


# ---------------------------------------------------------------- backgrounds

def bg_menu(w=720, h=1280):
    rng = np.random.RandomState(7)
    y = np.linspace(0, 1, h, dtype=np.float32)[:, None]
    x = np.linspace(0, 1, w, dtype=np.float32)[None, :]
    top = np.array((3, 4, 12), np.float32)
    mid = np.array((14, 12, 48), np.float32)
    hor = np.array((70, 20, 96), np.float32)
    horizon = 0.64
    k = np.clip(y / horizon, 0, 1)
    img = top + (mid - top) * k[..., None] ** 1.4
    img = np.broadcast_to(img, (h, w, 3)).copy()
    # horizon glow
    g = np.exp(-((y - horizon) / 0.06) ** 2) * (0.55 + 0.45 * np.exp(-((x - 0.5) / 0.35) ** 2))
    img += (hor - img) * np.clip(g, 0, 1)[..., None]
    # floor below the horizon
    below = y > horizon
    img = np.where(below[..., None], img * 0.55 + np.array((4, 4, 16), np.float32) * 0.45, img)
    # stars
    n = 140
    sx = rng.randint(0, w, n)
    sy = rng.randint(0, int(h * horizon * 0.95), n)
    sv = rng.uniform(60, 220, n)
    for i in range(n):
        img[sy[i], sx[i]] = np.maximum(img[sy[i], sx[i]], sv[i])
    base = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    # perspective grid (drawn at 2x for smooth lines)
    gl = Image.new("RGBA", (w * 2, h * 2), (0, 0, 0, 0))
    d = ImageDraw.Draw(gl)
    hy = horizon * h * 2
    cx = w
    for i in range(-14, 15):
        x0 = cx + i * w * 0.30
        d.line([(cx + i * 6, hy), (x0, h * 2)], fill=PURPLE + (110,), width=3)
    for j in range(1, 16):
        t = (j / 15.0) ** 2.2
        yy = hy + (h * 2 - hy) * t
        d.line([(0, yy), (w * 2, yy)], fill=ELECTRIC + (int(40 + 110 * t),), width=3)
    gl = gl.resize((w, h), Image.LANCZOS)
    glow = gl.filter(ImageFilter.GaussianBlur(6))
    base = Image.alpha_composite(base, glow)
    base = Image.alpha_composite(base, gl)
    # neon arena rings above the horizon
    rl = Image.new("RGBA", (w * 2, h * 2), (0, 0, 0, 0))
    d = ImageDraw.Draw(rl)
    ccx, ccy = w, hy - h * 0.34
    for i, (rad, col, a) in enumerate([(w * 0.62, MAGENTA, 150), (w * 0.50, PURPLE, 110), (w * 0.38, ELECTRIC, 90)]):
        pts = [(ccx + math.cos(math.pi / 6 + j * math.pi / 3) * rad, ccy + math.sin(math.pi / 6 + j * math.pi / 3) * rad) for j in range(6)]
        d.line(pts + [pts[0]], fill=col + (a,), width=4, joint="curve")
    rl = rl.resize((w, h), Image.LANCZOS)
    base = Image.alpha_composite(base, rl.filter(ImageFilter.GaussianBlur(10)))
    base = Image.alpha_composite(base, rl)
    return base.convert("RGB")


def bg_game(w=360, h=640):
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt(((x - w / 2) / (w * 0.75)) ** 2 + ((y - h * 0.45) / (h * 0.7)) ** 2)
    c0 = np.array((10, 11, 36), np.float32)
    c1 = np.array((3, 3, 10), np.float32)
    k = np.clip(d, 0, 1)[..., None] ** 1.3
    img = c0 + (c1 - c0) * k
    return Image.fromarray(img.astype(np.uint8), "RGB")


# ---------------------------------------------------------------- D-pad
# One small sheet (512 x 256): disc (256), chevron (128, points right, white:
# tinted in game), glow (128). All D-pad drawing is one batch.

def dpad_sheet():
    sheet = Image.new("RGBA", (512, 256), (0, 0, 0, 0))
    c = Canvas(256)
    c.circle(0, 0, 0.98, (3, 4, 12), 150)
    c.ring(0, 0, 0.96, 0.025, ELECTRIC, 160)
    c.ring(0, 0, 0.30, 0.016, PURPLE, 100)
    for k in range(4):
        a = k * 90.0 + 45.0
        c.ring(0, 0, 0.66, 0.008, ELECTRIC, 60, a - 8.0, a + 8.0)
    sheet.paste(c.result(), (0, 0))
    a = Canvas(128)
    a.line([(-0.30, -0.55), (0.30, 0.0), (-0.30, 0.55)], 0.16, WHITE)
    sheet.paste(a.result(), (256, 0))
    sheet.paste(fx_glow().resize((128, 128), Image.LANCZOS), (384, 0))
    return sheet


# ---------------------------------------------------------------- packing

def pack(frames, cols, cell):
    rows = (len(frames) + cols - 1) // cols
    sheet = Image.new("RGBA", (cols * cell, rows * cell), (0, 0, 0, 0))
    rects = {}
    for i, (name, img) in enumerate(frames):
        x, y = (i % cols) * cell, (i // cols) * cell
        sheet.paste(img, (x, y))
        rects[name] = [x, y, cell, cell]
    return sheet, rects


def main():
    frames = []
    for i in range(6):
        frames.append(("player_body_%d" % i, player_body(i / 6.0)))
    for i in range(6):
        frames.append(("player_detail_%d" % i, player_detail(i / 6.0)))
    frames.append(("player_detail_idle", player_detail(0.0, flame=False)))
    # up-facing copies (the game draws right, left and down by mirroring and
    # transposing these frames; up needs its own, see Art.draw_facing)
    for i in range(6):
        frames.append(("player_body_%d_up" % i, player_body(i / 6.0).rotate(90)))
        frames.append(("player_detail_%d_up" % i, player_detail(i / 6.0).rotate(90)))
    frames.append(("player_detail_idle_up", player_detail(0.0, flame=False).rotate(90)))
    for i in range(8):
        frames.append(("player_death_%d" % i, player_death(i / 8.0)))
    for i in range(4):
        frames.append(("power_aura_%d" % i, power_aura(i / 4.0)))
    for e, fn in enumerate(ENEMY_FNS):
        for i in range(6):
            frames.append(("enemy_%d_%d" % (e, i), fn(i / 6.0, ENEMY[e])))
        frames.append(("enemy_%d_fright" % e, fn(0.0, ENEMY[e], (FRIGHT, FRIGHT_RIM))))
        frames.append(("enemy_%d_flash" % e, fn(0.0, ENEMY[e], ((236, 238, 255), (255, 77, 122)))))
    frames.append(("eye_white", eye_white()))
    frames.append(("eye_pupil", eye_pupil()))
    for i in range(6):
        frames.append(("power_orb_%d" % i, power_orb(i / 6.0)))
    for t in range(8):
        frames.append(("bonus_%d" % t, bonus_gem(t)))
    frames += [("fx_glow", fx_glow()), ("fx_spark", fx_spark()), ("fx_ring", fx_ring()),
               ("fx_shard", fx_shard()), ("fx_confetti", fx_confetti()),
               ("icon_crown", icon_crown()), ("icon_broken", icon_broken()), ("icon_life", icon_life())]
    sheet, rects = pack(frames, COLS, F)

    env = [("floor_%d" % v, env_floor(v)) for v in range(4)]
    env += [("wall_fill", env_wall_fill()), ("gate", env_gate()), ("house", env_house())]
    env_sheet, env_rects = pack(env, 4, T)

    out_s = os.path.join(ROOT, "assets", "sprites")
    out_e = os.path.join(ROOT, "assets", "env")
    out_u = os.path.join(ROOT, "assets", "ui")
    for d in (out_s, out_e, out_u):
        os.makedirs(d, exist_ok=True)
    sheet.save(os.path.join(out_s, "actors.png"), optimize=True)
    pellet(32).save(os.path.join(out_s, "pellet.png"), optimize=True)
    env_sheet.save(os.path.join(out_e, "env.png"), optimize=True)
    bg_menu().save(os.path.join(out_u, "bg_menu.png"), optimize=True)
    bg_game().save(os.path.join(out_u, "bg_game.png"), optimize=True)
    dpad_sheet().save(os.path.join(out_u, "dpad.png"), optimize=True)
    # Frame map as GDScript (plain .json files are not exported by default).
    def gd_dict(d):
        return "{\n" + "".join('\t"%s": Rect2(%d, %d, %d, %d),\n' % (k, *d[k]) for k in sorted(d)) + "}"
    with open(os.path.join(ROOT, "src", "view", "atlas_frames.gd"), "w") as f:
        f.write("class_name AtlasFrames\n## GENERATED by tools/art/gen_art.py - do not edit.\n"
                "## Frame rectangles in assets/sprites/actors.png and assets/env/env.png.\n\n"
                "const FRAME := %d\nconst ENV_TILE := %d\n\nconst ACTORS := %s\n\nconst ENV := %s\n"
                % (F, T, gd_dict(rects), gd_dict(env_rects)))
    print("actors %dx%d (%d frames), env %dx%d" % (sheet.size[0], sheet.size[1], len(frames), env_sheet.size[0], env_sheet.size[1]))


if __name__ == "__main__":
    main()
