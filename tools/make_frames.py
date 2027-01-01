#!/usr/bin/env python3
"""Draw clock/fonts/frames/WIDTHxHEIGHT.png, the rounded frames of the sections (needs Pillow).

One image per size used by layout() and view_story() in clock.sh: a single drawing call each.
"""
import os
from PIL import Image, ImageDraw

LINE, R, S = 4, 24, 4           # line width, corner radius, supersampling
SIZES = [(902, h) for h in (464, 402, 212, 366, 586)] + [(1436, 174), (1436, 586), (1436, 324), (1436, 320), (1436, 142), (1436, 800), (713, 98), (330, 60)] + \
        [(524, h) for h in (464, 285, 286, 433, 876, 346, 348, 525, 1060)]
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "clock", "fonts", "frames")
os.makedirs(OUT, exist_ok=True)
for w, h in SIZES:
    im = Image.new("L", (w * S, h * S), 255)
    ImageDraw.Draw(im).rounded_rectangle((0, 0, w * S - 1, h * S - 1), R * S, outline=0, width=LINE * S)
    im.resize((w, h), Image.LANCZOS).save(os.path.join(OUT, f"{w}x{h}.png"), optimize=True)
