"""Jádro Vertex 3D: model scény, geometrie (manifold3d), formát projektu .cad3D (JSON kompatibilní s macOS verzí), příkazy API."""
from __future__ import annotations
import copy, json, math, os, struct, uuid, hashlib
from pathlib import Path
import numpy as np
import manifold3d as m3d

HOME = Path.home()
DATA_DIR = HOME / ".cad3d"
AUTOSAVE = DATA_DIR / "autosave.cad3D"
LIB_DIR = HOME / "Documents" / "cad3D"
KINDS = ["box", "sphere", "cylinder", "cone", "torus", "pyramid", "wedge", "text"]

def new_id() -> str: return uuid.uuid4().hex[:6]
def vec(x=0.0, y=0.0, z=0.0): return {"x": float(x), "y": float(y), "z": float(z)}
def v3(d) -> np.ndarray: return np.array([d["x"], d["y"], d["z"]], dtype=float)

def new_shape(kind, name=None, **kw) -> dict:
    s = {"id": new_id(), "name": name or kind, "kind": kind, "position": vec(), "size": vec(20, 20, 20), "rotation": vec(),
         "color": "#3B82F6", "isHole": False}
    for k, v in kw.items():
        s[k] = v
    return s

# ---------------------------------------------------------------- síť
Mesh = tuple  # (V (n,3) float64, F (m,3) int64)
EMPTY = (np.zeros((0, 3)), np.zeros((0, 3), dtype=np.int64))

def mesh_to_json(m: Mesh) -> dict:
    V, F = m
    return {"vertices": [vec(*p) for p in V], "indices": [int(i) for i in F.reshape(-1)]}
def mesh_from_json(d: dict) -> Mesh:
    V = np.array([[p["x"], p["y"], p["z"]] for p in d.get("vertices", [])], dtype=float).reshape(-1, 3)
    F = np.array(d.get("indices", []), dtype=np.int64).reshape(-1, 3)
    return V, F

def to_manifold(m: Mesh):
    V, F = m
    mm = m3d.Mesh(vert_properties=np.ascontiguousarray(V, dtype=np.float32), tri_verts=np.ascontiguousarray(F, dtype=np.uint32))
    try: mm.merge()
    except Exception: pass
    return m3d.Manifold(mm)
def from_manifold(M) -> Mesh:
    mm = M.to_mesh()
    return np.asarray(mm.vert_properties, dtype=float)[:, :3].copy(), np.asarray(mm.tri_verts, dtype=np.int64).copy()

def bbox(m: Mesh):
    V = m[0]
    if len(V) == 0: return np.zeros(3), np.zeros(3)
    return V.min(axis=0), V.max(axis=0)
def overlap(a: Mesh, b: Mesh) -> bool:
    if len(a[0]) == 0 or len(b[0]) == 0: return False
    (al, ah), (bl, bh) = bbox(a), bbox(b)
    return bool(np.all(al <= bh) and np.all(ah >= bl))

def boolean(op: str, a: Mesh, b: Mesh) -> Mesh:
    A, B = to_manifold(a), to_manifold(b)
    R = {"union": lambda: A + B, "subtract": lambda: A - B, "intersect": lambda: A ^ B}[op]()
    return from_manifold(R)

def concat(a: Mesh, b: Mesh) -> Mesh:
    return np.vstack([a[0], b[0]]), np.vstack([a[1], b[1] + len(a[0])]) if len(a[0]) else b[1]

