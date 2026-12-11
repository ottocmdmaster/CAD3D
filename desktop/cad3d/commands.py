"""API příkazy (stejný protokol jako macOS verze): JSON {op:…} → JSON."""
import copy, os
from pathlib import Path
import numpy as np
from . import core
from .core import new_shape, vec, KINDS

def _vec(a):
    try:
        if isinstance(a, (list, tuple)) and len(a) == 3: return vec(*[float(x) for x in a])
    except Exception: pass
    return None

def describe(s):
    p, z, r = s["position"], s["size"], s["rotation"]
    return {"id": s["id"], "name": s["name"], "kind": s["kind"], "position": [p["x"], p["y"], p["z"]], "size": [z["x"], z["y"], z["z"]],
            "rotation": [r["x"], r["y"], r["z"]], "color": s["color"], "hole": bool(s.get("isHole")), "merged": bool(s.get("mesh"))}

def apply_fields(j, s):
    if "name" in j: s["name"] = str(j["name"])
    for k, jk in (("position", "position"), ("size", "size"), ("rotation", "rotation")):
        v = _vec(j.get(jk))
        if v: s[k] = v
    if "color" in j: core.set_color(s, str(j["color"]))
    if "hole" in j: s["isHole"] = bool(j["hole"])
    if "sides" in j: s["sides"] = int(j["sides"])
    if "text" in j: s["text"] = str(j["text"])

def run(app, j: dict) -> dict:
    """app: MainWindow-like objekt (doc, viewport, chat, port, set_preset, ask, save_project, load_project, screenshot)"""
    d = app.doc
    if "ops" in j: return {"results": [run(app, o) for o in j["ops"]]}
    op = j.get("op", "")
    try:
        if op == "add":
            k = j.get("kind")
            if k not in KINDS: return {"error": f"kind: {KINDS}"}
            s = new_shape(k, j.get("name") or k); apply_fields(j, s); d.add(s); return {"ok": True, "id": s["id"]}
        if op == "update":
            s = d.get(j.get("id"))
            if not s: return {"error": "neznámé id"}
            d.update(s["id"], lambda x: apply_fields(j, x)); return {"ok": True}
        if op == "delete":
            ids = j.get("ids") or ([j["id"]] if j.get("id") else None)
            if not ids: return {"error": "id/ids"}
            d.remove(set(ids)); return {"ok": True}
        if op == "clear": d.clear(); return {"ok": True}
        if op == "undo": d.do_undo(); return {"ok": True}
        if op == "redo": d.do_redo(); return {"ok": True}
        if op == "select": d.selection = set(j.get("ids") or []); d._changed(); return {"ok": True}
        if op == "duplicate":
            s = d.get(j.get("id"))
            if not s: return {"error": "id"}
            c = copy.deepcopy(s); c["id"] = core.new_id(); apply_fields(j, c); d.add(c); return {"ok": True, "id": c["id"]}
        if op == "boolean":
            ids = j.get("ids") or []
            if j.get("type") not in ("union", "subtract", "intersect") or len(ids) < 2: return {"error": "type=union|subtract|intersect, ids>=2 (první minus ostatní)"}
            r = d.merge(j["type"], ids, j.get("name"))
            return {"error": "neznámé id"} if r is None else {"ok": True, "id": r[0], "triangles": r[1]}
        if op == "group":
            gid = d.group(set(j.get("ids") or []), j.get("name"))
            if not gid: return {"error": "ids: aspoň 2 platná id"}
            if j.get("color"): d.update(gid, lambda x: core.set_color(x, str(j["color"])))
            return {"ok": True, "id": gid}
        if op == "ungroup":
            if not d.ungroup(j.get("id")): return {"error": "id skupiny"}
            return {"ok": True, "ids": sorted(d.selection)}
        if op == "camera": app.set_preset(j.get("preset", "iso")); return {"ok": True}
        if op == "list": return {"shapes": [describe(s) for s in d.shapes], "selection": sorted(d.selection)}
        if op == "export":
            fmt = j.get("format", "stl"); items = core.evaluate(d.shapes, False)
            path = Path(os.path.expanduser(j.get("path") or f"~/model.{fmt}"))
            if fmt == "obj": path.write_text(core.obj_text(items))
            else: path.write_bytes(core.stl_bytes(items))
            return {"ok": True, "path": str(path)}
        if op == "import":
            p = Path(os.path.expanduser(j.get("path", "")))
            m = core.import_stl(p.read_bytes(), float(j.get("scale", 1)), _vec(j.get("position"))) if p.exists() else None
            if m is None: return {"error": "nelze načíst STL"}
            s = new_shape("box", j.get("name") or p.name); s["mesh"] = core.mesh_to_json(m)
            if j.get("color"): s["color"] = str(j["color"])
            d.add(s); return {"ok": True, "id": s["id"]}
        if op == "save": return {"ok": True, "path": app.save_project(os.path.expanduser(j.get("path") or "~/projekt.cad3D"))}
        if op == "load": return {"ok": True} if app.load_project(os.path.expanduser(j.get("path", ""))) else {"error": "nelze načíst"}
        if op == "screenshot":
            path = Path(os.path.expanduser(j.get("path") or "~/.cad3d/ws/shot.png")); path.parent.mkdir(parents=True, exist_ok=True); path.write_bytes(app.screenshot_png()); return {"ok": True, "path": str(path)}
        if op == "ask": app.ask(j.get("text", "")); return {"ok": True}
        return {"error": "neznámé op. Platné: add update delete clear undo redo select duplicate boolean group ungroup camera screenshot list export import save load"}
    except Exception as e:
        return {"error": f"{type(e).__name__}: {e}"}
