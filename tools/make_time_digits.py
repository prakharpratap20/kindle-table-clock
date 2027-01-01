#!/usr/bin/env python3
"""Draw clock/fonts/time/*.png, the digits of the time on the main screen (needs Pillow).

Images, because FBInk cannot place text this large so close to the top edge of the
screen: the empty part of the font's line above the digits would be outside it.
"""
import os
from PIL import Image, ImageDraw, ImageFont

EM, S = 500, 4                  # font size, supersampling; a digit is .4 em wide (DIGW in clock.sh), the colon .188 (COLW)
FONTS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "clock", "fonts")
H, BASE = 360, 355              # image height, and the baseline in it
font = ImageFont.truetype(os.path.join(FONTS, "BebasNeue-Regular.ttf"), EM * S)
os.makedirs(os.path.join(FONTS, "time"), exist_ok=True)
for c in "0123456789:":
    w = 94 if c == ":" else 200
    im = Image.new("L", (w * S, H * S), 255)
    ImageDraw.Draw(im).text((w * S / 2, BASE * S), c, font=font, fill=0, anchor="ms")
    im.resize((w, H), Image.LANCZOS).save(os.path.join(FONTS, "time", ("colon" if c == ":" else c) + ".png"))
