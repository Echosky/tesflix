#!/usr/bin/env python3
"""Try Tesflix without a car: serves webapp/ with the demo library from make_demo.py.

Usage: python demo/make_demo.py en && python demo/serve.py en     then open http://localhost:8080/
Every video plays demo/site-<lang>/sample.mp4; Request shows the demo server catalogue.
"""
import http.server, json, os, sys, time, urllib.parse

LANG = (sys.argv[1] if len(sys.argv) > 1 else "en").lower()
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8080
HERE = os.path.dirname(os.path.abspath(__file__))
WEB = os.path.join(HERE, "..", "webapp")
SITE = os.path.join(HERE, f"site-{LANG}")
TYPES = {".html": "text/html; charset=utf-8", ".js": "application/javascript; charset=utf-8", ".json": "application/json; charset=utf-8",
         ".jpg": "image/jpeg", ".png": "image/png", ".mp4": "video/mp4", ".vtt": "text/vtt; charset=utf-8", ".css": "text/css"}


class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send(self, body, ctype="application/json; charset=utf-8", code=200, extra=None):
        if isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype); self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def file(self, path):
        if not os.path.isfile(path):
            return self.send('{"error":"not found"}', code=404)
        size = os.path.getsize(path); ctype = TYPES.get(os.path.splitext(path)[1], "application/octet-stream")
        rng = self.headers.get("Range")
        with open(path, "rb") as f:
            if rng and rng.startswith("bytes="):   # video seeking
                a, _, b = rng[6:].partition("-")
                a = int(a or 0); b = min(int(b) if b else size - 1, a + 4_000_000, size - 1)
                f.seek(a)
                return self.send(f.read(b - a + 1), ctype, 206, {"Content-Range": f"bytes {a}-{b}/{size}", "Accept-Ranges": "bytes"})
            self.send(f.read(), ctype, 200, {"Accept-Ranges": "bytes"})

    def do_GET(self):
        u = urllib.parse.urlparse(self.path); p = urllib.parse.unquote(u.path); q = urllib.parse.parse_qs(u.query)
        if p == "/":
            return self.send("", code=302, extra={"Location": "/home.html"})
        if p in ("/library.json", "/meta.json"):
            return self.file(os.path.join(SITE, p[1:]))
        if p == "/site.js":
            return self.send('window.SITE = { plexUrl: "https://app.plex.tv/", readeckUrl: "https://readeck.org/", copilotUrl: "https://example.com/" };', TYPES[".js"])
        if p.startswith("/media/"):
            rel = p[len("/media/"):]
            return self.file(os.path.join(SITE, "sample.mp4") if rel.endswith(".mp4") else os.path.join(SITE, "media", *rel.split("/")))
        if p == "/api/req":
            if q.get("a") == ["catalog"]:
                return self.file(os.path.join(SITE, "catalog.json"))
            return self.send(json.dumps({"ok": True, "now": int(time.time()), "miner": "on", "transcoding": False,
                                         "next_regular": 0, "items": [], "outbox": [], "rejected": [], "phone": False}))
        if p == "/api/updates":
            return self.send('{"allowed":false,"domains":0}')
        return self.file(os.path.join(WEB, *p.lstrip("/").split("/")))

    do_HEAD = do_GET

    def do_POST(self):
        self.send('{"ok":false,"msg":"demo"}')


print(f"Tesflix demo ({LANG}) on http://localhost:{PORT}/")
http.server.ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
