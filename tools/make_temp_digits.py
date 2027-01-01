#!/usr/bin/env python3
"""Draw clock/fonts/temp/*.png, the temperature on the main screen (needs Pillow).

Images, because FBInk cannot place text this large so close to the top edge of the
screen (see make_time_digits.py). As wide as textw() in clock.sh says the character is.
"""
import os
from PIL import Image, ImageDraw, ImageFont

PX, S, H, BASE = 244, 4, 150, 143       # size as FBInk counts it, supersampling, image height, the baseline in it
FONTS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "clock", "fonts")
font = ImageFont.truetype(os.path.join(FONTS, "Outfit-Medium.ttf"), PX / 1.26 * S)
os.makedirs(os.path.join(FONTS, "temp"), exist_ok=True)
for c in "0123456789°−":
    w = round(font.getlength("-" if c == "−" else c) / S)
    im = Image.new("L", (w * S, H * S), 255)
    if c == "−": ImageDraw.Draw(im).text((w * S / 2, BASE * S), c, font=font, fill=0, anchor="ms")
    else: ImageDraw.Draw(im).text((0, BASE * S), c, font=font, fill=0, anchor="ls")
    im.resize((w, H), Image.LANCZOS).save(os.path.join(FONTS, "temp", {"°": "degree", "−": "minus"}.get(c, c) + ".png"))
