#!/usr/bin/env python3
"""Draw clock/fonts/news.png, the newspaper on the news button (needs Pillow)."""
import os
from PIL import Image, ImageDraw

SIZE, S = 72, 8                 # final px, supersampling
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "clock", "fonts", "news.png")
im = Image.new("L", (SIZE * S, SIZE * S), 255)
d = ImageDraw.Draw(im)
r = lambda x0, y0, x1, y1, q, c=0: d.rounded_rectangle([x0 * S, y0 * S, x1 * S - 1, y1 * S - 1], q * S, fill=c)
r(2, 8, 72, 64, 9)              # page
r(8, 14, 66, 58, 4, 255)
r(15, 21, 37, 40, 1)            # picture
for y in (21, 34):              # text beside it, and a line below
    r(43, y, 59, y + 6, 1)
r(15, 46, 59, 52, 1)
im.resize((SIZE, SIZE), Image.LANCZOS).save(OUT)
