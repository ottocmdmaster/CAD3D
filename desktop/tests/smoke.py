"""Kouřový test: spustí CAD3D (offscreen), přes HTTP API postaví scénu a zkontroluje výsledky.
Použití: python tests/smoke.py [cesta/k/CAD3D.exe]   (bez argumentu spustí `python -m cad3d` ze zdrojů)"""
import json, os, subprocess, sys, tempfile, time, urllib.request
from pathlib import Path

home = Path.home(); (home / ".cad3d").mkdir(exist_ok=True); (home / ".cad3d" / "lang.txt").write_text("en")
port_file = home / ".cad3d_port"; port_file.unlink(missing_ok=True)
cmd = [sys.argv[1]] if len(sys.argv) > 1 else [sys.executable, "-m", "cad3d"]
env = dict(os.environ, QT_QPA_PLATFORM="offscreen")
proc = subprocess.Popen(cmd, env=env, cwd=str(Path(__file__).resolve().parent.parent), stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
def fail(msg):
    proc.kill(); out = proc.stdout.read().decode("utf8", "ignore") if proc.stdout else ""; print("FAIL:", msg); print(out[-3000:]); sys.exit(1)
for _ in range(120):
    if port_file.exists() and port_file.read_text().strip(): break
    if proc.poll() is not None: fail("aplikace skončila předčasně")
    time.sleep(0.5)
else: fail("API se nespustilo")
base = f"http://127.0.0.1:{port_file.read_text().strip()}"
def post(o): return json.loads(urllib.request.urlopen(urllib.request.Request(base + "/cmd", json.dumps(o).encode()), timeout=120).read())
tmp = Path(tempfile.mkdtemp())
r = post({"ops": [
    {"op": "add", "kind": "box", "size": [80, 60, 10], "color": "#8B5A2B"},
    {"op": "add", "kind": "cylinder", "position": [0, 0, -1], "size": [20, 20, 12], "hole": True},
    {"op": "add", "kind": "text", "text": "OK", "position": [0, 0, 10], "size": [0, 12, 4], "color": "#EF4444"},
    {"op": "add", "kind": "sphere", "position": [30, 0, 10], "size": [14, 14, 14], "color": "#3B82F6"}]})
ids = [x.get("id") for x in r["results"]]
if not all(ids): fail(f"add: {r}")
lst = post({"op": "list"})["shapes"]
if len(lst) != 4: fail(f"list: {len(lst)} != 4")
g = post({"op": "group", "ids": ids[:3], "name": "g"})
if "id" not in g: fail(f"group: {g}")
if "id" not in post({"op": "boolean", "type": "union", "ids": [g["id"], ids[3]]}): fail("boolean")
post({"op": "undo"}); post({"op": "undo"})
if len(post({"op": "list"})["shapes"]) != 4: fail("undo")
png = tmp / "shot.png"; post({"op": "camera", "preset": "iso"}); urllib.request.urlopen(f"{base}/screenshot?path={png}", timeout=120).read()
if not png.exists() or png.read_bytes()[:4] != b"\x89PNG" or png.stat().st_size < 10000: fail("screenshot")
stl = tmp / "m.stl"; e = post({"op": "export", "format": "stl", "path": str(stl)})
if not stl.exists() or stl.stat().st_size < 1000: fail(f"export: {e}")
proj = tmp / "p.cad3D"; post({"op": "save", "path": str(proj)}); post({"op": "clear"})
if "error" in post({"op": "load", "path": str(proj)}) or len(post({"op": "list"})["shapes"]) != 4: fail("save/load")
if "error" in post({"op": "import", "path": str(stl)}): fail("import")
proc.kill(); print("SMOKE OK:", len(lst), "tvary, screenshot", png.stat().st_size, "B, STL", stl.stat().st_size, "B")
