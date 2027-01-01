#!/usr/bin/env python3
"""Draw clock/fonts/holidays/*.png (104 px) and large/ (230 px): a symbol for each holiday, see hol_icon in clock.sh.

The flag and the palm tree (any other holiday) are drawn here; the others are from Google's fonts
Noto Emoji and Noto Sans Symbols (SIL Open Font License), to be downloaded first:
https://github.com/google/fonts/tree/main/ofl/notoemoji and .../notosanssymbols
Usage: tools/make_holiday_icons.py NotoEmoji.ttf NotoSansSymbols.ttf      (needs Pillow)
"""
import math, os, sys
from PIL import Image, ImageChops, ImageDraw, ImageFont, ImageOps

S = 16      # supersampling
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "clock", "fonts", "holidays")
SYMBOLS = {"eid": (1, "\u262a"), "holi": (0, "\U0001f4a6"), "cross": (1, "\u271d"), "bow": (0, "\U0001f3f9"), "hand": (0, "\U0001f590"), "goat": (0, "\U0001f410"),
           "lotus": (0, "\U0001fab7"), "moon": (0, "\U0001f319"), "kite": (0, "\U0001fa81"), "mosque": (0, "\U0001f54c"), "flute": (0, "\U0001fa88"),
           "glasses": (0, "\U0001f453"), "fire": (0, "\U0001f525"), "lamp": (0, "\U0001fa94"), "khanda": (1, "\u262c"), "tree": (0, "\U0001f384")}


def holiday(d):
    p = lambda q: [(x * S, y * S) for x, y in q]
    d.pieslice([4 * S, 35 * S, 44 * S, 57 * S], 180, 360, fill=0)       # the island
    for i in range(41):                                                  # the trunk, bent, wider at the foot
        t = i / 40; x, y, w = 27 - 6 * math.sin(t * 1.5), 13 + 24 * t, 1.7 + 1.3 * t
        d.ellipse([(x - w) * S, (y - w) * S, (x + w) * S, (y + w) * S], fill=0)
    for a, l, b in ((-160, 20, 9), (-115, 13, 5), (-62, 14, 5), (-20, 19, 9), (165, 16, 13), (15, 15, 13)):      # leaves that hang down: angle, length, drop
        up, low = [], []
        for i in range(21):
            t = i / 20; x = 27 + l * t * math.cos(math.radians(a)); y = 12 + l * t * math.sin(math.radians(a)) + b * t * t
            h = 2.5 * math.sin(math.pi * (t * .9 + .1)); up.append((x, y - h)); low.append((x, y + h))
        d.polygon(p(up + low[::-1]), fill=0)


def flag(d):        # India's, in the wind: saffron as grey, green as black
    d.rounded_rectangle([4 * S, 3 * S, 7 * S, 46 * S], S, fill=0)
    wave = lambda x: 2.2 * math.sin((x - 7) / 37 * 2 * math.pi)
    edge = lambda y: [(x * S, (y + wave(x)) * S) for x in range(7, 45)]
    for y, c in ((6, 125), (15, 255), (24, 0)): d.polygon(edge(y) + edge(y + 9)[::-1], fill=c)
    for y in (6, 33): d.line(edge(y), fill=0, width=int(1.3 * S), joint="curve")
    d.line([(44 * S, (6 + wave(44)) * S), (44 * S, (33 + wave(44)) * S)], fill=0, width=int(1.3 * S))
    x, y, r = 25.5, 19.5 + wave(25.5), 3.9
    d.ellipse([(x - r) * S, (y - r) * S, (x + r) * S, (y + r) * S], outline=0, width=int(.9 * S))
    for k in range(12): a = math.pi * k / 6; d.line([x * S, y * S, (x + r * math.cos(a)) * S, (y + r * math.sin(a)) * S], fill=0, width=int(.45 * S))


def save(im, name):     # cut to the drawing, then as large as it fits
    im = im.crop(ImageOps.invert(im).getbbox())
    for folder, px in (("", 104), ("large", 230)):
        k = px / max(im.size); i = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
        o = Image.new("L", (px, px), 255); o.paste(i, ((px - i.width) // 2, (px - i.height) // 2))
        os.makedirs(os.path.join(OUT, folder), exist_ok=True); o.save(os.path.join(OUT, folder, name + ".png"), optimize=True)


for name, draw in (("palm", holiday), ("flag", flag)):
    im = Image.new("L", (48 * S, 60 * S), 255); draw(ImageDraw.Draw(im)); save(im, name)
fonts = [ImageFont.truetype(f, 900) for f in sys.argv[1:3]]
for f in fonts: f.set_variation_by_axes([700])
for name, (k, c) in SYMBOLS.items():
    im = Image.new("L", (1500, 1500), 255); ImageDraw.Draw(im).text((200, 200), c, font=fonts[k], fill=0); save(im, name)
