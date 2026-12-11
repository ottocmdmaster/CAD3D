"""Viewport: software renderer (QPainter + numpy) – bez OpenGL, funguje všude. Orbit/pan/zoom, výběr, tahání tvarů."""
import math
import numpy as np
from PySide6.QtCore import Qt, QPointF, Signal
from PySide6.QtGui import QPainter, QColor, QPolygonF, QImage, QPen, QBrush
from PySide6.QtWidgets import QWidget
from .core import v3, bbox, cached_mesh

FOV = math.radians(35)
LIGHT = np.array([0.45, 0.35, 0.82]); LIGHT /= np.linalg.norm(LIGHT)

class Camera:
    def __init__(self): self.yaw = math.radians(45); self.pitch = math.radians(33); self.dist = 250.0; self.target = np.array([0.0, 0.0, 15.0])
    def pos(self): return self.target + self.dist * np.array([math.cos(self.pitch) * math.cos(self.yaw), math.cos(self.pitch) * math.sin(self.yaw), math.sin(self.pitch)])
    def basis(self):
        f = self.target - self.pos(); f /= np.linalg.norm(f); r = np.cross(f, [0, 0, 1.0]); r /= np.linalg.norm(r); u = np.cross(r, f); return r, u, f
    def preset(self, name, lo, hi):
        c = (lo + hi) / 2; r = max(30.0, float(np.linalg.norm(hi - lo)) / 2)
        yaw, pitch = {"front": (-90, 14), "back": (90, 14), "left": (180, 14), "right": (0, 14), "top": (-90, 89.9)}.get(name, (45, 33))
        self.yaw, self.pitch, self.target, self.dist = math.radians(yaw), math.radians(pitch), c, r * 2.8

def subdivide(T: np.ndarray, L: float) -> np.ndarray:
    """rozdělí trojúhelníky s hranou delší než L (kvůli správnému řazení v painter's algoritmu)"""
    for _ in range(7):
        e = np.stack([np.linalg.norm(T[:, 1] - T[:, 0], axis=1), np.linalg.norm(T[:, 2] - T[:, 1], axis=1), np.linalg.norm(T[:, 0] - T[:, 2], axis=1)], axis=1)
        big = e.max(axis=1) > L
        if not big.any(): break
        B = T[big]; k = e[big].argmax(axis=1); out = np.empty_like(B)
        for i in range(3):
            m = k == i; idx = [(i + j) % 3 for j in range(3)]; out[m] = B[m][:, idx]
        a, b, c = out[:, 0], out[:, 1], out[:, 2]; mid = (a + b) / 2
        T = np.concatenate([T[~big], np.stack([a, mid, c], axis=1), np.stack([mid, b, c], axis=1)])
    return T

def project(cam: Camera, P: np.ndarray, w: int, h: int):
    r, u, f = cam.basis(); d = P - cam.pos(); x, y, z = d @ r, d @ u, d @ f
    fp = (h / 2) / math.tan(FOV / 2); z_safe = np.where(z > 1e-3, z, 1e-3)
    return np.stack([w / 2 + x / z_safe * fp, h / 2 - y / z_safe * fp], axis=-1), z

def _hex(c: str) -> np.ndarray:
    c = c.lstrip("#");  c = "".join(ch * 2 for ch in c) if len(c) == 3 else c
    try: return np.array([int(c[i:i + 2], 16) for i in (0, 2, 4)], dtype=float)
    except Exception: return np.array([128.0, 128, 128])

