"""Time, calendar, holidays, weather, air quality, countdown, views and touch."""
import json, calendar, datetime as dt, glob, os, re, struct, subprocess, time, unittest
from harness import Call, CLOCK, ROOT, SHELL, ClockTest, air, cricket, cricket_page, epoch, forecast, scoreboard, standings, summary

DATES = [dt.date(2024, 2, 29), dt.date(2026, 12, 31), dt.date(2027, 1, 1), dt.date(2027, 3, 21), dt.date(2028, 2, 29), dt.date(2100, 3, 1)]
WMO = [0, 1, 2, 3, 45, 48, 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 71, 73, 75, 77, 80, 81, 82, 85, 86, 95, 96, 99]


class Time(ClockTest):
    def shown(self, now, config=""):      # the digits are images; then the date
        c = self.draw("draw_time", now=now, config=config); d = [x for x in c if "/time/" in (x.args and " ".join(x.args))]
        for a, b in zip(d, d[1:]): self.assertEqual(b.x - a.x, 91 if "colon" in a.file else 193)        # side by side
        self.assertGreaterEqual(d[0].x, 24); self.assertLessEqual(d[-1].x + 193, 890); self.assertAlmostEqual(d[0].x, 914 - d[-1].x - 193, delta=1)
        for x in d: self.assertTrue(os.path.exists(x.file))
        return ["".join(os.path.basename(x.file)[:-4].replace("colon", ":") for x in d)] + self.texts(c)

    def test_12_hour(self):
        for now, digits, ap in (("2026-12-31 00:05", "12:05", "AM"), ("2026-12-31 09:08", "9:08", "AM"),
                                ("2026-12-31 12:00", "12:00", "PM"), ("2026-12-31 23:59", "11:59", "PM")):
            t = self.shown(now)
            self.assertEqual(t, [digits, f"Thursday, 31 December  ·  {ap}"])

    def test_24_hour(self):
        self.assertEqual(self.shown("2027-01-01 00:05", "H24=1"), ["00:05", "Friday, 1 January"])

    def test_date_line(self):       # symbol, then the date: not touching, centred together
        for now in ("2026-12-31 22:33", "2026-09-30 12:00", "2027-05-07 09:00"):
            c = self.draw("draw_time", now); date, = [x for x in c if x.kind == "text"]; icon, = [x for x in c if x.kind == "image" and "calendar" in x.file]
            self.assertTrue(os.path.exists(icon.file))
            end = date.left + int(self.sh(f'textw SEMI {date.px} "{date.text}"'))
            self.assertLess(icon.x + 49, date.left)
            self.assertGreaterEqual(icon.x, 24); self.assertAlmostEqual(icon.x, 914 - end, delta=2)

    def test_big_clock_view(self):
        self.weather()
        t = self.texts(self.draw("draw_view time"))
        self.assertIn("Week 53  ·  Day 365 of 365  ·  last day of the year", t)
        self.assertIn("Sunrise 7:10 AM  ·  Sunset 5:35 PM", t)
        self.assertIn("10 h 25 min of daylight", t)
        self.assertIn("Week 52  ·  Day 365 of 366  ·  1 day left", self.texts(self.draw("draw_view time", now="2028-12-30 10:00")))

    def test_time_zone_from_config(self):
        self.assertEqual(self.sh("date +%H:%M", config='TZ="IST-5:30"'), "12:00")


class Battery(ClockTest):       # beside the date
    D, W = "sys/class/power_supply/x-battery", "sys/devices/system/wario_charger/wario_charger0"

    def line(self, cap, state="Discharging", now=None, config="", mode=None):      # -> the texts and the symbol in the date line
        os.makedirs(self.p(self.D), exist_ok=True); self.put(self.D + "/capacity", f"{cap}\n"); self.put(self.D + "/status", state + "\n")
        if mode is not None: os.makedirs(self.p(self.W), exist_ok=True); self.put(self.W + "/mode", f"{mode}\n"); self.put(self.W + "/connected", "1\n")
        self.c = [c for c in self.draw("draw_time", now, config) if "fonts/time" not in str(c.o.get("file"))]
        return self.texts(self.c), [x[8:-4] for x in self.images(self.c) if x.startswith("battery/")]

    def test_level(self):
        for cap, icon in ((100, "100"), (98, "100"), (97, "95"), (80, "80"), (53, "55"), (52, "50"), (3, "5"), (2, "0"), (0, "0")):
            self.assertEqual(self.line(cap), (["Thu, 31 December  ·  AM", f"{cap}%"], [icon])); self.assertTrue(os.path.exists(f"{CLOCK}/fonts/battery/{icon}.png")); self.assertTrue(os.path.exists(f"{CLOCK}/fonts/battery/{icon}c.png"))
        self.assertEqual(self.line(""), (["Thursday, 31 December  ·  AM"], []))

    def test_bolt_while_charging(self):
        self.assertEqual(self.line(60, "Charging")[1], ["60c"]); self.assertEqual(self.line(99, "Full")[1], ["100"])
        for mode, state, icon in ((5, "Charging", "75c"), (5, "Discharging", "75c"), (4, "Charging", "75"), (0, "Charging", "75"), (5, "Full", "75")): self.assertEqual(self.line(75, state, mode=mode)[1], [icon], (mode, state))

    def test_fits_and_is_centred(self):
        for now in [f"2026-{m:02}-{d} 12:30" for m in range(1, 13) for d in (23, 28)]:
            for cap in (9, 100):
                self.line(cap, now=now); cal, date, bat, pct = self.c[-4:]
                end = lambda c: c.left + int(self.sh(f'textw SEMI {c.px} "$(plain "{c.text}")"'))
                right = end(pct); self.assertGreaterEqual(cal.x, 24, now); self.assertLessEqual(right, 890, now); self.assertAlmostEqual(cal.x, 914 - right, delta=3, msg=now)
                self.assertLess(end(date) + 20, bat.x); self.assertLess(bat.x + 76, pct.left); self.assertGreaterEqual(date.px, 56)

    def test_timer_takes_its_place(self):
        self.put("tmp/tableclock.timer", "off 3000 5\n"); t, icons = self.line(80); self.assertEqual(icons, []); self.assertNotIn("80%", t); self.assertTrue(any("Paused" in x for x in t))


class Calendar(ClockTest):
    def test_date_maths(self):
        out = self.sh("\n".join(f"echo $(dow {d.year} {d.month} {d.day}) $(mdays {d.year} {d.month}) $(jdn {d.year} {d.month} {d.day})" for d in DATES))
        want = [f"{d.isoweekday() % 7} {calendar.monthrange(d.year, d.month)[1]} {d.toordinal() + 1721425}" for d in DATES]
        self.assertEqual(out.splitlines(), want)
        self.assertEqual(self.sh("mdays 1900 2; mdays 2000 2; mdays 2027 2"), "28\n29\n28")

    def test_first_column_follows_week_start(self):     # 1 Dec 2026 is a Tuesday
        self.assertEqual(self.sh("slot1 2026 12", config="WEEK_START=sun"), "2")
        self.assertEqual(self.sh("slot1 2026 12", config="WEEK_START=mon"), "1")

    def test_days_and_today(self):
        calls = self.draw("draw_calendar", config="WEEK_START=mon")
        t = self.texts(calls)
        self.assertEqual(t[:7], list("MTWTFSS"))
        self.assertEqual(t[7:], [str(d) for d in range(1, 31)])        # the 31st is today: an image
        self.assertEqual(self.images(calls), ["today/landscape5-31.png"])

    def test_every_month_fits_and_has_its_today_image(self):
        for y, m in ((2026, 12), (2027, 1), (2027, 2), (2027, 5), (2027, 8)):    # 4, 5 and 6 rows
            for ws in ("sun", "mon"):
                with self.subTest(y=y, m=m, ws=ws):
                    calls = self.draw("draw_calendar", f"{y}-{m:02d}-15 10:00", f"WEEK_START={ws}; HOLIDAYS=india")
                    for c in calls:
                        if c.kind == "image": self.assertTrue(os.path.exists(c.file), c.file)
                        if c.kind == "text": self.assertTrue(0 <= c.top < 1072 and 0 <= c.left < 1448, c.args)

    def test_all_today_images_exist(self):
        for s in ("landscape4", "landscape5", "landscape6"):
            for d in range(1, 29 if s == "landscape4" else 32):
                self.assertTrue(os.path.exists(f"{CLOCK}/fonts/today/{s}-{d}.png"), (s, d))

    def test_full_screen_view(self):
        t = self.texts(self.draw("draw_view calendar", now="2027-01-10 10:00", config="HOLIDAYS=india; WEEK_START=mon"))
        self.assertEqual(t[:3], ["←", "January 2027", "→"]); self.assertEqual(t[3:10], "Mon Tue Wed Thu Fri Sat Sun".split())
        self.assertEqual([x for x in t[10:] if x.isdigit()], [str(d) for d in range(1, 32)]); i = t.index("26"); self.assertEqual(t[i + 1:i + 3], ["Republic", "Day"])

    def test_today_in_the_full_screen_view(self):
        for now, month, want in (("2027-01-10 10:00", "", ["10"]), ("2027-01-26 10:00", "", ["26", "Republic", "Day"]), ("2027-01-10 10:00", "2027 2", []), ("2027-01-10 10:00", "2026 1", [])):
            self.put("tmp/tableclock.calmonth", month + "\n") if month else None
            c = self.draw("draw_view calendar", now, "HOLIDAYS=india; WEEK_START=mon"); self.assertEqual([x.text for x in c if x.kind == "text" and "-h" in x.args][1:], want)

    def test_other_months(self):
        tap = lambda x, y: (self.sh(f"cal_tap {x} {y}", now="2026-12-10 10:00"), self.get("tmp/tableclock.calmonth"))
        for x, want in ((1400, "2027 1"), (1400, "2027 2"), (100, "2027 1"), (100, "2026 12"), (100, "2026 11")): self.assertEqual(tap(x, 60), ("calendar", want + "\n"))
        self.assertIn("November 2026", self.texts(self.draw("draw_view calendar"))); self.assertEqual(tap(700, 60)[0], "main"); self.assertEqual(tap(100, 300)[0], "main")


class Holidays(ClockTest):
    CONFIG = "AQI_SCALE=off; HOLIDAYS=test"

    def setUp(self):
        super().setUp()
        os.remove(self.p("tmp/tableclock/holidays")); os.mkdir(self.p("tmp/tableclock/holidays"))
        self.put("tmp/tableclock/holidays/test.txt", "# comment\n2027-01-26 Republic Day\n2026-12-25 Christmas Day\n")

    def nxt(self, now):
        return self.sh('Y=$(date +%Y); M=$(num "$(date +%m)"); D=$(num "$(date +%d)"); next_holiday && echo "$HNAME|$HDAY|$HIN" || echo none', now)

    def test_next(self):
        self.assertEqual(self.nxt("2026-12-08 10:00"), "Christmas Day|Fri 25 Dec|17")
        self.assertEqual(self.nxt("2026-12-25 10:00"), "Christmas Day|Fri 25 Dec|0")
        self.assertEqual(self.nxt("2026-12-26 10:00"), "Republic Day|Tue 26 Jan|31")
        self.assertEqual(self.nxt("2027-01-27 10:00"), "none")

    def test_card(self):
        for now, w in (("2027-01-26 09:00", "Today"), ("2027-01-25 09:00", "Tomorrow"), ("2027-01-20 09:00", "in 6 days"),
                       ("2027-02-01 09:00", "List needs updating")):
            self.assertIn(w, self.texts(self.draw("draw_cards", now=now)))

    def test_dot_only_under_holidays(self):
        dots = [c for c in self.draw("draw_calendar", now="2027-01-10 09:00") if c.kind == "box"]
        self.assertEqual(len(dots), 1)

    def test_view(self):
        t = self.texts(self.draw("draw_view holidays", now="2027-01-25 09:00"))
        self.assertIn("Republic Day", t); self.assertIn("Tuesday, 26 January", t); self.assertIn("1", t); self.assertIn("day", t); self.assertNotIn("Christmas Day", t)
        self.assertIn("Holiday list needs updating", self.texts(self.draw("draw_view holidays", now="2027-02-01 09:00")))
        self.assertIn("Today", self.texts(self.draw("draw_view holidays", now="2027-01-26 09:00")))

    def test_every_holiday_has_its_symbol(self):
        names = {l[11:].strip() for l in open(CLOCK + "/holidays/india.txt") if l[0].isdigit()}; ic = {n: self.sh(f"hol_icon '{n}'") for n in names}
        self.assertNotIn("palm", ic.values()); self.assertEqual(len(set(ic.values())), len(names)); self.assertEqual(self.sh("hol_icon 'My birthday'"), "palm")
        for d in ("", "large/"): self.assertEqual({f[:-4] for f in os.listdir(f"{CLOCK}/fonts/holidays/{d}") if f.endswith(".png")}, set(ic.values()) | {"palm"})

    def test_shipped_lists_are_valid(self):
        for f in glob.glob(CLOCK + "/holidays/*.txt"):
            with open(f) as h: days = [l.split(" ", 1) for l in h.read().splitlines() if l and not l.startswith("#")]
            for d, name in days:
                dt.date.fromisoformat(d); self.assertTrue(name.strip())


