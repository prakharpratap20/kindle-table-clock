#!/usr/bin/env python3
"""Send clock updates to the Kindle over Wi-Fi, and receive its log.

The Kindle (with SYNC_HOST and SYNC_KEY set in its config.sh) asks this server for
the current version every minute. The version is sha256(bundle + SYNC_KEY), so the
Kindle can check a downloaded bundle came from whoever holds the key.

The bundle is the repo's clock/ folder plus your own config.sh, which lives outside
git in device/config.sh (it must set SYNC_HOST and SYNC_KEY). It is packed once, when
the server starts, so edits in progress never reach the Kindle: restart the server
to publish. The Kindle's log is saved to device/clock.log.

Usage: tools/sync-server.py [--port 8765]          (Python 3, standard library only)
"""
import gzip, hashlib, hmac, io, os, re, sys, tarfile, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLOCK = os.path.join(ROOT, "clock")
DEVICE = os.path.join(ROOT, "device")
CONFIG = os.path.join(DEVICE, "config.sh")
SKIP = {"weather", "drawn", "rotation", "sync_version", "once.sh", "once.done", "clock.log", "install.log", ".DS_Store"}


def files():
    """(path in bundle, path on disk) for everything the Kindle should have."""
    out = [("config.sh", CONFIG)]
    once = os.path.join(DEVICE, "once.sh")  # optional one-off script, run once by the Kindle
    if os.path.exists(once):
        out.append(("once.sh", once))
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


_cache = {}


def bundle():
    """(bundle bytes, version), packed once per server run. Deterministic."""
    if not _cache:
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
        data = gz.getvalue()
        _cache.update(data=data, version=hashlib.sha256(data + key().encode()).hexdigest())
        log(f"bundle {_cache['version'][:8]}: {len(fl)} files, {len(data) // 1024} KB")
    return _cache["data"], _cache["version"]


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


if __name__ == "__main__":
    port = int(sys.argv[sys.argv.index("--port") + 1]) if "--port" in sys.argv else 8765
    if not os.path.exists(CONFIG):
        sys.exit(f"Put your settings in {CONFIG} first (see README: Updating over Wi-Fi).")
    bundle()
    log(f"serving updates on port {port}")
    ThreadingHTTPServer(("", port), Handler).serve_forever()