def render(p: QPainter, cam: Camera, items: list, selection: set, w: int, h: int, bg=QColor(237, 237, 237)):
    p.fillRect(0, 0, w, h, bg); p.setRenderHint(QPainter.Antialiasing, True)
    # mřížka
    def line(a, b, pen):
        P = np.array([a, b], dtype=float); S, z = project(cam, P, w, h)
        if z[0] < 1 and z[1] < 1: return
        if z[0] < 1 or z[1] < 1:   # ořez o blízkou rovinu
            t = (1 - z[0]) / (z[1] - z[0]); Q = P[0] + (P[1] - P[0]) * t; P = np.array([Q, P[1]] if z[0] < 1 else [P[0], Q]); S, z = project(cam, P, w, h)
        p.setPen(pen); p.drawLine(QPointF(*S[0]), QPointF(*S[1]))
    thin, thick = QPen(QColor(205, 205, 205), 1), QPen(QColor(170, 170, 170), 1)
    for k in range(-200, 201, 10):
        line((k, -200, 0), (k, 200, 0), thin); line((-200, k, 0), (200, k, 0), thin)
    for k in range(-1000, 1001, 50):
        line((k, -1000, 0), (k, 1000, 0), thick); line((-1000, k, 0), (1000, k, 0), thick)
    # trojúhelníky
    polys = []
    for it in items:
        V, F = it["mesh"]
        if len(F) == 0: continue
        T3 = it.get("T3"); T3 = V[F] if T3 is None else T3
        S, z = project(cam, T3.reshape(-1, 3), w, h); S = S.reshape(-1, 3, 2); z = z.reshape(-1, 3)
        So, zo = project(cam, V, w, h); So = So[F]; zok = np.all(zo[F] > 1.0, axis=1)
        ok = np.all(z > 1.0, axis=1)
        n = np.cross(T3[:, 1] - T3[:, 0], T3[:, 2] - T3[:, 0]); l = np.linalg.norm(n, axis=1); l[l == 0] = 1; n = n / l[:, None]
        shade = 0.38 + 0.62 * np.abs(n @ LIGHT)
        base = _hex(it["color"]); sel = it["id"] in selection and not it["hole"]
        col = np.clip(base[None, :] * shade[:, None] + (38 if sel else 0), 0, 255).astype(int)
        depth = z.mean(axis=1); idx = np.nonzero(ok)[0]
        polys.append((depth[idx], idx, S, col, it["hole"], sel, len(F), So, zok))
    allq = [(d, ii, pi) for pi, (depth, idx, *_r) in enumerate(polys) for ii, d in zip(idx, depth)]
    allq.sort(key=lambda t: -t[0])
    p.setPen(Qt.NoPen)
    for d, ii, pi in allq:
        _, _, S, col, hole, sel, nf, _a, _b = polys[pi]
        c = QColor(*col[ii]); 
        if hole: c = QColor(130, 130, 130, 110)
        pts = S[ii]; poly = QPolygonF([QPointF(*pts[0]), QPointF(*pts[1]), QPointF(*pts[2])])
        p.setBrush(QBrush(c)); p.setPen(QPen(c, 0.6)); p.drawPolygon(poly)
    # obrys vybraného (jen jednoduché tvary)
    for depth, idx, S, col, hole, sel, nf, So, zok in polys:
        if sel and nf < 2400:
            p.setPen(QPen(QColor(255, 140, 0), 1)); p.setBrush(Qt.NoBrush)
            for ii in np.nonzero(zok)[0]: pts = So[ii]; p.drawPolygon(QPolygonF([QPointF(*pts[0]), QPointF(*pts[1]), QPointF(*pts[2])]))

def pick(cam: Camera, items: list, x: float, y: float, w: int, h: int):
    best, best_z = None, 1e18
    for it in items:
        V, F = it["mesh"]
        if len(F) == 0: continue
        S, z = project(cam, V, w, h); A, B, C = S[F[:, 0]], S[F[:, 1]], S[F[:, 2]]
        d = (B[:, 1] - C[:, 1]) * (A[:, 0] - C[:, 0]) + (C[:, 0] - B[:, 0]) * (A[:, 1] - C[:, 1]); d[np.abs(d) < 1e-9] = 1e-9
        l1 = ((B[:, 1] - C[:, 1]) * (x - C[:, 0]) + (C[:, 0] - B[:, 0]) * (y - C[:, 1])) / d
        l2 = ((C[:, 1] - A[:, 1]) * (x - C[:, 0]) + (A[:, 0] - C[:, 0]) * (y - C[:, 1])) / d
        hit = (l1 >= 0) & (l2 >= 0) & (l1 + l2 <= 1) & (z[F].min(axis=1) > 1)
        if hit.any():
            zz = (l1 * z[F[:, 0]] + l2 * z[F[:, 1]] + (1 - l1 - l2) * z[F[:, 2]])[hit].min()
            if zz < best_z: best, best_z = it["id"], zz
    return best

def ray(cam: Camera, x: float, y: float, w: int, h: int):
    r, u, f = cam.basis(); fp = (h / 2) / math.tan(FOV / 2)
    d = f + r * ((x - w / 2) / fp) - u * ((y - h / 2) / fp); return cam.pos(), d / np.linalg.norm(d)