# ---------------------------------------------------------------- primitiva (lokální prostor: x,y ∈ [-.5,.5], z ∈ [0,1])
_prim_cache: dict = {}
def _prim(kind: str, sides: int) -> Mesh:
    key = (kind, sides)
    if key in _prim_cache: return _prim_cache[key]
    n = max(3, sides)
    if kind == "box":
        M = m3d.Manifold.cube([1, 1, 1], False).translate([-0.5, -0.5, 0])
    elif kind == "cylinder":
        M = m3d.Manifold.cylinder(1.0, 0.5, 0.5, n)
    elif kind == "cone":
        M = m3d.Manifold.cylinder(1.0, 0.5, 0.0, n)
    elif kind == "sphere":
        M = m3d.Manifold.sphere(0.5, n).translate([0, 0, 0.5])
    elif kind == "torus":
        M = m3d.CrossSection.circle(0.12, max(8, n // 3)).translate([0.38, 0]).revolve(n).translate([0, 0, 0.5])
    elif kind == "pyramid":
        M = m3d.Manifold.cylinder(1.0, 0.5 * math.sqrt(2), 0.0, 4).rotate([0, 0, 45])
    elif kind == "wedge":   # profil v rovině (y,z): (-.5,0) (.5,0) (.5,1), vytažený podél x
        P = m3d.CrossSection([[(-0.5, 0.0), (0.5, 0.0), (0.5, 1.0)]]).extrude(1.0)
        V, F = from_manifold(P)
        V = np.stack([V[:, 2] - 0.5, V[:, 0], V[:, 1]], axis=1)   # (px,py,pz) -> (pz-.5, px, py)
        _prim_cache[key] = (V, F); return V, F
    else:
        raise ValueError(kind)
    _prim_cache[key] = from_manifold(M)
    return _prim_cache[key]

def rot_matrix(rot: dict) -> np.ndarray:
    rx, ry, rz = (math.radians(rot[k]) for k in "xyz")
    cx, sx, cy, sy, cz, sz = math.cos(rx), math.sin(rx), math.cos(ry), math.sin(ry), math.cos(rz), math.sin(rz)
    Rx = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]]); Ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]); Rz = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return Rz @ Ry @ Rx

def text_local(text: str, size: dict) -> Mesh:
    """3D text přes Qt (QPainterPath → manifold extruze). Výška písmen = size.y, tloušťka = size.z, šířka podle textu; střed základny v počátku."""
    from PySide6.QtGui import QFont, QPainterPath
    path = QPainterPath(); f = QFont(); f.setPixelSize(100); f.setBold(True)
    path.addText(0, 0, f, text or "Text")
    polys = [[(p.x(), -p.y()) for p in poly] for poly in path.toSubpathPolygons() if len(poly) >= 3]
    if not polys: return EMPTY
    cs = m3d.CrossSection.even_odd(polys)
    V, F = from_manifold(cs.extrude(1.0))
    lo, hi = V.min(axis=0), V.max(axis=0)
    k = size["y"] / max(1e-6, hi[1] - lo[1])
    V = (V - np.array([(lo[0] + hi[0]) / 2, lo[1], 0])) * np.array([k, k, size["z"]])
    V[:, 1] -= size["y"] / 2   # střed v y; world_mesh přičte základ
    return V, F

def world_mesh(s: dict) -> Mesh:
    if s.get("mesh"): return mesh_from_json(s["mesh"])
    size = v3(s["size"]); pos = v3(s["position"]); R = rot_matrix(s["rotation"])
    c = np.array([0, 0, size[2] / 2])
    if s["kind"] == "text":
        V, F = text_local(s.get("text") or "Text", s["size"])
        V = (V - c) @ R.T + c + pos
        return V, F
    V, F = _prim(s["kind"], int(s.get("sides") or 40))
    V = ((V * size - c) @ R.T) + c + pos
    return V, F

_mesh_cache: dict = {}
def _key(s: dict) -> str: return hashlib.md5(json.dumps(s, sort_keys=True).encode()).hexdigest()
def cached_mesh(s: dict) -> Mesh:
    k = _key(s)
    if k not in _mesh_cache:
        if len(_mesh_cache) > 500: _mesh_cache.clear()
        _mesh_cache[k] = world_mesh(s)
    return _mesh_cache[k]

def translate_shape(s: dict, d: np.ndarray) -> dict:
    s = copy.deepcopy(s)
    if s.get("mesh"):
        for p in s["mesh"]["vertices"]: p["x"] += d[0]; p["y"] += d[1]; p["z"] += d[2]
    for k, i in zip("xyz", range(3)): s["position"][k] += float(d[i])
    if s.get("children"): s["children"] = [translate_shape(c, d) for c in s["children"]]
    return s

def set_color(s: dict, c: str):
    s["color"] = c
    for ch in s.get("children") or []:
        if not ch.get("isHole"): set_color(ch, c)

def group_mesh(children: list) -> Mesh:
    acc = None
    for c in children:
        if c.get("isHole"): continue
        m = cached_mesh(c)
        if len(m[1]) == 0: continue
        acc = m if acc is None else (boolean("union", acc, m) if overlap(acc, m) else concat(acc, m))
    if acc is None: return EMPTY
    for h in children:
        if h.get("isHole"):
            m = cached_mesh(h)
            if overlap(acc, m): acc = boolean("subtract", acc, m)
    return acc

