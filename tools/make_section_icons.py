#!/usr/bin/env python3
"""Draw clock/fonts/news.png (a newspaper, beside the headline) and holiday.png (a party popper, beside the date of the next holiday). Needs Pillow."""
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
    p = lambda *q: [(x * S, y * S) for x, y in q]
    dot = lambda x, y, q: d.ellipse([(x - q) * S, (y - q) * S, (x + q) * S, (y + q) * S], fill=0)
    d.polygon(p((3, 45), (15, 16), (32, 33)), fill=0)        # the cone, with two white stripes
    for a, b in (((9.6, 29), (19.2, 38.4)), ((6.6, 36.4), (12, 41.6))): d.line(p(a, b), fill=255, width=int(2.4 * S))
    dot(3.6, 44.2, 1.8)
    for a in (-80, -45, -10):                                # what flies out of it
        c, s = math.cos(math.radians(a)), math.sin(math.radians(a)); x, y = 25, 23
        d.line(p((x + 6 * c, y + 6 * s), (x + 15 * c, y + 15 * s)), fill=0, width=int(3.4 * S))
        for k in (6, 15): dot(x + k * c, y + k * s, 1.7)
    for x, y in ((20, 4.5), (43.5, 28), (43, 5), (34, 3.5), (44.5, 14)): dot(x, y, 2.4)


icon("news.png", 48, 92, news)
icon("holiday.png", 48, 60, holiday)
