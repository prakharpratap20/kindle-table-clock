#!/usr/bin/env python3
"""Draw clock/fonts/news.png (a newspaper, beside the headline) and holiday.png (a palm tree, beside the next holiday). Needs Pillow."""
import math, os
from PIL import Image, ImageDraw

S = 16      # supersampling
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "clock", "fonts")


def icon(name, size, px, draw):       # drawn in size units, saved at px
    im = Image.new("L", (size * S, size * S), 255); draw(ImageDraw.Draw(im))
    im.resize((px, px), Image.LANCZOS).save(os.path.join(OUT, name))


def news(d):
    r = lambda x0, y0, x1, y1, q, c=0: d.rounded_rectangle([x0 * S, y0 * S, x1 * S - 1, y1 * S - 1], q * S, fill=c)
    r(30, 13, 46, 43, 5); r(34, 17, 42, 39, 2, 255)          # the page behind
    r(1, 5, 37, 43, 5); r(5, 9, 33, 39, 2, 255)              # the front page
    r(9, 13, 29, 18, 1)                                      # its title, picture and text
    r(9, 22, 18, 35, 1)
    for y in (22, 27, 32): r(21, y, 29, y + 3, 1)


def holiday(d):
    p = lambda q: [(x * S, y * S) for x, y in q]
    d.pieslice([4 * S, 35 * S, 44 * S, 57 * S], 180, 360, fill=0)       # the island
    for i in range(41):                                                  # the trunk, bent, wider at the foot
        t = i / 40; x, y, w = 27 - 6 * math.sin(t * 1.5), 13 + 24 * t, 1.7 + 1.3 * t
        d.ellipse([(x - w) * S, (y - w) * S, (x + w) * S, (y + w) * S], fill=0)
    for a, l, b in ((-160, 20, 9), (-115, 13, 5), (-62, 14, 5), (-20, 19, 9), (165, 16, 13), (15, 15, 13)):      # leaves that hang down: angle, length, drop
        up, low = [], []
        for i in range(21):
            t = i / 20; x = 27 + l * t * math.cos(math.radians(a)); y = 12 + l * t * math.sin(math.radians(a)) + b * t * t
            h = 2.5 * math.sin(math.pi * (t * .9 + .1)); up.append((x, y - h)); low.append((x, y + h))
        d.polygon(p(up + low[::-1]), fill=0)


icon("news.png", 48, 64, news)
icon("holiday.png", 48, 104, holiday)