class Matches(ClockTest):
    CONFIG = "AQI_SCALE=off; HOLIDAYS=off; MATCHES=eng.1; WEEK_START=mon"
    FILE = "tmp/tableclock/matches"

    def fixtures(self, *m):     # (UTC start, home, away[, time confirmed])
        self.put(self.FILE, "".join(f"{epoch(x[0])}|{x[1]}|{x[2]}|{x[3] if len(x) > 3 else 'true'}\n" for x in m))

    def test_fetch(self):
        self.put("league.json", scoreboard(days=["2026-12-20", "2026-12-31", "2027-01-02", "2027-01-20"]))
        self.put("day-20261231.json", scoreboard(("2026-12-31T01:00Z", "Old", "Over", "post"), ("2026-12-31T06:00Z", "Leeds", "Everton", "in")))
        self.put("day-20270102.json", scoreboard(("2027-01-02T15:00Z", "Nottm Forest", "Brighton"), ("2027-01-02T12:30Z", "A|B", "C", "pre", False)))
        self.put("day-20270120.json", scoreboard())
        self.sh("update_matches")
        self.assertEqual(self.get(self.FILE).splitlines(), [f"{epoch('2026-12-31 06:00')}|Leeds|Everton|true|in|0|0|0'|20261231|||0.0|1:eng.1|11|22|1",
                         f"{epoch('2027-01-02 12:30')}|AB|C|false|pre||||20270102||||1:eng.1|11|22|1", f"{epoch('2027-01-02 15:00')}|Nottm Forest|Brighton|true|pre||||20270102||||1:eng.1|11|22|0"])
        self.assertNotIn("20261220", self.get("urls"))
        self.assertIn("matches unchanged", self.sh("update_matches"))

    def test_failed_fetch_keeps_the_old_list(self):
        self.fixtures(("2027-01-01 20:00", "Leeds", "Everton")); old = self.get(self.FILE)
        self.assertIn("failed", self.sh("update_matches || echo failed"))
        self.put("league.json", scoreboard(days=["2027-01-02"])); self.assertIn("failed for 20270102", self.sh("update_matches"))
        self.assertEqual(self.get(self.FILE), old)

    def test_when(self):
        self.fixtures(("2026-12-31 04:00", "Old", "Over"), ("2026-12-31 06:00", "Leeds", "Everton"), ("2026-12-31 18:29", "A", "B"),
                      ("2026-12-31 18:30", "C", "D"), ("2027-01-01 20:00", "E", "F", "false"))
        self.assertEqual(self.sh("next_matches 9", config='TZ="IST-5:30"').splitlines(),
                         ["Leeds v Everton|Now|started 11:30 AM", "A v B|Today|11:59 PM", "C v D|Tomorrow|12:00 AM", "E v F|Sat 2 Jan|time to be confirmed"])

    def test_local_time_with_and_without_date_d(self):
        old = 'date() { case "$1" in -d) return 1;; +%z) echo "$Z";; esac; }\n'
        for s, tz, z, want in (("2027-01-01 20:00", "IST-5:30", "+0530", "2027 1 2 0130"), ("2028-03-01 02:15", "X4", "-0400", "2028 2 29 2215")):
            self.assertEqual(self.sh(f"local_time {epoch(s)}", config=f'TZ="{tz}"'), want)
            self.assertEqual(self.sh(f"Z={z}\n{old}local_time {epoch(s)}"), want)

    def test_week_across_months_and_years(self):
        for now, ws, want, today in (("2026-12-31 10:00", "mon", [28, 29, 30, 1, 2, 3], 31), ("2027-01-02 10:00", "sun", [27, 28, 29, 30, 31, 1], 2),
                                     ("2027-03-01 10:00", "mon", [2, 3, 4, 5, 6, 7], 1), ("2027-02-28 10:00", "mon", [22, 23, 24, 25, 26, 27], 28)):
            c = self.draw("draw_calendar", now, f"WEEK_START={ws}")
            self.assertEqual(self.texts(c)[7:], [str(d) for d in want]); self.assertEqual(self.images(c), [f"today/landscape4-{today}.png"])
            for x in c: self.assertTrue(x.kind != "image" or os.path.exists(x.file))

    def test_screen_and_view(self):
        self.fixtures(("2027-01-01 20:00", "Leeds", "Everton"), ("2027-01-02 12:30", "Brighton", "Man Utd"), ("2027-01-02 15:00", "Arsenal", "Ipswich"))
        t = self.texts(self.draw()); self.assertEqual(t[-4:], ["Leeds v Everton", "Tomorrow  ·  8:00 PM", "Brighton v Man Utd", "Sat 2 Jan  ·  12:30 PM"])
        t = self.texts(self.draw("draw_view matches")); self.assertEqual(t, ["8:00 PM", "Tomorrow", "Leeds", "Everton", "12:30 PM", "Sat 2 Jan", "Brighton", "Man Utd", "3:00 PM", "Sat 2 Jan", "Arsenal", "Ipswich"])

    PLAYING = ("2026-12-31T06:00Z", "Leeds", "Everton", "in", True, 1, 0, "28'", "STATUS_FIRST_HALF")

    def test_live(self):        # kick-off to the final result, fetching only that day
        self.fixtures(("2026-12-31 06:00", "Leeds", "Everton"), ("2027-01-02 12:30", "A", "B"))
        s = self.get(self.FILE).replace("Everton|true", "Everton|true|pre||||20261231||||1:eng.1"); self.put(self.FILE, s)
        go = lambda now="2026-12-31 06:30": self.sh('d=$(live_days); [ -n "$d" ] && update_live $d; next_matches 2', now).splitlines()
        self.assertEqual(self.sh("live_days", "2026-12-31 05:59"), "")            # not before the start
        self.put("day-20261231.json", scoreboard(self.PLAYING)); self.put("urls", "")
        self.assertEqual(go(), ["Leeds 1 - 0 Everton|Live|28'||||eng.1|11|22|0", "A v B|Sat 2 Jan|12:30 PM"])
        self.assertEqual(self.get("urls").count("\n"), 1)
        c = self.draw("draw_matches"); self.assertIn("live.png", self.images(c)); self.assertIn("28'", self.texts(c))
        self.assertEqual(self.sh("next_matches 1", "2026-12-31 06:40"), "Leeds 1 - 0 Everton|Now|score at 28'||||eng.1|11|22|0")   # no answer for 10 min
        self.put("day-20261231.json", scoreboard((*self.PLAYING[:5], 1, 1, "45'+2'", "STATUS_HALFTIME")))
        self.assertEqual(go("2026-12-31 06:50")[0], "Leeds 1 - 1 Everton|Live|Half time||||eng.1|11|22|0")
        self.put("day-20261231.json", scoreboard((*self.PLAYING[:3], "post", True, 2, 1, "90'+4'", "STATUS_FULL_TIME")))
        self.assertEqual(go("2026-12-31 07:55")[0], "Leeds 2 - 1 Everton|Today|Full time||||eng.1|11|22|0")
        self.assertEqual(self.sh("live_days", "2026-12-31 07:56"), "")            # over: no more checks
        self.assertEqual(self.sh("next_matches 1", "2026-12-31 11:59")[:19], "Leeds 2 - 1 Everton"); self.assertEqual(self.sh("next_matches 1", "2026-12-31 12:01"), "A v B|Sat 2 Jan|12:30 PM")

    def test_results(self):
        row = lambda t, h, st, k: f"{epoch('2026-12-31 ' + t)}|{h}|Z|true|{st}|1|0||20261231||||1:eng.1|11|22|{k}\n"
        go = lambda *rows, now="2026-12-31 06:30", what="next_matches 2": (self.put(self.FILE, "".join(rows)), [x.split("|")[0] for x in self.sh(what, now).splitlines()])[1]
        a, b, nxt = row("04:00", "A", "post", 71), row("04:00", "B", "post", 72), row("09:00", "N", "pre", 73) + row("10:00", "O", "pre", 74)
        self.assertEqual(go(a, nxt), ["A 1 - 0 Z", "N v Z"])                                            # one result, then the next match
        self.assertEqual(go(nxt), ["N v Z", "O v Z"])
        self.assertEqual({go(a, b, nxt, now=f"2026-12-31 06:3{m}")[0] for m in (0, 1)}, {"A 1 - 0 Z", "B 1 - 0 Z"})    # several take turns
        live = row("06:00", "L", "in", 75)
        self.assertEqual(go(a, live, nxt), ["L 1 - 0 Z", "N v Z"])                                      # another match is on
        self.assertEqual(go(a, row("06:30", "S", "pre", 76), nxt), ["S v Z", "N v Z"])                  # ... or just starting
        self.assertEqual(go(a, live, nxt, what="next_matches 1 71"), ["A 1 - 0 Z"])                     # its own page stays
        self.put("day.json", scoreboard(("2026-12-31T00:31Z", "Late", "X", "post", True, 1, 0, "90'", "STATUS_FULL_TIME"), ("2026-12-31T00:29Z", "Old", "X", "post", True, 1, 0, "90'", "STATUS_FULL_TIME")))
        out = self.sh('parse_matches 20261230 1:eng.1 < "$BOX/day.json"', "2026-12-31 06:30"); self.assertIn("Late", out); self.assertNotIn("Old", out)

    def test_live_comes_first_and_failures_keep_the_score(self):
        self.put(self.FILE, f"{epoch('2026-12-31 05:00')}|A|B|true|post|3|0||20261231\n{epoch('2026-12-31 06:00')}|C|D|true|in|0|2|30'|20261231\n")
        self.put("tmp/tableclock/matches_ok", str(epoch(self.NOW))); old = self.get(self.FILE)
        self.assertEqual(self.sh("next_matches 9").splitlines(), ["C 0 - 2 D|Live|30'|||"])     # a result gives way to a live match
        self.assertEqual(self.sh("update_live 1:eng.1/20261231 || echo failed"), "failed"); self.assertEqual(self.get(self.FILE), old)

    def live(self, hs, as_, clock="43'", name="STATUS_FIRST_HALF", goals=(), poss="57.6"):
        self.put("day.json", scoreboard((*self.PLAYING[:5], hs, as_, clock, name, goals, poss)))
        self.sh('parse_matches 20261231 < "$BOX/day.json" > "$MATCHFILE"; date +%s > "$MATCHES_OK"')
        return self.sh("next_matches 1"), self.draw("draw_matches")

    def test_scorers(self):     # the latest of each team, on its side of the minute
        n, c = self.live(2, 1, goals=(("home", "A. Stach", "12'"), ("away", "João Pedro", "25'"), ("home", "D. Calvert-Lewin", "45'+2'")))
        self.assertEqual(n, "Leeds 2 - 1 Everton|Live|43'|Calvert-Lewin 45+2'|João Pedro 25'|||11|22|0")
        l, r, m = ([x for x in c if x.text and k in x.text][0] for k in ("Calvert", "Pedro", "43'")); b, = [x for x in c if x.kind == "image"]
        self.assertGreaterEqual(l.left, 24); self.assertLessEqual(1448 - l.right, b.x)            # its box ends before the badge
        self.assertGreater(r.left, m.left); self.assertLessEqual(1448 - r.right, 890)
        n, c = self.live(0, 1, goals=(("away", "J. Hill", "80'", True),)); self.assertIn("|Live|43'||Hill og 80'|", n)
        self.assertEqual(len([x for x in c if x.kind == "text"]), 3)

    def test_long_scorer_is_shortened(self):
        self.assertEqual(self.sh('W=1448; sw=177; ty=0; REG=x; txt() { echo "$2 $7"; }; draw_scorer 0 "Williams-Barnett 45+2\'"').split(" ", 1)[1], "W-Barnett 45+2'")

    def test_possession_at_0_0(self):
        n, c = self.live(0, 0); self.assertEqual(n, "Leeds 0 - 0 Everton|Live|43'|||58||11|22|0")
        self.assertIn("58%", self.texts(c)); self.assertIn("42%", self.texts(c))
        for clock, name in (("45'+2'", "STATUS_FIRST_HALF"), ("45'", "STATUS_HALFTIME")):
            _, c = self.live(0, 0, clock, name); t = [x for x in c if x.text and "%" in x.text]
            self.assertLessEqual(t[1].left + 90, 892); self.assertGreaterEqual(min(x.x for x in c if x.kind == "image"), 24)
        self.assertIn("HT", self.texts(c))
        _, c = self.live(0, 0, "1'", poss="0.0"); self.assertFalse([t for t in self.texts(c) if "%" in t])   # not known yet

    def test_live_matches_take_turns(self):
        t = epoch("2026-12-31 06:00")
        def shown(live, minutes=10):    # the home teams on the screen, minute by minute
            self.put(self.FILE, "".join(f"{t}|{h}|X|true|in|1|0|30'|20261231|||\n" for h in live) + f"{t + 9000}|Next|X|true|pre||||20261231|||\n")
            s = f'echo $(({t} + 3600)) > "$MATCHES_OK"; for m in {" ".join(map(str, range(minutes)))}; do for s in 0 59; do FAKE_NOW=$(({t} + 1800 + m * 60 + s)); echo $(next_matches 2 | cut -d" " -f1); done; done'
            out = self.sh(s).splitlines()
            self.assertEqual(out[::2], out[1::2])               # no change within a minute
            return out[::2]
        self.assertEqual(set(shown("A")), {"A Next"}); self.assertEqual(set(shown("AB")), {"A B"})
        for live in ("ABC", "ABCD", "ABCDE"):
            o = shown(live); self.assertNotIn("Next", " ".join(o))
            for a, b in zip(o, o[1:]): self.assertNotEqual(a, b)
            for k in range(len(o) - 2): self.assertEqual(set(" ".join(o[k:k + 3]).split()), set(live))   # all seen within 3 minutes

    TWO = 'MATCHES="uefa.champions eng.1"'

    def test_two_leagues_fetch(self):       # the cup has stages instead of days: whole months
        self.put("league.json", scoreboard(days=["2026-12-31"]))
        self.put("day-20261231.json", scoreboard(("2026-12-31T20:00Z", "Arsenal", "Leeds")))
        cup = json.loads(scoreboard()); cup["leagues"][0]["calendar"] = [{"label": "Cup", "entries": [{"label": "Final", "startDate": "2027-06-01T07:00Z"}]}]
        self.put("uefa.champions-league.json", json.dumps(cup, separators=(",", ":")))
        self.put("uefa.champions-day-202612.json", scoreboard(("2026-12-09T20:00Z", "Old", "Over", "post", True, 1, 0, "90'", "STATUS_FULL_TIME"), ("2026-12-31T20:00Z", "Porto", "Inter")))
        self.put("uefa.champions-day-202701.json", scoreboard(("2027-01-01T01:00Z", "Night", "Game"), ("2027-01-19T20:00Z", "Lille", "Roma")))
        self.sh("update_matches", config=self.TWO)
        self.assertEqual([(l.split("|")[1], l.split("|")[8], l.split("|")[12]) for l in self.get(self.FILE).splitlines()],
                         [("Porto", "20261231", "1:uefa.champions"), ("Arsenal", "20261231", "2:eng.1"), ("Night", "20261231", "1:uefa.champions"), ("Lille", "20270119", "1:uefa.champions")])
        old = self.get(self.FILE); os.remove(self.p("uefa.champions-league.json"))      # one league fails: the other is still updated
        self.put("day-20261231.json", scoreboard(("2026-12-31T20:30Z", "Arsenal", "Leeds")))
        self.assertIn("bad", self.sh("update_matches || echo bad", config=self.TWO))
        self.assertEqual([l for l in self.get(self.FILE).splitlines() if "champions" in l], [l for l in old.splitlines() if "champions" in l])
        self.assertIn(str(epoch("2026-12-31 20:30")), self.get(self.FILE))

    def test_months(self):
        for now, want in (("2026-12-31 06:30", "202612 202701"), ("2027-04-01 01:00", "202703 202704"), ("2027-01-02 12:00", "202701 202702"), ("2027-02-10 12:00", "202702 202703")):
            self.assertEqual(self.sh("echo $(match_months)", now), want)

    def test_champions_league_first(self):
        t = epoch("2026-12-31 06:00"); u, p = "1:uefa.champions", "2:eng.1"
        row = lambda h, l: f"{t}|{h}|X|true|in|1|0|30'|20261231||||{l}\n"
        def shown(cup, pl):
            self.put(self.FILE, "".join(row(h, p) for h in pl) + "".join(row(h, u) for h in cup))
            s = f'echo $(({t} + 3600)) > "$MATCHES_OK"; for m in 0 1 2 3 4 5; do FAKE_NOW=$(({t} + 1800 + m * 60)); echo $(next_matches 2 | cut -d" " -f1); done'
            return self.sh(s, config=self.TWO).splitlines()
        self.assertEqual(set(shown("a", "A")), {"a A"}); self.assertEqual(set(shown("ab", "AB")), {"a b"})
        o = shown("a", "ABC"); self.assertTrue(all(x.startswith("a ") for x in o)); self.assertEqual({x[2] for x in o}, set("ABC"))
        self.assertEqual({c for x in shown("abc", "AB") for c in x.split()}, set("abc"))

    def test_crests(self):
        fonts = self.p("tmp/tableclock/fonts"); src = os.path.realpath(fonts); os.remove(fonts); os.makedirs(fonts + "/logos/teams/92")
        for n in os.listdir(src): os.symlink(os.path.join(src, n), os.path.join(fonts, n))
        t = epoch("2026-12-31 20:00"); crests = lambda c: [x for x in c if x.kind == "image" and "/teams/" in x.file]
        for who in (("A", "B"), ("Nottm Forest", "Bournemouth")):
            self.put(self.FILE, f"{t}|{who[0]}|{who[1]}|true|pre||||20261231||||1:eng.1|11|22\n")
            for what, font, lo, hi, d, z in (("draw_all", "SEMI", 24, 890, "teams/92", 92),):
                f = lambda n: f"tmp/tableclock/fonts/logos/{d}/{n}.png"
                for n in ("11", "22"):
                    if os.path.exists(self.p(f(n))): os.remove(self.p(f(n)))
                self.put(f(11), ""); self.assertEqual(crests(self.draw(what)), [])      # both or none
                self.put(f(22), ""); c = self.draw(what); a, b = crests(c); m, = [x for x in c if x.text == " v ".join(who)]
                self.assertEqual([os.path.basename(x.file) for x in (a, b)], ["11.png", "22.png"])
                self.assertGreaterEqual(a.x, lo); self.assertLess(a.x + z, m.left)
                self.assertGreater(b.x, m.left + int(self.sh(f'textw {font} {m.px} "{m.text}"'))); self.assertLessEqual(b.x + z, hi)

    def test_table_fetch(self):
        self.put("standings.json", standings(20)); self.sh("update_tables")
        t = self.get("tmp/tableclock/table-eng.1").splitlines(); self.assertEqual(len(t), 20)
        self.assertEqual((t[0], t[9], t[19]), ("1|101|Team 1|18|+9|59|Up", "10|110|Team 10|18|0|50|", "20|120|Team 20|18|-10|40|"))
        os.remove(self.p("standings.json")); self.sh("update_tables"); self.assertEqual(self.get("tmp/tableclock/table-eng.1").splitlines(), t)   # a failure keeps it
        self.put("standings.json", standings(4).replace("]}}]}", "]}},{\"x\":[") + standings(4)[len('{"children":[{"standings":{"entries":['):].replace("]}}]}", "]}]}"))
        self.sh("update_tables"); self.assertEqual(self.get("tmp/tableclock/table-eng.1").splitlines(), t)     # groups are not one table

    def test_league_page(self):
        t = epoch("2027-01-02 12:00")
        for n, lg, lines in ((20, "eng.1", 20), (18, "ger.1", 18), (4, "ind.1", 4), (24, "esp.1", 24), (36, "uefa.champions", 36)):
            self.put(self.FILE, "".join(f"{t + i}|Home{i}|Away|true|pre||||20270102||||1:{lg}|11|22\n" for i in range(7)) + f"{t}|Other|X|true|pre||||20270102||||2:x.1|11|22\n")
            self.put(("" if lg == "eng.1" else lg + "-") + "standings.json", standings(n, "Wolverhampton Wanderers"))
            self.sh("update_tables", config=f"MATCHES={lg}")
            c = self.draw(f"draw_view league:{lg}", config=f"MATCHES={lg}"); x = self.texts(c)
            self.assertEqual(sum("Wolverhampton" in k for k in x), lines); self.assertEqual(sum("Home" in k for k in x), 5); self.assertFalse([k for k in x if "Other" in k])
            self.assertIn({"eng.1": "Premier League", "uefa.champions": "Champions League"}.get(lg, ""), x + [""])
            for k in c:                                                   # everything is on the screen
                if k.kind == "text": self.assertGreaterEqual(k.left, 0); self.assertLessEqual(k.top + k.px, 1072)
                if k.kind == "box" and k.color == "BLACK": self.assertLessEqual(k.top + k.height, 1072); self.assertLessEqual(k.left + k.width, 1442)
            names = [k for k in c if k.text and "Wolverhampton" in k.text]
            self.assertEqual(len({k.left for k in names}), 3 if n > 20 else 2)
            self.assertLessEqual(names[0].left + int(self.sh(f'textw MED {names[0].px} "{names[0].text}"')), names[0].left + 480)

    def test_places_in_a_league(self):      # the badges behind them, and no text on another
        zones = ((4, "Champions League"), (5, "Europa League"), (17, ""), (20, "Relegation")); self.put("standings.json", standings(20, "Nottm Forest", zones).replace('"-10"', '"-100"').replace('"59"', '"100"')); self.sh("update_tables")
        c = self.draw("draw_view league:eng.1"); self.assertEqual([x.split("/")[1][:-6] for x in self.images(c) if "badges/" in x], ["black"] * 4 + ["line"] + ["grey"] * 3)
        white = [k.text for k in c if k.kind == "text" and "-h" in k.args]; self.assertEqual(white, ["1", "2", "3", "4"])
        rows = {}
        for k in c:
            if k.kind == "text" and k.top + k.px // 2 < 830: rows.setdefault((k.left >= 729, round((k.top + k.px * .516) / 20)), []).append((k.left, k.left + int(self.sh(f'textw {"SEMI" if "Semi" in k.regular else "MED" if "Medium" in k.regular else "REG"} {k.px} "{k.text.replace(chr(8722), "+")}"'))))
        self.assertEqual(len(rows), 22)
        for (second, _), r in rows.items():
            r.sort(); self.assertLessEqual(r[-1][1], 1420 if second else 697)
            for (_, a), (b, _) in zip(r, r[1:]): self.assertLess(a + 6, b, r)

    def test_scores_on_the_league_page(self):
        t = epoch("2026-12-31 06:00"); self.put(self.FILE, f"{t}|Leeds|Everton|true|in|10|0|64'|20261231||||1:eng.1|11|22\n{t}|Hull|Spurs|true|in|1|1|HT|20261231||||1:eng.1|11|22\n"); self.put("tmp/tableclock/matches_ok", str(t + 1800))
        for z in ("72", "92"): os.makedirs(self.p(f"mnt/us/extensions/clock/logos/teams/{z}"), exist_ok=True)
        c = self.draw("draw_view league:eng.1", config="MATCHES=eng.1"); x = self.texts(c); self.assertIn("Leeds 10 - 0 Everton", x); self.assertIn("Half time", x); self.assertEqual(self.images(c).count("live.png"), 2)

    def test_league_page_without_data(self):
        self.assertIn("The table needs Wi-Fi", self.texts(self.draw("draw_view league:eng.1")))

    def on_screen(self, calls):
        for k in calls:
            if k.kind == "text": self.assertGreaterEqual(k.left, 0); self.assertGreaterEqual(k.top, 0); self.assertLessEqual(k.top + k.px, 1072)
            if k.kind == "box" and k.color == "BLACK": self.assertLessEqual(k.top + k.height, 1072); self.assertLessEqual(k.left + k.width, 1442)

    def test_page_before_a_match(self):
        for n in (0, 1, 5):
            c = self.before(n)
            t = self.texts(c); self.on_screen(c)
            for x in ("Leeds", "Atlético", "Sat 2 Jan", "12:30 PM", "Old Ground", "11th", "22nd", "Goal diff.", "Scored", "27", "18", "Conceded", "14", "25", "Last five"): self.assertIn(x, t)
            m = self.images(c); self.assertEqual([m.count(f"match/{x}.png") for x in "WDL"], [4, 2, 4])       # WDLWW, LLDLW
            self.assertEqual(sum(x.endswith((" 2025", " 2024", " 2023", " 2022", " 2021")) for x in t), n); self.assertEqual("No earlier meetings" in t, n == 0)
            if n: self.assertIn("26 Jan 2025", t); self.assertIn("3", t)
            for k in c:                                                            # no label runs into the next
                if k.text in ("Place", "Points", "Goal diff.", "Scored", "Conceded"): self.assertLessEqual(int(self.sh(f'textw REG {k.px} "{k.text}"')), 1448 - k.left - k.right)
        # the last hour: only the minutes
        c = self.texts(self.draw("draw_view match:77", "2027-01-02 11:48")); self.assertIn("42 min", c); self.assertIn("Starts in", c); self.assertNotIn("12:30 PM", c)
        os.remove(self.p("tmp/tableclock/match-77")); c = self.texts(self.draw("draw_view match:77")); self.assertIn("Loading...", c); self.assertIn("12:30 PM", c)

    def before(self, n):
        self.put(self.FILE, f"{epoch('2027-01-02 12:30')}|Leeds|Atlético|true|pre||||20270102||||1:eng.1|11|22|77\n")
        self.put("standings.json", standings(30).replace('"111"', '"11"').replace('"122"', '"22"'))
        self.put("summary-77.json", summary("pre", stats={"totalGoals": (27, 18), "goalsConceded": (14, 25)}, meetings=n))
        self.sh("update_tables; update_match 77"); return self.draw("draw_view match:77")

    def test_page_of_a_live_match(self):
        full = {k: (5, 9) for k in "possessionPct totalShots shotsOnTarget wonCorners offsides saves foulsCommitted".split()}
        goals = [(0, "kickoff", "x", "")] + [(11, "goal", "João Pedro", "7'"), (22, "penalty---scored", "Igor Thiago", "45'+2'"), (11, "own-goal", "Ilia Gruev", "50'"), (11, "goal", "João Pedro", "62'"), (22, "red-card", "Virgil van Dijk", "66'"), (22, "yellow-card", "No Body", "67'")]
        c = self.live_page(summary("in", 3, 1, "68'", full, goals)); t = self.texts(c); self.on_screen(c); m = [os.path.basename(x) if x.endswith("live.png") else x for x in self.images(c)]
        for x in ("3 - 1", "Leeds", "Atlético", "68'", "Pedro 7'", "Pedro 62'", "Gruev 50' og", "Thiago 45+2' pen", "van Dijk 66'", "Possession", "5% – 95%", "Corners", "5 – 9"): self.assertIn(x, t)
        self.assertFalse([x for x in t if "Twice" in x or "Body" in x or "Helper" in x or x in ("Offsides", "Saves", "Fouls")])
        self.assertEqual([m.count(x) for x in ("live.png", "match/ball.png", "match/card.png", "match/now.png")], [1, 4, 1, 1])
        for x in ("match/seg-557-2.png", "match/seg-557-1.png"): self.assertIn(x, m)                       # the first half over, the second begun
        t = self.texts(self.live_page(summary("in", 0, 0, "3'", {"possessionPct": (61, 39), "totalShots": (0, 0), "wonCorners": (1, 0)})))
        self.assertIn("61% – 39%", t); self.assertIn("1 – 0", t); self.assertNotIn("Shots", t)     # nothing to tell yet
        self.assertIn("Statistics appear as the match goes on", self.texts(self.live_page(summary("in", 0, 0, "1'", {"totalShots": (0, 0)}))))
        c = self.live_page(summary(clock="HT")); self.assertIn("Half time", self.texts(c)); self.assertNotIn("match/now.png", self.images(c)); self.assertIn("match/seg-557-0.png", self.images(c))
        c = self.live_page(summary("post", 2, 2)); self.assertIn("Full time", self.texts(c)); self.assertNotIn("live.png", self.images(c)); self.assertEqual(self.images(c).count("match/seg-557-2.png"), 2)
        c = self.live_page(summary("in", 2, 2, "105'")); self.assertIn("120'", self.texts(c)); self.assertEqual(self.images(c).count("match/seg-389-2.png"), 2); self.assertIn("match/seg-260-1.png", self.images(c))

    def test_names_on_the_timeline_never_overlap(self):
        few = [(11, "goal", "A Rudoni", "27'"), (22, "goal", "B Thiago", "45'")]
        two = [(11, "goal", "A Barnes", "10'"), (11, "goal", "A Barnes", "20'")]
        late = [(11 + 11 * (k % 2), "goal", "Alexis Mac Allister", f"90'+{k}'") for k in range(10)]
        many = [(11, "goal", "Trent Alexander-Arnold", f"{5 * k + 1}'") for k in range(16)]
        for ev, px in ((few, 60), (two, 60), (late, 38), (many, 38)):
            c = self.live_page(summary("in", 9, 9, "90'+9'", events=ev)); self.on_screen(c)
            n = [k for k in c if k.kind == "text" and k.px in (60, 46, 38) and 340 < k.top < 656 and k.text not in ("League table", "All matches")]
            self.assertEqual(len(n), len(ev)); self.assertEqual({k.px for k in n}, {px})
            box = [(k.left, k.top, k.left + int(self.sh(f'textw MED {k.px} "{k.text}"')), k.top + k.px) for k in n]
            box += [(k.x, k.y, k.x + 34, k.y + 34) for k in c if k.kind == "image" and k.file.endswith("ball.png")] if ev is not late else []
            for i, a in enumerate(box):
                self.assertGreaterEqual(a[0], 116); self.assertLessEqual(a[2], 1432); self.assertGreaterEqual(a[1], 344); self.assertLessEqual(a[3], 656)
                for b in box[:i]: self.assertFalse(a[0] < b[2] and b[0] < a[2] and a[1] < b[3] and b[1] < a[3], (a, b))

    def live_page(self, page):
        self.put(self.FILE, f"{epoch('2026-12-31 05:20')}|Leeds|Atlético|true|in|2|1|60'|20261231||||1:eng.1|11|22|77\n")
        self.put("summary-77.json", page); self.sh('date +%s > "$MATCHES_OK"; update_match 77'); return self.draw("draw_view match:77")

    def test_main_loop_survives_every_view(self):     # a view that reuses a variable of the main loop can stop the clock
        self.live_page(summary(events=[(11, "goal", "A B", "7'")])); os.remove(self.p("tmp/tableclock/match-77"))
        src = self.moved(f"{CLOCK}/bin/clock.sh"); self.put("loop.sh", src[src.index('\nwhile [ ! -f "$STOP" ]; do') + 1:src.index("\ncleanup\n", src.index('\nwhile [ ! -f "$STOP" ]; do'))])
        start = src[src.index("\nlastmin=$(date") + 1:].split("\n")[0]
        self.stub("usleep", 'k=$(cat "$BOX/k" 2>/dev/null); k=$((k + 1)); echo $k > "$BOX/k"; [ $k -ge 8 ] && touch "$BOX/tmp/tableclock.stop"; /bin/sleep 0.1')
        for v in ("match:77", "match:78", "league:eng.1", "matches", "calendar", "weather", "time", "story"):
            self.put("k", "0"); self.put("calls", "")
            out = self.sh(f'STOP=$BOX/tmp/tableclock.stop; rm -f "$STOP"; layout; VIEW=main; PIDS=; {start}\nlastmin=x; echo {v} > "$VIEWFLAG"; . "$BOX/loop.sh"; wait; echo alive $((MINS))', "2026-12-31 06:31")
            self.assertTrue(out.endswith("alive 1"), (v, out, self.err)); self.assertEqual(self.err, "", v)
            if v == "match:77": self.assertIn("match page updated", out); self.assertIn("B 7'", self.texts([Call(l.split("\037")[:-1]) for l in self.get("calls").splitlines()]))

    def test_match_page_without_data(self):
        self.live_page(summary()); page = "tmp/tableclock/match-77"; old = self.get(page); self.assertTrue(old)
        self.put("summary-77.json", "<html>"); self.sh("update_match 77", "2026-12-31 06:31"); self.assertEqual(self.get(page), old)      # a failure keeps the page
        os.remove(self.p(page)); t = self.texts(self.draw("draw_view match:77"))
        for x in ("Loading...", "2 - 1", "60'"): self.assertIn(x, t)             # until then what the list of matches says
        self.assertIn("This match is over", self.texts(self.draw("draw_view match:78")))
        for now, want in (("2026-12-31 05:19", "no"), ("2026-12-31 05:20", "yes"), ("2026-12-31 08:21", "no")): self.assertEqual(self.sh("match_on 77 && echo yes || echo no", now), want)

    def test_the_newer_score_counts(self):        # of the list, here 2 - 1, and of the page, 1 - 0
        self.live_page(summary("in", 1, 0, "58'")); view = lambda: self.texts(self.draw("draw_view match:77"))
        self.assertIn("1 - 0", view()); self.assertIn("58'", view())
        self.put("tmp/tableclock/matches_ok", str(epoch(self.NOW) + 20)); t = view(); self.assertIn("2 - 1", t); self.assertIn("60'", t); self.assertNotIn("1 - 0", t); self.assertNotIn("Statistics appear as the match goes on", t)

    def test_pages_are_fetched_ahead(self):
        t = epoch("2026-12-31 08:00"); row = lambda k, st="pre": f"{t}|Leeds|Everton|true|{st}||||20261231||||1:eng.1|11|22|{k}\n"; page = lambda k: self.get(f"tmp/tableclock/match-{k}")
        only = "next_matches() { :; }; "          # just those on the home screen
        for k in (77, 78, 79): self.put(f"summary-{k}.json", summary("pre"))
        self.put(self.FILE, row(77) + row(78) + row(79)); self.put("tmp/tableclock.matches", "77|78|"); urls = lambda: (self.get("urls") or "").count("summary")
        self.sh(only + "fetch_ahead"); self.assertEqual(urls(), 2); self.assertTrue(page(77) and page(78)); self.assertIsNone(page(79)); self.assertNotIn("Loading...", self.texts(self.draw("draw_view match:77")))
        self.sh(only + "fetch_ahead", "2026-12-31 06:50"); self.assertEqual(urls(), 2); self.sh(only + "fetch_ahead", "2026-12-31 07:00"); self.assertEqual(urls(), 4)      # every half an hour
        self.assertEqual(page(77).split("\n")[0], str(epoch(self.NOW)))                                                         # the same page: nothing to draw again
        self.sh(only + "fetch_ahead", "2026-12-31 08:10"); self.assertEqual(urls(), 6)                                                  # while it is on
        self.sh(only + "fetch_ahead; fetch_ahead", "2026-12-31 08:10"); self.assertEqual(urls(), 6)                                      # every minute
        self.sh(only + 'echo "79|78|" > "$SHOWN"; fetch_ahead', "2026-12-31 08:10"); self.assertEqual(urls(), 7); self.put("tmp/tableclock.matches", "77|78|")      # others take their turn
        for k in (77, 78): self.sh(f"rm -f $MPAGE-{k}*")
        self.sh(only + "fetch_ahead"); self.sh(only + "fetch_ahead", "2026-12-31 07:00"); self.assertEqual(urls(), 11)
        wait = lambda k, now: int(self.sh(f"open_match {k}; echo $(( MNEXT > 0 ? MNEXT - $(date +%s) : 0 ))", now))
        self.assertEqual(wait(77, "2026-12-31 07:10"), 3000); self.assertEqual(wait(77, "2026-12-31 07:50"), 0); self.assertTrue(page(77) and page(78))      # shown, and fetched again if it is old
        self.assertEqual(wait(77, "2026-12-31 08:01"), 0); self.assertIsNone(page(77)); self.assertIsNone(self.get("tmp/tableclock/match-77.at"))      # from before the match
        self.put(self.FILE, row(77, "in") + row(78)); self.sh("update_match 77", "2026-12-31 08:30"); self.assertEqual(wait(77, "2026-12-31 08:31"), 0); self.assertTrue(page(77))
        self.assertEqual(wait(79, "2026-12-31 08:33"), 0); self.assertTrue(page(77)); self.put("tmp/tableclock.matches", "78|"); wait(79, "2026-12-31 08:33"); self.assertIsNone(page(77))      # only what is on the home screen is kept
        self.sh("update_match 78", "2026-12-31 07:00"); self.put(self.FILE, row(78, "post")); self.assertEqual(wait(78, "2026-12-31 07:01"), 0); self.assertIsNone(page(78))

    def test_all_listed_matches_are_fetched_ahead(self):
        t = epoch("2026-12-31 08:00"); row = lambda k: f"{t + k}|Leeds|Everton|true|pre||||20261231||||1:eng.1|11|22|{k}\n"; has = lambda: [k for k in range(70, 80) if self.get(f"tmp/tableclock/match-{k}")]
        self.put(self.FILE, "".join(map(row, range(70, 80)))); self.put("tmp/tableclock.matches", "70|71|"); self.sh("fetch_ahead"); tried = lambda: (self.get("urls") or "").count("summary")
        self.assertEqual((has(), tried()), ([], 2))                                                          # nothing comes: it does not go on
        for k in range(70, 80): self.put(f"summary-{k}.json", summary("pre"))
        self.sh("fetch_ahead"); self.assertEqual((has(), tried()), (list(range(70, 78)), 10)); self.sh("fetch_ahead"); self.assertEqual(tried(), 10)
        for k in range(70, 80): os.remove(self.p(f"summary-{k}.json"))
        self.sh("fetch_ahead", "2026-12-31 07:20"); self.assertEqual((has(), tried()), (list(range(70, 78)), 12))           # nor with old ones
        self.sh("open_match 75"); self.assertEqual(has(), list(range(70, 78))); self.put("tmp/tableclock.ahead", "72|"); self.sh("open_match 75"); self.assertEqual(has(), [70, 71, 72, 75])

    def test_taps_on_matches(self):
        t = epoch("2026-12-31 20:00"); row = lambda h, l: f"{t}|{h}|X|true|pre||||20261231||||{l}\n"
        tap = "layout; draw_all; section_at 130 760; section_at 500 950; section_at 130 600"
        for lines, want in ((row("A", "2:eng.1|11|22|71") + row("B", "1:uefa.champions|11|22|72"), "match:71\nmatch:72\ncalendar"), (row("A", "2:eng.1|11|22|71"), "match:71\nmatch:71\ncalendar"),
                            (row("A", "2:eng.1") + row("B", "2:eng.1"), "matches\nmatches\ncalendar"), ("", "matches\nmatches\ncalendar")):
            self.put(self.FILE, lines); self.assertEqual(self.sh(tap, config=self.TWO), want)

    def many(self, n=8, league="eng.1"):      # one being played, one over, and the rest still to come
        t = epoch("2026-12-31 06:00"); row = lambda t, h, a, rest, k: f"{t}|{h}|{a}|true|{rest}|20261231||||1:{league}|{k}|{k + 20}|{70 + k}\n"
        self.put(self.FILE, row(t, "Nottm Forest", "Bournemouth", "in|10|0|67'", 1) + "".join(row(t + 3600 * k, "Bournemouth", "Nottm Forest", "pre|||", k) for k in range(2, n + 1)))
        self.put("tmp/tableclock/matches_ok", str(t + 1800))

    def test_all_matches(self):
        self.many(); c = self.draw("draw_view matches"); t = self.texts(c); self.assertEqual(self.images(c).count("live.png"), 1); self.assertEqual(t[:4], ["10 - 0", "67'", "Nottm Forest", "Bournemouth"]); self.assertEqual(len(t), 32); self.assertIn("8:00 AM", t)
        for x, y, v in ((10, 10, 71), (1400, 200, 72), (300, 300, 73), (1400, 1060, 78)):
            self.put("tmp/tableclock.viewcur", "matches"); self.sh(f"POWERDEV=x; START=0; on_tap {y} {1447 - x}"); self.assertEqual(self.get("tmp/tableclock.view").strip(), f"match:{v}")
        self.many(3); self.draw("draw_view matches"); self.sh("POWERDEV=x; START=0; on_tap 1000 700"); self.assertEqual(self.get("tmp/tableclock.view").strip(), "main")
        t = self.texts(self.draw("FAKE_NOW=$((FAKE_NOW + 3600)); draw_view matches")); self.assertIn("Starts in", t); self.assertIn("30 min", t)

    def test_lists_follow_the_scores(self):       # the page with all matches and that of a league
        for view in ("matches", "league:eng.1"):
            self.many(); self.put("calls", ""); go = f'refresh() {{ echo "refresh $1"; }}; VIEW={view}; VIEWAT=0; draw_view $VIEW; list_again 0630; '
            self.assertEqual(self.sh(go + 'echo "$VIEWAT"; list_again 0630; list_again 0631').splitlines(), [str(epoch(self.NOW))])       # nothing new; it stays during a match
            self.assertEqual(self.sh(go + "/bin/sleep 1; sed -i.x 's/|10|0|/|10|1|/' \"$MATCHFILE\"; list_again 0630; list_again 0630; grep -c '10 - 1' \"$BOX/calls\"").splitlines(), ["refresh ", "1"])
            self.put(self.FILE, self.get(self.FILE).split("\n", 1)[1]); self.assertEqual(self.sh(go + 'echo "$VIEWAT"'), "0")

    def test_button_to_the_table(self):
        self.live_page(summary(events=[(11, "goal", f"Player Number {i}", f"{i}'") for i in range(8)]))
        for page in (self.draw("draw_view match:77"), self.live_page(summary("pre"))):
            b, = [c for c in page if c.text == "League table"]; self.assertEqual(b.top, 1010)
            for c in page:
                if c.kind == "text" and c.top < 1000: self.assertLessEqual(c.top + c.px, 1012, c.args)       # nothing over the button
        for x, y, v in ((200, 1030, "league:eng.1"), (200, 900, "main"), (900, 1030, "main"), (500, 1030, "matches"), (500, 900, "main")):
            self.put("tmp/tableclock.viewcur", "match:77"); self.sh(f'POWERDEV=x; START=0; on_tap {y} {1447 - x}'); self.assertEqual(self.get("tmp/tableclock.view").strip(), v)

    def test_countdown_in_the_last_hour(self):
        t = epoch("2026-12-31 20:00"); row = lambda e, h, ok="true": f"{e}|{h}|X|{ok}|pre||||20261231||||1:eng.1|11|22|7\n"
        self.put(self.FILE, row(t, "A") + row(t + 1800, "B"))
        at = lambda d: self.sh(f"FAKE_NOW=$(({t} - {d})); next_matches 2").splitlines()
        for d, a, b in ((3601, "", ""), (3600, "60", ""), (3541, "60", ""), (3540, "59", ""), (1800, "30", "60"), (61, "2", "32"), (60, "1", "31"), (1, "1", "31")):
            self.assertEqual([l.split("|")[1:10] for l in at(d)], [["Today", "8:00 PM", a, "", "", "eng.1", "11", "22", "7"], ["Today", "8:30 PM", b, "", "", "eng.1", "11", "22", "7"]], d)
        self.assertEqual(at(0)[0].split("|")[1:4], ["Now", "started 8:00 PM", ""])
        self.put(self.FILE, row(t, "A", "false")); self.assertEqual(at(600)[0].split("|")[1:4], ["Today", "time to be confirmed", ""])
        self.put(self.FILE, row(t, "Wolverhampton") + row(t + 1800, "B")); self.put("tmp/tableclock/matches_ok", str(t))
        for now, want in (("2026-12-31 19:00", ["60"]), ("2026-12-31 19:30", ["30", "60"]), ("2026-12-31 19:59", ["1", "31"]), ("2026-12-31 18:59", []), ("2026-12-31 20:00", ["30"])):
            for news in ("toi", "off"):
                c = self.draw("draw_matches", now, f"MATCHES=eng.1; NEWS={news}"); soon = [x for x in c if x.kind == "image" and "/soon/" in x.file]
                self.assertEqual([os.path.basename(x.file)[:-4] for x in soon], want, now)
                for x in soon:
                    w, h = struct.unpack(">II", open(x.file, "rb").read(24)[16:]); self.assertAlmostEqual(x.x + w / 2, 457, delta=3)       # centred (no logo here)
                    self.assertFalse([y for y in c if y.text and abs(y.top - x.y) < 20])        # without the time
                    self.assertLessEqual(x.y + h, 878 if news == "toi" else 1062)

    def test_every_minute_has_a_label(self):
        for n in range(1, 61):
            with open(f"{CLOCK}/fonts/soon/{n}.png", "rb") as f: w, h = struct.unpack(">II", f.read(24)[16:])
            self.assertEqual(h, 58)
            if n % 7 == 1: self.assertAlmostEqual(w, 36 + int(self.sh(f'textw SEMI 60 "Starts in {n} min"')), delta=3)

    def test_logos_of_two_leagues(self):
        fonts = self.p("tmp/tableclock/fonts"); src = os.path.realpath(fonts); os.remove(fonts); os.makedirs(fonts + "/logos")
        for n in os.listdir(src): os.symlink(os.path.join(src, n), os.path.join(fonts, n))
        for n in ("eng.1", "uefa.champions"):
            for v in ("", "-mini", "-tiny"): self.put(f"tmp/tableclock/fonts/logos/{n}{v}.png", "")
        t = epoch("2026-12-31 20:00"); row = lambda h, l: f"{t}|{h}|X|true|pre||||20261231||||{l}\n"
        logos = lambda c: [os.path.basename(x.file) for x in c if x.kind == "image" and "/logos/" in x.file]
        self.put(self.FILE, row("A", "1:uefa.champions") + row("B", "2:eng.1"))
        self.assertEqual(logos(self.draw(config=self.TWO)), ["uefa.champions-mini.png", "eng.1-mini.png"])
        self.assertEqual(logos(self.draw("draw_view matches", config=self.TWO)), ["uefa.champions-tiny.png", "eng.1-tiny.png"])
        self.put(self.FILE, row("A", "1:uefa.champions") + row("B", "1:uefa.champions"))
        self.assertEqual(logos(self.draw(config=self.TWO)), ["uefa.champions-mini.png"] * 2)

    def test_postponed_is_dropped(self):
        self.put("day.json", scoreboard((*self.PLAYING[:3], "post", True, 0, 0, "0'", "STATUS_POSTPONED")))
        self.assertEqual(self.sh('parse_matches 20261231 < "$BOX/day.json"'), "")

    def test_logo(self):
        self.fixtures(("2027-01-01 20:00", "Nottm Forest", "Crystal Palace"), ("2027-01-02 12:30", "Leeds", "Everton"))
        logos = lambda c: [x for x in c if x.kind == "image" and "/logos/" in x.file]
        self.assertEqual(logos(self.draw()), [])
        fonts = self.p("tmp/tableclock/fonts"); src = os.path.realpath(fonts); os.remove(fonts); os.makedirs(fonts + "/logos")
        for n in os.listdir(src):
            if n != "logos": os.symlink(os.path.join(src, n), os.path.join(fonts, n))
        self.put("tmp/tableclock/fonts/logos/eng.1-mini.png", "")
        for news in ("toi", "off"):
            c = self.draw(config=f"MATCHES=eng.1; NEWS={news}"); l = logos(c); self.assertEqual(len(l), 2)
            for x in l:                 # left of the day and time, inside the frame
                k = [y for y in c if y.text and "  ·  " in y.text and y.kind == "text" and abs(y.top - x.y) < 20][0]
                self.assertGreaterEqual(x.x, 24); self.assertLessEqual(x.x + 70, k.left); self.assertLessEqual(x.y + 70, 878 if news == "toi" else 1062)
        self.assertEqual(logos(self.draw(config="MATCHES=esp.1")), [])   # another league

    def test_nothing_to_show(self):
        self.assertIn("Matches need Wi-Fi", self.texts(self.draw())); self.put(self.FILE, "")
        self.assertIn("No matches scheduled", self.texts(self.draw())); self.assertIn("No matches scheduled", self.texts(self.draw("draw_view matches")))

    def test_redraw_when_a_match_ends(self):
        self.fixtures(("2026-12-31 05:00", "Leeds", "Everton"), ("2027-01-01 20:00", "A", "B"))
        s = 'touch "$MDRAWN"; MSHOWN=$(next_matches 2); matches_changed && echo yes || echo no; FAKE_NOW=$((FAKE_NOW + 1800)); matches_changed && echo yes || echo no'
        self.assertEqual(self.sh(s), "no\nyes")

    def test_tap(self):
        self.assertEqual(self.sh("layout; section_at 400 600; section_at 400 800; section_at 400 200"), "calendar\nmatches\ntime")
        self.assertEqual(self.sh("layout; section_at 400 800", config="MATCHES=off"), "calendar")


