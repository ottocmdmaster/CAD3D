"""Kouřový test: spustí Vertex 3D (offscreen), přes soukromý socket/rouru postaví scénu a zkontroluje výsledky.
Použití: python tests/smoke.py [cesta/k/Vertex3D.exe]   (bez argumentu spustí `python -m cad3d` ze zdrojů)"""
import os, subprocess, sys, tempfile, time
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from cad3d import api

home = Path.home(); (home / ".cad3d").mkdir(exist_ok=True); (home / ".cad3d" / "lang.txt").write_text("en")
cmd = [sys.argv[1]] if len(sys.argv) > 1 else [sys.executable, "-m", "cad3d"]
env = dict(os.environ, QT_QPA_PLATFORM="offscreen")
proc = subprocess.Popen(cmd, env=env, cwd=str(Path(__file__).resolve().parent.parent), stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
def fail(msg):
    proc.kill(); out = proc.stdout.read().decode("utf8", "ignore") if proc.stdout else ""; print("FAIL:", msg); print(out[-3000:]); sys.exit(1)
for _ in range(120):
    try: api.call({"op": "list"}, timeout=5); break
    except Exception:
        if proc.poll() is not None: fail("aplikace skončila předčasně")
        time.sleep(0.5)
else: fail("API se nespustilo")
post = api.call; tmp = Path(tempfile.mkdtemp())
r = post({"ops": [
    {"op": "add", "kind": "box", "size": [80, 60, 10], "color": "#8B5A2B"},
    {"op": "add", "kind": "cylinder", "position": [0, 0, -1], "size": [20, 20, 12], "hole": True},
    {"op": "add", "kind": "text", "text": "OK", "position": [0, 0, 10], "size": [0, 12, 4], "color": "#EF4444"},
    {"op": "add", "kind": "sphere", "position": [30, 0, 10], "size": [14, 14, 14], "color": "#3B82F6"}]})
ids = [x.get("id") for x in r["results"]]
if not all(ids): fail(f"add: {r}")
if len(post({"op": "list"})["shapes"]) != 4: fail("list")
g = post({"op": "group", "ids": ids[:3], "name": "g"})
if "id" not in g: fail(f"group: {g}")
if "id" not in post({"op": "boolean", "type": "union", "ids": [g["id"], ids[3]]}): fail("boolean")
post({"op": "undo"}); post({"op": "undo"})
if len(post({"op": "list"})["shapes"]) != 4: fail("undo")
png = tmp / "shot.png"; post({"op": "camera", "preset": "iso"}); post({"op": "screenshot", "path": str(png)})
if not png.exists() or png.read_bytes()[:4] != b"\x89PNG" or png.stat().st_size < 10000: fail("screenshot")
stl = tmp / "m.stl"; e = post({"op": "export", "format": "stl", "path": str(stl)})
if not stl.exists() or stl.stat().st_size < 1000: fail(f"export: {e}")
proj = tmp / "p.cad3D"; post({"op": "save", "path": str(proj)}); post({"op": "clear"})
if "error" in post({"op": "load", "path": str(proj)}) or len(post({"op": "list"})["shapes"]) != 4: fail("save/load")
if "error" in post({"op": "import", "path": str(stl)}): fail("import")
if os.name != "nt":   # soukromí: socket jen pro uživatele, žádný TCP port
    mode = api.SOCK_PATH.stat().st_mode & 0o777
    if mode & 0o077: fail(f"socket má široká oprávnění: {oct(mode)}")
proc.kill(); print("SMOKE OK:", "4 tvary, screenshot", png.stat().st_size, "B, STL", stl.stat().st_size, "B, socket 0600")
