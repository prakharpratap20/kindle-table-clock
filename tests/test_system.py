"""Wi-Fi reconnect, updates over Wi-Fi, start-up and the watchdog."""
import hashlib, importlib.util, os, shutil, subprocess, threading, time, unittest, urllib.error, urllib.request
from http.server import ThreadingHTTPServer
from harness import CLOCK, ROOT, SHELL, ClockTest

NOSLEEP = 'sleep() { echo "sleep $1"; }\n'


class WiFi(ClockTest):
    def test_airplane_mode_is_left_alone(self):
        self.put("wifi", "0\n"); self.assertIn("airplane mode", self.sh(NOSLEEP + "wifi_reconnect")); self.assertIsNone(self.get("lipc"))

    def test_not_when_the_router_answers(self):
        self.put("router", ""); self.assertIn("router answers", self.sh(NOSLEEP + "wifi_reconnect")); self.assertIsNone(self.get("lipc"))

    def test_off_then_on(self):
        out = self.sh(NOSLEEP + "wifi_reconnect")
        self.assertEqual(self.get("lipc"), "set wirelessEnable=0\nset wirelessEnable=1\n"); self.assertIn("state CONNECTED", out)
        self.assertIsNone(self.get("mnt/us/extensions/clock/wifi_off"))

    def test_gives_up_waiting(self):
        self.put("state", "NA\n"); self.assertIn("state NA after 45s", self.sh(NOSLEEP + "wifi_reconnect"))

    def test_never_turned_off_without_a_marker(self):    # or an interruption could leave it off for good
        shutil.rmtree(self.src); self.sh(NOSLEEP + "wifi_reconnect"); self.assertIsNone(self.get("lipc"))

    def test_interrupted_reconnect_is_finished(self):
        self.put("wifi", "0\n"); self.put("mnt/us/extensions/clock/wifi_off", "")
        self.sh(NOSLEEP + 'update_weather() { touch "$STOP"; }; weather_loop')
        self.assertEqual(self.get("wifi"), "1\n"); self.assertIsNone(self.get("mnt/us/extensions/clock/wifi_off"))

    def test_failed_switch_on_is_retried(self):
        self.stub("lipc-set-prop", '[ "$3" = 1 ] && [ ! -f "$BOX/ok" ] && exit 1; echo "$3" > "$BOX/wifi"')
        self.sh(NOSLEEP + 'wifi_reconnect; touch "$BOX/ok"; wifi_reconnect'); self.assertEqual(self.get("wifi"), "1\n")

    def loop(self, fails):
        return self.sh(NOSLEEP + f'rm -f "$STOP"; n=0; wifi_reconnect() {{ echo RECONNECT; }}\n'
                       f'update_weather() {{ n=$((n+1)); [ $n -gt {fails} ] && touch "$STOP"; [ $n -gt {fails} ]; }}\nweather_loop').splitlines()

    def test_retry_schedule(self):
        self.assertEqual(self.loop(0), ["sleep 900"])
        self.assertEqual(self.loop(2), ["sleep 60"] * 2 + ["sleep 900"])
        self.assertEqual(self.loop(15), ["sleep 60"] * 2 + ["RECONNECT", "sleep 10"] + ["sleep 300"] * 11 + ["RECONNECT", "sleep 10", "sleep 900"])


