#!/usr/bin/env python3
"""Draw clock/fonts/frames/WIDTHxHEIGHT.png, the rounded frames of the sections, and buttons/, the same filled black (needs Pillow).

One image per size used by layout() and view_story() in clock.sh: a single drawing call each.
"""
import os
from PIL import Image, ImageDraw

LINE, R, S = 4, 24, 4           # line width, corner radius, supersampling
SIZES = [(902, h) for h in (464, 402, 212, 366, 586)] + [(1436, 174), (1436, 586), (1436, 324), (1436, 320), (1436, 142), (1436, 908), (330, 60)] + \
        [(352, 120), (713, 150), (1436, 150), (231, 150), (260, 200)] + \
        [(524, h) for h in (464, 285, 286, 433, 876, 346, 348, 525, 1060)]
BLACK = [(352, 120), (713, 150), (1436, 150), (231, 150), (290, 66)]
FONTS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "clock", "fonts")
for folder, w, h in [("frames", *s) for s in SIZES] + [("buttons", *s) for s in BLACK]:
    os.makedirs(os.path.join(FONTS, folder), exist_ok=True)
    im = Image.new("L", (w * S, h * S), 255)
    ImageDraw.Draw(im).rounded_rectangle((0, 0, w * S - 1, h * S - 1), R * S, outline=0, width=LINE * S, fill=0 if folder == "buttons" else 255)
    im.resize((w, h), Image.LANCZOS).save(os.path.join(FONTS, folder, f"{w}x{h}.png"), optimize=True)
