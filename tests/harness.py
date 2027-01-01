"""Runs functions of the real clock.sh on a computer, in a throwaway folder.

Everything above clock.sh's "Preview mode" line (settings and functions) is loaded with
its device paths (/tmp, /mnt/us, /sys, /etc) moved into the sandbox. Stand-ins replace
date (a fixed time), fbink (records the drawing calls), curl, lipc, route and ping.
"""
import calendar, json, os, re, shutil, subprocess, tempfile, time, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLOCK = os.path.join(ROOT, "clock")
SHELL = shutil.which("dash") or "/bin/sh"     # close to the Kindle's busybox sh

STUBS = {
    "date": 'case "$1 $2" in "-d @"*) FAKE_NOW=${2#@}; shift 2;; esac\n'      # date -d @EPOCH, as on the Kindle
            'if /bin/date -r 0 +%s >/dev/null 2>&1; then exec /bin/date -r "$FAKE_NOW" "$@"\n'
            'else exec /bin/date -d "@$FAKE_NOW" "$@"; fi',
    "fbink": 'printf "%s\\037" "$@" >> "$BOX/calls"; echo >> "$BOX/calls"',
    # canned answers: $BOX/forecast.json and $BOX/air.json; no file = no network
    "curl": 'for u; do :; done; echo "$u" >> "$BOX/urls"\n'
            'l=${u%/s[ct][oa][rn]*}; l=${l##*/}; [ "$l" = eng.1 ] && l= || l=$l-\n'
            'case "$u" in *sport=cricket*) [ -f "$BOX/nocricket" ] || cat "$BOX/cricket-${u##*=}.json" 2>/dev/null || { [ -f "$BOX/nocricket" ] || echo \'{"sports":[{"leagues":[]}]}\'; };; *timesofindia*) cat "$BOX/toi.xml";; *bbci*) cat "$BOX/bbc.xml";; *scoreboard?dates=*) cat "$BOX/${l}day-${u##*=}.json";; *scoreboard) cat "$BOX/${l}league.json";; */standings) cat "$BOX/${l}standings.json";; */summary*) cat "$BOX/summary-${u##*=}.json";;\n'
            '*air-quality*) cat "$BOX/air.json";; *) cat "$BOX/forecast.json";; esac 2>/dev/null',
    "lipc-get-prop": 'case $2 in wirelessEnable) cat "$BOX/wifi";; cmState) cat "$BOX/state";; esac',
    "lipc-set-prop": 'echo "set $2=$3" >> "$BOX/lipc"; [ "$2" = wirelessEnable ] && echo "$3" > "$BOX/wifi"; exit 0',
    "route": 'echo "0.0.0.0 10.0.0.1 0.0.0.0 UG"',
    "ifconfig": 'echo "          inet addr:127.0.0.1  Bcast:127.0.0.255  Mask:255.255.255.0"',
    "ping": '[ -f "$BOX/router" ]',
    "mntroot": "exit 0",
}


def forecast(**kw):
    v = dict(t=5.5, code=1, hum=77, feels=1.4, wind=15.8, hi=7.1, lo=4.2, day=1)
    v.update(kw)
    return json.dumps({
        "current_units": {"temperature_2m": "°C"},
        "current": {"time": "2026-12-31T06:30", "temperature_2m": v["t"], "weather_code": v["code"],
                    "relative_humidity_2m": v["hum"], "apparent_temperature": v["feels"], "wind_speed_10m": v["wind"], "is_day": v["day"]},
        "hourly_units": {"temperature_2m": "°C"},
        "hourly": {"time": ["2026-12-31T%02d:00" % h for h in range(6, 18)],
                   "temperature_2m": [5.4, -0.6] + [6.0] * 10,
                   "precipitation_probability": [0, None] + [40] * 10, "weather_code": [1, 61] + [3] * 10},
        "daily_units": {"sunrise": "iso8601"},
        "daily": {"time": ["2026-12-31", "2027-01-01", "2027-01-02", "2027-01-03"],
                  "temperature_2m_max": [v["hi"], 5.0, 4.2, 4.7], "temperature_2m_min": [v["lo"], 1.8, 1.1, -0.2],
                  "weather_code": [51, 71, 3, 51], "precipitation_probability_max": [29, 96, 2, 10],
                  "sunrise": ["2026-12-31T07:10"] * 4, "sunset": ["2026-12-31T17:35"] * 4},
    }, separators=(",", ":"), ensure_ascii=False)


def air(pm25=45, pm10=80, us=112):
    return json.dumps({"current": {"time": "x", "us_aqi": us},
                       "hourly": {"time": ["2026-12-31T%02d:00" % (h % 24) for h in range(25)],
                                  "pm2_5": [pm25] * 24 + [None], "pm10": [pm10] * 24 + [None]}}, separators=(",", ":"))