class Cricket(ClockTest):       # now = Thu 31 Dec 2026 06:30 UTC
    CONFIG = "AQI_SCALE=off; HOLIDAYS=off; MATCHES=eng.1; CRICKET=6; NEWS=toi"
    FILE = "tmp/tableclock/cricket"
    CHASE = dict(state="in", home="187/3 (31.4/50 ov, target 244)", away="243")

    def feed(self, day="20261231", **kw): self.put(f"cricket-{day}.json", cricket(**kw))
    def rows(self, now=None, n=2): return self.sh(f"next_matches {n}", now).splitlines()
    def after(self, now=None, **kw): self.feed(**kw); self.sh("update_cricket", now); self.assertEqual(self.err, ""); return self.rows(now)

    def test_before(self):
        self.assertEqual(self.after(date="2026-12-31T20:00:00Z"), ["India v Zimbabwe|Today|8:00 PM  ·  1st ODI||||cricket|c6|c9|900"])
        self.assertEqual(self.rows("2026-12-31 19:18"), ["India v Zimbabwe|Today|8:00 PM|42|||cricket|c6|c9|900"])
        self.assertEqual(self.rows("2026-12-31 21:00"), ["India v Zimbabwe|Now|yet to start||||cricket|c6|c9|900"])           # rain
        self.assertEqual(self.rows("2027-01-01 03:00"), [])
        self.put("tmp/tableclock/matches", f"{epoch('2026-12-31 19:00')}|Early|X|true|pre||||20261231||||1:eng.1|1|2|7\n{epoch('2026-12-31 21:00')}|Later|X|true|pre||||20261231||||1:eng.1|1|2|8\n")
        self.assertEqual([x.split("|")[0] for x in self.rows(n=3)], ["Early v X", "India v Zimbabwe", "Later v X"])

    def test_live_rows(self):
        for want, kw in (("India 187/3|Live|31.4 ov|57 to beat Zimbabwe|||cricket|c6", self.CHASE),
                         ("Zimbabwe 98/2|Live|18 ov|against India|||cricket|c9", dict(state="in", away="98/2 (18/50 ov)")),
                         ("Zimbabwe 311/5|Live||Innings break  ·  v India|||cricket|c9", dict(state="in", away="311/5", what="Innings break")),
                         ("India v Zimbabwe|Live||Zimbabwe won toss & fielded|||cricket|c6", dict(state="in", summary="Zimbabwe won toss &amp; fielded")),
                         ("India 457 & 103/6|Live|27.3 ov|75 to beat Zimbabwe|||cricket|c6", dict(state="in", home="457 & 103/6 (27.3 ov, target 178)", away="276 & 358/6d", kind="Test")),
                         ("Zimbabwe 42/1|Live|13 ov|Zimbabwe trail by 41 runs|||cricket|c9", dict(state="in", home="83", away="42/1 (13 ov)", kind="Test", summary="Zimbabwe trail by 41 runs", what="Stumps"))):
            self.assertEqual(self.after(**kw), [want + "||900"])
        self.assertEqual(self.rows("2026-12-31 06:40")[0].split("|")[1], "Now")           # no news of it for 10 minutes: not "live"

    def test_result(self):
        self.after(**self.CHASE); over = dict(state="post", home="244/4", away="243", what="Result")
        for want, text in (("India won|Over||by 6 wickets v Zimbabwe|||cricket|c6", "India won by 6 wkts (16b rem)"), ("Zimbabwe won|Over||by 3 runs v India|||cricket|c9", "Zimbabwe won by 3 runs (DLS)"),
                           ("India v Zimbabwe|Over||No result|||cricket|c6", "No result"), ("India won|Over||by an innings & 2 runs v Zimbabwe|||cricket|c6", "India won by an inns &amp; 2 runs")):
            self.assertEqual(self.after(summary=text, **over), [want + "||900"])
        # it stays beside live football for an hour, and is gone after four
        foot = lambda t: self.put("tmp/tableclock/matches", "".join(f"{epoch(t)}|F{k}|X|true|in|1|0|9'|20261231||||1:eng.1|1|2|{k}\n" for k in range(2)))
        foot("2026-12-31 06:00"); self.assertEqual([x.split("|")[0][:5] for x in self.rows("2026-12-31 07:00")][0], "India")
        self.assertNotIn("India", "".join(self.rows("2026-12-31 07:40"))); self.put("tmp/tableclock/matches", "")
        self.assertEqual(len(self.rows("2026-12-31 10:00")), 1); self.assertEqual(self.rows("2026-12-31 10:31"), [])
        # one that was over long before the clock saw it is not news
        os.remove(self.p(self.FILE)); self.assertEqual(self.after(date="2026-12-30T04:30:00Z", summary="India won by 1 run", **over), [])

    def test_fetching(self):
        self.feed("20270102", ev="901", date="2027-01-02T08:30:00Z"); self.feed(**self.CHASE); self.put("urls", ""); self.sh("update_cricket")
        u = self.get("urls").split(); self.assertEqual([u[0][-8:], u[-1][-8:], len(u)], ["20261230", "20270114", 16]); self.assertTrue(all(x.startswith("http://") and "team=6&" in x for x in u))
        self.assertEqual([x.split("|")[15] for x in self.get(self.FILE).splitlines()], ["900", "901"])
        self.put("urls", ""); self.feed(state="in", home="200/3 (33/50 ov, target 244)", away="243"); self.sh("update_cricket live")      # only the day of the one that is on
        self.assertEqual(len(self.get("urls").split()), 1); self.assertIn("India 200/3", self.rows()[0]); self.assertEqual(len(self.get(self.FILE).splitlines()), 2)
        self.put("nocricket", ""); old = self.get(self.FILE); self.assertIn("fetch failed", self.sh("update_cricket live; update_cricket")); self.assertEqual(self.get(self.FILE), old)
        self.put("urls", ""); self.sh("update_cricket live", "2027-01-01 20:00"); self.assertEqual(self.get("urls"), "")                 # nothing is on

    def page(self, now=None, **kw):
        self.put("summary-900.json", cricket_page()); self.feed(**kw); self.sh("update_cricket; update_match 900", now); c = self.draw("draw_view match:900", now)
        for k in c:
            if k.kind == "text": self.assertLessEqual(k.top + k.px * .8, 1072); self.assertGreaterEqual(k.left, 0)
        return self.texts(c)

    def test_innings_break(self):           # the target; what is needed per over only if the feed gives the overs
        brk = lambda **kw: self.page(**dict(dict(state="in", away="", what="Innings break"), **kw))
        t = brk(home="243"); self.assertIn("Target", t); self.assertIn("244", t); self.assertNotIn("Needed", t); self.assertNotIn("Numbers appear as the match goes on", t); self.assertIn("Fours", t); self.assertIn("Sixes", t)
        t = brk(home="243/9 (50 ov)"); self.assertIn("4.88", t); self.assertIn("Needed", t); t = brk(home="99 (20.3/25 ov)"); self.assertIn("100", t); self.assertIn("4.00", t)
        t = brk(home="243", kind="Test"); self.assertNotIn("Target", t)

    def test_pages(self):
        t = self.page(**self.CHASE)
        for x in ("187/3", "31.4 overs", "Zimbabwe 243", "India batting", "Gill", "54*", "60 balls", "Kohli", "3*", "1 ball", "Zimbabwe bowling", "Muzarabani", "2/38", "7 overs", "Raza", "8.4 overs",
                  "To win", "57", "Balls left", "110", "Run rate", "5.91", "Needed", "3.11", "1st ODI  ·  Zimbabwe tour of India", "All matches"): self.assertIn(x, t)
        for x, y, v in ((200, 1030, "matches"), (500, 1030, "main"), (200, 700, "main")):
            self.put("tmp/tableclock.viewcur", "match:900"); self.sh(f"POWERDEV=x; START=0; on_tap {y} {1447 - x}"); self.assertEqual(self.get("tmp/tableclock.view").strip(), v)
        self.assertFalse({"Sharma", "99", "Hand", "One", "Costly"} & set(t)); self.assertNotIn("League table", t)
        t = self.page(state="in", home="98/2 (18 ov)"); self.assertIn("5.44", t); self.assertIn("192", t); self.assertIn("Fours", t)
        t = self.page(state="post", home="244/4", away="243", summary="India won by 6 wkts (16b rem)")
        for x in ("India won", "by 6 wickets", "244/4", "243", "Sharma", "99", "Gill"): self.assertIn(x, t)
        t = self.page(date="2027-01-02T08:30:00Z")
        for x in ("8:30 AM", "Sat 2 Jan", "1st ODI", "Eden Gardens, Kolkata", "Last meetings", "289/8", "276", "22 Aug 2022", "22 Aug 2020"): self.assertIn(x, t)
        self.assertEqual(t.count("22 Aug 2022"), 1)
        t = self.page("2026-12-31 06:30", date="2026-12-31T07:12:00Z"); self.assertIn("42 min", t); self.assertIn("Starts in", t)
        os.remove(self.p("tmp/tableclock/match-900")); self.assertIn("Loading...", self.texts(self.draw("draw_view match:900")))

    def test_on_the_main_screen(self):
        self.weather(); self.after(**self.CHASE); c = self.draw(); t = self.texts(c)
        for x in ("India 187/3", "31.4 ov", "57 to beat Zimbabwe"): self.assertIn(x, t)
        self.assertIn("live.png", self.images(c)); self.assertEqual(self.get("tmp/tableclock.matches").split("|")[0], "900")
        self.assertEqual(self.sh("match_on 900 && echo on"), "on"); self.assertEqual(self.sh("match_on 900 || echo off", "2027-01-01 20:00"), "off")
        c = self.draw("draw_view matches"); self.assertIn("India 187/3", self.texts(c)); self.assertTrue(any(x.startswith("Live  ·  ") for x in self.texts(c)))


