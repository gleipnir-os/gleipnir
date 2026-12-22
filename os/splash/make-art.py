#!/usr/bin/env python3
"""Source of os/splash/gleipnir-splash.png (560x300, white on black, for landscape boot screens).

Three silk ribbons drawn as tapered blades, bound in the middle by a crossed tie.
Needs pycairo and Pillow; it is not run by the image build (the PNG is committed).
usage: make-art.py out.png
"""
import math, sys
import cairo
from PIL import Image

W, H = 560, 300

def blade(c, p0, p1, ctrl, thick, e0, e1, n=300, extra=0.0):
    norm = (e0 / (e0 + e1)) ** e0 * (e1 / (e0 + e1)) ** e1
    def q(t):
        return ((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * ctrl[0] + t * t * p1[0],
                (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * ctrl[1] + t * t * p1[1])
    a, b = [], []
    for k in range(n + 1):
        t = k / n
        x, y = q(t)
        xa, ya = q(max(t - 1e-3, 0)); xb, yb = q(min(t + 1e-3, 1))
        dx, dy = xb - xa, yb - ya; l = math.hypot(dx, dy); nx, ny = -dy / l, dx / l
        u = min(max(t, 1e-6), 1 - 1e-6)
        h = thick * (u ** e0) * ((1 - u) ** e1) / norm / 2 + extra
        a.append((x + nx * h, y + ny * h)); b.append((x - nx * h, y - ny * h))
    c.new_path(); c.move_to(*a[0])
    for p in a[1:] + b[::-1]:
        c.line_to(*p)
    c.close_path()

s = cairo.ImageSurface(cairo.FORMAT_ARGB32, W, H); c = cairo.Context(s)
c.set_source_rgb(0, 0, 0); c.paint()
for p0, p1, ctrl, t, e0, e1 in (((28, 122), (530, 96), (280, 70), 36, 1.0, 0.55),
                                ((62, 160), (548, 150), (300, 128), 42, 0.8, 0.8),
                                ((22, 198), (505, 206), (260, 212), 30, 1.1, 0.55)):
    blade(c, p0, p1, ctrl, t, e0, e1); c.set_source_rgb(1, 1, 1); c.fill()
cx, cy = 272, 158
for p0, p1, ctrl in (((cx - 56, cy - 90), (cx + 46, cy + 86), (cx - 28, cy + 4)),
                     ((cx + 56, cy - 90), (cx - 46, cy + 86), (cx + 28, cy + 4))):
    blade(c, p0, p1, ctrl, 28, 0.3, 0.3, extra=8); c.set_source_rgb(0, 0, 0); c.fill()
    blade(c, p0, p1, ctrl, 28, 0.3, 0.3); c.set_source_rgb(1, 1, 1); c.fill()
tmp = sys.argv[1] + ".tmp.png"
s.write_to_png(tmp)
Image.open(tmp).convert("RGBA").save(sys.argv[1])
