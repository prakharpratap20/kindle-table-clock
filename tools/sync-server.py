#!/usr/bin/env python3
"""Send clock updates to the Kindle over Wi-Fi, and receive its log.

The Kindle (with SYNC_HOST and SYNC_KEY set in its config.sh) asks this server for
the current version every minute. The version is sha256(bundle + SYNC_KEY), so the
Kindle can check a downloaded bundle came from whoever holds the key.

The bundle is the repo's clock/ folder plus your own config.sh, which lives outside
git in device/config.sh (it must set SYNC_HOST and SYNC_KEY), and any league logos in
device/logos/. Publishing packs it into
device/bundle.tar.gz, and only that file is served, so edits in progress never reach
the Kindle. The Kindle's log is saved to device/clock.log.

Usage (Python 3, standard library only):
  tools/sync-server.py              publish, then serve (unless a server is already running)
  tools/sync-server.py --serve      serve what was last published
  tools/sync-server.py --install    macOS: keep a server running in the background, from login
  tools/sync-server.py --uninstall  macOS: stop that and remove it
  --port N                          another port than 8765
"""
import errno, gzip, hashlib, hmac, io, os, plistlib, re, subprocess, sys, tarfile, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLOCK = os.path.join(ROOT, "clock")
DEVICE = os.path.join(ROOT, "device")
CONFIG = os.path.join(DEVICE, "config.sh")
LABEL = "kindle-table-clock.sync-server"
AGENT = os.path.expanduser(f"~/Library/LaunchAgents/{LABEL}.plist")
SKIP = {"sync_host", "wifi_off", "countdown", "weather", "drawn", "rotation", "sync_version", "once.sh", "once.done", "clock.log", "install.log", ".DS_Store"}


def files():
    """(path in bundle, path on disk) for everything the Kindle should have."""
    out = [("config.sh", CONFIG)]
    once = os.path.join(DEVICE, "once.sh")  # optional one-off script, run once by the Kindle
    if os.path.exists(once):
        out.append(("once.sh", once))
    logos = os.path.join(DEVICE, "logos")   # optional, from tools/make_league_logo.py and make_team_logos.py
    for d, dirs, names in os.walk(logos):
        dirs.sort()
        out += [("fonts/logos/" + os.path.relpath(os.path.join(d, n), logos), os.path.join(d, n))
                for n in sorted(names) if n.endswith(".png") and not n.startswith("._")]
    for d, dirs, names in os.walk(CLOCK):
        dirs[:] = sorted(x for x in dirs if x != "__pycache__")
        for n in sorted(names):
            if n in SKIP or n.startswith("._") or n.endswith(".log") or n == "config.sh" and d == CLOCK:
                continue
            p = os.path.join(d, n)
            out.append((os.path.relpath(p, CLOCK), p))
    return out


def key():
    m = re.search(r'^SYNC_KEY="?([A-Za-z0-9]+)"?', open(CONFIG).read(), re.M)
    if not m:
        sys.exit(f"{CONFIG} must set SYNC_KEY")
    return m.group(1)


def published():
    return os.path.join(DEVICE, "bundle.tar.gz")


def publish():
    """Pack the bundle for the Kindle. The same files always give the same bundle."""
    fl = files()
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.USTAR_FORMAT) as tar:
        for arc, p in fl:
            ti = tarfile.TarInfo(arc)
            ti.size = os.path.getsize(p)
            ti.mode = 0o755 if os.access(p, os.X_OK) else 0o644
            ti.mtime = 0
            with open(p, "rb") as f:
                tar.addfile(ti, f)
    gz = io.BytesIO()
    with gzip.GzipFile(fileobj=gz, mode="wb", mtime=0) as g:
        g.write(raw.getvalue())
    tmp = published() + ".tmp"
    with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "wb") as f:   # it holds SYNC_KEY
        f.write(gz.getvalue())
    os.replace(tmp, published())
    log(f"published {bundle()[1][:8]}: {len(fl)} files, {len(gz.getvalue()) // 1024} KB")


def bundle():
    """(bundle bytes, version) of what was last published."""
    with open(published(), "rb") as f:
        data = f.read()
    return data, hashlib.sha256(data + key().encode()).hexdigest()


def log(msg):
    print(time.strftime("%H:%M:%S"), msg, flush=True)


class Handler(BaseHTTPRequestHandler):
    def send(self, body, ctype="text/plain"):
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = urlparse(self.path).path
        data, version = bundle()
        if path == "/v":
            with open(os.path.join(DEVICE, "last-seen"), "w") as f:
                f.write(f"{time.strftime('%Y-%m-%d %H:%M:%S')} {self.client_address[0]}\n")
            self.send(version.encode() + b"\n")
        elif path == "/bundle.tar.gz":
            log(f"sending {version[:8]} to {self.client_address[0]}")
            self.send(data, "application/gzip")
        else:
            self.send_error(404)

    def do_POST(self):
        u = urlparse(self.path)
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        k = parse_qs(u.query).get("k", [""])[0]
        if u.path != "/log" or not hmac.compare_digest(k, hashlib.sha256(body + key().encode()).hexdigest()):
            return self.send_error(403)
        with open(os.path.join(DEVICE, "clock.log"), "wb") as f:
            f.write(body)
        self.send(b"ok\n")

    def log_message(self, *a):
        pass


class Server(ThreadingHTTPServer):
    allow_reuse_port = False    # a second server must fail to start, not share the port


def agent(port):
    """The launchd job that keeps a server running."""
    out = os.path.join(DEVICE, "server.log")
    return dict(Label=LABEL, RunAtLoad=True, KeepAlive=True, StandardOutPath=out, StandardErrorPath=out,
                ProgramArguments=[sys.executable, os.path.abspath(__file__), "--serve", "--port", str(port)])


def uninstall():
    subprocess.run(["launchctl", "bootout", f"gui/{os.getuid()}/{LABEL}"], stderr=subprocess.DEVNULL)
    if os.path.exists(AGENT):
        os.remove(AGENT)


def install(port):
    uninstall()
    os.makedirs(os.path.dirname(AGENT), exist_ok=True)
    with open(AGENT, "wb") as f:
        plistlib.dump(agent(port), f)
    for _ in range(10):     # launchd needs a moment to let go of a job that was just removed
        if subprocess.run(["launchctl", "bootstrap", f"gui/{os.getuid()}", AGENT], stderr=subprocess.DEVNULL).returncode == 0:
            return log("the server now runs in the background, and starts when you log in")
        time.sleep(0.5)
    sys.exit("launchctl could not start the server")


if __name__ == "__main__":
    port = int(sys.argv[sys.argv.index("--port") + 1]) if "--port" in sys.argv else 8765
    if "--uninstall" in sys.argv:
        uninstall()
        log("the background server is removed")
        sys.exit()
    if not os.path.exists(CONFIG):
        sys.exit(f"Put your settings in {CONFIG} first (see README: Updating over Wi-Fi).")
    if "--serve" not in sys.argv and "--install" not in sys.argv or not os.path.exists(published()):
        publish()
    if "--install" in sys.argv:
        install(port)
        sys.exit()
    try:
        server = Server(("", port), Handler)
    except OSError as e:
        if e.errno != errno.EADDRINUSE or "--serve" in sys.argv:
            raise
        log(f"a server is already running on port {port}: it will send this to the Kindle")
        sys.exit()
    log(f"serving updates on port {port}")
    server.serve_forever()