def drop_top(calls): return next(c.y for c in calls if c.kind == "image" and "drop" in c.file)      # where the line below the temperature begins


class Weather(ClockTest):
    def saved(self):
        return dict(l.split("=", 1) for l in self.get("tmp/tableclock/weather").replace("'", "").splitlines())

    def test_fetch_and_parse(self):
        self.put("forecast.json", forecast(t=-0.6, lo=-3.5))
        self.assertIn("weather -0.6C", self.sh("update_weather"))
        w = self.saved()
        self.assertEqual([w[k] for k in ("T", "C", "HU", "HI", "LO", "FL", "WS", "SR", "SS")], ["-1", "1", "77", "7", "-4", "1", "16", "0710", "1735"])
        self.assertEqual(w["HH"].split(), ["%02d" % h for h in range(6, 18)])
        self.assertEqual(w["HP"].split()[:3], ["0", "-", "40"])          # null -> "-"
        self.assertEqual(w["DD"].split()[1], "2027-01-01")
        self.assertEqual(self.get("tmp/tableclock/weather_ok").strip(), str(epoch(self.NOW)))

    def test_failed_fetch_keeps_the_old_weather(self):
        self.weather(age=5000); before = self.get("tmp/tableclock/weather")
        for bad in (None, "", "<html>502</html>", '{"error":true,"reason":"x"}'):
            if bad is not None: self.put("forecast.json", bad)
            self.assertIn("rc=1", self.sh("update_weather; echo rc=$?"))
        self.assertEqual(self.get("tmp/tableclock/weather"), before)
        self.assertEqual(self.get("tmp/tableclock/weather_ok"), str(epoch(self.NOW) - 5000))

    def test_unchanged_weather_does_not_trigger_a_redraw(self):
        self.put("forecast.json", forecast())
        self.assertIn("weather unchanged", self.sh('update_weather; update_weather'))

    def test_response_cannot_inject_shell(self):
        self.put("forecast.json", forecast().replace("2026-12-31T07:10", "'; touch $BOX/pwned; '"))
        self.sh("update_weather; load_weather")
        self.assertIsNone(self.get("pwned"))

    def test_page_hours(self):        # two hours each: the worse weather and the higher chance of rain of both
        self.weather(); c = self.draw("draw_view weather"); t = self.texts(c); small = [os.path.basename(x) for x in self.images(c) if "small" in x]
        self.assertEqual(small[3:], ["rain-light.png"] + ["cloudy.png"] * 5); self.assertIn("Now", t); self.assertEqual(t.count("40%"), 5)
        for now, first in (("2026-12-31 07:05", "9 AM"), ("2026-12-31 08:30", "10 AM")):
            t = self.texts(self.draw("draw_view weather", now)); self.assertIn("Now", t); self.assertIn(first, t); self.assertNotIn("6 AM", t); self.assertNotIn("7 AM", t)
        self.weather(HC=""); self.draw("draw_view weather")                      # saved by an older version

    def test_every_code_has_a_name_and_a_symbol(self):
        out = self.sh("\n".join(f'echo "$(condition {c})|$(icon {c})"' for c in WMO)).splitlines()
        self.assertEqual(len(out), len(WMO))
        for c, l in zip(WMO, out):
            name, ic = l.split("|")
            self.assertNotEqual(name, "—", c)
            with open(f"{CLOCK}/fonts/weather/{ic}.png", "rb") as f:
                self.assertEqual(struct.unpack(">II", f.read(24)[16:]), (156, 154))
        self.assertEqual(self.sh('icon 42; icon ""'), "")

    def test_symbols_tell_the_weather_apart(self):
        want = {0: "clear-day", 1: "mostly-day", 2: "partly-day", 3: "cloudy", 48: "fog", 51: "drizzle", 61: "rain-light", 63: "rain", 65: "rain-heavy", 82: "rain-heavy", 81: "showers-day",
                57: "freezing", 66: "freezing", 73: "snow", 75: "snow-heavy", 95: "thunder", 99: "hail"}
        self.assertEqual(self.sh("\n".join(f"icon {c}" for c in want)).splitlines(), list(want.values()))
        self.assertEqual(self.sh("ID=0; icon 1; icon 80"), "mostly-night\nshowers-night")
        used = set(self.sh("\n".join(f"ID={d}; icon {c}" for c in WMO for d in (0, 1))).splitlines())      # no symbol is missing, none is left over
        self.assertEqual(used, {f[:-4] for f in os.listdir(CLOCK + "/fonts/weather")})
        self.assertEqual(len(used), len({open(f"{CLOCK}/fonts/weather/{u}.png", "rb").read() for u in used}))

    def test_sun_by_day_moon_by_night(self):
        for now, want in (("07:09", "night"), ("07:10", "day"), ("17:34", "day"), ("17:35", "night"), ("00:00", "night"), ("08:09", "day")):
            self.assertEqual(self.sh("SR=0710 SS=1735; icon 0; icon 2", f"2026-12-31 {now}"), f"clear-{want}\npartly-{want}", now)
        self.assertEqual(self.sh("icon 0"), "clear-day")                 # sun times unknown

    def test_symbol_when_the_sun_sets_after_midnight(self):
        self.assertEqual(self.sh("SR=0255 SS=0003; icon 0", "2027-06-21 13:00"), "clear-day")
        self.assertEqual(self.sh("SR=0255 SS=0003; icon 0", "2027-06-21 01:30"), "clear-night")
        self.assertEqual(self.sh("SR=0255 SS=0003; icon 0", "2027-06-21 00:02"), "clear-day")

    def test_symbol_when_the_sun_stays_up_or_down(self):
        for times in ("SR=0000 SS=0000", "SR= SS="):
            self.assertEqual(self.sh(times + "; ID=0; icon 0; ID=1; icon 0"), "clear-night\nclear-day")
        self.put("forecast.json", forecast(day=0)); self.sh("update_weather"); self.assertEqual(self.saved()["ID"], "0")

    def temperature(self, calls):       # ["8°", ".2"], from images or text
        d = [os.path.basename(c.file)[:-4] for c in calls if c.kind == "image" and "/temp/" in c.file]
        whole = "".join({"degree": "°", "minus": "−"}.get(x, x) for x in d); t = [x for x in self.texts(calls) if x.startswith(".") or x.endswith("°") and not whole]
        return [whole] + t[:1] if whole else t[:2]

    def width(self, c): return int(self.sh(f'textw MED {c.px} "{c.text.replace("−", "-")}"'))

    def test_card(self):
        self.weather(); calls = self.draw("draw_cards", now="2026-12-31 10:00"); t = self.texts(calls)
        self.assertEqual(self.temperature(calls), ["8°", ".2"])
        for s in ("6°", "20°", "77%"): self.assertIn(s, t)
        ic, drop = [c for c in calls if c.kind == "image" and ("/weather/" in c.file or "drop" in c.file)]
        self.assertTrue(ic.file.endswith("clear-day.png")); self.assertTrue(os.path.exists(drop.file))

    def test_card_is_centred_and_nothing_touches(self):
        for w in (dict(T=8, TD="8.2"), dict(T=34, TD="34.5", LO=27, HI=41, HU=100), dict(T=-10, TD="-10.4", LO=-12, HI=-10, HU=100), dict(C=42)):
            self.weather(**w); calls = self.draw("draw_cards", config="NEWS=toi; MIDDLE_CARD=countdown; HOLIDAYS=india")      # three cards: the lowest height
            by = lambda k: [c for c in calls if k(c)]
            dec = by(lambda c: c.kind == "text" and c.text.startswith("."))[0]; digits = by(lambda c: c.kind == "image" and "/temp/" in c.file)
            png = lambda c: struct.unpack(">II", open(c.file, "rb").read(24)[16:])[0]
            for a, b in zip(digits, digits[1:]): self.assertAlmostEqual(a.x + png(a), b.x, delta=1)       # side by side, as wide as textw says
            if digits: l, r, top = digits[0].x, digits[-1].x + png(digits[-1]), digits[0].y
            else: big = by(lambda c: c.kind == "text" and c.px > 180)[0]; l, r, top = big.left, big.left + self.width(big), big.top
            ic = by(lambda c: c.kind == "image" and "/weather/" in c.file); right = max(r, dec.left + self.width(dec))
            left = ic[0].x if ic else l
            if ic: self.assertLessEqual(ic[0].x + 156 + 10, l); self.assertGreater(ic[0].y, 6 + 10); self.assertLess(ic[0].y + 154, drop_top(calls))
            self.assertGreaterEqual(left, 935); self.assertLessEqual(right, 1424 + 4); self.assertAlmostEqual((left + right) / 2, 1180, delta=6)
            dash, = by(lambda c: c.kind == "box" and c.width == 36); drop, = by(lambda c: c.kind == "image" and "drop" in c.file)
            lo, hi, hu = by(lambda c: c.kind == "text" and 40 <= c.px <= 80 and c.top > top + 60 and c is not dec)[:3]; self.assertTrue(hu.text.endswith("%"))
            self.assertGreaterEqual(lo.left, 935); self.assertLess(lo.left + self.width(lo), dash.left); self.assertLess(dash.left + 36, hi.left)
            self.assertLess(hi.left + self.width(hi), drop.x); self.assertLess(drop.x + 34, hu.left); self.assertLessEqual(hu.left + self.width(hu), 1424)
            self.assertAlmostEqual((lo.left + hu.left + self.width(hu)) / 2, 1180, delta=3)

    def test_every_two_digit_temperature_is_large(self):
        for t in range(10, 50): self.weather(T=t, TD=f"{t}.8", C=3); self.assertTrue([x for x in self.images(self.draw("draw_cards")) if x.startswith("temp/")], t)

    def test_temperature_is_not_rounded(self):
        for t, whole, dec in ((8.2, "8°", ".2"), (8.96, "9°", ".0"), (24.6, "24°", ".6"), (7, "7°", ".0"), (-0.4, "−0°", ".4"), (-10.4, "−10°", ".4"), (-0.01, "0°", ".0")):
            self.put("forecast.json", forecast(t=t)); self.sh("update_weather")
            for what in ("draw_cards", "draw_view weather"):
                self.assertEqual(self.temperature(self.draw(what)), [whole, dec], (t, what))

    def test_below_zero_is_drawn(self):         # text starting with "-" would be an fbink option
        self.weather(T=-10, LO=-12, HI=-3)
        for what in ("draw_all", "draw_view weather"):
            calls = self.draw(what)
            self.assertTrue(any(t.startswith("−10°") for t in self.texts(calls)), what)
            self.assertFalse([t for t in self.texts(calls) if t.startswith("-")], what)

    def test_no_weather_yet(self):
        self.assertIn("Weather needs Wi-Fi", self.texts(self.draw("draw_cards")))
        self.assertIn("Weather needs Wi-Fi", self.texts(self.draw("draw_view weather")))

    def test_age_label(self):
        for age, want in ((0, ""), (3599, ""), (3600, "1 h ago"), (11000, "3 h ago"), (172799, "47 h ago"), (172800, "2 days ago"), (-500, "")):
            self.weather(age=age); self.assertEqual(self.sh("stale"), want, age)
        os.remove(self.p("tmp/tableclock/weather_ok")); self.assertEqual(self.sh("stale"), "")

    def test_old_weather_is_labelled_everywhere(self):
        self.weather(age=11000)
        t = self.texts(self.draw()); self.assertIn("Updated 3 h ago", t); self.assertNotIn("77%", t)
        self.assertIn("Updated 3 h ago", self.texts(self.draw("draw_view weather")))
        self.weather(); self.assertNotIn("Updated", " ".join(self.texts(self.draw())))

    def test_view(self):
        self.weather(); t = self.texts(self.draw("draw_view weather"))
        for s in ("8°", ".2", "Feels like 5.2°", "Low 6.2°  ·  High 20.2°", "77%", "9 km/h", "7:10 AM", "5:35 PM", "Tomorrow", "Saturday", "Sunday", "5° / 2°", "96%"): self.assertIn(s, t)

    def test_rain_on_its_way(self):
        none = "0 - 40 40 40 40 40 40 40 40 40 40"
        for hp, now, want in ((none, "06:30", "77%"), ("0 - 40 40 50 90 40 40 40 40 40 40", "06:30", "10 AM"), ("0 0 0 0 0 0 0 0 0 0 0 60", "06:30", "5 PM"), ("80 0 0 0 0 0 0 0 0 0 0 0", "06:30", "Soon"),
                              ("80 0 0 0 0 0 0 0 0 0 0 0", "07:10", "77%"), ("80 0 0 0 0 70 0 0 0 0 0 0", "07:10", "11 AM")):
            self.weather(HP=hp); c = self.draw("draw_cards", "2026-12-31 " + now); self.assertIn(want, self.texts(c), (hp, now))
            self.assertEqual(("umbrella.png" in self.images(c), "drop.png" in self.images(c)), (want != "77%", want == "77%"))
        self.weather(HP="0 90 90 0 0 0 0 0 0 0 0 0", C=61); self.assertIn("77%", self.texts(self.draw("draw_cards")))      # it rains already, as the symbol shows
        self.weather(HP="0 0 0 0 0 90 0 0 0 0 0 0", LO=-12, HI=-10); c = self.draw("draw_cards"); k = next(x for x in c if x.text == "11 AM")
        self.assertLessEqual(k.left + int(self.sh(f'textw MED {k.px} "11 AM"')), 1448 - 20)


