#!/usr/bin/env python3
"""Turn a league's logo into the black-on-white image shown beside its matches (needs Pillow).

Usage: tools/make_league_logo.py logo.png eng.1      -> device/logos/eng.1*.png

Use a PNG with a transparent background: everything that isn't transparent becomes
black. League logos are trademarks, so the result goes in device/, which is not in git.
With several leagues, small versions mark each match: only the symbol, without a name below it.
"""
import os, sys
from PIL import Image

W, H = 175, 280                 # LOGOW and LOGOH in clock.sh
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

if len(sys.argv) != 3:
    sys.exit(__doc__)
a = Image.open(sys.argv[1]).convert("RGBA").getchannel("A")
if a.getextrema()[0] == 255:
    sys.exit("This image has no transparent background.")
a = a.crop(a.getbbox())
out = os.path.join(ROOT, "device", "logos", sys.argv[2])
os.makedirs(os.path.dirname(out), exist_ok=True)


def save(a, w, h, name):
    k = min(w / a.width, h / a.height)
    a = a.resize((round(a.width * k), round(a.height * k)), Image.LANCZOS)
    im = Image.new("L", (w, h), 255)
    im.paste(0, ((w - a.width) // 2, (h - a.height) // 2), a)
    im.save(name)
    print(name)


save(a, W, H, out + ".png")
# the symbol ends at the first gap that is at least 3% of the height
rows = [a.crop((0, y, a.width, y + 1)).getextrema()[1] > 40 for y in range(a.height)]
gap = max(2, a.height * 3 // 100)
end = next((y for y in range(a.height // 4, a.height - gap) if not any(rows[y:y + gap])), a.height)
sym = a.crop((0, 0, a.width, end))
sym = sym.crop(sym.getbbox())
save(sym, 110, 110, out + "-small.png")
save(sym, 70, 70, out + "-mini.png")
save(sym, 48, 48, out + "-tiny.png")