_parts_cache: dict = {}
def group_parts(g: dict) -> list:
    """Barevné díly skupiny: každé těleso má svou barvu, pozdější těleso překrývá dřívější, díry se odečtou."""
    k = _key(g)
    if k in _parts_cache: return _parts_cache[k]
    ch = g.get("children") or []; solids = [c for c in ch if not c.get("isHole")]; holes = [cached_mesh(c) for c in ch if c.get("isHole")]
    ms = [cached_mesh(c) for c in solids]; out = []
    for i, sh in enumerate(solids):
        m = ms[i]
        for h in holes:
            if overlap(m, h): m = boolean("subtract", m, h)
        for j in range(i + 1, len(ms)):
            if overlap(m, ms[j]): m = boolean("subtract", m, ms[j])
        if len(m[1]): out.append((sh["color"], m))
    if not out: out = [(g["color"], cached_mesh(g))]
    if len(_parts_cache) > 200: _parts_cache.clear()
    _parts_cache[k] = out; return out

def evaluate(shapes: list, show_holes: bool = True) -> list:
    """→ [{id,color,mesh,hole}] : tělesa (skupiny po barvách) minus díry; díry samostatně (poloprůhledně)."""
    holes = [(cached_mesh(s), s) for s in shapes if s.get("isHole")]
    out = []
    for s in shapes:
        if s.get("isHole"): continue
        pieces = group_parts(s) if s.get("children") else [(s["color"], cached_mesh(s))]
        for col, pm in pieces:
            m = pm
            for h, _ in holes:
                if overlap(m, h): m = boolean("subtract", m, h)
            if len(m[1]): out.append({"id": s["id"], "color": col, "mesh": m, "hole": False})
    if show_holes:
        for h, s in holes: out.append({"id": s["id"], "color": "#999999", "mesh": h, "hole": True})
    return out

# ---------------------------------------------------------------- STL / OBJ
def _tri_normals(V, F):
    n = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]); l = np.linalg.norm(n, axis=1, keepdims=True); l[l == 0] = 1; return n / l
def stl_bytes(items: list) -> bytes:
    tris = [(it["mesh"]) for it in items if not it["hole"] and len(it["mesh"][1])]
    n = sum(len(m[1]) for m in tris); out = bytearray(80) + struct.pack("<I", n)
    for V, F in tris:
        N = _tri_normals(V, F)
        for i, f in enumerate(F):
            out += struct.pack("<12fH", *N[i], *V[f[0]], *V[f[1]], *V[f[2]], 0)
    return bytes(out)
def obj_text(items: list) -> str:
    s = []; off = 1
    for it in items:
        if it["hole"]: continue
        V, F = it["mesh"]; s.append(f"o {it['id']}")
        s += [f"v {x} {y} {z}" for x, y, z in V]; s += [f"f {a+off} {b+off} {c+off}" for a, b, c in F]; off += len(V)
    return "\n".join(s) + "\n"
def import_stl(data: bytes, scale=1.0, at=None) -> Mesh | None:
    tris = None
    if len(data) > 84 and 84 + struct.unpack_from("<I", data, 80)[0] * 50 == len(data):
        n = struct.unpack_from("<I", data, 80)[0]
        a = np.frombuffer(data, dtype=np.dtype([("n", "<f4", 3), ("v", "<f4", (3, 3)), ("a", "<u2")]), count=n, offset=84)
        tris = a["v"].astype(float).reshape(-1, 3)
    else:
        vs = [list(map(float, l.split()[1:4])) for l in data.decode("utf8", "ignore").splitlines() if l.strip().startswith("vertex")]
        if vs: tris = np.array(vs, dtype=float)
    if tris is None or len(tris) < 3: return None
    tris = tris * scale
    # svaření vrcholů
    q = np.round(tris, 5); uniq, inv = np.unique(q, axis=0, return_inverse=True)
    V = uniq; F = inv.reshape(-1, 3).astype(np.int64)
    at = at or vec()
    lo, hi = V.min(axis=0), V.max(axis=0)
    V = V + np.array([at["x"] - (lo[0] + hi[0]) / 2, at["y"] - (lo[1] + hi[1]) / 2, at["z"] - lo[2]])
    return V, F