class Sync(ClockTest):
    """The real server and the real client code, over localhost."""
    KEY = "testkey123"

    def setUp(self):
        super().setUp()
        spec = importlib.util.spec_from_file_location("sync_server", ROOT + "/tools/sync-server.py")
        self.srv = importlib.util.module_from_spec(spec); spec.loader.exec_module(self.srv)
        os.makedirs(self.p("repo/clock/bin")); os.makedirs(self.p("repo/device"))
        self.put("repo/clock/bin/clock.sh", "echo new version\n"); self.put("repo/clock/config.sh", "EXAMPLE=1\n")
        self.put("repo/clock/clock.log", "skip me"); self.put("repo/device/config.sh", f'SYNC_KEY="{self.KEY}"\nMINE=1\n')
        self.srv.CLOCK, self.srv.DEVICE, self.srv.CONFIG = self.p("repo/clock"), self.p("repo/device"), self.p("repo/device/config.sh")
        self.srv.log = lambda m: None
        self.srv.publish()
        self.http = ThreadingHTTPServer(("127.0.0.1", 0), self.srv.Handler); self.port = self.http.server_port
        threading.Thread(target=self.http.serve_forever, daemon=True).start()
        self.addCleanup(self.http.server_close); self.addCleanup(self.http.shutdown)
        os.remove(self.p("bin/curl"))                                    # the real curl
        self.put("mnt/us/extensions/clock/clock.log", "log line\n"); self.put("mnt/us/extensions/clock/watchdog.log", "wd line\n")

    def sync(self, key=KEY, n=1):
        return self.sh("sync_once\n" * n, config=f"SYNC_HOST=127.0.0.1:{self.port}; SYNC_KEY={key}")

    def test_update_is_installed_once(self):
        out = self.sync(n=2)
        self.assertEqual(out.count("sync: applied"), 1)
        self.assertEqual(self.get("mnt/us/extensions/clock/bin/clock.sh"), "echo new version\n")
        self.assertIn("MINE=1", self.get("mnt/us/extensions/clock/config.sh"))      # the personal config, not the example
        self.assertEqual(self.get("mnt/us/extensions/clock/clock.log"), "log line\n")
        self.assertIsNotNone(self.get("tmp/tableclock.restart")); self.assertIn("127.0.0.1", self.get("repo/device/last-seen"))

    def test_log_is_sent_back(self):
        self.sync(); self.assertEqual(self.get("repo/device/clock.log"), "log line\n== watchdog.log\nwd line\n")

    def test_wrong_key_is_refused_both_ways(self):
        self.assertIn("failed its check", self.sync("wrong"))
        self.assertIsNone(self.get("mnt/us/extensions/clock/bin/clock.sh")); self.assertIsNone(self.get("repo/device/clock.log"))

    def test_broken_clock_is_not_installed(self):
        self.put("repo/clock/bin/clock.sh", "if then (\n"); self.srv.publish()
        self.assertIn("has errors, not applied", self.sync()); self.assertIsNone(self.get("mnt/us/extensions/clock/bin/clock.sh"))

    def test_no_script_or_setting_may_be_broken(self):
        for f in ("repo/clock/bin/start.sh", "repo/clock/bin/watchdog.sh", "repo/device/config.sh"):
            old = self.get(f); self.put(f, (old or "") + "if then (\n"); self.srv.publish(); self.assertIn("has errors, not applied", self.sync(), f)
            if old is None: os.remove(self.p(f))
            else: self.put(f, old)
        self.srv.publish(); self.assertIn("sync: applied", self.sync())

    def test_server_off(self):
        self.http.shutdown(); self.http.server_close(); self.assertEqual(self.sync(), "")

    def test_nothing_else_is_served(self):
        for path in ("/", "/config.sh", "/../device/config.sh"):
            with self.assertRaises(urllib.error.HTTPError) as e: urllib.request.urlopen(f"http://127.0.0.1:{self.port}{path}", timeout=5)
            self.assertEqual(e.exception.code, 404); e.exception.close()

    def test_version_and_once_script(self):
        data, v = self.srv.bundle(); self.assertEqual(v, hashlib.sha256(data + self.KEY.encode()).hexdigest())
        self.srv.publish(); self.assertEqual(self.srv.bundle()[1], v)              # same files, same version
        self.put("repo/device/once.sh", "echo hi\n"); self.assertEqual(self.srv.bundle()[1], v)    # not until published
        self.srv.publish(); self.assertNotEqual(self.srv.bundle()[1], v)
        self.assertIn("once.sh", [a for a, _ in self.srv.files()])
        os.makedirs(self.p("repo/device/logos")); self.put("repo/device/logos/eng.1.png", "")
        os.makedirs(self.p("repo/device/logos/teams")); self.put("repo/device/logos/teams/11.png", "")
        self.assertLessEqual({"fonts/logos/eng.1.png", "fonts/logos/teams/11.png"}, {a for a, _ in self.srv.files()})


    HOSTFILE = "mnt/us/extensions/clock/sync_host"

    def loop(self, host, checks=3, script=""):      # sync_loop, stopped after `checks` waits
        wait = f'n=0; sleep() {{ n=$((n+1)); [ $n -ge {checks} ] && touch "$STOP"; }}; rm -f "$STOP"\n'
        return self.sh(wait + script + "sync_loop", config=f"SYNC_HOST={host}; SYNC_KEY={self.KEY}", timeout=60)

    def test_finds_a_computer_that_moved(self):
        old = f"127.0.0.250:{self.port}"            # nothing answers there
        self.stub("curl", 'case "$*" in *127.0.0.1:*) exec /usr/bin/curl "$@";; esac; exit 7')
        out = self.loop(old)
        self.assertIn(f"found the computer at 127.0.0.1:{self.port}", out); self.assertIn("sync: applied", out)
        self.assertEqual(self.get(self.HOSTFILE), f"{old} 127.0.0.1:{self.port}\n")
        self.assertIn(f"checking 127.0.0.1:{self.port}", self.loop(old, 1))          # remembered
        self.assertIn("checking 127.0.0.9:1 ", self.loop("127.0.0.9:1", 1))          # an edited SYNC_HOST wins

    def test_search_covers_the_network_and_gives_up(self):
        self.stub("curl", 'for u; do :; done; echo "$u" >> "$BOX/urls"; exit 7')
        self.assertEqual(self.sh("find_host || echo no", config="SYNC_HOST=10.9.9.9:8765"), "no")
        self.assertEqual(sorted(self.get("urls").split()), sorted(f"http://127.0.0.{i}:8765/v" for i in range(1, 255)))
        self.assertIsNone(self.get(self.HOSTFILE))

    def test_no_search_without_a_network(self):
        self.stub("ifconfig", "exit 1"); self.assertEqual(self.sh("find_host || echo no", config="SYNC_HOST=10.9.9.9:8765"), "no")
        self.assertIsNone(self.get("urls"))

    def test_search_schedule(self):
        out = self.loop("10.9.9.9:8765", 24, 'sync_once() { echo check; return 1; }; find_host() { echo search; return 1; }\n')
        steps = out.split("\n", 1)[1].replace("check\nsearch", "search").splitlines()
        self.assertEqual([i + 1 for i, x in enumerate(steps) if x == "search"], [3, 13, 23])

    def test_background_job(self):
        a = self.srv.agent(8765); self.assertIn("--serve", a["ProgramArguments"]); self.assertTrue(a["RunAtLoad"] and a["KeepAlive"])


