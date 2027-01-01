#!/usr/bin/env python3
"""Draw clock/fonts/live.png, the badge of a match being played (needs Pillow).

An image because white text drawn by FBInk comes out black on the Kindle.
"""
import os
from PIL import Image, ImageDraw, ImageFont

W, H, S = 108, 46, 8            # final px (LIVEW in clock.sh), supersampling
FONTS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "clock", "fonts")
im = Image.new("L", (W * S, H * S), 255)
d = ImageDraw.Draw(im)
d.rounded_rectangle([0, 0, W * S - 1, H * S - 1], 10 * S, fill=0)
d.text((W * S / 2, H * S / 2 + 12.3 * S), "LIVE", font=ImageFont.truetype(os.path.join(FONTS, "Outfit-SemiBold.ttf"), 35 * S), fill=255, anchor="ms")
im.resize((W, H), Image.LANCZOS).save(os.path.join(FONTS, "live.png"))
