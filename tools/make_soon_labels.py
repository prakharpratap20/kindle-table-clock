#!/usr/bin/env python3
"""Draw clock/fonts/soon/1.png to 60.png: "Starts in 42 min", beside a match in its last hour (needs Pillow).

Images because white text drawn by FBInk comes out black on the Kindle.
As wide as draw_matches in clock.sh works out: the text at 60 px, and 18 px on each side.
"""
import os
from PIL import Image, ImageDraw, ImageFont

PX, H, S = 60, 58, 4            # text size as FBInk counts it, height, supersampling
FONTS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "clock", "fonts")
font = ImageFont.truetype(os.path.join(FONTS, "Outfit-SemiBold.ttf"), PX / 1.26 * S)
os.makedirs(os.path.join(FONTS, "soon"), exist_ok=True)
for n in range(1, 61):
    t = f"Starts in {n} min"; w = round(font.getlength(t) / S) + 36
    im = Image.new("L", (w * S, H * S), 255); d = ImageDraw.Draw(im)
    d.rounded_rectangle((0, 0, w * S - 1, H * S - 1), 12 * S, fill=0)
    d.text((w * S / 2, (H / 2 + PX * .278) * S), t, font=font, fill=255, anchor="ms")
    im.resize((w, H), Image.LANCZOS).save(os.path.join(FONTS, "soon", f"{n}.png"), optimize=True)
