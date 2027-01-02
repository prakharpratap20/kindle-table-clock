#!/usr/bin/env python3
"""Draw clock/fonts/frames/WIDTHxHEIGHT.png, the rounded frames of the sections, and buttons/, the same filled black (needs Pillow).

One image per size used by layout() and view_story() in clock.sh: a single drawing call each.
"""
import os
from PIL import Image, ImageDraw

LINE, R, S = 4, 24, 4           # line width, corner radius, supersampling
SIZES = [(902, h) for h in (464, 402, 212, 366, 586)] + [(1436, 174), (1436, 586), (1436, 324), (1436, 320), (1436, 142), (1436, 908), (330, 60)] + \
        [(352, 120), (713, 150), (1436, 150), (231, 150), (260, 200)] + \
        [(900, 614), (524, 198), (1436, 292), (1436, 130), (1436, 918), (713, 130), (230, 120), (1436, 120), (1436, 330), (713, 232), (713, 824), (472, 824), (1436, 824), (1436, 224), (713, 257)] + \
        [(524, h) for h in (464, 285, 286, 433, 876, 346, 348, 525, 1060)]
BLACK = [(352, 120), (713, 150), (1436, 150), (231, 150), (290, 66), (236, 66), (713, 130), (956, 120), (200, 174), (200, 138), (200, 113), (353, 255), (200, 209), (200, 165), (200, 136)]
FONTS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "clock", "fonts")
for folder, w, h in [("frames", *s) for s in SIZES] + [("buttons", *s) for s in BLACK]:
    os.makedirs(os.path.join(FONTS, folder), exist_ok=True)
    im = Image.new("L", (w * S, h * S), 255)
    ImageDraw.Draw(im).rounded_rectangle((0, 0, w * S - 1, h * S - 1), R * S, outline=0, width=LINE * S, fill=0 if folder == "buttons" else 255)
    im.resize((w, h), Image.LANCZOS).save(os.path.join(FONTS, folder, f"{w}x{h}.png"), optimize=True)
# The countdown's calendar, and the one of its own page: all cells in one image, columns x rows
os.makedirs(os.path.join(FONTS, "grids"), exist_ok=True)
for cols, rows, pw, ph, name in ((7, 4, 206, 182, ""), (7, 5, 206, 146, ""), (7, 6, 206, 121, ""), (4, 3, 361, 263, ""),
                                 (7, 4, 206, 217, "calendar"), (7, 5, 206, 173, "calendar"), (7, 6, 206, 144, "calendar")):
    im = Image.new("L", (1436 * S, (rows * ph - 8) * S), 255); d = ImageDraw.Draw(im)
    for k in range(cols * rows):
        x, y = k % cols * pw, k // cols * ph
        d.rounded_rectangle((x * S, y * S, (x + pw - (6 if cols == 7 else 8)) * S - 1, (y + ph - 8) * S - 1), R * S, outline=0, width=LINE * S)
    im.resize((1436, rows * ph - 8), Image.LANCZOS).save(os.path.join(FONTS, "grids", f"{name}{cols}x{rows}.png"), optimize=True)
# Behind a place in a league table
os.makedirs(os.path.join(FONTS, "badges"), exist_ok=True)
for size in (60, 46):
    for name, fill, line in (("black", 0, 0), ("line", 255, 0), ("grey", 204, 204)):
        im = Image.new("L", (size * S, size * S), 255)
        ImageDraw.Draw(im).rounded_rectangle((0, 0, size * S - 1, size * S - 1), 14 * S, outline=line, width=LINE * S, fill=fill)
        im.resize((size, size), Image.LANCZOS).save(os.path.join(FONTS, "badges", f"{name}{size}.png"), optimize=True)
# In the badges of the stopwatch and the timer beside the date: white on black
N = 46; K = N * S / 24
for name in ("stopwatch", "timer", "pause"):
    im = Image.new("L", (N * S, N * S), 0); d = ImageDraw.Draw(im)
    line = lambda *p, w=2.4: (d.line([v * K for v in p], fill=255, width=round(w * K)), [d.ellipse([(x - w / 2) * K, (y - w / 2) * K, (x + w / 2) * K, (y + w / 2) * K], fill=255) for x, y in zip(p[::2], p[1::2])])
    if name == "stopwatch":
        d.ellipse([3 * K, 5 * K, 21 * K, 23 * K], outline=255, width=round(2.4 * K)); line(12, 14, 12, 9.5); line(9.5, 1.5, 14.5, 1.5); line(12, 1.5, 12, 5); line(19.3, 5.7, 20.6, 4.4)
    elif name == "timer":          # an hourglass
        line(5, 2, 19, 2); line(5, 22, 19, 22); line(7, 2, 7, 6, 17, 18, 17, 22, w=2); line(17, 2, 17, 6, 7, 18, 7, 22, w=2); d.polygon([v * K for v in (9, 21, 15, 21, 12, 16.5)], fill=255)
    else: line(8, 5, 8, 19, w=4); line(16, 5, 16, 19, w=4)
    im.resize((N, N), Image.LANCZOS).save(os.path.join(FONTS, "badges", f"{name}.png"), optimize=True)
