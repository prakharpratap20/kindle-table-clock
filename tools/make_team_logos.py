#!/usr/bin/env python3
"""Download the crests of a league's teams for the football matches (needs Pillow).

"cricket" stands for the flags of the cricket teams (c6.png = India).

Usage: tools/make_team_logos.py eng.1 uefa.champions cricket      -> device/logos/teams/[92/|72/|60/|40/|120/|170/]ID.png

They come from the same public feed as the matches. Run it again when a new season
brings other teams. Crests are trademarks, so they go in device/, which is not in git.
"""
import io, json, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from PIL import Image, ImageDraw, ImageOps

SIZES = {92: "92", 52: "", 72: "72", 60: "60", 40: "40", 120: "120", 170: "170"}     # px: folder. Beside a match (CREST in clock.sh), in the list of matches, below and in the table of a league, in one with three columns, on the page before a match, on the page of a match
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "device", "logos", "teams")
if len(sys.argv) < 2:
    sys.exit(__doc__)


def get(url):       # curl: Python from python.org has no certificates until they are installed
    r = subprocess.run(["curl", "-sSf", "-m", "20", url], capture_output=True)
    if r.returncode:
        raise OSError(r.stderr.decode().strip())
    return r.stdout


teams = {}
CRICKET = "1 2 3 4 5 6 7 8 9 11 15 25 27 28 29 30 33 37 40".split()      # England ... India ... Afghanistan, at ESPNcricinfo
for league in sys.argv[1:]:
    if league == "cricket":
        teams.update({"c" + t: ("cricket " + t, f"https://a.espncdn.com/i/teamlogos/cricket/500/{t}.png") for t in CRICKET})
        continue
    j = json.loads(get(f"https://site.api.espn.com/apis/site/v2/sports/soccer/{league}/teams"))
    for t in j["sports"][0]["leagues"][0]["teams"]:
        t = t["team"]
        url = next((x["href"] for x in t.get("logos", [])), "")
        if t["id"].isdigit() and url.startswith("https://a.espncdn.com/"):
            teams[t["id"]] = t["shortDisplayName"], url
        else:
            print("no crest for", t["shortDisplayName"])


def save(item):
    tid, (name, url) = item
    try:
        a = Image.open(io.BytesIO(get(url))).convert("RGBA")
        a = a.crop(a.getchannel("A").getbbox())
        for size, folder in SIZES.items():
            c = a.copy()
            c.thumbnail((size, size), Image.LANCZOS)
            if tid[0] == "c":                       # a flag can be white at its edge
                ImageDraw.Draw(c).rectangle((0, 0, c.width - 1, c.height - 1), outline="black", width=max(2, size // 50))
            g = Image.new("RGBA", (size, size), "white")
            g.alpha_composite(c, ((size - c.width) // 2, (size - c.height) // 2))
            ImageOps.autocontrast(g.convert("L"), cutoff=1).save(os.path.join(OUT, folder, tid + ".png"))   # stronger greys for e-ink
        return 1
    except (OSError, ValueError, TypeError) as e:
        print("no crest for", name, e)
        return 0


for folder in SIZES.values():
    os.makedirs(os.path.join(OUT, folder), exist_ok=True)
with ThreadPoolExecutor(6) as p:
    print(sum(p.map(save, teams.items())), "of", len(teams), "crests in", OUT)
