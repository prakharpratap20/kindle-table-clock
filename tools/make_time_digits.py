#!/usr/bin/env python3
"""Draw clock/fonts/time/*.png and big/*.png, the digits of the time on the main screen and of the stopwatch and timer (needs Pillow).

Images, because FBInk cannot place text this large so close to the top edge of the
screen: the empty part of the font's line above the digits would be outside it.
"""
import os
from PIL import Image, ImageDraw, ImageFont

S = 4                           # supersampling
FONTS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "clock", "fonts")
# folder, font size, width of a digit (DIGW in clock.sh, .4 em) and of the colon (COLW, .19 em), image height, the baseline in it
for folder, em, dw, cw, h, base in (("time", 482, 193, 91, 347, 342), ("big", 620, 248, 117, 450, 442), ("huge", 780, 312, 148, 564, 555)):      # big: the stopwatch and the timer; huge: the countdown
    font = ImageFont.truetype(os.path.join(FONTS, "BebasNeue-Regular.ttf"), em * S)
    os.makedirs(os.path.join(FONTS, folder), exist_ok=True)
    for c in "0123456789:":
        w = cw if c == ":" else dw
        im = Image.new("L", (w * S, h * S), 255)
        ImageDraw.Draw(im).text((w * S / 2, base * S), c, font=font, fill=0, anchor="ms")
        im.resize((w, h), Image.LANCZOS).save(os.path.join(FONTS, folder, ("colon" if c == ":" else c) + ".png"))
