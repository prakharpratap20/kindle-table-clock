"""Regenerate clock/fonts/today/*.png: the highlighted 'today' cell of the calendar.

FBInk on the Kindle would not draw white TrueType text reliably, so today's date is
a small pre-rendered image (white number on a black rounded square).
Usage: python3 tools/make_today_images.py   (needs Pillow)
"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

FONTS = Path(__file__).resolve().parent.parent / "clock" / "fonts"
FONT = FONTS / "Outfit-SemiBold.ttf"
SIZES = {"landscape4": (104, 84), "landscape5": (86, 70), "landscape6": (72, 58),
         "small4": (72, 58), "small5": (58, 46), "small6": (48, 38)}     # with news
# square size, text px (FBInk px); sets by how many rows the month needs

def em_for_px(px):
    f = ImageFont.truetype(str(FONT), 1000)
    a, d = f.getmetrics()
    return round(px * 1000 / (a + d))

(FONTS / "today").mkdir(exist_ok=True)
for name, (size, px) in SIZES.items():
    S = 4
    font = ImageFont.truetype(str(FONT), em_for_px(px) * S)
    for n in range(1, 32):
        im = Image.new("L", (size * S, size * S), 255)
        d = ImageDraw.Draw(im)
        d.rounded_rectangle((0, 0, size * S - 1, size * S - 1), radius=round(11 * size / 72) * S, fill=0)
        d.text((size * S / 2, size * S / 2), str(n), font=font, fill=255, anchor="mm")
        im.resize((size, size), Image.LANCZOS).save(FONTS / "today" / f"{name}-{n}.png")
# the "now" marker on the weather card's temperature bar: a ring, white inside
S = 4; R = 56
im = Image.new("L", (R * S, R * S), 255); d = ImageDraw.Draw(im)
d.ellipse((0, 0, R * S - 1, R * S - 1), fill=0); d.ellipse((10 * S, 10 * S, (R - 10) * S - 1, (R - 10) * S - 1), fill=255)
im.resize((R, R), Image.LANCZOS).save(FONTS / "ring.png")
print("done")