class Viewport(QWidget):
    picked = Signal(object, bool)          # id|None, shift
    def __init__(self, doc):
        super().__init__(); self.doc = doc; self.cam = Camera(); self.items = []; self.setMinimumSize(400, 300); self.setMouseTracking(False)
        self._press = None; self._mode = None; self._last = None; self._drag_id = None; self._gz = 0.0
        doc.listeners.append(self.refresh); self.refresh()
    def refresh(self):
        from .core import evaluate
        try:
            self.items = evaluate(self.doc.shapes, self.doc.show_holes); lo, hi = self.scene_bounds(); L = max(5.0, float(np.linalg.norm(hi - lo)) / 16)
            for it in self.items: V, F = it["mesh"]; it["T3"] = subdivide(V[F], L) if len(F) else None
        except Exception as e: print("evaluate:", e); self.items = []
        self.update()
    def scene_bounds(self):
        lo, hi = np.full(3, 1e18), np.full(3, -1e18)
        for s in self.doc.shapes:
            m = cached_mesh(s)
            if len(m[0]): a, b = bbox(m); lo, hi = np.minimum(lo, a), np.maximum(hi, b)
        return (np.array([-20.0, -20, 0]), np.array([20.0, 20, 20])) if lo[0] > hi[0] else (lo, hi)
    def set_preset(self, name): self.cam.preset(name, *self.scene_bounds()); self.update()
    def paintEvent(self, e): p = QPainter(self); render(p, self.cam, self.items, self.doc.selection, self.width(), self.height()); p.end()
    def snapshot(self, w=1000, h=700) -> QImage:
        img = QImage(w, h, QImage.Format_RGB32); p = QPainter(img); render(p, self.cam, self.items, self.doc.selection, w, h); p.end(); return img
    def _ground(self, x, y, z):
        o, d = ray(self.cam, x, y, self.width(), self.height())
        if abs(d[2]) < 1e-6: return None
        return o + d * ((z - o[2]) / d[2])
    def mousePressEvent(self, e):
        x, y = e.position().x(), e.position().y(); self._press = (x, y); self._last = (x, y); self._moved = False
        shift = bool(e.modifiers() & Qt.ShiftModifier)
        if e.button() in (Qt.RightButton, Qt.MiddleButton): self._mode = "pan"; return
        pid = pick(self.cam, self.items, x, y, self.width(), self.height())
        if pid and pid in self.doc.selection and not shift:
            s = self.doc.get(pid); self._mode = "drag"; self._drag_id = pid; self._gz = s["position"]["z"]; self.doc.checkpoint(); self._gp = self._ground(x, y, self._gz)
        else: self._mode = "orbit"
    def mouseMoveEvent(self, e):
        x, y = e.position().x(), e.position().y(); lx, ly = self._last; dx, dy = x - lx, y - ly
        if abs(x - self._press[0]) + abs(y - self._press[1]) > 4: self._moved = True
        if self._mode == "orbit": self.cam.yaw -= dx * 0.01; self.cam.pitch = max(-1.55, min(1.55, self.cam.pitch + dy * 0.01)); self.update()
        elif self._mode == "pan":
            r, u, _ = self.cam.basis(); k = self.cam.dist * 0.0016; self.cam.target = self.cam.target - r * dx * k + u * dy * k; self.update()
        elif self._mode == "drag":
            if e.modifiers() & Qt.AltModifier: self.doc.move(self._drag_id, [0, 0, -dy * 0.5])
            else:
                g = self._ground(x, y, self._gz)
                if g is not None and self._gp is not None:
                    sn = max(0.1, self.doc.snap); d = g - self._gp; d = np.array([round(d[0] / sn) * sn, round(d[1] / sn) * sn, 0.0])
                    if d[0] or d[1]: self.doc.move(self._drag_id, d); self._gp = self._gp + d
        self._last = (x, y)
    def mouseReleaseEvent(self, e):
        if self._mode in ("orbit", "pan") and not self._moved and e.button() == Qt.LeftButton:
            self.picked.emit(pick(self.cam, self.items, e.position().x(), e.position().y(), self.width(), self.height()), bool(e.modifiers() & Qt.ShiftModifier))
        elif self._mode == "drag" and not self._moved: self.doc.undo.pop() if self.doc.undo else None
        self._mode = None
    def wheelEvent(self, e):
        self.cam.dist = max(5.0, self.cam.dist * (0.9985 ** e.angleDelta().y())); self.update()