def scoreboard(*matches, days=()):     # (utc start, home, away[, state[, time confirmed[, home score, away score, minute, status name[, goals, possession]]]])
    # goals: ("home"|"away", player, minute[, own goal])
    ev = []
    for i, m in enumerate(matches):
        d, h, a, state, ok, hs, as_, clock, name, goals, poss = (*m, *("pre", True, 0, 0, "0'", "STATUS_X", (), "0.0")[len(m) - 3:])
        team = lambda side, n: {"id": "1", "uid": "s:600~t:1", "homeAway": side, "score": str(hs if side == "home" else as_), "team": {"id": {"home": "11", "away": "22"}[side], "displayName": n + " FC", "shortDisplayName": n},
                                 "statistics": [{"name": "possessionPct", "abbreviation": "PP", "displayValue": poss if side == "home" else "1"}]}
        ev.append({"id": str(i), "uid": f"s:600~l:700~e:{i}", "date": d, "name": f"{a} at {h}", "competitions": [
            {"id": str(i), "uid": f"s:600~l:700~e:{i}~c:{i}", "date": d, "timeValid": ok, "status": {"displayClock": clock, "type": {"name": name, "state": state, "completed": name == "STATUS_FULL_TIME"}},
             "competitors": [team("home", h), team("away", a)],
             "details": [{"type": {"id": "94", "text": "Yellow Card"}, "clock": {"displayValue": "1'"}, "team": {"id": "11"}, "scoringPlay": False, "ownGoal": False, "athletesInvolved": [{"shortName": "Y. Card"}]}]
                        + [{"type": {"id": "70", "text": "Goal"}, "clock": {"value": 1.0, "displayValue": g[2]}, "team": {"id": {"home": "11", "away": "22"}[g[0]]},
                            "scoringPlay": True, "ownGoal": len(g) > 3, "athletesInvolved": [{"shortName": g[1], "team": {"id": "9"}}]} for g in goals]}]})
    return json.dumps({"leagues": [{"id": "700", "uid": "s:600~l:700", "calendar": [f"{d}T08:00Z" for d in days]}], "events": ev},
                      separators=(",", ":"), ensure_ascii=False)


def cricket(date="2026-12-31T04:30:00Z", state="pre", home="", away="", summary="", what="Live", kind="ODI", ev="900", teams=(("6", "India"), ("9", "Zimbabwe")), title="1st ODI (D/N)"):      # one match, as in the header feed
    team = lambda w, t, sc: {"id": t[0], "uid": f"s:200~e:{ev}~c:{ev}~t:{t[0]}", "type": "team", "order": 1, "homeAway": w, "winner": False, "score": sc, "displayName": t[1], "name": "X"}
    return json.dumps({"sports": [{"id": "200", "uid": "s:200", "name": "Cricket", "leagues": [{"id": "24283", "uid": "s:200~l:24283", "name": "Zimbabwe tour of India 2026/27", "events": [
        {"recent": False, "id": ev, "competitionId": ev, "uid": f"s:200~e:{ev}~c:{ev}", "date": date, "timeValid": True, "name": "x", "title": title, "status": state, "summary": "Result", "eventType": kind,
         "fullStatus": {"longSummary": "long", "summary": summary, "type": {"id": "1", "description": what, "state": state}},
         "competitors": [team("home", teams[0], home), team("away", teams[1], away)]}]}]}]}, separators=(",", ":"))


def cricket_page():
    bat = lambda n, r, b, out: {"playerID": "1", "playerName": n, "dismissal": out, "runs": r, "ballsFaced": b, "fours": "2" if r else "", "sixes": "1" if r else ""}
    bowl = lambda n, o, c, w: {"playerID": "1", "playerName": n, "overs": o, "maidens": "0", "conceded": c, "wickets": w}
    card = lambda k, inn, t, pl: {"extras": "(b 8, w 2)", "runs": "1", "typeID": k, "inningsNumber": inn, "teamName": t, "playerDetails": pl}
    meet = lambda y: {"gameDate": f"{y}-08-22T07:15Z", "homeTeamId": "9", "awayTeamId": "6", "homeTeamScore": "276 (49.3/50 ov, target 290)", "awayTeamScore": "289/8"}
    return json.dumps({"gameInfo": {"venue": {"id": "1", "fullName": "Eden Gardens, Kolkata"}}, "headToHeadGames": [{"team": {"id": "6"}, "events": [meet(y) for y in (2022, 2021, 2020)]}, {"team": {"id": "9"}, "events": [meet(2022)]}],
                       "matchcards": [card("11", "1", "Zimbabwe", [bat("Old Hand", "200", "90", "caught")]), card("12", "1", "India", [bowl("Wrong One", "9.0", "1", "9")]),
                                      card("11", "2", "India", [bat("RG Sharma", "99", "80", "caught"), bat("Shubman Gill", "54", "60", "not out"), bat("V Kohli", "3", "1", "not out"), bat("KL Rahul", "", "", "")]),
                                      card("12", "2", "Zimbabwe", [bowl("B Muzarabani", "7.0", "38", "2"), bowl("Sikandar Raza", "8.4", "44", "1"), bowl("X Costly", "9", "80", "1")])],
                       "header": {"id": "900"}}, separators=(",", ":"))