class WatchOver(ClockTest):
    """What the clock notices and repairs by itself."""
    LOOPS = 'weather_loop() { echo run >> "$BOX/runs"; exec /bin/sleep 20 > /dev/null 2>&1; }; news_loop() { exec /bin/sleep 20 > /dev/null 2>&1; }; MINS=1\n'
    END = '\nfor p in $PIDS; do kill $p; done 2>/dev/null'

    def test_a_dead_loop_is_started_again(self):
        out = self.sh(self.LOOPS + 'start_helper weather; start_helper news; a=$P_weather; n=$P_news; /bin/sleep 0.3; kill -9 $a; wait $a 2>/dev/null; watch_over && echo fine\n'
                      '[ $a != $P_weather ] && [ $n = $P_news ] && kill -0 $P_weather && echo new; [ "$(cat "$BOX/tmp/tableclock.pids")" = "$P_weather $P_news" ] && echo noted; /bin/sleep 0.2' + self.END)
        self.assertIn("weather has died; starting it again", out); self.assertEqual(out.splitlines()[-3:], ["fine", "new", "noted"]); self.assertEqual(self.get("runs"), "run\nrun\n")

    def test_a_loop_that_hangs_is_started_again(self):
        for age, want in ((1700, False), (1900, True)):
            out = self.sh(self.LOOPS + f'start_helper weather; a=$P_weather; echo $(($(date +%s) - {age})) > "$BEAT-weather"; watch_over; kill -0 $a 2>/dev/null && echo old' + self.END)
            self.assertEqual("weather hangs; starting it again" in out, want); self.assertEqual("old" in out, not want)

    def test_too_many_failures_restart_the_clock(self):
        out = self.sh(self.LOOPS + 'start_helper news; for i in 1 2 3 4 5 6; do kill -9 $P_news; wait $P_news 2>/dev/null; watch_over || echo restart $i; done' + self.END)
        self.assertEqual(out.count("starting it again"), 5); self.assertIn("restart 6", out); self.assertNotIn("restart 5", out)
        self.assertIn("drawing fails", self.sh('MINS=1; FBINK=false; refresh; refresh; watch_over && echo fine; refresh; watch_over || echo restart'))
        self.assertEqual(self.sh('MINS=1; FBINK=false; refresh; refresh; FBINK=true; refresh; FBINK=false; refresh; watch_over && echo fine'), "fine")

    def test_every_loop_shows_it_is_alive(self):
        stop = 'update_weather() { touch "$STOP"; }; update_matches() { touch "$STOP"; }; update_tables() { :; }; update_news() { touch "$STOP"; }; sync_once() { touch "$STOP"; }; check_time() { :; }\n'
        for x in ("weather", "matches", "news", "sync"):
            self.sh(NOSLEEP + stop + f'rm -f "$STOP"; {x}_loop'); self.assertEqual(self.get(f"tmp/tableclock.beat-{x}"), self.env()["FAKE_NOW"] + "\n", x)

    def test_the_kindle_screen_and_rotation(self):
        self.put("sys/class/graphics/fb0/rotate", "3\n"); self.stub("status", 'cat "$BOX/gui"'); self.stub("stop", 'echo "$1" >> "$BOX/stopped"; echo "lab126_gui stop/waiting" > "$BOX/gui"')
        self.put("gui", "lab126_gui start/running\n"); run = NOSLEEP + 'MINS=1; ROT=2; FBROT=2; watch_over; echo "redraw $REDRAW"; REDRAW=; watch_over; echo "then $REDRAW"'
        out = self.sh(run); self.assertEqual(self.get("stopped"), "lab126_gui\n"); self.assertEqual(self.get("sys/class/graphics/fb0/rotate"), "2\n")
        self.assertIn("the Kindle UI is running", out); self.assertIn("the screen was turned", out); self.assertIn("redraw 1", out); self.assertEqual(out.splitlines()[-1], "then")

    def test_the_watchdog_is_watched(self):
        self.put("tmp/tableclock-watchdog.sh", 'touch "$BOX/wd"\n'); self.stub("setsid", 'exec "$@"'); self.put("tmp/tableclock-watchdog.pid", str(os.getpid()))
        self.assertEqual(self.sh("MINS=1; watch_over"), ""); self.assertIsNone(self.get("wd"))
        self.put("tmp/tableclock-watchdog.pid", "999999"); self.assertIn("the watchdog has died", self.sh("MINS=1; watch_over; /bin/sleep 0.5")); self.assertIsNotNone(self.get("wd"))

    def time(self, a, b, now="2026-12-31 06:30"):      # two servers, so many seconds ahead
        for n, s in (("a", a), ("b", b)): self.put(n, "" if s is None else time.strftime("HTTP/1.1 404 Not Found\r\nDate: %a, %d %b %Y %H:%M:%S GMT\r\n\r\n", time.gmtime(int(self.env(now)["FAKE_NOW"]) + s)))
        self.stub("curl", 'case "$*" in *open-meteo*) cat "$BOX/a";; *) cat "$BOX/b";; esac')
        return self.sh('date() { if [ "$1" = -s ]; then echo "$2" > "$BOX/set"; else command date "$@"; fi; }; check_time; check_time', now)

    def test_wrong_time_is_corrected(self):
        for a, b, want in ((8, 8, 8), (9, 8, 9), (-3700, -3699, -3700), (3, 3, 3), (-3, -3, -3), (2, 2, None), (0, 0, None), (8, 90, None), (8, 1, None), (None, 8, None), (8, None, None)):
            for now in ("2026-12-31 06:30", "2028-02-29 23:59"):
                if os.path.exists(self.p("set")): os.remove(self.p("set"))
                out = self.time(a, b, now); self.assertEqual(self.get("set"), None if want is None else f"@{int(self.env(now)['FAKE_NOW']) + want}\n", (a, b))
                self.assertEqual(out.count("corrected"), want is not None)
        self.assertEqual(self.sh('date() { echo 1000; }; TIMEAT=900; curl() { echo asked; }; check_time'), "")       # once an hour

    def test_health_line(self):
        self.assertRegex(self.sh("MINS=60; watch_over"), r"health: battery")


