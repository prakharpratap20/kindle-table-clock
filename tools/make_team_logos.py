#!/usr/bin/env python3
"""Download the crests of a league's teams for the football matches (needs Pillow).

Usage: tools/make_team_logos.py eng.1 uefa.champions      -> device/logos/teams/ID.png

They come from the same public feed as the matches. Run it again when a new season
brings other teams. Crests are trademarks, so they go in device/, which is not in git.
"""
import io, json, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from PIL import Image, ImageOps

SIZE = 52                       # CREST in clock.sh
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "device", "logos", "teams")
if len(sys.argv) < 2:
    sys.exit(__doc__)


def get(url):       # curl: Python from python.org has no certificates until they are installed
    r = subprocess.run(["curl", "-sSf", "-m", "20", url], capture_output=True)
    if r.returncode:
        raise OSError(r.stderr.decode().strip())
    return r.stdout


teams = {}
for league in sys.argv[1:]:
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
        a.thumbnail((SIZE, SIZE), Image.LANCZOS)
        g = Image.new("RGBA", (SIZE, SIZE), "white")
        g.alpha_composite(a, ((SIZE - a.width) // 2, (SIZE - a.height) // 2))
        ImageOps.autocontrast(g.convert("L"), cutoff=1).save(os.path.join(OUT, tid + ".png"))   # stronger greys for e-ink
        return 1
    except (OSError, ValueError, TypeError) as e:
        print("no crest for", name, e)
        return 0


os.makedirs(OUT, exist_ok=True)
with ThreadPoolExecutor(6) as p:
    print(sum(p.map(save, teams.items())), "of", len(teams), "crests in", OUT)
