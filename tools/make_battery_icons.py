#!/usr/bin/env python3
"""Draw clock/fonts/battery/LEVEL.png and LEVELc.png (being charged), the battery in the date line (needs Pillow).

LEVEL is 0, 5 ... 100: the part of the battery that is filled.
"""
import os
from PIL import Image, ImageDraw

W, H, S = 76, 42, 8             # size (BIC in clock.sh), supersampling
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "clock", "fonts", "battery")
os.makedirs(OUT, exist_ok=True)
BOLT = [(37, 4), (20, 23), (31, 23), (28, 38), (47, 17), (35, 17)]
for level in range(0, 101, 5):
    for charging in (False, True):
        im = Image.new("L", (W * S, H * S), 255)
        d = ImageDraw.Draw(im)
        r = lambda x0, y0, x1, y1, q, c: d.rounded_rectangle([x0 * S, y0 * S, x1 * S - 1, y1 * S - 1], q * S, fill=c)
        r(66, 13, 76, 29, 4, 0)                         # the contact
        r(0, 0, 70, 42, 11, 0); r(5, 5, 65, 37, 7, 255)
        if level:
            fill = Image.new("L", im.size, 0)           # the charge, cut off straight at its end
            ImageDraw.Draw(fill).rounded_rectangle([9 * S, 9 * S, 61 * S - 1, 33 * S - 1], 4 * S, fill=255)
            fill.paste(0, (round((9 + 52 * level / 100) * S), 0, W * S, H * S)); im.paste(0, (0, 0), fill)
        if charging:
            p = [(x * S, y * S) for x, y in BOLT]
            d.line(p + p[:2], fill=255, width=9 * S, joint="curve"); d.polygon(p, fill=0)
        im.resize((W, H), Image.LANCZOS).save(os.path.join(OUT, f"{level}{'c' if charging else ''}.png"), optimize=True)