def standings(n, name="Team", zones=((4, "Up"), (99, ""))):      # n teams, last place first
    e = []
    for r in range(n, 0, -1):
        z = next(z for k, z in zones if r <= k)
        st = lambda k, v: {"name": k, "displayName": "x", "displayValue": str(v)}
        e.append({"team": {"id": str(100 + r), "uid": "s:600~t:1", "displayName": "x", "shortDisplayName": f"{name} {r}"}, **({"note": {"color": "#1", "description": z}} if z else {}),
                  "stats": [st("gamesPlayed", 18), st("losses", 1), st("pointDifferential", f"{10 - r:+d}" if r != 10 else "0"), st("points", 60 - r), st("rank", r)]})
    return json.dumps({"children": [{"standings": {"entries": e}}]}, separators=(",", ":"), ensure_ascii=False)


def summary(state="in", hs=1, as_=0, clock="28'", stats=None, events=(), meetings=1):    # home is team 11, away 22
    stats = stats if stats is not None else {"possessionPct": (57.6, 42.4), "totalShots": (7, 3), "accuratePasses": (90, 40), "totalPasses": (100, 80), "redCards": (0, 0)}
    team = lambda i, x: {"team": {"id": str(i), "displayName": "x"}, "statistics": [{"name": k, "displayValue": str(v[x]), "label": "x"} for k, v in stats.items()]}
    ev = lambda k, i, t, name, mn: {"id": str(k), "type": {"id": "70", "text": "x", "type": t}, "clock": {"value": 1.0, "displayValue": mn}, "scoringPlay": "card" not in t and t != "kickoff",
                                    "team": {"id": str(i), "displayName": "x"}, "participants": [{"athlete": {"id": "1", "displayName": name}}, {"athlete": {"id": "2", "displayName": "Helper"}}], "shootout": False}
    last = lambda i, r: {"displayOrder": 1, "team": {"id": str(i)}, "events": [{"id": "1", "gameResult": x} for x in r]}
    meet = lambda k: {"id": str(k), "uid": f"s:600~l:700~e:{k}~c:{k}", "date": f"20{25 - k}-01-26T20:00:00Z", "statusType": {"completed": True},
                      "competitors": [{"homeAway": "home", "team": {"id": "22"}, "score": "3"}, {"homeAway": "away", "team": {"id": "11"}, "score": str(k)}]}
    return json.dumps({"boxscore": {"teams": [team(11, 0), team(22, 1)]}, "format": {}, "gameInfo": {"venue": {"id": "1", "fullName": "Old Ground"}},
                       "lastFiveGames": [last(11, "WDLWW"), last(22, "LLDLW")], "leaders": [], "odds": [{"header": {"text": "Game Odds"}}],
                       "header": {"id": "1", "competitions": [{"competitors": [{"homeAway": "home", "score": str(hs)}, {"homeAway": "away", "score": str(as_)}],
                                  "status": {"displayClock": clock, "type": {"name": "STATUS_HALFTIME" if clock == "HT" else "STATUS_X", "state": state}}}]}, "news": {},
                       "seasonseries": [{"events": [meet(k) for k in range(meetings)]}],
                       "keyEvents": [ev(k, *e) for k, e in enumerate(events)], "commentary": [{"play": ev(99, 11, "goal", "Twice", "1'")}]}, separators=(",", ":"), ensure_ascii=False)


def epoch(s):       # "2026-12-31 06:30", read as UTC (the tests run with TZ=UTC0)
    return calendar.timegm(time.strptime(s, "%Y-%m-%d %H:%M"))


class Call:
    """One fbink call: kind is text, box, image or refresh."""
    def __init__(self, a):
        self.args, self.text, self.color = a, None, None
        kv = lambda s: dict(p.split("=", 1) if "=" in p else (p, "") for p in s.split(","))
        self.kind, self.o = "refresh", {}
        for i, x in enumerate(a):
            if x == "-t": self.kind, self.o, self.text = "text", kv(a[i + 1]), a[-1]
            elif x == "-k": self.kind, self.o = "box", kv(a[i + 1])
            elif x == "-g": self.kind, self.o = "image", kv(a[i + 1])
            elif x == "-B": self.color = a[i + 1]

    def __getattr__(self, k):
        try: v = self.__dict__["o"][k]
        except KeyError: raise AttributeError(k)
        return int(v) if re.fullmatch(r"-?\d+", v) else v


