#!/usr/bin/env python3
"""Draw clock/fonts/calendar.png, the symbol in the date line (needs Pillow)."""
import os
from PIL import Image, ImageDraw

SIZE, OUTPX, S = 42, 49, 16     # drawn in 42 units, final px (DIC in clock.sh), supersampling
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "clock", "fonts", "calendar.png")
im = Image.new("L", (SIZE * S, SIZE * S), 255)
d = ImageDraw.Draw(im)
r = lambda x0, y0, x1, y1, q, c=0: d.rounded_rectangle([x0 * S, y0 * S, x1 * S - 1, y1 * S - 1], q * S, fill=c)
r(2, 5, 40, 41, 7)              # page: outline, then the inside below a solid header
r(6, 17, 38 - 2, 37, 3, 255)
for x in (12, 26):              # rings, with a white gap around them
    r(x - 2, 0, x + 6, 12, 3, 255)
    r(x, 0, x + 4, 10, 2)
for y in (21, 29):              # days
    for x in (10, 19, 28):
        r(x, y, x + 4, y + 4, 1)
im.resize((OUTPX, OUTPX), Image.LANCZOS).save(OUT)
