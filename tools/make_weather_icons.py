#!/usr/bin/env python3
"""Draw the weather symbols in clock/fonts/weather/ (needs Pillow): one for each kind of weather (see icon in clock.sh).

Black line art on white, drawn in units of about 120 to a side, then as large as it fits in W x H px.
Usage: tools/make_weather_icons.py [output folder]
"""
import math, os, sys
from PIL import Image, ImageDraw, ImageOps

W, H, S, ST = 156, 154, 8, 7      # final px, supersampling, stroke width
EDGE = 40                         # room around the drawing; what is left of it is cut off
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "clock", "fonts", "weather")


class Icon:
    def __init__(self):
        self.im = Image.new("L", (200 * S, 200 * S), 255); self.d = ImageDraw.Draw(self.im)

    def at(self, *p): return [((x + EDGE) * S, (y + EDGE) * S) for x, y in p]

    def disc(self, x, y, r, c=0): self.d.ellipse(self.at((x - r, y - r), (x + r, y + r)), fill=c)

    def line(self, x0, y0, x1, y1, w=ST):   # round ends
        self.d.line(self.at((x0, y0), (x1, y1)), fill=0, width=int(w * S))
        self.disc(x0, y0, w / 2); self.disc(x1, y1, w / 2)

    def sun(self, x, y, r, ray, rays=range(8)):
        for i in rays:
            a = math.pi * i / 4; c, s = math.cos(a), math.sin(a)
            self.line(x + c * (r + 9), y + s * (r + 9), x + c * (r + 9 + ray), y + s * (r + 9 + ray))
        self.disc(x, y, r); self.disc(x, y, r - ST, 255)

    def moon(self, x, y, r):                # crescent outline: the inner shape is inset by the stroke
        for g, ink in ((0, 0), (ST, 255)):
            m = Image.new("L", self.im.size, 0); d = ImageDraw.Draw(m)
            bx, by, br = x + r * .48, y - r * .38, r * .82 + g
            d.ellipse(self.at((x - r + g, y - r + g), (x + r - g, y + r - g)), fill=255); d.ellipse(self.at((bx - br, by - br), (bx + br, by + br)), fill=0)
            self.im.paste(ink, mask=m)

    def cloud(self, x=0, y=0, k=1):
        for g, c in ((5, 255), (0, 0), (-ST, 255)):      # white gap to what is behind, outline, inside
            for a, b, r in ((34, 64, 20), (60, 50, 29), (88, 65, 19)): self.disc(x + a * k, y + b * k, r * k + g, c)
            self.d.rectangle(self.at((x + 34 * k, y + 58 * k), (x + 88 * k, y + 84 * k + g)), fill=c)

    def drops(self, r, *p):
        for x, y in p:
            self.disc(x, y, r)
            self.d.polygon(self.at((x - r * .93, y - r * .37), (x + r * .93, y - r * .37), (x + r * .25, y - r * 2.5), (x - r * .05, y - r * 2.6)), fill=0)

    def streaks(self, y, length, *xs):
        for x in xs: self.line(x, y, x - length * .42, y + length, 6)

    def flakes(self, r, *p):
        for x, y in p:
            for k in range(3):
                a = math.pi * k / 3 + math.pi / 6; c, s = math.cos(a) * r, math.sin(a) * r
                self.line(x - c, y - s, x + c, y + s, 3.6)

    def bolt(self, x, y): self.d.polygon(self.at(*((x + a, y + b) for a, b in ((10, 0), (-12, 25), (2, 25), (-8, 46), (20, 16), (6, 16), (16, 0)))), fill=0)

    def save(self, name):
        cut = self.im.crop(ImageOps.invert(self.im).getbbox())
        for folder, w, h in (("", W, H), ("-large", 300, 296), ("-small", 120, 118)):      # the main screen; the weather page
            k = min(w / cut.width, h / cut.height); i = cut.resize((round(cut.width * k), round(cut.height * k)), Image.LANCZOS)
            o = Image.new("L", (w, h), 255); o.paste(i, ((w - i.width) // 2, (h - i.height) // 2))
            os.makedirs(OUT + folder, exist_ok=True); o.save(os.path.join(OUT + folder, name + ".png"))


def behind(i, day):                         # the sun or the moon behind a cloud
    if day: i.sun(84, 26, 18, 8, (5, 6, 7, 0))
    else: i.moon(86, 24, 27)


os.makedirs(OUT, exist_ok=True)
for day, n in ((True, "-day"), (False, "-night")):
    i = Icon(); i.sun(60, 60, 27, 13) if day else i.moon(58, 62, 44); i.save("clear" + n)
    i = Icon(); i.sun(66, 48, 27, 12, (0, 1, 4, 5, 6, 7)) if day else i.moon(66, 48, 42); i.cloud(-4, 54, .62); i.save("mostly" + n)
    i = Icon(); behind(i, day); i.cloud(0, 14); i.save("partly" + n)
    i = Icon(); behind(i, day); i.cloud(0, 8); i.drops(6, (36, 119), (61, 128), (86, 119)); i.save("showers" + n)
i = Icon(); i.cloud(42, -8, .78); i.cloud(0, 14); i.save("cloudy")
i = Icon(); i.cloud(0, -14)
for x0, x1, y in ((14, 88, 82), (32, 108, 96), (14, 80, 110)): i.line(x0, y, x1, y)
i.save("fog")
i = Icon(); i.cloud(0, -14); i.drops(4.4, (40, 92), (62, 106), (84, 92)); i.save("drizzle")
i = Icon(); i.cloud(0, -14); i.drops(6.6, (46, 102), (78, 102)); i.save("rain-light")
i = Icon(); i.cloud(0, -14); i.drops(6.6, (34, 98), (61, 109), (88, 98)); i.save("rain")
i = Icon(); i.cloud(0, -16); i.streaks(82, 31, 36, 54, 72, 90); i.save("rain-heavy")
i = Icon(); i.cloud(0, -14); i.drops(6.6, (36, 102), (88, 102)); i.flakes(10, (62, 104)); i.save("freezing")
i = Icon(); i.cloud(0, -14); i.flakes(11, (44, 96), (78, 96)); i.save("snow")
i = Icon(); i.cloud(0, -16); i.flakes(9.5, (30, 86), (61, 86), (92, 86), (45, 108), (77, 108)); i.save("snow-heavy")
i = Icon(); i.cloud(0, -16); i.bolt(60, 73); i.streaks(80, 24, 34, 98); i.save("thunder")
i = Icon(); i.cloud(0, -16); i.bolt(60, 73)
for x, y in ((28, 84), (36, 104), (92, 84), (86, 106)): i.disc(x, y, 5.6)
i.save("hail")

# The water drop beside the humidity on the main screen, 34 x 50, beside the weather folder.
d = Image.new("L", (34 * S, 50 * S), 255); g = ImageDraw.Draw(d)
g.polygon([(17 * S, 0), (32 * S, 25 * S), (2 * S, 25 * S)], fill=0); g.ellipse([0, 16 * S, 34 * S - 1, 50 * S - 1], fill=0)
d.resize((34, 50), Image.LANCZOS).save(os.path.join(os.path.dirname(OUT), "drop.png"))

# The umbrella in its place when rain is on its way, 56 x 50.
d = Image.new("L", (56 * S, 50 * S), 255); g = ImageDraw.Draw(d)
g.pieslice([0, 2 * S, 56 * S - 1, 54 * S], 180, 360, fill=0); g.rectangle([26 * S, 0, 30 * S, 44 * S], fill=0)
g.arc([13 * S, 34 * S, 30 * S, 50 * S - 1], 0, 180, fill=0, width=4 * S)
d.resize((56, 50), Image.LANCZOS).save(os.path.join(os.path.dirname(OUT), "umbrella.png"))