# ---------------------------------------------------------------- dokument
class Document:
    def __init__(self):
        self.shapes: list = []; self.selection: set = set(); self.undo: list = []; self.redo: list = []
        self.show_holes = True; self.snap = 1.0; self.listeners = []
    def _changed(self):
        for f in self.listeners: f()
    def checkpoint(self):
        self.undo.append(copy.deepcopy(self.shapes)); self.redo.clear()
        if len(self.undo) > 100: self.undo.pop(0)
    def do_undo(self):
        if self.undo: self.redo.append(copy.deepcopy(self.shapes)); self.shapes = self.undo.pop(); self._prune(); self._changed()
    def do_redo(self):
        if self.redo: self.undo.append(copy.deepcopy(self.shapes)); self.shapes = self.redo.pop(); self._changed()
    def _prune(self): ids = {s["id"] for s in self.shapes}; self.selection &= ids
    def get(self, i): return next((s for s in self.shapes if s["id"] == i), None)
    def add(self, s):
        self.checkpoint(); self.shapes.append(s); self.selection = {s["id"]}; self._changed(); return s
    def update(self, i, f):
        s = self.get(i)
        if s is None: return
        self.checkpoint(); f(s); self._changed()
    def remove(self, ids):
        self.checkpoint(); self.shapes = [s for s in self.shapes if s["id"] not in ids]; self.selection -= set(ids); self._changed()
    def clear(self): self.checkpoint(); self.shapes = []; self.selection = set(); self._changed()
    def move(self, i, d):
        for k, s in enumerate(self.shapes):
            if s["id"] == i: self.shapes[k] = translate_shape(s, np.asarray(d, dtype=float))
        self._changed()
    def duplicate(self, ids):
        self.checkpoint(); new = set()
        for s in [x for x in self.shapes if x["id"] in ids]:
            c = translate_shape(s, np.array([10, 10, 0.0])); c["id"] = new_id(); self.shapes.append(c); new.add(c["id"])
        self.selection = new; self._changed()
    def group(self, ids, name=None):
        ss = [s for s in self.shapes if s["id"] in ids]
        if len(ss) < 2: return None
        g = new_shape("box", name or "skupina"); g["mesh"] = mesh_to_json(group_mesh(ss)); g["children"] = copy.deepcopy(ss)
        g["color"] = next((s["color"] for s in ss if not s.get("isHole")), ss[0]["color"])
        self.checkpoint(); self.shapes = [s for s in self.shapes if s["id"] not in ids]; self.shapes.append(g); self.selection = {g["id"]}; self._changed(); return g["id"]
    def ungroup(self, i):
        g = self.get(i)
        if not g or not g.get("children"): return False
        self.checkpoint(); self.shapes = [s for s in self.shapes if s["id"] != i] + g["children"]; self.selection = {c["id"] for c in g["children"]}; self._changed(); return True
    def merge(self, op, ids, name=None):
        ss = [self.get(i) for i in ids]
        if len(ss) < 2 or any(s is None for s in ss): return None
        m = cached_mesh(ss[0])
        for s in ss[1:]: m = boolean(op, m, cached_mesh(s))
        r = copy.deepcopy(ss[0]); r["id"] = new_id(); r["mesh"] = mesh_to_json(m); r["name"] = name or op; r["isHole"] = False; r.pop("children", None)
        self.checkpoint(); self.shapes = [s for s in self.shapes if s["id"] not in ids]; self.shapes.append(r); self.selection = {r["id"]}; self._changed(); return r["id"], len(m[1])

    # ---- projekt
    def snapshot(self, chat=None, session=None) -> dict:
        return {"format": "cad3d", "version": 1, "saved": __import__("datetime").datetime.utcnow().strftime("%Y-%m-%dT%H:%M:%SZ"),
                "shapes": self.shapes, "selection": sorted(self.selection), "undo": self.undo, "redo": self.redo,
                "showHoles": self.show_holes, "snap": self.snap, "chat": chat or [], **({"claudeSession": session} if session else {})}
    def apply(self, f: dict):
        self.shapes = f.get("shapes", []); self.selection = set(f.get("selection", [])); self.undo = f.get("undo", []); self.redo = f.get("redo", [])
        self.show_holes = f.get("showHoles", True); self.snap = f.get("snap", 1.0); self._changed()

def read_project(path) -> dict | None:
    try: d = json.loads(Path(path).read_text(encoding="utf8"))
    except Exception: return None
    if isinstance(d, list): return {"shapes": d}          # starý formát: jen pole tvarů
    return d if isinstance(d, dict) and "shapes" in d else None
def write_project(path, snap: dict):
    p = Path(path).expanduser(); p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_suffix(p.suffix + ".tmp"); tmp.write_text(json.dumps(snap, ensure_ascii=False), encoding="utf8"); os.replace(tmp, p)