class AirQuality(ClockTest):
    CONFIG = "AQI_SCALE=india; HOLIDAYS=off"

    def test_indian_scale(self):        # (PM2.5, PM10) -> AQI at the CPCB breakpoints
        for a, want in (((0, 0), 0), ((30, 0), 50), ((60, 0), 100), ((90, 0), 200), ((120, 0), 300), ((250, 0), 400), ((900, 0), 500), ((0, 350), 300), ((30, 100), 100)):
            self.assertEqual(self.sh("india_aqi %d %d" % a), str(want), a)

    def test_categories(self):
        self.assertEqual(self.sh("for v in 50 51 200 201 400 401; do aqi_cat $v; done").splitlines(), ["Good", "Satisfactory", "Moderate", "Poor", "Very Poor", "Severe"])
        self.assertEqual(self.sh("for v in 50 100 150 200 300 301; do us_cat $v; done").splitlines(), ["Good", "Moderate", "Unhealthy for some", "Unhealthy", "Very Unhealthy", "Hazardous"])

    def test_fetch(self):
        self.put("forecast.json", forecast()); self.put("air.json", air())
        self.sh("update_weather"); w = self.get("tmp/tableclock/weather")
        for s in ("AQI='80'", "AQICAT='Satisfactory'", "PM25='45'", "PM10='80'"): self.assertIn(s, w)    # PM10 80 -> 80 beats PM2.5 45 -> 75
        self.sh("update_weather", config="AQI_SCALE=us")
        self.assertIn("AQI='112'", self.get("tmp/tableclock/weather"))

    def test_weather_is_kept_when_air_quality_is_down(self):
        self.weather(T=30, age=20000); self.put("forecast.json", forecast(t=5.5))
        self.sh("update_weather"); self.assertIn("T='6'", self.get("tmp/tableclock/weather"))
        self.assertEqual(self.sh("stale"), "")

    def test_weather_that_cannot_be_saved_is_not_fresh(self):
        self.weather(age=20000); self.put("forecast.json", forecast()); os.mkdir(self.p("tmp/tableclock/weather.tmp"))
        self.assertIn("rc=1", self.sh("update_weather; echo rc=$?")); self.assertEqual(self.sh("stale"), "5 h ago")

    def test_off_makes_no_request(self):
        self.put("forecast.json", forecast()); self.sh("update_weather", config="AQI_SCALE=off")
        self.assertNotIn("air-quality", self.get("urls")); self.assertNotIn("AQI=", self.get("tmp/tableclock/weather"))

    def test_card_and_view(self):
        self.weather(AQI=80, AQICAT="Satisfactory", PM25=45, PM10=80, SI25=75, SI10=80, AH="05 06", AP="40 -")
        self.assertIn("AQI 80", self.texts(self.draw("draw_cards")))
        t = self.texts(self.draw("draw_view aqi"))
        self.assertIn("index 80  ·  sets the AQI", t); self.assertIn("dashed line: safe limit 60", t)
        self.weather(); self.assertIn("Air quality needs Wi-Fi", self.texts(self.draw("draw_view aqi")))


