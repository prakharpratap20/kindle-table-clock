#!/usr/bin/env python3
"""Turn a league's logo into the black-on-white image shown beside its matches (needs Pillow).

Usage: tools/make_league_logo.py logo.png eng.1      -> device/logos/eng.1.png

Use a PNG with a transparent background: everything that isn't transparent becomes
black. League logos are trademarks, so the result goes in device/, which is not in git.
"""
import os, sys
from PIL import Image

W, H = 150, 240                 # LOGOW and LOGOH in clock.sh
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

if len(sys.argv) != 3:
    sys.exit(__doc__)
a = Image.open(sys.argv[1]).convert("RGBA").getchannel("A")
if a.getextrema()[0] == 255:
    sys.exit("This image has no transparent background.")
a = a.crop(a.getbbox())
k = min(W / a.width, H / a.height)
a = a.resize((round(a.width * k), round(a.height * k)), Image.LANCZOS)
im = Image.new("L", (W, H), 255)
im.paste(0, ((W - a.width) // 2, (H - a.height) // 2), a)
out = os.path.join(ROOT, "device", "logos", sys.argv[2] + ".png")
os.makedirs(os.path.dirname(out), exist_ok=True)
im.save(out)
print(out)
