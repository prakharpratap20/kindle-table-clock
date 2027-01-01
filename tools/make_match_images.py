#!/usr/bin/env python3
"""Draw clock/fonts/match/*.png: the parts of the timeline on the page of a match (needs Pillow).

seg-WIDTH-0|1|2.png: a part of the match not begun, begun (the clock fills it) and over; the
widths are the ones timeline() in clock.sh uses. ball, card: a goal, a red card. now: this minute.
W, D, L: a match won, drawn, lost, on the page before a match.
"""
import os
from PIL import Image, ImageDraw, ImageFont

S, H = 8, 18                    # supersampling, height of the line
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "clock", "fonts", "match")
os.makedirs(OUT, exist_ok=True)


def save(name, w, h, draw):
    im = Image.new("L", (w * S, h * S), 255)
    draw(ImageDraw.Draw(im))
    im.resize((w, h), Image.LANCZOS).save(os.path.join(OUT, name + ".png"), optimize=True)


def circle(d, c, r, fill):
    d.ellipse(((c - r) * S, (c - r) * S, (c + r) * S - 1, (c + r) * S - 1), fill=fill)


for w in (557, 389, 260):
    for state in (0, 1, 2):
        def seg(d):
            d.rounded_rectangle((0, 0, w * S - 1, H * S - 1), H * S // 2, outline=0, width=3 * S, fill=0 if state == 2 else 255)
            if state == 1:      # the round left end is black
                d.pieslice((0, 0, H * S - 1, H * S - 1), 90, 270, fill=0)
        save(f"seg-{w}-{state}", w, H, seg)
save("ball", 34, 34, lambda d: [circle(d, 17, r, f) for r, f in ((17, 0), (12.5, 255), (6, 0))])
save("card", 26, 34, lambda d: d.rounded_rectangle((0, 0, 26 * S - 1, 34 * S - 1), 5 * S, fill=0))
save("now", 42, 42, lambda d: [circle(d, 21, r, f) for r, f in ((21, 0), (12, 255))])

font = ImageFont.truetype(os.path.join(os.path.dirname(OUT), "Outfit-SemiBold.ttf"), 33 * S)
for t, fill, ink in (("W", 0, 255), ("D", 255, 0), ("L", 190, 0)):
    def badge(d):
        d.rounded_rectangle((0, 0, 56 * S - 1, 56 * S - 1), 12 * S, fill=fill, outline=0, width=3 * S)
        d.text((28 * S, 40 * S), t, font=font, fill=ink, anchor="ms")
    save(t, 56, 56, badge)
