"""HTTP API na 127.0.0.1:7733+ (POST /cmd, GET /scene, GET /screenshot?path=…) + CLI klient (`cad3d --cli`)."""
import json, sys, threading, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from PySide6.QtCore import QObject, Signal, Qt
from .core import DATA_DIR

PORT_FILE = Path.home() / ".cad3d_port"

class Bridge(QObject):
    call = Signal(object)
    def __init__(self):
        super().__init__(); self.call.connect(self._run, Qt.QueuedConnection)
    def _run(self, job): 
        try: job["result"] = job["fn"]()
        except Exception as e: job["result"] = {"error": str(e)}
        job["event"].set()
    def invoke(self, fn, timeout=120):
        job = {"fn": fn, "event": threading.Event(), "result": None}; self.call.emit(job); job["event"].wait(timeout); return job["result"]

def start_server(app) -> int:
    bridge = Bridge(); app._bridge = bridge
    from . import commands
    class H(BaseHTTPRequestHandler):
        def log_message(self, *a): pass
        def _send(self, code, ctype, body): self.send_response(code); self.send_header("Content-Type", ctype); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
        def do_GET(self):
            if self.path.startswith("/screenshot"):
                png = bridge.invoke(lambda: app.screenshot_png())
                if "path=" in self.path:
                    from urllib.parse import unquote; Path(unquote(self.path.split("path=", 1)[1])).write_bytes(png); return self._send(200, "application/json", b'{"ok":true}')
                return self._send(200, "image/png", png)
            r = bridge.invoke(lambda: commands.run(app, {"op": "list"})); self._send(200, "application/json", json.dumps(r).encode())
        def do_POST(self):
            n = int(self.headers.get("Content-Length", 0)); body = self.rfile.read(n)
            try: j = json.loads(body or b"{}")
            except Exception: j = {}
            r = bridge.invoke(lambda: commands.run(app, j)); self._send(200, "application/json", json.dumps(r, ensure_ascii=False).encode("utf8"))
    for port in range(7733, 7761):
        try: srv = ThreadingHTTPServer(("127.0.0.1", port), H); break
        except OSError: continue
    else: return 0
    threading.Thread(target=srv.serve_forever, daemon=True).start(); PORT_FILE.write_text(str(port)); return port

def cli(argv: list) -> int:
    """cad3d --cli '<json>' | list | shot [soubor.png] [preset]   (JSON lze dát i na stdin)"""
    try: port = int(PORT_FILE.read_text())
    except Exception: print('{"error":"CAD3D neběží"}'); return 1
    base = f"http://127.0.0.1:{port}"
    def post(obj): return urllib.request.urlopen(urllib.request.Request(base + "/cmd", json.dumps(obj).encode(), {"Content-Type": "application/json"}), timeout=300).read().decode()
    if argv and argv[0] == "list": print(post({"op": "list"})); return 0
    if argv and argv[0] == "shot":
        path = argv[1] if len(argv) > 1 else str(DATA_DIR / "ws" / "shot.png"); preset = argv[2] if len(argv) > 2 else "iso"
        post({"op": "camera", "preset": preset}); urllib.request.urlopen(f"{base}/screenshot?path={path}", timeout=60).read(); print(path); return 0
    raw = " ".join(argv) if argv else sys.stdin.read()
    try: obj = json.loads(raw)
    except Exception as e: print(json.dumps({"error": f"neplatný JSON: {e}"})); return 1
    print(post(obj)); return 0
