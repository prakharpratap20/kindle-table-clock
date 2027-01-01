#!/usr/bin/env python3
"""Draw the weather symbols in clock/fonts/weather/ (needs Pillow).

Black line art on white, drawn in 120-unit coordinates, then as large as it fits in W x H px.
Usage: tools/make_weather_icons.py [output folder]
"""
import math, os, sys
from PIL import Image, ImageDraw, ImageOps

W, H, S, ST = 156, 154, 8, 8      # final px, supersampling, stroke width
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "clock", "fonts", "weather")


class Icon:
    def __init__(self):
        self.im = Image.new("L", (120 * S, 120 * S), 255)
        self.d = ImageDraw.Draw(self.im)

    def disc(self, x, y, r, c=0):
        self.d.ellipse([(x - r) * S, (y - r) * S, (x + r) * S, (y + r) * S], fill=c)

    def line(self, x0, y0, x1, y1, w=ST):   # round ends
        self.d.line([x0 * S, y0 * S, x1 * S, y1 * S], fill=0, width=int(w * S))
        self.disc(x0, y0, w / 2); self.disc(x1, y1, w / 2)

    def sun(self, x, y, r, ray, rays=range(8)):
        for i in rays:
            a = math.pi * i / 4; c, s = math.cos(a), math.sin(a)
            self.line(x + c * (r + 11), y + s * (r + 11), x + c * (r + 11 + ray), y + s * (r + 11 + ray))
        self.disc(x, y, r); self.disc(x, y, r - ST, 255)

    def moon(self, x, y, r):                # crescent outline: inner shape inset by the stroke
        m = Image.new("L", self.im.size, 0); d = ImageDraw.Draw(m)
        e = lambda cx, cy, q, c: d.ellipse([(cx - q) * S, (cy - q) * S, (cx + q) * S, (cy + q) * S], fill=c)
        bx, by, br = x + r * .48, y - r * .38, r * .82
        e(x, y, r, 255); e(bx, by, br, 0)
        i = Image.new("L", self.im.size, 0); d = ImageDraw.Draw(i)
        e(x, y, r - ST, 255); e(bx, by, br + ST, 0)
        self.im.paste(0, mask=m); self.im.paste(255, mask=i)

    def cloud(self, dy=0, dx=0):
        def shape(g, c):                    # g: grow (+) or inset (-)
            for x, y, r in ((34, 64, 20), (60, 50, 29), (88, 65, 19)):
                self.disc(x + dx, y + dy, r + g, c)
            self.d.rectangle([(34 + dx) * S, (58 + dy) * S, (88 + dx) * S, (84 + dy + g) * S], fill=c)
        shape(6, 255); shape(0, 0); shape(-ST, 255)   # white gap to what is behind, outline, inside

    def save(self, name):
        i = self.im.crop(ImageOps.invert(self.im).getbbox()); k = min(W / i.width, H / i.height)
        i = i.resize((round(i.width * k), round(i.height * k)), Image.LANCZOS)
        o = Image.new("L", (W, H), 255); o.paste(i, ((W - i.width) // 2, (H - i.height) // 2)); o.save(os.path.join(OUT, name + ".png"))


os.makedirs(OUT, exist_ok=True)
i = Icon(); i.sun(60, 60, 25, 13); i.save("clear-day")
i = Icon(); i.moon(58, 62, 44); i.save("clear-night")
i = Icon(); i.sun(76, 42, 17, 6, (5, 6, 7, 0)); i.cloud(22, -6); i.save("partly-day")
i = Icon(); i.moon(84, 36, 28); i.cloud(22, -6); i.save("partly-night")
i = Icon(); i.cloud(8); i.save("cloudy")
i = Icon(); i.cloud(-13)
for x0, x1, y in ((18, 102, 86), (32, 88, 102)): i.line(x0, y, x1, y)
i.save("fog")
i = Icon(); i.cloud(-13)
for x, y in ((38, 84), (62, 84), (86, 84), (50, 103), (74, 103)): i.line(x, y, x - 2, y + 5)
i.save("drizzle")
i = Icon(); i.cloud(-13)
for x in (40, 64, 88): i.line(x, 84, x - 10, 108)
i.save("rain")
i = Icon(); i.cloud(-13)
for x, y in ((34, 88), (61, 98), (88, 88)):
    for k in range(3):
        a = math.pi * k / 3 + math.pi / 6; c, s = math.cos(a) * 10, math.sin(a) * 10
        i.line(x - c, y - s, x + c, y + s, 4)
i.save("snow")
i = Icon(); i.cloud(-13)
i.d.polygon([(p[0] * S, p[1] * S) for p in ((64, 77), (44, 99), (58, 99), (50, 118), (76, 92), (62, 92), (72, 77))], fill=0)
i.save("thunder")

# The water drop beside the humidity on the main screen, 34 x 50, beside the weather folder.
d = Image.new("L", (34 * S, 50 * S), 255); g = ImageDraw.Draw(d)
g.polygon([(17 * S, 0), (32 * S, 25 * S), (2 * S, 25 * S)], fill=0); g.ellipse([0, 16 * S, 34 * S - 1, 50 * S - 1], fill=0)
d.resize((34, 50), Image.LANCZOS).save(os.path.join(os.path.dirname(OUT), "drop.png"))

# The umbrella in its place when rain is on its way, 56 x 50.
d = Image.new("L", (56 * S, 50 * S), 255); g = ImageDraw.Draw(d)
g.pieslice([0, 2 * S, 56 * S - 1, 54 * S], 180, 360, fill=0); g.rectangle([26 * S, 0, 30 * S, 44 * S], fill=0)
g.arc([13 * S, 34 * S, 30 * S, 50 * S - 1], 0, 180, fill=0, width=4 * S)
d.resize((56, 50), Image.LANCZOS).save(os.path.join(os.path.dirname(OUT), "umbrella.png"))