class Countdown(ClockTest):
    CONFIG = "AQI_SCALE=off; HOLIDAYS=off; MIDDLE_CARD=countdown; WEEK_START=mon"

    def setto(self, d): self.put("mnt/us/extensions/clock/countdown", d + "\n")

    def test_card(self):
        for d, want in (("2027-03-21", ["80 days", "Sun 21 Mar 2027", "11 weeks, 3 days"]), ("2026-12-31", ["Today", "Thu 31 Dec 2026"]),
                        ("2027-01-01", ["1 day", "Fri 1 Jan 2027"]), ("2027-01-08", ["8 days", "Fri 8 Jan 2027", "1 week, 1 day"]), ("2027-01-14", ["14 days", "Thu 14 Jan 2027", "2 weeks"])):
            self.setto(d); self.assertEqual(self.texts(self.draw("draw_countdown")), want)

    def test_unset_past_or_broken(self):
        self.assertIn("Tap to pick a day", self.texts(self.draw("draw_countdown")))
        for d in ("2026-12-30", "garbage", ""):
            self.setto(d); self.assertIn("Tap to pick a day", self.texts(self.draw("draw_countdown")), d)

    def test_holiday_name(self):
        self.setto("2027-01-26")
        self.assertIn("Republic Day", self.texts(self.draw("draw_countdown", config="HOLIDAYS=india")))

    def hit(self, state, x, y):
        self.put("tmp/tableclock.cdmonth", state); return self.sh(f"cd_geom; cd_hit {x} {y}")

    def test_picker_months(self):
        for a, want in ((("2026", 100, 60), "none"), (("2027", 100, 60), "prev"), (("2027", 1400, 60), "next"), (("2027", 700, 60), "none"), (("2027", 700, 1000), "back"),
                        (("2027", 100, 200), "month 1"), (("2027", 1300, 900), "month 12"), (("2026", 100, 200), "none"), (("2026", 1300, 900), "month 12")):
            self.assertEqual(self.hit(*a), want, a)

    def test_picker_days(self):         # March 2027 starts on a Monday: day 1 is the first cell
        for a, want in ((("2027 3", 100, 240), "day 1"), (("2027 3", 1300, 240), "day 7"), (("2027 3", 700, 60), "months"), (("2027 3", 100, 60), "prev"), (("2026 12", 100, 60), "none"), (("2026 12", 100, 240), "none"),
                        (("2026 12", 300, 240), "none"), (("2027 3", 500, 900), "day 31"), (("2027 3", 700, 900), "none"), (("2027 3", 700, 170), "none"), (("2027 3", 700, 1000), "back")):
            self.assertEqual(self.hit(*a), want, a)

    def test_picker_drawing(self):
        self.setto("2027-03-21"); on = lambda c: [x for x in c if "-h" in x.args]
        self.put("tmp/tableclock.cdmonth", "2027"); c = self.draw("draw_view countdown"); self.assertEqual([x.text for x in on(c)], ["2027", "March"])
        self.put("tmp/tableclock.cdmonth", "2027 3"); c = self.draw("draw_view countdown"); self.assertEqual([x.text for x in on(c)], ["March 2027", "21"]); self.assertIn("31", self.texts(c)); self.assertIn("←", self.texts(c))
        for m, rows in (("2027 2", 4), ("2027 3", 5), ("2027 5", 6)):        # what is drawn is where a tap finds it
            self.put("tmp/tableclock.cdmonth", m); c = self.draw("draw_view countdown"); self.assertIn(f"grids/7x{rows}.png", self.images(c))
            for d in ("1", "14", "28"):
                x = next(x for x in c if x.text == d); self.assertEqual(self.hit(m, (x.left + 1448 - x.right) // 2, x.top + x.px // 2), f"day {d}", m)

    def test_past_days_have_no_cell(self):
        self.put("tmp/tableclock.cdmonth", "2027 1"); c = self.draw("draw_view countdown", now="2027-01-13 09:00"); self.assertNotIn("←", self.texts(c)); self.assertIn("today", self.texts(c))
        white = [(x.left, x.top, x.left + x.width, x.top + x.height) for x in c if x.kind == "box" and x.width < 1448]
        for d in range(1, 32):
            x = next(x for x in c if x.text == str(d)); px, py = (x.left + 1448 - x.right) // 2, x.top + x.px // 2
            self.assertEqual(any(a <= px <= e and b <= py <= f for a, b, e, f in white), d < 13, d)

    def test_page(self):
        for d, want in (("2027-03-21", ["days", "until Sunday, 21 March 2027", "11 weeks, 3 days", "Change the day", "Close"]), ("2027-01-01", ["day", "until Friday, 1 January 2027", "Change the day", "Close"]),
                        ("2026-12-31", ["Today", "Thursday, 31 December 2026", "Change the day", "Close"])):
            self.setto(d); c = self.draw("draw_view countdown"); self.assertEqual(self.texts(c), want)
            g = [x for x in c if x.kind == "image" and "/huge/" in x.file]
            if g: self.assertEqual(g[0].x, 1448 - g[-1].x - 312)
        self.setto("2029-12-31"); self.assertEqual([x.x for x in self.draw("draw_view countdown") if x.kind == "image" and "/huge/" in x.file], [100, 412, 724, 1036])
        self.setto("2026-01-01"); self.assertIn("2026", self.texts(self.draw("draw_view countdown")))          # over: the picker at once



def rss(*items):      # (headline, pubDate[, summary])
    return ("<?xml version='1.0'?><rss><channel><title>Feed</title><description>About</description>\n" + "\n".join(
        f"<item>\n<title><![CDATA[{i[0]}]]></title><description><![CDATA[{i[2] if len(i) > 2 else ''}]]></description><link>http://x/?a=1&amp;b=2</link><pubDate>{i[1]}</pubDate></item>"
        for i in items) + "</channel></rss>")


class News(ClockTest):       # now = Thu 31 Dec 2026 06:30 UTC
    CONFIG = 'AQI_SCALE=off; HOLIDAYS=india; MIDDLE_CARD=countdown; NEWS="toi bbc"'
    LONG = "Officials said the work would go on through the night in every district. " * 9

    def feeds(self):
        self.put("toi.xml", rss(("T one", "Thu, 31 Dec 2026 11:00:00 +0530"), ("T two", "Thu, 31 Dec 2026 08:30:00 +0530", self.LONG), ("T three", "Thu, 31 Dec 2026 05:30:00 +0530", "Sum 3")))
        self.put("bbc.xml", rss(("B one", "Thu, 31 Dec 2026 06:10:00 GMT", "Sum B"), ("B two", "Wed, 30 Dec 2026 06:00:00 GMT"), ("B old", "Mon, 28 Dec 2026 06:00:00 GMT")))

    def news(self): return [l.split("|") for l in (self.get("tmp/tableclock/news") or "").splitlines()]

    def test_messages_for_the_owner(self):
        self.put("tmp/tableclock/news", f"{epoch('2026-12-31 06:00')}|BBC|A story|More.\n"); self.weather(); d = "sys/class/power_supply/x-battery"; os.makedirs(self.p(d))
        def show(cap, state, now="2026-12-31 06:30"):
            self.put(d + "/capacity", f"{cap}\n"); self.put(d + "/status", state + "\n"); return self.texts(self.draw("draw_news", now, 'NEWS="bbc"'))
        for cap, state, want in ((15, "Discharging", True), (30, "Not charging", True), (31, "Discharging", False), (15, "Charging", False), (99, "Full", False)):
            self.assertEqual(f"Battery at {cap}%: plug in the Kindle" in show(cap, state), want, (cap, state))
        show(15, "Discharging"); t = " ".join(self.texts(self.draw("draw_view story", config='NEWS="bbc"'))); self.assertIn("Check the cable and the charger.", t)     # tapped
        self.assertNotIn("No internet", " ".join(show(99, "Full", "2026-12-31 07:28")))
        for now, want in (("2026-12-31 07:30", True), ("2026-12-31 07:31", False), ("2026-12-31 07:32", True)):       # an hour later, every other minute
            t = " ".join(show(99, "Full", now)); self.assertEqual("No internet since 6:30 AM" in t, want, now); self.assertEqual("A story" in t, not want)
        self.assertIn("No internet since 31 Dec, 6:30 AM", " ".join(show(99, "Full", "2027-01-02 06:30")))
        self.put("tmp/tableclock/news_ok", str(epoch("2026-12-31 07:25"))); self.assertNotIn("No internet", " ".join(show(99, "Full", "2026-12-31 07:30")))       # something still works

    def test_sources_take_turns_and_the_top_story_has_a_summary(self):
        self.feeds(); self.assertEqual(self.sh("update_news && echo ok"), "ok")
        self.assertEqual([x[2] for x in self.news()], ["B one", "T one", "T two", "B two", "T three"])      # "B old" is over 2 days old
        self.assertEqual(self.news()[1][:2], [str(epoch("2026-12-31 05:30")), "Times of India"])
        self.assertEqual(self.news()[0][:2], [str(epoch("2026-12-31 06:10")), "BBC"])

    def test_four_sources(self):
        self.stub("curl", 'for u; do :; done; case "$u" in *sport/football*) f=F;; *www.cricinfo.com*/6.xml) f=C;; *timesofindia*) f=T;; *) f=B;; esac; cat "$BOX/four-$f.xml"')
        for f in "TBFC": self.put(f"four-{f}.xml", rss(*((f"{f}{i}", f"Thu, 31 Dec 2026 0{5 - i}:00:00 GMT", "Sum") for i in range(5))))
        self.sh("update_news", config='NEWS="toi bbc football cricket"')
        self.assertEqual([x[2] for x in self.news()], [f"{f}{i}" for i in range(3) for f in "TBFC"])        # 12 stories, three of each
        self.assertEqual([x[1] for x in self.news()[:4]], ["Times of India", "BBC", "BBC Sport", "ESPNcricinfo"])

    def test_text_is_cleaned(self):
        for raw, want in (("A &amp; B", "A & B"), ("It\u2019s \u201cfine\u201d \u2013 ok", "It's \"fine\" - ok"), ("a|b\\c", "a b c"), ("<b>Bold</b>  x", "Bold x"),
                          ("&amp;#39;Hi&amp;#39;", "'Hi'"), ("\u20b9500 crore", "Rs 500 crore"), ("Caf\u00e9 $(id) `id`", "Caf\u00e9 $(id) `id`")):
            self.put("toi.xml", rss((raw, "Thu, 31 Dec 2026 11:00:00 +0530")))
            self.assertEqual(self.sh("parse_news X < $BOX/toi.xml").split("|")[2], want)

    def test_failed_source_keeps_its_stories(self):
        self.feeds(); self.sh("update_news"); before = self.news()
        os.remove(self.p("bbc.xml")); self.put("toi.xml", "<html>Error</html>")
        self.assertIn("failed", self.sh("update_news && echo ok || echo failed")); self.assertEqual(self.news(), before)

    def test_unchanged_news_does_not_trigger_a_redraw(self):
        self.feeds(); self.sh("update_news"); os.utime(self.p("tmp/tableclock/news"), (1, 1)); self.sh("update_news")
        self.assertEqual(os.path.getmtime(self.p("tmp/tableclock/news")), 1)

    def home(self, now=None, config="MATCHES=eng.1"): return self.draw("draw_all", now, config)

    def test_a_new_headline_every_minute(self):
        self.feeds(); self.sh("update_news"); seen = []
        for m in range(30, 36):
            t = self.texts(self.home(f"2026-12-31 06:{m}")); j = " ".join(" ".join(t).split()); seen += [x for x in ("B one", "T one", "T two", "B two", "T three") if x in j]; self.assertNotIn("M", t)
        self.assertEqual(len(seen), 6); self.assertEqual(len(set(seen)), 5); self.assertEqual(seen[0], seen[5])

    def test_headline_stays_between_the_lines(self):
        for n in (1, 2, 6, 9, 14, 30, 0):
            head = " ".join(["Headline"] * n) or "Headline: why they are in a 'seat-uationship'"; n = n or 1       # the last one ends in a long word
            self.put("tmp/tableclock/news", f"{epoch(self.NOW) - 3600}|Times of India|{head}|\n")
            calls = [c for c in self.home() if c.kind == "text" and 892 <= c.top]
            self.assertTrue(calls[-1].text.endswith("Times of India  ·  1 h ago"), calls[-1].text)      # whole, at the end
            a, b = calls[-2:]; self.assertAlmostEqual(a.top + a.px * .794, b.top + b.px * .794, delta=1.5)       # same baseline
            self.assertLess(b.px, a.px); self.assertGreaterEqual(b.px, 46); self.assertRegex(calls[-2].text, "Headline|ship")   # never on a line of its own
            self.assertEqual(sum(c.text.count("Headline") for c in calls) == n, n < 30)
            self.assertGreaterEqual(calls[0].top + calls[0].px * .2, 904); self.assertLessEqual(a.top + a.px, 1060); self.assertGreaterEqual(calls[0].px, 56)
            for c in calls:
                w = int(self.sh(f'textw {"REG" if "Regular" in c.regular else "MED"} {c.px} "{c.text}"')); self.assertLessEqual(w, 1400)
                if "-m" not in c.args: self.assertTrue(c.left >= 24 and c.left + w <= 1424, (c.left, w))

    def read(self, at="", now=None):
        f = self.p("tmp/tableclock.readat")
        if at: self.put("tmp/tableclock.readat", at + "\n")
        elif os.path.exists(f): os.remove(f)
        c = self.draw('draw_view story; echo "$RSTORY $RPAGE $RPAGES $RSTORIES" > "$BOX/tmp/tableclock.readnow"', now); t = self.texts(c)
        for x in c:
            if x.kind == "text": self.assertTrue(0 <= x.top and x.top + x.px <= 1072 and 0 <= x.left < 1448, x.args)
        return c, t, (self.get("tmp/tableclock.readnow") or "").split()

    def test_story(self):
        long = f"{epoch(self.NOW) - 7200}|X|A long one|" + " ".join(f"w{k:03d}" for k in range(160)); short = f"{epoch(self.NOW) - 60}|BBC Sport|Short one|Little to say."; bare = f"{epoch(self.NOW)}|Y|Only a headline|"
        self.put("tmp/tableclock/news", "\n".join((short, long, bare)) + "\n"); self.put("tmp/tableclock.news", bare + "\n")
        c, t, now = self.read(); self.assertEqual(now, ["3", "1", "1", "3"])              # opens the one that was on the screen
        self.assertEqual(t, ["Only a headline", "6:30", "Y", "just now"]); self.assertEqual([x.px for x in c if x.text == "Only a headline"], [141])
        c, t, now = self.read("1 1"); self.assertEqual(now, ["1", "1", "1", "3"])
        for x in ("BBC Sport", "1 min ago", "Short one", "Little to say."): self.assertIn(x, t)
        self.assertEqual([x.px for x in c if x.text == "Little to say."], [108])
        words, k = [], 1                                                                  # a long one: large too, on more pages, no word lost
        while True:
            c, t, now = self.read(f"2 {k}"); pages = int(now[2]); self.assertEqual(now, ["2", str(k), str(pages), "3"]); self.assertEqual("A long one" in t, k == 1)
            self.assertEqual({x.px for x in c if x.text and x.text.startswith("w")}, {84}); words += " ".join(x for x in t if x.startswith("w")).split()
            self.assertIn(f"X  ·  {k}/{pages}", t); k += 1
            if k > pages: break
        self.assertGreater(pages, 1); self.assertEqual(words, [f"w{k:03d}" for k in range(160)])
        self.put("tmp/tableclock/news", bare + "\n"); self.put("tmp/tableclock.news", f"{epoch(self.NOW)}|Clock|A message|Do this.\n")
        self.assertIn("Do this.", self.read()[1]); self.put("tmp/tableclock/news", ""); self.assertIn("Only a headline", self.read("2 1")[1])       # the list stays as it was
        
    def test_holiday_icon(self):
        self.weather(); c = self.draw("draw_cards", config="HOLIDAYS=india"); k = next(x for x in c if x.text == "Tue 26 Jan"); i = next(x for x in c if x.kind == "image" and x.file.endswith("holidays/flag.png"))
        z = next(x for x in c if x.text == "in 26 days")
        self.assertEqual((k.px, z.px), (74, 64)); self.assertGreaterEqual(i.x, 935); self.assertLess(abs(i.y + 52 - (k.top + k.px * .516 + z.top + z.px * .516) / 2), 5)      # on the middle of both lines
        for x in (k, z): self.assertGreaterEqual(x.left, i.x + 104 + 20); self.assertGreaterEqual(x.right, 1448 - 1428)

    def test_slide_show(self):
        line = lambda n, x="": f"{epoch(self.NOW)}|X|Story {n}|{x}\n"; news = line(1) + line(2, "Word " * 100) + line(3)
        for shown, want in ((3, ["3 1", "1 1", "2 1", "2 2"]), (1, ["1 1", "2 1", "2 2", "3 1"]), (2, ["2 1", "2 2", "3 1", "1 1"])):      # once round, from the one that was tapped
            self.put("tmp/tableclock/news", news); self.put("tmp/tableclock.news", news.splitlines()[shown - 1] + "\n"); self.read()
            self.put("tmp/tableclock.readat", ""); seen = self.sh('layout; view_story; while :; do cat "$READAT"; next_slide || break; view_story; done').splitlines(); self.assertEqual(seen, want)
        for one in (line(1), ""):
            self.put("tmp/tableclock/news", one); self.put("tmp/tableclock.news", one); self.put("tmp/tableclock.readat", ""); self.assertEqual(self.sh("layout; view_story; next_slide || echo over"), "over")

    def test_without_news(self):
        self.assertIn("News needs Wi-Fi", self.texts(self.home())); self.assertIn("News needs Wi-Fi", self.texts(self.draw("draw_view story")))

    def test_wrapping(self):
        t = "More than 40 dead and dozens missing in Kashmir avalanche that buried village"
        full = self.sh(f'wraps MED 44 445 9 "{t}"').splitlines(); self.assertEqual(" ".join(full), t)
        for l in full: self.assertLessEqual(int(self.sh(f'textw MED 44 "{l}"')), 445)
        cut = self.sh(f'wraps MED 44 445 2 "{t}"').splitlines(); self.assertEqual(len(cut), 2); self.assertTrue(cut[1].endswith("…"))


class Touch(ClockTest):
    CONFIG = "AQI_SCALE=off; HOLIDAYS=india; MIDDLE_CARD=countdown; WEEK_START=mon"

    def tap(self, x, y, view="main", config="", pre="POWERDEV=x; START=0"):
        self.put("tmp/tableclock.viewcur", view)
        for f in ("view", "stop"):
            if os.path.exists(self.p("tmp/tableclock." + f)): os.remove(self.p("tmp/tableclock." + f))
        self.out = self.sh(f"{pre}; on_tap {y} {1447 - x}", config=config)
        return (self.get("tmp/tableclock.view") or "").strip()

    def test_sections_open_their_view(self):
        for x, y, v in ((400, 200, "time"), (400, 800, "calendar"), (1200, 150, "weather"), (1200, 500, "countdown"), (1200, 900, "holidays")):
            self.assertEqual(self.tap(x, y), v)
        self.assertEqual(self.tap(1200, 500, config="MIDDLE_CARD=aqi; AQI_SCALE=us"), "aqi")
        self.assertEqual(self.tap(1200, 600, config="MIDDLE_CARD=aqi"), "holidays")      # air quality off: two cards, half the height each
        self.assertEqual(self.tap(1200, 900, config="HOLIDAYS=off"), "countdown")      # it takes the place of the holidays

    def test_any_tap_goes_back(self):
        for v in ("time", "weather", "calendar", "holidays", "aqi"): self.assertEqual(self.tap(700, 700, v), "main")

    def test_news_taps(self):
        on = dict(config="NEWS=toi; MATCHES=eng.1")
        for x, y, v in ((400, 200, "time"), (400, 455, "calendar"), (400, 600, "matches"), (400, 800, "matches"), (1200, 800, "holidays"), (400, 980, "story"), (1200, 980, "story")): self.assertEqual(self.tap(x, y, **on), v)
        self.assertEqual(self.tap(400, 455), "calendar"); self.assertEqual(self.tap(400, 900, config="NEWS=toi"), "story")
        for x, y in ((400, 200), (400, 700), (1200, 600)): self.assertEqual(self.tap(x, y, "story", **on), "main")
        self.assertEqual(self.tap(1000, 1010, "story", **on), "main"); self.put("tmp/tableclock.readat", "3 1\n")
        self.assertEqual(self.tap(400, 980, **on), "story"); self.assertIsNone(self.get("tmp/tableclock.readat"))              # opened anew

    def test_taps_just_after_start_are_ignored(self):
        self.assertEqual(self.tap(400, 200, pre="POWERDEV=x; START=$(date +%s)"), "")

    def test_holding_is_just_a_tap(self):
        self.ev((0, 3, 57, 5), (0, 3, 53, 200), (0, 3, 54, 1047), (3000, 3, 57, -1))
        self.put("tmp/tableclock.viewcur", "main")
        out = self.sh('OD=1; POWERDEV=x; START=0; log() { echo "$*"; touch "$STOP"; }; touch_loop "$BOX/ev"')
        self.assertIn("tap at 400,200 -> time", out); self.assertEqual(self.get("tmp/tableclock.view"), "time\n")

    def test_pick_a_day(self):
        month = lambda: self.get("tmp/tableclock.cdmonth")
        self.assertEqual(self.tap(1200, 500), "countdown"); self.assertIsNone(month())                    # nothing set: the picker at once
        self.assertEqual(self.tap(1400, 60, "countdown"), "countdown"); self.assertEqual(month(), "2027\n")
        self.tap(1000, 300, "countdown"); self.assertEqual(month(), "2027 3\n")
        self.assertEqual(self.tap(700, 170, "countdown"), ""); self.assertEqual(self.tap(1300, 500, "countdown"), "main")
        self.assertEqual(self.get("mnt/us/extensions/clock/countdown"), "2027-03-21\n")
        self.assertEqual(self.tap(1200, 500), "countdown"); self.assertIsNone(month())                    # now its page, then the picker
        self.assertEqual(self.tap(1000, 1000, "countdown"), "main"); self.assertEqual(self.tap(700, 400, "countdown"), "main"); self.assertIsNone(month())
        self.assertEqual(self.tap(300, 1000, "countdown"), "countdown"); self.assertEqual(month(), "2027 3\n")
        self.assertEqual(self.tap(700, 1000, "countdown"), "countdown"); self.assertIsNone(month())       # Back

    def test_picker_arrows_cross_the_year(self):
        self.put("tmp/tableclock.cdmonth", "2026 12"); self.tap(1400, 60, "countdown")
        self.assertEqual(self.get("tmp/tableclock.cdmonth"), "2027 1\n")
        self.tap(100, 60, "countdown"); self.assertEqual(self.get("tmp/tableclock.cdmonth"), "2026 12\n")

    def test_three_taps_exit_without_a_power_button(self):
        self.tap(1, 1, pre='START=0; on_tap 1 1; FAKE_NOW=$((FAKE_NOW+1)); on_tap 1 1; FAKE_NOW=$((FAKE_NOW+1))')
        self.assertIsNotNone(self.get("tmp/tableclock.stop"))
        self.tap(1, 1, pre='START=0; on_tap 1 1; FAKE_NOW=$((FAKE_NOW+9))'); self.assertIsNone(self.get("tmp/tableclock.stop"))

    def ev(self, *evs):     # input_event with 32-bit times: seconds, microseconds, type, code, value
        with open(self.p("ev"), "wb") as f:
            for ms, t, c, v in evs: f.write(struct.pack("<IIHHi", 1000 + ms // 1000, ms % 1000 * 1000, t, c, v))

    def test_touch_events(self):
        self.ev((0, 3, 57, 5), (0, 3, 53, 300), (0, 3, 54, 700), (0, 0, 0, 0), (240, 3, 57, -1))
        out = self.sh('OD=1; on_tap() { echo "$1 $2"; touch "$STOP"; }; touch_loop "$BOX/ev"')
        self.assertEqual(out, "300 700")

    def test_a_tap_counts_when_the_finger_lands(self):
        self.ev((0, 3, 57, 5), (0, 3, 53, 300), (0, 3, 54, 700), (0, 0, 0, 0))      # not lifted yet
        self.assertEqual(self.sh('OD=1; on_tap() { echo "$1 $2"; touch "$STOP"; }; touch_loop "$BOX/ev"'), "300 700"); os.remove(self.p("tmp/tableclock.stop"))
        press = lambda k, *at: [(k, 3, 57, 5 + k), *at, (k, 0, 0, 0), (k + 90, 3, 57, -1), (k + 90, 0, 0, 0)]      # a second tap at the same place has no position of its own
        self.ev(*press(0, (0, 3, 53, 300), (0, 3, 54, 700)), *press(500), *press(900, (900, 3, 54, 9)))
        self.assertEqual(self.sh('OD=1; on_tap() { echo "$1 $2"; [ $2 = 9 ] && touch "$STOP"; }; touch_loop "$BOX/ev"'), "300 700\n300 700\n300 9")

    def test_a_finger_that_moves_is_one_tap(self):
        move = [(i * 10, *e) for i in range(150) for e in ((3, 53, 200 + i), (3, 54, 200 + i), (0, 0, 0))]
        self.ev((0, 3, 57, 5), *move, (1600, 3, 57, -1), (1700, 3, 57, 6), (1700, 3, 53, 9), (1700, 3, 54, 8), (1750, 3, 57, -1))
        out = self.sh('OD=1; on_tap() { echo "$1 $2"; [ $1 = 9 ] && touch "$STOP"; }; touch_loop "$BOX/ev"'); self.assertEqual(out, "200 200\n9 8")

    def test_a_tap_ends_the_wait(self):
        nap = 'mkfifo "$WAKE"; exec 4<> "$WAKE"; WAKEFD=4; POWERDEV=x; START=0; VIEW=main; TS=set; echo main > "$VIEWCUR"\n'
        self.sh(nap + "( /bin/sleep 0.2; on_tap 200 1047 ) & read -r x <&4; echo woken $x > $BOX/w", timeout=5); self.assertEqual(self.get("w"), "woken x\n")
        self.assertEqual(self.sh('usleep() { echo short; }; sleep() { echo long; }; for v in main weather stopwatch timer timeup; do VIEW=$v; TS=set; nap; done; VIEW=main; TS=on; nap').split(), "long short short short short short".split())

    def test_power_button(self):
        self.ev((0, 1, 116, 1), (90, 1, 116, 0))
        self.assertIn("power button: exit", self.sh('OD=1; START=0; power_loop "$BOX/ev"'))


class Pictures(ClockTest):      # pages that are ready to be shown
    CONFIG = "AQI_SCALE=off; HOLIDAYS=india; MIDDLE_CARD=countdown; WEEK_START=mon; NEWS=toi"
    PRE = 'FB=$BOX/fb; lastmin=$(date +%H%M); lastday=$(date +%d); TS=set\n'

    def setUp(self):
        super().setUp(); self.put("sys/class/graphics/fb0/stride", "1448\n"); self.weather(); self.put("mnt/us/extensions/clock/countdown", "2027-03-19\n"); self.touch(-60)
        # the screen is a file: what was drawn since it was last cleared
        self.stub("fbink", 'printf "%s|" "$@" >> "$BOX/calls"; echo >> "$BOX/calls"; case "$*" in *" -s"*) exit;; *top=0,left=0,width=1448,height=1072*) : > "$BOX/fb";; esac; printf "%s|" "$@" >> "$BOX/fb"; echo >> "$BOX/fb"')

    def touch(self, s, f="tmp/tableclock/weather"): t = time.time() + s; os.utime(self.p(f), (t, t))

    def run_(self, script, now=None, config=""):      # -> what was drawn, and the screen
        self.put("calls", ""); self.out = self.sh(self.PRE + script, now, config); self.assertEqual(self.err, ""); return self.get("calls").splitlines(), self.get("fb")

    def test_a_page_is_drawn_once(self):
        for v in ("weather", "holidays", "calendar", "countdown"):
            first, a = self.run_(f"open_page {v}"); again, b = self.run_(f"box 0 0 1448 1072 BLACK; open_page {v}")
            self.assertGreater(len(first), 5, v); self.assertEqual(len(again), 1, v); self.assertEqual(a, b, v)
        self.put("standings.json", standings(20)); self.sh("update_tables", config="MATCHES=eng.1"); eng = dict(config="MATCHES=eng.1")
        first, a = self.run_("open_page league:eng.1", **eng); again, b = self.run_("box 0 0 1448 1072 BLACK; open_page league:eng.1", **eng); self.assertEqual(a, b); self.assertGreater(len(first), 100); self.assertLess(len(again), 6)
        self.put("standings.json", standings(18)); self.sh("update_tables", config="MATCHES=eng.1"); self.assertGreater(len(self.run_("open_page league:eng.1", **eng)[0]), 90)
        for v in ("matches", "story"): self.run_(f"open_page {v}"); self.assertGreater(len(self.run_(f"open_page {v}")[0]), 1, v)

    def test_a_page_is_drawn_again_when_something_changed(self):
        drawn = lambda v, **kw: len(self.run_(f"open_page {v}", **kw)[0]) > 1
        for v in ("weather", "holidays", "calendar", "countdown"): drawn(v); self.assertFalse(drawn(v), v)
        self.assertTrue(drawn("weather", now="2026-12-31 07:00")); self.assertFalse(drawn("holidays", now="2026-12-31 07:00"))
        drawn("weather"); self.weather(T=9); self.assertTrue(drawn("weather"))
        for v in ("holidays", "calendar", "countdown"): self.assertTrue(drawn(v, now="2027-01-01 00:00"), v)
        drawn("countdown"); self.put("mnt/us/extensions/clock/countdown", "2027-04-01\n"); self.assertTrue(drawn("countdown")); self.assertFalse(drawn("countdown"))
        self.put("tmp/tableclock.cdmonth", "2027 3\n"); self.assertTrue(drawn("countdown")); self.assertTrue(drawn("countdown"))          # the picker is always drawn
        os.remove(self.p("tmp/tableclock.cdmonth")); self.assertFalse(drawn("countdown"))

    def test_pages_are_made_ready_on_the_home_screen(self):
        calls, fb = self.run_('draw_all; cp "$FB" "$BOX/home"; n=0; while prepare_page; do n=$((n + 1)); cmp "$FB" "$BOX/home" || echo differs; done; echo $n')
        self.assertEqual(self.out, "8"); self.assertFalse([c for c in calls if "|-s" in c])          # nothing was shown
        for v in ("weather", "holidays", "calendar", "countdown"): self.assertEqual(self.run_(f"open_page {v}")[0], [], v)
        self.assertEqual(self.run_("prepare_page || echo ready")[0], []); self.assertEqual(self.out, "ready")

    def test_match_pages_are_made_ready_too(self):
        t = epoch("2026-12-31 20:00"); eng = "MATCHES=eng.1"; row = lambda k, h="Leeds", at=t, st="pre": f"{at}|{h}|Everton|true|{st}||||20261231||||1:eng.1|11|22|{k}\n"
        self.put("standings.json", standings(20)); self.put("tmp/tableclock/matches", row(77) + row(78) + row(79)); self.put("tmp/tableclock/matches_ok", str(epoch(self.NOW)))
        for k in (77, 78, 79): self.put(f"summary-{k}.json", summary("pre"))
        ready = 'n=0; while prepare_page; do n=$((n + 1)); [ "$(cksum < "$FB")" = "$h" ] || echo differs; done; echo $n'; self.run_('update_tables; draw_all; fetch_ahead; h=$(cksum < "$FB")\n' + ready, config=eng); self.assertEqual(self.out, "14")
        for v in ("match:77", "match:78", "match:79", "matches", "league:eng.1"):
            calls, a = self.run_(f'open_match 77; LISTSHOWN=; rm -f "$LISTED"; open_page {v}; [ "$MPT" ] && echo page; echo "$LISTSHOWN" | grep -c Everton; cat "$LISTED" 2>/dev/null', config=eng); self.assertEqual(calls, [], v)
            self.assertEqual(self.out.split(), {"matches": ["3", "77", "78", "79"], "league:eng.1": ["3"]}.get(v, ["page", "0"])); self.run_(f"draw_view {v}", config=eng); self.assertEqual(self.get("fb"), a, v)      # the very same page
        drawn = lambda v, now=None: len(self.run_(f"open_page {v}", now, eng)[0]) > 1
        self.assertTrue(drawn("match:77", "2026-12-31 19:30")); self.assertTrue(drawn("match:77", "2026-12-31 19:31")); self.assertTrue(drawn("matches", "2026-12-31 19:31"))           # the minutes left
        self.put("tmp/tableclock/matches", row(77, "Hull") + row(78)); self.assertTrue(drawn("matches")); self.assertTrue(drawn("match:77")); self.assertTrue(drawn("league:eng.1")); self.assertFalse(drawn("match:78"))
        # a match is on: ready until the score, the minute or its page changes
        now = "2026-12-31 06:40"; on = lambda score, c: self.put("tmp/tableclock/matches", f"{t - 50000}|Leeds|Everton|true|in|{score}|0|{c}|20261231||||1:eng.1|11|22|77\n" + row(78))
        ok = lambda s: self.put("tmp/tableclock/matches_ok", str(epoch(now) + s)); page = lambda *a: (self.put("summary-77.json", summary("in", *a)), self.sh("update_match 77", now)); on(0, "20'"); ok(-5); page(0, 0, "20'")
        for v in ("match:77", "matches", "league:eng.1"): self.assertTrue(drawn(v, now), v); self.assertFalse(drawn(v, now), v)
        on(0, "21'"); self.assertTrue(drawn("match:77", now)); self.assertTrue(drawn("matches", now)); self.assertTrue(drawn("league:eng.1", now)); on(1, "21'"); self.assertTrue(drawn("match:77", now)); self.assertTrue(drawn("matches", now)); self.assertFalse(drawn("matches", now))
        self.assertFalse(drawn("match:77", now)); page(1, 0, "22'"); self.assertTrue(drawn("match:77", now)); self.assertIn("22'", self.get("fb")); self.assertFalse(drawn("match:77", now))
        on(2, "23'"); ok(5); self.assertTrue(drawn("match:77", now)); self.assertIn("2 - 0", self.get("fb")); self.assertNotIn("22'", self.get("fb"))          # the list is newer than the page
        self.put("tmp/tableclock.matches", "78|"); self.put("tmp/tableclock.ahead", "79|78|"); self.run_("prepare_page", config=eng); self.assertNotIn("match:77", os.listdir(self.p("tmp/tableclock/pics"))); self.assertIn("match:78", os.listdir(self.p("tmp/tableclock/pics")))

    def test_nothing_is_made_when_the_time_is_about_to_change(self):
        for s, n in ((56, True), (57, False), (59, False), (60, True)): self.assertEqual(bool(self.run_(f"draw_all; rm -rf $PICS; : > $BOX/calls; FAKE_NOW=$((FAKE_NOW + {s})); prepare_page && echo later")[0]), n, s); self.assertEqual(self.out, "later")

    def test_the_months_beside_are_made_ready(self):
        for month, want in (("2026 12", {"2027-1", "2026-11"}), ("2027 1", {"2027-2", "2026-12"}), ("2027 5", {"2027-6", "2027-4"})):
            self.sh('rm -rf "$PICS"'); self.put("tmp/tableclock.calmonth", month + "\n")
            self.run_('open_page calendar; h=$(cksum < "$FB"); n=0; while prepare_month; do n=$((n + 1)); [ "$(cksum < "$FB")" = "$h" ] || echo differs; done; echo $n; cat "$CALMONTH"'); self.assertEqual(self.out, "2\n" + month)
            self.assertEqual({x[9:] for x in os.listdir(self.p("tmp/tableclock/pics")) if x.startswith("calendar") and "key" not in x} - {month.replace(" ", "-")}, want)
        calls, fb = self.run_("cal_tap 1400 60; open_page calendar"); self.assertEqual(calls, []); self.assertIn("June 2027", fb)
        os.remove(self.p("tmp/tableclock.calmonth")); self.run_("prepare_page"); self.assertFalse([x for x in os.listdir(self.p("tmp/tableclock/pics")) if x.startswith("calendar-2027")])

    def test_time_stopwatch_and_timer(self):
        up = 'UPTIME="$BOX/uptime"; '; self.put("uptime", "1000.00 9.0\n"); drawn = lambda v, now=None: len(self.run_(up + f"open_page {v}", now)[0]) > 1
        for v in ("time", "stopwatch", "timer"): self.assertTrue(drawn(v)); self.assertFalse(drawn(v)); self.assertTrue(drawn(v, "2026-12-31 06:31"), v); self.assertFalse(drawn(v, "2026-12-31 06:31"))
        for v, states in (("stopwatch", ("off 500", "on 100", "off 0")), ("timer", ("off 3000 5", "on 14000 10", "set 0 15"))):
            for st in states:
                self.put("tmp/tableclock." + v, st + "\n"); self.assertTrue(drawn(v), st); self.assertEqual(drawn(v), st.startswith("on"), st)          # while it runs it is always drawn

    def test_a_tap_stops_the_making(self):
        # the tap comes after a few drawing calls: nothing more is drawn, no picture is kept, and the screen is as it was
        for view in ("holidays", "calendar", "weather"):
            part = 'n=0; give_way() { n=$((n + 1)); [ $n -ge 3 ] && echo main > "$VIEWFLAG"; [ -f "$VIEWFLAG" ] && { echo "stopped $n"; exit 1; }; return 0; }; '
            self.run_(f'draw_all; h=$(cksum < "$FB"); rm -rf "$PICS"/*; {part} make_page {view} && echo made; [ "$(cksum < "$FB")" = "$h" ] && echo same; ls "$PICS" | grep {view}; rm -f "$VIEWFLAG"')
            self.assertIn("stopped", self.out, view); self.assertTrue(self.out.endswith("same"), self.out); self.assertNotIn("made", self.out)

    def test_no_pictures_when_memory_is_short(self):
        for free, n in ((11000, "0"), (12000, "8")):
            self.stub("df", f'echo "Filesystem 1K-blocks Used Available Use% Mounted on"; echo "tmpfs 65536 1 {free} 50% /var"'); self.run_("draw_all; n=0; while prepare_page; do n=$((n + 1)); done; echo $n"); self.assertEqual(self.out, n)

    KINDS = staticmethod(lambda calls: ["soft" if "REAGL" in c else "flash" if "|-f|" in c else "fast" if "DU" in c else "full" for c in calls])

    def test_the_flash_waits_until_nobody_taps(self):
        up = 'UPTIME="$BOX/uptime"; VIEW=main; at() { echo "$1 9.0" > "$UPTIME"; timer_state; clean_page; }; '
        kinds = lambda steps: self.KINDS(self.run_(up + "at 1000.00; " + steps)[0])
        self.assertEqual(kinds("show_page; at 1059.00"), ["fast", "soft"])
        self.assertEqual(kinds("show_page; at 1060.10; at 1200.00"), ["fast", "soft", "flash"])          # once
        self.assertEqual(kinds("show_page; at 1040.00; show_page; at 1070.00; at 1101.00"), ["fast", "soft"] * 2 + ["flash"])
        self.assertEqual(kinds('show_page; echo main > "$VIEWFLAG"; at 1062.00; rm "$VIEWFLAG"'), ["fast", "soft"])       # a tap goes first
        self.assertEqual(kinds("show_page; refresh flash; at 1062.00"), ["fast", "soft", "flash"])       # cleared already
        self.assertEqual(kinds("VIEW=story; show_page; at 1062.00; VIEW=main; at 1063.00"), ["fast", "soft", "flash"])       # not while reading
        self.assertEqual(kinds("VIEW=stopwatch; tool_again; VIEW=main; at 1062.00")[-2:], ["soft", "flash"])

    def test_no_pages_are_made_while_the_screen_is_updated(self):
        self.run_('prepare_page() { echo made; }; VIEW=main; PREPARE=1; refresh; prepare_next; echo then; prepare_next; refresh soft; prepare_next; prepare_next')
        self.assertEqual(self.out.split(), ["then", "made", "made"])

    def test_a_tap_goes_before_making_pages_ready(self):
        self.put("tmp/tableclock.view", "weather"); self.assertEqual(self.run_("prepare_page || echo no")[0], []); self.assertEqual(self.out, "no")

    GO = "draw_all; leave_home; open_page weather; : > $BOX/calls\n"

    def test_back_to_the_home_screen(self):
        calls, fb = self.run_('draw_all; cp "$FB" "$BOX/home"; leave_home; open_page weather; : > $BOX/calls; show_home weather; cmp "$FB" "$BOX/home" && echo same; home_late')
        self.assertEqual((self.out, calls), ("same", []))
        later = self.GO + 'FAKE_NOW=$((FAKE_NOW + 60)); show_home weather; echo "shown" >> $BOX/calls; home_late'        # a minute later: the time, and then the news
        calls, _ = self.run_(later); i = calls.index("shown"); self.assertTrue(any("fonts/time" in c for c in calls[:i])); self.assertFalse(any("fonts/frames" in c for c in calls)); self.assertTrue(any("News" in c for c in calls[i:]))

    def test_left_before_the_new_minute_was_drawn(self):       # only the time is drawn, then the news
        calls, _ = self.run_("draw_all; lastmin=0629; leave_home; open_page weather; : > $BOX/calls; show_home weather; echo shown >> $BOX/calls; home_late")
        i = calls.index("shown"); self.assertTrue(any("fonts/time" in c for c in calls[:i])); self.assertFalse(any("fonts/frames" in c for c in calls)); self.assertTrue(any("News" in c for c in calls[i:]))

    def test_the_month_after_is_ready(self):
        for now, name, other in ((None, "calendar-2027-1", "calendar-2026-12"), ("2027-03-09 05:00", "calendar-2027-4", "calendar-2027-3")):
            self.run_('draw_all; while prepare_page; do :; done; prepare_queue; ls "$PICS"; [ -f "$CALMONTH.x" ] && echo left; true', now); pics = self.out.split(); self.assertIn(name, pics); self.assertIn(other, pics); self.assertEqual(len([p for p in pics if p.startswith("calendar") and not p.endswith(".key")]), 2, pics)

    def test_home_is_drawn_again_when_something_changed(self):
        full = lambda change, before=self.GO: any("fonts/frames" in c for c in self.run_(before + change + "; show_home weather")[0])
        self.assertFalse(full(":")); self.assertTrue(full("FAKE_NOW=$((FAKE_NOW + 86400))")); self.assertTrue(full('echo 2027-05-05 > "$CDFILE"')); self.put("mnt/us/extensions/clock/countdown", "2027-03-19\n")
        self.assertTrue(full("FAKE_NOW=$((FAKE_NOW + 7200))"))                                         # "Updated 2 h ago"
        self.assertTrue(full(":", "draw_all; lastday=30; leave_home; open_page weather; : > $BOX/calls\n"))      # left before the new day was drawn
        self.assertTrue(full('/bin/sleep 1; touch "$WEATHER"')); self.touch(-60)
        self.assertTrue(any("fonts/frames" in c for c in self.run_(self.GO + 'show_home ""')[0]))      # a repair

    def test_without_a_screen_to_copy_everything_is_drawn(self):
        os.remove(self.p("sys/class/graphics/fb0/stride")); calls, _ = self.run_('open_page weather; prepare_page || echo no; leave_home; show_home weather; echo $?')
        self.assertEqual(self.out, "no\n0"); self.assertGreater(len(calls), 40); self.assertFalse(os.listdir(self.p("tmp/tableclock/pics")))


class Tools(ClockTest):         # the stopwatch and the timer
    SW, TM = "tmp/tableclock.stopwatch", "tmp/tableclock.timer"

    def up(self, t): self.put("uptime", f"{t:.2f} 99.00\n")      # seconds since the Kindle was started

    def run_(self, script, **kw): return self.sh(f'UPTIME="$BOX/uptime"; layout; {script}', **kw)

    def tap(self, view, x, y): return self.run_(f"tool_tap {view} {x} {y}")

    def shown(self, view):      # the large digits, as drawn
        calls = self.draw(f'UPTIME="$BOX/uptime"; draw_view {view}'); d = [c for c in calls if c.kind == "image" and re.search("/fonts/(big|time)/", c.file)]
        png = lambda c: struct.unpack(">II", open(c.file, "rb").read(24)[16:])[0]
        for m, n in zip(d, d[1:]): self.assertEqual(m.x + png(m), n.x)
        self.assertAlmostEqual(d[0].x, 1448 - d[-1].x - png(d[-1]), delta=1); self.assertGreaterEqual(d[0].x, 6)
        return "".join(os.path.basename(c.file)[:-4].replace("colon", ":") for c in d), [t for t in self.texts(calls)]

    def test_tabs(self):
        for v in ("time", "stopwatch", "timer"):
            self.assertEqual([self.tap(v, x, 1000) for x in (100, 540, 900, 1300)], ["time", "stopwatch", "timer", "main"])
        self.assertEqual(self.tap("time", 700, 300), "main"); self.assertEqual(self.tap("stopwatch", 700, 300), "")
        self.assertEqual(self.sh("tool_tap weather 1 1; echo $?"), "1")

    def test_stopwatch(self):
        self.up(1000); self.assertEqual(self.shown("stopwatch")[0], "00:00"); self.assertIn("Start", self.shown("stopwatch")[1])
        self.assertEqual(self.tap("stopwatch", 1300, 800), "stopwatch"); self.up(1207.9)       # Start is as wide as the page
        d, t = self.shown("stopwatch"); self.assertEqual(d, "03:27"); self.assertIn("Pause", t); self.assertIn("Reset", t)
        self.tap("stopwatch", 300, 800); self.up(5000); d, t = self.shown("stopwatch"); self.assertEqual(d, "03:27"); self.assertIn("Resume", t)
        self.tap("stopwatch", 300, 800); self.up(5010); self.assertEqual(self.shown("stopwatch")[0], "03:37")
        self.up(5000 + 3600); self.assertEqual(self.shown("stopwatch")[0], "1:03:27"); self.up(5000 + 36000); self.assertEqual(self.shown("stopwatch")[0], "10:03:27")
        self.tap("stopwatch", 1100, 800); self.assertEqual(self.shown("stopwatch")[0], "00:00"); self.assertIn("Start", self.shown("stopwatch")[1])

    def test_set_the_timer(self):
        self.up(1000); m = lambda: self.shown("timer")[0]; self.assertEqual(m(), "10:00")
        for k, want in enumerate(("01", "05", "10", "15", "30", "60")): self.tap("timer", 6 + k * 241 + 115, 620); self.assertEqual(m(), want + ":00")
        for x, want in ((1300, "65"), (100, "60"), (100, "55")): self.tap("timer", x, 320); self.assertEqual(m(), want + ":00")
        self.tap("timer", 600, 620)
        for x, want in ((100, "09"), (1300, "10"), (1300, "15")): self.tap("timer", x, 320); self.assertEqual(m(), want + ":00")
        self.tap("timer", 100, 620); self.assertEqual(self.tap("timer", 100, 320), ""); self.assertEqual(m(), "01:00")       # the least
        self.put(self.TM, "set 0 95\n"); self.assertEqual(self.tap("timer", 1300, 320), ""); self.assertEqual(m(), "95:00")
        self.assertEqual(self.tap("timer", 724, 320), "")

    def test_timer(self):
        self.up(1000); self.tap("timer", 700, 800); self.up(1138.1); d, t = self.shown("timer"); self.assertEqual(d, "07:42"); self.assertIn("Cancel", t)
        self.assertEqual(self.tap("timer", 300, 620), ""); self.assertEqual(self.shown("timer")[0], "07:42")              # no presets while it runs
        self.tap("timer", 300, 800); self.up(3000); self.assertEqual(self.shown("timer")[0], "07:42"); self.assertIn("Resume", self.shown("timer")[1])
        self.tap("timer", 300, 800); self.up(3001); self.assertEqual(self.shown("timer")[0], "07:41")
        self.tap("timer", 1100, 800); self.assertEqual(self.shown("timer")[0], "10:00")

    def test_the_end_of_the_timer(self):
        self.up(1600); self.put(self.TM, "on 16001 10\n"); tick = 'log() { :; }; tick; echo "$?"'
        for v in ("main", "stopwatch", "weather"): self.assertEqual(self.run_(f"VIEW={v}; CT=; SHOWNT=; BADGE='Timer 00:01'; {tick}"), "0")
        self.up(1600.1)
        for v in ("main", "stopwatch", "weather", "match:7"):
            self.assertEqual(self.run_(f"VIEW={v}; {tick}"), "1"); self.assertEqual(self.get("tmp/tableclock.view"), "timeup\n"); os.remove(self.p("tmp/tableclock.view"))
        self.up(1720.1); t = self.texts(self.draw('UPTIME="$BOX/uptime"; draw_view timeup')); self.assertIn("10 min timer  ·  6:28 AM", t); self.assertIn("Time's up", t)
        for white in ("", "white"):
            calls = self.draw(f'UPTIME="$BOX/uptime"; view_timeup {white}'); self.assertEqual(calls[0].color, "WHITE" if white else "BLACK")
            self.assertEqual({"-h" in c.args for c in calls if c.kind == "text"}, {not white})
        calls = self.draw('UPTIME="$BOX/uptime"; VIEW=timeup; FLASHAT=0; for i in 1 2 3; do tick; FLASHAT=0; done'); self.assertEqual([c.color for c in calls if c.kind == "box"], ["WHITE", "BLACK", "WHITE"])
        self.assertEqual(self.tap("timeup", 5, 5), "main"); self.assertEqual(self.get(self.TM), "set 0 10\n"); self.assertEqual(self.run_(f"VIEW=main; {tick}"), "0")

    def test_the_date_makes_room_for_a_badge(self):
        self.up(1000); on, off = (self.SW, "on 9000\n"), (self.SW, "off 0\n"); ton, tset = (self.TM, "on 14000 5\n"), (self.TM, "set 0 5\n")
        def go(before, after):       # is the line with the date drawn anew?
            for f, v in before: self.put(f, v)
            new = "; ".join(f"echo '{v.strip()}' > \"$BOX/{f}\"" for f, v in after) or ":"
            return sum("calendar.png" in " ".join(c.args) for c in self.draw(f'UPTIME="$BOX/uptime"; VIEW=main; layout; draw_time; {new}; tick')) > 1
        for before, after, want in (([off, tset], [], 0), ([off, tset], [on], 1), ([on, tset], [], 0), ([on, tset], [off], 1), ([on, tset], [ton], 1), ([on, ton], [], 0), ([on, ton], [off], 1), ([off, ton], [], 0), ([off, ton], [tset], 1)):
            self.assertEqual(go(before, after), bool(want), (before, after))

    def test_seconds_count_only_where_they_show(self):
        def n(ts, ss, sv): return self.sh(f'for v in main stopwatch timer timeup time weather calendar; do VIEW=$v TS={ts} SS_={ss} SV={sv}; seconds_run && echo $v; done; true').split()
        self.assertEqual(n("set", "off", 0), ["timeup"]); self.assertEqual(n("on", "off", 0), ["main", "timer", "timeup"]); self.assertEqual(n("off", "off", 50), ["timeup"])
        self.assertEqual(n("set", "on", 35999), ["main", "stopwatch", "timeup"]); self.assertEqual(n("set", "on", 36000), ["stopwatch", "timeup"]); self.assertEqual(n("on", "on", 36000), ["main", "stopwatch", "timer", "timeup"])

    def test_a_button_shows_at_once(self):
        self.up(1000); n = lambda view: ["DU" in c.args for c in self.draw(f'UPTIME="$BOX/uptime"; sw_state; timer_state; VIEW={view}; tool_again') if c.kind == "box" and "-s" in c.args or c.kind == "refresh"]
        self.assertEqual(n("stopwatch"), [True, False]); self.assertEqual(n("timer"), [True, False]); self.put(self.SW, "on 9000\n"); self.assertEqual(n("stopwatch"), [True]); self.assertEqual(n("timer"), [True, False]); self.put(self.TM, "on 11000 5\n"); self.assertEqual(n("timer"), [True])

    def test_only_what_changed_is_drawn(self):
        self.up(1029); self.put(self.SW, "on 10000\n"); files = lambda calls: [os.path.basename(c.file) for c in calls if c.kind == "image"]
        pre = 'UPTIME="$BOX/uptime"; VIEW=stopwatch; SHOWNT='
        self.assertEqual(files(self.draw(pre + "00:28; tick")), ["9.png"]); self.assertEqual(self.draw(pre + "00:29; tick"), [])
        self.up(1030); self.assertEqual(files(self.draw(pre + "00:29; tick")), ["3.png", "0.png"])
        for c in self.draw(pre + "00:29; tick"): self.assertNotIn("-b", c.args)                                          # on the screen at once
        self.up(1000 + 3600); self.assertEqual(files(self.draw(pre + "59:59; tick"))[:7], ["1.png", "colon.png", "0.png", "0.png", "colon.png", "0.png", "0.png"])

    def test_timer_on_the_main_screen(self):
        self.up(1000); on = "NEWS=toi; MATCHES=eng.1; HOLIDAYS=india; MIDDLE_CARD=countdown"; go = 'UPTIME="$BOX/uptime"; '
        for now in ("2026-12-31 06:30", "2026-09-30 22:58"):
            self.put(self.TM, "set 0 10\n"); self.assertFalse([t for t in self.texts(self.draw(go + "draw_time", now, on)) if "Timer" in t])
            for state, want in (("on 14620 10", "Timer 07:42"), ("off 4620 10", "Paused 07:42"), ("on 67000 95", "Timer 95:00")):
                self.put(self.TM, state + "\n"); calls = self.draw(go + "draw_time", now, on); badge, = [c for c in calls if c.kind == "text" and c.text == want]; self.assertAlmostEqual(badge.left - 604, 894 - badge.left - int(self.sh(f"textw SEMI {badge.px} '{want}'")), delta=2)
                date = next(c for c in calls if c.kind == "text" and c is not badge); w = int(self.sh(f"textw SEMI {date.px} '{date.text}'")); self.assertLessEqual(date.left + w, 604 - 10); self.assertGreaterEqual(date.px, 48)
                self.assertLessEqual(int(self.sh(f"textw SEMI {badge.px} '{want}'")), 262)
                self.assertEqual(self.run_("section_at 700 420; section_at 300 420; section_at 700 200", config=on).split(), ["timer", "calendar", "time"])
        self.put(self.TM, "set 0 10\n"); self.assertEqual(self.run_("section_at 700 420", config=on), "calendar")

    def test_stopwatch_on_the_main_screen(self):
        self.up(1000); on = "NEWS=toi; MATCHES=eng.1; HOLIDAYS=india; MIDDLE_CARD=countdown"; go = 'UPTIME="$BOX/uptime"; '
        symbols = lambda calls: [(x[7:-4], c.x) for c in calls if c.kind == "image" for x in self.images([c]) if x.startswith("badges/")]
        for now in ("2026-12-31 06:30", "2026-09-30 22:58"):
            for sw, tm, want in (("on 9250", "set 0 10", [("stopwatch", "01:15")]), ("on -80000", "set 0 10", [("stopwatch", "2 h 30 m")]), ("on -3500000", "set 0 10", [("stopwatch", "99 h 59 m")]),
                                 ("on 9250", "on 14620 10", [("timer", "07:42"), ("stopwatch", "01:15")]), ("on -3500000", "off 57000 95", [("pause", "95:00"), ("stopwatch", "99 h 59 m")]), ("off 500", "set 0 10", [])):
                if sw == "on -3500000": self.up(9990)
                else: self.up(1000)
                self.put(self.SW, sw + "\n"); self.put(self.TM, tm + "\n"); calls = self.draw(go + "draw_time", now, on); s = symbols(calls); b = [c for c in calls if c.kind == "text" and "-h" in c.args]
                if "3500000" in sw: self.assertEqual([x[0] for x in s], [x[0] for x in want])
                else: self.assertEqual([(x[0], c.text) for x, c in zip(s, b)], want)
                boxes = sorted((c.x, c.x + int(re.search(r"(\d+)x66", c.file)[1])) for c in calls if c.kind == "image" and "x66" in c.file); self.assertEqual(len(boxes), len(want)); self.assertTrue(all(x[1] <= 894 for x in boxes))
                for (_, x), c in zip(s, b):       # the symbol and the text inside their own badge
                    box, = [z for z in boxes if z[0] + 8 <= x < z[1]]; self.assertLess(x + 46, c.left); self.assertLessEqual(c.left + int(self.sh(f"textw SEMI {c.px} '{c.text}'")), box[1] - 8); self.assertGreaterEqual(c.px, 38)
                if boxes: date = next(c for c in calls if c.kind == "text"); w = int(self.sh(f"textw SEMI {date.px} '{date.text}'")); self.assertLessEqual(date.left + w, boxes[0][0] - 8); self.assertGreaterEqual(date.px, 44)
                at = self.run_("section_at 500 420; section_at 800 420; section_at 200 420; section_at 500 200", config=on).split()
                self.assertEqual(at, [["calendar", "calendar", "stopwatch"][len(want)] if len(want) != 2 else "stopwatch", ["calendar", "stopwatch", "timer"][len(want)], "calendar", "time"], (sw, tm))

    def test_stopwatch_moves_on_the_main_screen(self):
        self.up(1000); self.put(self.SW, "on 9250\n"); pre = 'UPTIME="$BOX/uptime"; VIEW=main; SWBADGE='
        self.assertEqual(self.draw(pre + "01:15; tick"), []); c = self.draw(pre + "01:14; tick"); self.assertIn("01:15", self.texts(c)); self.assertEqual(c[-1].kind, "refresh")
        self.put(self.SW, "on -80000\n"); self.up(1020); self.assertEqual(self.draw(pre + "'2 h 30 m'; tick"), [])      # only once a minute from an hour on

    def test_left_from_before_a_restart(self):
        self.up(100); self.put(self.SW, "on 50000\n"); self.put(self.TM, "on 900000 10\n"); self.assertEqual(self.shown("stopwatch")[0], "00:00"); self.assertEqual(self.shown("timer")[0], "10:00")

    def test_nothing_touches(self):
        self.up(1000); self.weather()
        for v in ("time", "stopwatch", "timer"):
            calls = self.draw(f'UPTIME="$BOX/uptime"; draw_view {v}'); b = []
            for c in calls:
                if c.kind == "image": w, h = struct.unpack(">II", open(c.file, "rb").read(24)[16:]); b.append((c.x, c.y, c.x + w, c.y + h))
            for i, p in enumerate(b):
                self.assertTrue(p[0] >= 6 and p[2] <= 1442 and p[3] <= 1066, p)
                for q in b[i + 1:]: self.assertTrue(p[2] <= q[0] or q[2] <= p[0] or p[3] <= q[1] or q[3] <= p[1], (v, p, q))


class Frames(ClockTest):        # every section has a frame, and nothing is drawn over one
    CONFIG = "WEEK_START=mon"

    def clear_of_corners(self, r, f):     # the corners of a frame are round: radius 24, 20 inside its line
        for dx in (r[0] - f[0], f[0] + f[2] - r[0] - r[2]):
            for dy in (r[1] - f[1], f[1] + f[3] - r[1] - r[3]):
                if dx < 24 and dy < 24: self.assertLessEqual((24 - dx) ** 2 + (24 - dy) ** 2, 400, (r, f))

    def check(self, calls):
        size = lambda c: struct.unpack(">II", open(c.file, "rb").read(24)[16:])
        frames = []
        for c in calls:
            if c.kind == "image" and "/frames/" in c.file: w, h = size(c); frames.append((c.x, c.y, w, h))
        for i, (x, y, w, h) in enumerate(frames):
            self.assertTrue(x >= 6 and y >= 6 and x + w <= 1442 and y + h <= 1066, (x, y, w, h))
            for a, b, c, d in frames[i + 1:]: self.assertTrue(x + w <= a or a + c <= x or y + h <= b or b + d <= y)
        for c in calls:
            if c.kind == "image" and "/frames/" in c.file or c.kind == "other": continue
            if c.kind == "box": x, y, w, h = c.left, c.top, c.width, c.height
            elif c.kind == "image": x, y = c.x, c.y; w, h = size(c)
            elif c.text:       # FBInk paints a white strip behind the whole line, unless told not to (-O)
                w = int(self.sh(f'textw {"REG" if "Regular" in c.regular else "SEMI"} {c.px} "$(plain "$T1")"', config=f"T1='{c.text}'")) if "'" not in c.text else 2
                x = c.left + (1448 - c.left - c.right - w) // 2 if "-m" in c.args else c.left
                y, h = (c.top + c.px // 5, c.px * 3 // 5) if "-O" in c.args else (c.top, c.px)
            else: continue
            if (x, y, w, h) == (0, 0, 1448, 1072): continue       # the blank screen
            inside = [(a, b, e, f) for a, b, e, f in frames if a + 4 <= x and b + 4 <= y and x + w <= a + e - 4 and y + h <= b + f - 4]
            self.assertTrue(inside, (x, y, w, h, c.args)); self.clear_of_corners((x, y, w, h), inside[0])
        return len(frames)

    def test_every_combination(self):
        self.put("mnt/us/extensions/clock/countdown", "2027-03-19")
        t = epoch("2026-12-31 20:00"); self.put("tmp/tableclock/matches", f"{t - 99999999}|x|y|true|post|1|1|||||||||\n{t}|Brighton|Man Utd|true|pre||||20261231||||1:eng.1|1|2|7\n{t}|Leeds|Everton|true|pre||||20261231||||1:eng.1|1|2|8\n")
        self.put("tmp/tableclock/news", f"{t}|Times of India|Teenager rescued after 5 days buried under snow, wreckage in north Kashmir|Long summary\n")
        for fl in (-3, 480):
            self.weather(FL=fl)
            for news, matches, mid, hol, n in (("toi", "eng.1", "countdown", "india", 6), ("toi", "off", "countdown", "india", 6), ("off", "eng.1", "countdown", "india", 6), ("off", "off", "countdown", "india", 5),
                                               ("toi", "eng.1", "countdown", "off", 5), ("toi", "eng.1", "aqi", "india", 5), ("off", "off", "aqi", "off", 3)):
                with self.subTest(news=news, matches=matches, mid=mid, hol=hol):
                    self.assertEqual(self.check(self.draw("draw_all", config=f"NEWS={news}; MATCHES={matches}; MIDDLE_CARD={mid}; HOLIDAYS={hol}; AQI_SCALE=off")), n)

    def test_cards_are_equally_high(self):
        for news in ("toi", "off"):
            for mid, hol, n in (("countdown", "india", 3), ("countdown", "off", 2), ("aqi", "india", 2), ("aqi", "off", 1)):
                c = [(c.y, struct.unpack(">II", open(c.file, "rb").read(24)[16:])[1]) for c in self.draw("draw_cards", config=f"NEWS={news}; MIDDLE_CARD={mid}; HOLIDAYS={hol}; AQI_SCALE=off") if c.kind == "image" and "/frames/" in c.file]
                self.assertEqual(len(c), n); h = [x[1] for x in c]; self.assertLessEqual(max(h) - min(h), 2); self.assertEqual(h[0], h[-1])
                self.assertEqual(c[0][0], 6); self.assertEqual(sum(c[-1]), 1066 if news == "off" else 882)
                for a, b in zip(c, c[1:]): self.assertEqual(sum(a) + 10, b[0])

    def test_months_of_4_5_and_6_rows(self):
        for now in ("2027-02-10 10:00", "2027-01-10 10:00", "2027-05-10 10:00"):
            for news in ("toi", "off"): self.check(self.draw("draw_all", now, f"NEWS={news}; AQI_SCALE=off; HOLIDAYS=india"))

    def test_partial_redraws(self):       # what changes every minute stays inside its frame
        self.put("tmp/tableclock/news", f"1|BBC|Headline|\n")
        for what, fr in (("draw_time", (6, 6, 902, 464)), ("draw_news", (6, 892, 1436, 174)), ("redraw_matches", (6, 480, 902, 402))):
            for c in self.draw(what, config="NEWS=toi; MATCHES=eng.1; HOLIDAYS=india"):
                if c.kind == "box": self.clear_of_corners((c.left, c.top, c.width, c.height), fr); self.assertTrue(fr[0] + 4 <= c.left and c.left + c.width <= fr[0] + fr[2] - 4 and fr[1] + 4 <= c.top and c.top + c.height <= fr[1] + fr[3] - 4, (what, c.args))

    def test_weather_page(self):
        m10 = " ".join(["-10"] * 12)
        for kw in (dict(), dict(C=65, T=-10, TD="-10.4", FL=-14, LO=-12, HI=-10, HU=100, WS=120, HT=m10, HP=" ".join(["100"] * 12), DHI="1 -10 -11 -12", DLO="1 -14 -15 -16", DP="100 100 100 100"), dict(T=48, TD="48.8", C=95, HI=49, LO=38), dict(C=42, DC="0 42 42 42")):
            self.weather(**kw); self.assertEqual(self.check(self.draw("draw_view weather")), 6)

    def test_calendar_page(self):
        for now in ("2027-02-10 10:00", "2027-01-26 10:00", "2027-05-20 10:00", "2027-08-15 10:00", "2027-10-02 10:00", "2027-11-14 10:00"):
            for ws in ("mon", "sun"):
                calls = self.draw("draw_view calendar", now, f"HOLIDAYS=india; WEEK_START={ws}"); days = [c for c in calls if c.kind == "text" and c.top > 200]
                for c in calls: self.assertTrue(c.kind != "image" or os.path.exists(c.file), c.args)
                rows = (int(self.sh(f"slot1 {now[:4]} {int(now[5:7])}", config=f"WEEK_START={ws}")) + calendar.monthrange(2027, int(now[5:7]))[1] + 6) // 7; h = 868 // rows
                for c in days:       # in its cell, clear of the line and the round corners
                    w = int(self.sh(f"""textw {"REG" if "Regular" in c.regular else "SEMI"} {c.px} "{c.text}" """)); self.assertLessEqual(w, 190, c.text)
                    top, low = (c.top + c.px * 17 // 100 - 206) % h, (c.top + c.px * 107 // 100 - 206) % h; self.assertGreaterEqual(top, 6, c.args); self.assertLessEqual(low, h - 8, c.args); self.assertLess(top, low)
                self.assertLessEqual(max(c.top + c.px for c in days), 1066)

    def test_matches_page(self):
        t = epoch("2027-01-02 12:00"); row = lambda k, rest, lg="1:uefa.champions": f"{t + k}|Bournemouth|Nottm Forest|true|{rest}|20270102||||{lg}|1|2|{k}\n"
        for n in (1, 3, 8): self.put("tmp/tableclock/matches", "".join(row(k, "pre|||") for k in range(n))); self.assertEqual(self.check(self.draw("draw_view matches", config="MATCHES='eng.1 uefa.champions'")), n)
        self.put("tmp/tableclock/matches", row(0, "in|10|10|45'+12'") + row(1, "in|1|0|HT") + row(2, "pre|||") + row(3, "post|2|2|FT"))
        for late in (600, 1800, -600): self.check(self.draw(f"FAKE_NOW={t + late}; draw_view matches", config="MATCHES='eng.1 uefa.champions'"))

    def test_league_page(self):
        for lg, n, frames in (("eng.1", 20, 3), ("ger.1", 18, 3), ("uefa.champions", 36, 4), ("esp.1", 0, 2)):
            self.put(("" if lg == "eng.1" else lg + "-") + "standings.json", standings(n, "Nottm Forest", ((4, "Up"), (6, "Europa"), (n - 3, ""), (99, "Relegation"))) if n else ""); self.sh("update_tables", config=f"MATCHES={lg}")
            self.put("tmp/tableclock/matches", "".join(f"{epoch('2027-01-02 12:00') + i}|Brighton|Man Utd|true|pre||||20270102||||1:{lg}|1|2|7\n" for i in range(6)))
            self.assertEqual(self.check(self.draw(f"draw_view league:{lg}", config=f"MATCHES={lg}")), frames)

    def test_holiday_page(self):
        for now in ("2026-12-31 06:30", "2027-06-10 09:00", "2027-01-26 09:00"): self.assertEqual(self.check(self.draw("draw_view holidays", now, "HOLIDAYS=india")), 7)
        self.assertEqual(self.check(self.draw("draw_view holidays", "2027-12-20 09:00", "HOLIDAYS=india")), 1)

    def test_story(self):
        self.put("tmp/tableclock.news", "1|BBC|Headline|" + "Word " * 9 + "\n"); self.assertEqual(self.check(self.draw("draw_view story", config="NEWS=toi; HOLIDAYS=india; AQI_SCALE=off")), 2)
        self.put("tmp/tableclock.news", "1|BBC|Headline|" + "Word " * 150 + "\n")
        for at in ("1 1", "1 2"): self.put("tmp/tableclock.readat", at); self.put("tmp/tableclock.reading", self.get("tmp/tableclock.news")); self.assertEqual(self.check(self.draw("draw_view story", config="NEWS=toi")), 2)


class WholeScreen(ClockTest):
    CONFIG = "AQI_SCALE=off; HOLIDAYS=india; MIDDLE_CARD=countdown; WEEK_START=mon"

    def test_everything_stays_on_the_screen(self):
        self.weather(C=95, T=-10, HU=100, HI=38, LO=-12)
        jobs = ["draw_all"] + ["draw_view " + v for v in ("time", "weather", "calendar", "holidays", "countdown")]
        w, h = 1448, 1072
        for what in jobs:
            for c in self.draw(what):
                with self.subTest(what=what, call=c.args):
                    if c.kind == "box": self.assertTrue(0 <= c.left and c.left + c.width <= w and 0 <= c.top and c.top + c.height <= h)
                    if c.kind == "text": self.assertTrue(0 <= c.top < h and 0 <= c.left < w and c.px > 20)
                    if c.kind == "image": self.assertTrue(os.path.exists(c.file) and c.x >= 0 and c.y >= 0)

    def test_text_shrinks_to_fit(self):
        self.assertEqual(self.sh("fitpx MED 56 1000 Clear"), "56")
        p = int(self.sh('fitpx MED 56 150 Thunderstorm')); self.assertLess(p, 56)
        self.assertLessEqual(int(self.sh(f"textw MED {p} Thunderstorm")), 150)

    def test_long_text_wraps(self):
        self.assertEqual(self.sh('wrap REG 40 200 "Guru Nanak Jayanti"').replace("\n", " "), "Guru Nanak Jayanti")
        self.assertGreater(len(self.sh('wrap REG 40 200 "Guru Nanak Jayanti"').splitlines()), 1)

    def test_scripts_parse(self):
        for f in glob.glob(CLOCK + "/bin/*.sh") + glob.glob(CLOCK + "/*.sh") + [ROOT + "/tools/preview.sh"]:
            self.assertEqual(subprocess.run([SHELL, "-n", f]).returncode, 0, f)


if __name__ == "__main__":
    unittest.main()
