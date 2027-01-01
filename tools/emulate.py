# Render the fbink calls logged by the stub, mimicking FBInk's TrueType placement
# (px = ascent - descent height, top margin = top of the line box).
import sys, json
from PIL import Image, ImageDraw, ImageFont
log, W, H, out = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
im = Image.new("L", (W, H), 255); d = ImageDraw.Draw(im)
def kv(s): return dict(p.split("=", 1) if "=" in p else (p, "") for p in s.split(","))
fonts = {}
def font(path, px):
    k = (path, px)
    if k not in fonts:
        f = ImageFont.truetype(path, 1000); a, de = f.getmetrics()
        fonts[k] = ImageFont.truetype(path, max(1, round(px * 1000 / (a + de))))
    return fonts[k]
for line in open(log):
    a = json.loads(line); opts = set(); i = 0; t = k = g = None; text = None; bg = "WHITE"; color = 0
    while i < len(a):
        x = a[i]
        if x == "-t": t = kv(a[i+1]); i += 1
        elif x == "-k": k = kv(a[i+1]); i += 1
        elif x == "-g": g = kv(a[i+1]); i += 1
        elif x == "-B": bg = a[i+1]; i += 1
        elif x == "-C": color = 255 if a[i+1] == "WHITE" else 0; i += 1
        elif x == "-h": color = 255
        elif x.startswith("-"): opts.add(x)
        else: text = x
        i += 1
    if k is not None:
        c = 0 if bg == "BLACK" else 255
        if k: d.rectangle((int(k["left"]), int(k["top"]), int(k["left"]) + int(k["width"]) - 1, int(k["top"]) + int(k["height"]) - 1), fill=c)
        else: d.rectangle((0, 0, W, H), fill=c)
    elif g:
        im.paste(Image.open(g["file"]).convert("L"), (int(g["x"]), int(g["y"])))
    elif t and text:
        f = font(t["regular"], int(t["px"])); top = int(t.get("top", 0)); L = int(t.get("left", 0)); R = int(t.get("right", 0))
        w = f.getlength(text)
        x = L + ((W - L - R) - w) / 2 if "-m" in opts else L
        d.text((x, top), text, font=f, fill=color, anchor="la")
im.save(out); print(out)