class Charging(ClockTest):
    W, B, FLAG = "sys/devices/system/wario_charger/wario_charger0", "sys/class/power_supply/x-battery", "mnt/us/extensions/clock/charge_limited"

    def kindle(self, cap, mode, connected=1):
        for d in (self.W, self.B): os.makedirs(self.p(d), exist_ok=True)
        for f, v in (("mode", mode), ("connected", connected), ("allow_charging", "")): self.put(f"{self.W}/{f}", f"{v}\n")
        self.put(self.B + "/capacity", f"{cap}\n"); self.put(self.B + "/status", "Full\n")

    def limit(self, cap, mode, limit="80", connected=1):      # -> the mode afterwards: writing 1 to allow_charging gives 5
        self.kindle(cap, mode, connected); self.out = self.sh("limit_charge", config=f"CHARGE_LIMIT={limit}")
        return 5 if self.get(self.W + "/allow_charging") == "1\n" else int(self.get(self.W + "/mode"))

    def test_the_battery_stays_between_75_and_80(self):
        for cap, mode, want in ((100, 5, 0), (99, 0, 0), (82, 5, 0), (81, 0, 0), (81, 4, 4), (81, 5, 4), (80, 0, 4), (80, 4, 4), (80, 5, 4),
                                (79, 5, 5), (79, 4, 4), (79, 0, 4), (76, 4, 4), (76, 5, 5), (75, 4, 5), (75, 0, 5), (30, 4, 5), (5, 0, 5), ("", 0, 5), ("x", 4, 5)):
            self.assertEqual(self.limit(cap, mode), want, (cap, mode))
        self.assertEqual(self.limit(70, 5, "70"), 4); self.assertEqual(self.limit(65, 4, "70"), 5)

    def test_a_whole_round(self):
        mode, cap, seen = 5, 99, []
        for _ in range(60):
            mode = self.limit(cap, mode); seen.append((cap, mode)); cap += {5: 1, 0: -1, 4: 0 if len(seen) < 25 else -1}[mode]
        self.assertEqual(seen[19], (80, 4)); self.assertTrue(all(75 <= c <= 80 for c, _ in seen[19:])); self.assertIn((75, 5), seen); self.assertEqual(seen[-1][1] in (4, 5), True)

    def test_off_or_without_a_cable_nothing_is_changed(self):
        for limit in ("off", "", "100", "20", "abc"): self.assertEqual(self.limit(99, 5, limit), 5); self.assertIsNone(self.get(self.FLAG)); self.assertEqual(self.get(self.W + "/allow_charging"), "\n")
        self.assertEqual(self.limit(99, 5, connected=0), 5); self.assertIsNone(self.get(self.FLAG))
        shutil.rmtree(self.p(self.W)); self.assertEqual(self.sh("limit_charge && echo fine", config="CHARGE_LIMIT=80"), "fine"); self.assertEqual(self.err, "")      # another Kindle

    def test_turning_the_limit_off_charges_again(self):
        self.assertEqual(self.limit(99, 5), 0); self.assertIsNotNone(self.get(self.FLAG)); self.assertEqual(self.limit(90, 0, "off"), 5); self.assertIsNone(self.get(self.FLAG))

    def test_the_log_has_one_line_for_each_change(self):
        self.kindle(99, 5); out = self.sh('limit_charge; limit_charge; echo 80 > "%s/capacity"; limit_charge; limit_charge' % self.p(self.B), config="CHARGE_LIMIT=80")
        self.assertEqual(len(out.splitlines()), 2); self.assertIn("battery at 99%, running from the battery down to 80% (mode 5, now 0)", out); self.assertIn("battery at 80%, running from the cable, the battery rests (mode 0, now 4)", out)

    def test_once_a_minute_and_back_to_normal_on_exit(self):
        self.kindle(99, 5); self.sh("MINS=1; watch_over", config="CHARGE_LIMIT=80"); self.assertEqual(self.get(self.W + "/mode"), "0\n")
        for n in ("start", "stop"): self.stub(n, "exit 0")
        full = self.moved(os.path.join(CLOCK, "bin/clock.sh")); end = full[full.index("\ncleanup() {"):]; end = end[:end.index("\n}\n") + 3]
        self.sh(end + "cleanup", config="CHARGE_LIMIT=80"); self.assertEqual(self.get(self.W + "/allow_charging"), "1\n"); self.assertIsNone(self.get(self.FLAG))


