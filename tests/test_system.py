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
        p = subprocess.Popen([SHELL, self.script("watchdog.sh")], env=dict(self.env(), WD_EVERY="0.1", SRC=self.src), stdout=subprocess.PIPE)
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

    def test_restarts_a_frozen_clock(self):
        s = self.sleeper(); self.put("tmp/tableclock.alive", str(int(self.env()["FAKE_NOW"]) - 300))
        self.watchdog(lambda p: self.get("restarts")); self.assertIn("frozen (no heartbeat for 300s)", self.out); self.assertIsNotNone(s.poll() or s.wait(5))

    def test_leaves_a_healthy_clock_alone(self):
        s = self.sleeper(); self.put("tmp/tableclock.alive", self.env()["FAKE_NOW"])
        self.watchdog(lambda p, end=time.time() + 1: time.time() > end); self.assertIsNone(self.get("restarts")); self.assertIsNone(s.poll())

    def test_autostart_switch(self):
        self.script("tableclock.conf", "job\n"); job = "etc/upstart/tableclock.conf"
        subprocess.run([SHELL, self.script("autostart_on.sh")], env=self.env(), check=True); self.assertEqual(self.get(job), "job\n")
        subprocess.run([SHELL, self.script("autostart_off.sh")], env=self.env(), check=True); self.assertIsNone(self.get(job))


if __name__ == "__main__":
    unittest.main()