class ClockTest(unittest.TestCase):
    NOW = "2026-12-31 06:30"
    CONFIG = "AQI_SCALE=off; HOLIDAYS=off"

    def setUp(self):
        self.box = os.path.realpath(tempfile.mkdtemp(prefix="clocktest"))
        self.addCleanup(shutil.rmtree, self.box, True)
        self.dir, self.src = self.p("tmp/tableclock"), self.p("mnt/us/extensions/clock")
        for d in ("bin", "tmp/tableclock", "mnt/us/extensions/clock/bin", "mnt/us/documents", "etc/upstart",
                  "sys/class/graphics/fb0"):
            os.makedirs(self.p(d))
        for d in ("fonts", "holidays"):
            os.symlink(os.path.join(CLOCK, d), os.path.join(self.dir, d))
        for n, body in STUBS.items():
            self.stub(n, body)
        if not shutil.which("sha256sum"):
            self.stub("sha256sum", 'exec shasum -a 256 "$@"')
        self.put("wifi", "1\n"); self.put("state", "CONNECTED\n")
        self.lib = self.p("lib.sh")
        self.put("lib.sh", self.moved(os.path.join(CLOCK, "bin/clock.sh")).split("# ---- Preview mode")[0])

    def p(self, rel): return os.path.join(self.box, rel)

    def put(self, rel, text):
        with open(self.p(rel), "w") as f: f.write(text)

    def get(self, rel):
        try:
            with open(self.p(rel)) as f: return f.read()
        except FileNotFoundError: return None

    def stub(self, name, body):
        self.put("bin/" + name, "#!/bin/sh\n" + body + "\n"); os.chmod(self.p("bin/" + name), 0o755)

    def moved(self, path):      # a script with its device paths moved into the sandbox
        with open(path) as f:
            return re.sub(r"/(tmp|mnt/us|sys|etc)/", lambda m: f"{self.box}/{m.group(1)}/", f.read())

    def env(self, now=None):
        return dict(PATH=f"{self.box}/bin:/usr/bin:/bin:/usr/sbin:/sbin", BOX=self.box, HOME=self.box, TZ="UTC0",
                    LC_ALL="C", FAKE_NOW=str(epoch(now or self.NOW)), FBINK=self.p("bin/fbink"), DIR=self.dir)

    def sh(self, script, now=None, config="", timeout=20):
        """Load clock.sh's functions, run script, return its output."""
        self.put("tmp/tableclock/config.sh", f"TZ=UTC0; {self.CONFIG}\n{config}\n")
        r = subprocess.run([SHELL, "-c", f'. "{self.lib}"\n{script}'], env=self.env(now), cwd=self.box,
                           capture_output=True, timeout=timeout)
        self.err = r.stderr.decode(errors="replace")
        return r.stdout.decode(errors="replace").strip()

    def weather(self, age=0, **kw):     # a saved weather file, fetched `age` seconds ago
        v = dict(T=8, C=0, HU=77, HI=20, LO=6, FL=5, WS=9, SR="0710", SS="1735",
                 HH="06 07 08 09 10 11 12 13 14 15 16 17", HT="5 -1 6 6 6 6 6 6 6 6 6 6", HP="0 - 40 40 40 40 40 40 40 40 40 40", HC="1 61 3 3 3 3 3 3 3 3 3 3",
                 DD="2026-12-31 2027-01-01 2027-01-02 2027-01-03", DHI="20 5 4 5", DLO="6 2 1 0", DC="0 71 3 51", DP="0 96 2 10")
        v.update(kw)
        for k, n in (("T", "TD"), ("FL", "FLD"), ("HI", "HID"), ("LO", "LOD")): v.setdefault(n, f"{v[k]}.2")
        self.put("tmp/tableclock/weather", "".join(f"{k}='{x}'\n" for k, x in v.items()))
        self.put("tmp/tableclock/weather_ok", str(epoch(self.NOW) - age))

    def draw(self, what="draw_all", now=None, config=""):
        """Run drawing code and return the fbink calls."""
        self.put("calls", "")
        self.sh(f"layout; {what}", now, config)
        self.assertEqual(self.err, "")
        calls = [Call(l.split("\037")[:-1]) for l in self.get("calls").splitlines()]
        for c in calls:         # FBInk counts a negative top from the bottom of the screen: the text would be missing
            if c.kind == "text": self.assertGreaterEqual(c.top, 0, c.args); self.assertGreaterEqual(c.right, 0, c.args); self.assertLess(c.left + c.right, 1448, c.args)      # margins it refuses
        return calls

    def texts(self, calls): return [c.text for c in calls if c.kind == "text"]
    def images(self, calls): return [os.path.relpath(c.file, self.dir + "/fonts") for c in calls if c.kind == "image"]