class StartAndWatchdog(ClockTest):
    def script(self, name, body=None):
        dst = "mnt/us/extensions/clock/bin/" + name
        self.put(dst, body if body is not None else self.moved(f"{CLOCK}/bin/{name}")); return self.p(dst)

    def wait(self, cond, t=8):
        end = time.time() + t
        while time.time() < end:
            if cond(): return True
            time.sleep(0.03)
        return False

    def test_start(self):
        self.script("clock.sh", 'echo started; touch "$BOX/ran"\n'); self.script("watchdog.sh", 'touch "$BOX/wd"\n')
        for d in ("fonts", "holidays"): os.makedirs(os.path.join(self.src, d), exist_ok=True)
        self.put("mnt/us/extensions/clock/config.sh", "A=1\n"); self.put("tmp/tableclock.exited", "")
        subprocess.run([SHELL, self.script("start.sh")], env=self.env(), check=True, timeout=10)
        self.assertTrue(self.wait(lambda: self.get("ran") is not None and self.get("wd") is not None and self.get("mnt/us/extensions/clock/clock.log")))
        self.assertIsNone(self.get("tmp/tableclock.exited")); self.assertEqual(self.get("tmp/tableclock/config.sh"), "A=1\n")
        self.assertTrue(self.get("tmp/tableclock.pid").strip().isdigit())

    def watchdog(self, until, start='echo x >> "$BOX/restarts"\n'):
        self.script("start.sh", start); self.stub("start", 'echo "$1" >> "$BOX/ui"')
        p = subprocess.Popen([SHELL, self.script("watchdog.sh")], env=dict(self.env(), WD_EVERY="0.1", WD_WELL="3", SRC=self.src), stdout=subprocess.PIPE)
        try: self.assertTrue(self.wait(lambda: until(p)))
        finally: p.kill(); self.out = p.communicate()[0].decode()

    def sleeper(self):
        s = subprocess.Popen(["/bin/sleep", "60"]); self.addCleanup(s.wait); self.addCleanup(s.kill)
        self.put("tmp/tableclock.pid", str(s.pid)); return s

    def test_stops_after_a_normal_exit(self):
        self.put("tmp/tableclock.exited", ""); self.watchdog(lambda p: p.poll() == 0); self.assertIsNone(self.get("restarts"))

    def test_restarts_a_crashed_clock_then_gives_up(self):
        self.watchdog(lambda p: p.poll() == 0)
        self.assertEqual(self.get("restarts").count("x"), 5); self.assertEqual(self.get("ui"), "lab126_gui\n"); self.assertIn("not running; restarting", self.out)

    def test_giving_up_turns_wifi_back_on(self):
        self.put("wifi", "0\n"); self.put("mnt/us/extensions/clock/wifi_off", "")
        self.watchdog(lambda p: p.poll() == 0); self.assertEqual(self.get("wifi"), "1\n")

    def limited(self, cap):       # the clock had limited charging
        w, b = "sys/devices/system/wario_charger/wario_charger0", "sys/class/power_supply/x-battery"
        for d in (w, b): os.makedirs(self.p(d))
        self.put(b + "/capacity", f"{cap}\n"); self.put("mnt/us/extensions/clock/charge_limited", "")
        return lambda: (self.get(w + "/allow_charging"), self.get("mnt/us/extensions/clock/charge_limited"))

    def test_giving_up_charges_normally(self):
        state = self.limited(90); self.watchdog(lambda p: p.poll() == 0); self.assertEqual(state(), ("1\n", None))

    def test_a_battery_below_half_is_charged(self):
        for cap, want in ((49, ("1\n", None)), (50, (None, ""))):
            with self.subTest(cap):
                self.sleeper(); self.put("tmp/tableclock.alive", self.env()["FAKE_NOW"])
                shutil.rmtree(self.p("sys/devices"), True); shutil.rmtree(self.p("sys/class/power_supply"), True)
                state = self.limited(cap); self.watchdog(lambda p, end=time.time() + 1: time.time() > end); self.assertEqual(state(), want); self.assertEqual(self.out.count("below 50%"), int(cap < 50))

    def test_going_back_to_an_older_version_charges_normally(self):
        good = "mnt/us/extensions/clock/good"; self.version("tmp/tableclock", "222\n", ""); self.version(good, "111\n", 'cat "$BOX/sys/devices/system/wario_charger/wario_charger0/allow_charging" >> "$BOX/then"\n')
        state = self.limited(90); self.watchdog(lambda p: p.poll() == 0); self.assertTrue(self.get("then").startswith("1\n")); self.assertEqual(state(), ("1\n", None))

    def test_restarts_a_frozen_clock(self):
        s = self.sleeper(); self.put("tmp/tableclock.alive", str(int(self.env()["FAKE_NOW"]) - 300))
        self.watchdog(lambda p: self.get("restarts")); self.assertIn("frozen (no heartbeat for 300s)", self.out); self.assertIsNotNone(s.poll() or s.wait(5))

    def test_leaves_a_healthy_clock_alone(self):
        s = self.sleeper(); self.put("tmp/tableclock.alive", self.env()["FAKE_NOW"])
        self.watchdog(lambda p, end=time.time() + 1: time.time() > end); self.assertIsNone(self.get("restarts")); self.assertIsNone(s.poll())

    def version(self, where, v, body):
        os.makedirs(self.p(where + "/bin"), exist_ok=True); self.put(where + "/version", v); self.put(where + "/bin/start.sh", body)

    def test_keeps_a_copy_of_a_version_that_works(self):
        self.sleeper(); self.put("tmp/tableclock.alive", self.env()["FAKE_NOW"]); good = "mnt/us/extensions/clock/good"
        self.version("tmp/tableclock", "111\n", "x\n"); self.put("tmp/tableclock/config.sh", "A=1\n")
        self.watchdog(lambda p: self.get(good + "/version") and not time.sleep(0.3)); self.assertIn("version 111 works", self.out)
        self.assertEqual((self.get(good + "/bin/start.sh"), self.get(good + "/config.sh")), ("x\n", "A=1\n"))

    def test_goes_back_to_the_last_version_that_worked(self):
        good = "mnt/us/extensions/clock/good"; fixed = f'echo ok >> "$BOX/good-runs"; cp "{self.src}/good/version" "{self.dir}/version"\n'
        self.version("tmp/tableclock", "222\n", ""); self.version(good, "111\n", fixed); self.put(good + "/config.sh", "GOOD=1\n")
        self.put("mnt/us/extensions/clock/clock.log", "syntax error near line 7\n")
        self.watchdog(lambda p: p.poll() == 0)                                    # which fails too: then the Kindle UI
        self.assertEqual((self.get("restarts").count("x"), self.get("good-runs").count("ok"), self.get("ui")), (2, 3, "lab126_gui\n"))
        self.assertEqual(self.out.count("version 222 keeps failing; going back to 111"), 1); self.assertEqual(self.get("mnt/us/extensions/clock/config.sh"), "GOOD=1\n")
        self.assertIn("    | syntax error near line 7", self.out)                  # why it crashed

    def test_version_is_that_of_the_scripts(self):
        self.script("clock.sh", "exit\n"); self.script("watchdog.sh", "exit\n"); start = self.script("start.sh"); seen = []
        for d in ("fonts", "holidays"): os.makedirs(os.path.join(self.src, d), exist_ok=True)
        for cfg in ("A=1\n", "A=1\n", "A=2\n"):
            self.put("mnt/us/extensions/clock/config.sh", cfg); subprocess.run([SHELL, start], env=self.env(), check=True, timeout=10); seen.append(self.get("tmp/tableclock/version"))
        self.assertTrue(seen[0].strip().isdigit()); self.assertEqual(seen[0], seen[1]); self.assertNotEqual(seen[1], seen[2])

    def test_autostart_switch(self):
        self.script("tableclock.conf", "job\n"); job = "etc/upstart/tableclock.conf"
        subprocess.run([SHELL, self.script("autostart_on.sh")], env=self.env(), check=True); self.assertEqual(self.get(job), "job\n")
        subprocess.run([SHELL, self.script("autostart_off.sh")], env=self.env(), check=True); self.assertIsNone(self.get(job))


if __name__ == "__main__":
    unittest.main()
