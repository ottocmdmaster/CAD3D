"""Hlavní okno Vertex 3D (Qt): paleta, viewport, inspektor, panel Claude, knihovna STL, jazyky, autosave."""
import sys, json, os
from pathlib import Path
import numpy as np
from PySide6.QtCore import Qt, QTimer, QSize, QByteArray, QBuffer, QIODevice
from PySide6.QtGui import QAction, QActionGroup, QColor, QIcon, QPixmap, QPainter, QImage, QKeySequence
from PySide6.QtWidgets import (QApplication, QMainWindow, QWidget, QHBoxLayout, QVBoxLayout, QPushButton, QLabel, QLineEdit, QDoubleSpinBox, QCheckBox,
                               QScrollArea, QFileDialog, QColorDialog, QDialog, QListWidget, QListWidgetItem, QInputDialog, QTextBrowser, QMessageBox, QFrame, QGridLayout, QSplitter)
from . import core, i18n
from .i18n import T
from .core import Document, new_shape, vec, AUTOSAVE, LIB_DIR, KINDS
from .viewport import Viewport, Camera, render
from .chat import ChatModel
from . import commands, api

ICONS = {"box": "▣", "sphere": "●", "cylinder": "⬭", "cone": "▲", "torus": "◎", "pyramid": "◭", "wedge": "◣"}

class Library(QDialog):
    """Seznam STL ze ~/Documents/cad3D s náhledy; dvojklik/klik vloží do scény."""
    def __init__(self, win):
        super().__init__(win, Qt.Popup); self.win = win; self.setMinimumSize(380, 340)
        lay = QVBoxLayout(self); top = QHBoxLayout(); top.addWidget(QLabel("<b>" + T("Knihovna STL", "STL library") + "</b>")); top.addStretch()
        b = QPushButton("📂"); b.setToolTip(T("Otevřít složku ~/Documents/cad3D", "Open folder ~/Documents/cad3D")); b.clicked.connect(self.open_dir); top.addWidget(b); lay.addLayout(top)
        self.lst = QListWidget(); self.lst.setViewMode(QListWidget.IconMode); self.lst.setIconSize(QSize(96, 96)); self.lst.setResizeMode(QListWidget.Adjust); self.lst.setSpacing(6)
        self.lst.itemClicked.connect(self.choose); lay.addWidget(self.lst)
        self.empty = QLabel(T("Složka ~/Documents/cad3D neobsahuje žádné .stl", "Folder ~/Documents/cad3D contains no .stl files")); self.empty.setStyleSheet("color:gray"); lay.addWidget(self.empty)
    def open_dir(self):
        LIB_DIR.mkdir(parents=True, exist_ok=True)
        from PySide6.QtGui import QDesktopServices; from PySide6.QtCore import QUrl; QDesktopServices.openUrl(QUrl.fromLocalFile(str(LIB_DIR)))
    def thumb(self, path: Path) -> QIcon:
        m = core.import_stl(path.read_bytes())
        if m is None or len(m[1]) == 0: return QIcon()
        cam = Camera(); lo, hi = core.bbox(m); cam.preset("iso", lo, hi); img = QImage(192, 192, QImage.Format_RGB32); p = QPainter(img)
        render(p, cam, [{"id": "t", "color": "#5A8CE6", "mesh": m, "hole": False}], set(), 192, 192); p.end(); return QIcon(QPixmap.fromImage(img))
    def reload(self):
        LIB_DIR.mkdir(parents=True, exist_ok=True); self.lst.clear()
        for f in sorted(LIB_DIR.glob("*.[sS][tT][lL]")):
            try: ic = self.thumb(f)
            except Exception: ic = QIcon()
            it = QListWidgetItem(ic, f.stem); it.setData(Qt.UserRole, str(f)); it.setSizeHint(QSize(112, 130)); self.lst.addItem(it)
        self.empty.setVisible(self.lst.count() == 0)
    def choose(self, it):
        p = Path(it.data(Qt.UserRole)); m = core.import_stl(p.read_bytes())
        if m: s = new_shape("box", p.stem); s["mesh"] = core.mesh_to_json(m); self.win.doc.add(s); self.win.set_preset("iso")
        self.close()

class Inspector(QScrollArea):
    def __init__(self, win):
        super().__init__(); self.win = win; self.doc = win.doc; self.setWidgetResizable(True); self.setFixedWidth(250)
        w = QWidget(); self.lay = QVBoxLayout(w); self.setWidget(w); self._build(); self.doc.listeners.append(self.refresh); self.refresh()
    def _spin3(self, label, key):
        self.lay.addWidget(QLabel(label)); row = QHBoxLayout(); box = {}
        for ax in "xyz":
            s = QDoubleSpinBox(); s.setRange(-100000, 100000); s.setDecimals(2); s.setSingleStep(1); s.valueChanged.connect(lambda v, a=ax, k=key: self._set(k, a, v)); row.addWidget(s); box[ax] = s
        self.lay.addLayout(row); self.spins[key] = box
    def _build(self):
        self.lay.addWidget(QLabel("<b>" + T("Vlastnosti", "Properties") + "</b>")); self.spins = {}
        self.name = QLineEdit(); self.name.setPlaceholderText(T("Název", "Name")); self.name.editingFinished.connect(lambda: self._upd(lambda s: s.__setitem__("name", self.name.text()))); self.lay.addWidget(self.name)
        self.text = QLineEdit(); self.text.setPlaceholderText("Text"); self.text.editingFinished.connect(lambda: self._upd(lambda s: s.__setitem__("text", self.text.text()))); self.lay.addWidget(self.text)
        self._spin3(T("Pozice (mm)", "Position (mm)"), "position"); self._spin3(T("Rozměry (mm)", "Size (mm)"), "size"); self._spin3(T("Rotace (°)", "Rotation (°)"), "rotation")
        self.color = QPushButton(T("Barva", "Color")); self.color.clicked.connect(self._pick_color); self.lay.addWidget(self.color)
        self.hole = QCheckBox(T("Díra", "Hole")); self.hole.toggled.connect(lambda v: self._upd(lambda s: s.__setitem__("isHole", v))); self.lay.addWidget(self.hole)
        self.lay.addWidget(QLabel(T("Boolean (vybrané tvary)", "Boolean (selected shapes)"))); row = QHBoxLayout()
        self.bool_btns = []
        for sym, op in (("∪", "union"), ("−", "subtract"), ("∩", "intersect")):
            b = QPushButton(sym); b.clicked.connect(lambda _=False, o=op: self.win.boolean(o)); row.addWidget(b); self.bool_btns.append(b)
        self.lay.addLayout(row); self.none = QLabel(T("Nic nevybráno", "Nothing selected")); self.none.setStyleSheet("color:gray"); self.lay.addWidget(self.none)
        self.show_holes = QCheckBox(T("Zobrazit díry", "Show holes")); self.show_holes.setChecked(self.doc.show_holes); self.show_holes.toggled.connect(self._toggle_holes); self.lay.addWidget(self.show_holes)
        self.count = QLabel(); self.count.setStyleSheet("color:gray"); self.lay.addWidget(self.count); self.lay.addStretch()
    def _toggle_holes(self, v): self.doc.show_holes = v; self.doc._changed()
    def _sel(self): return self.doc.get(next(iter(self.doc.selection))) if len(self.doc.selection) >= 1 else None
    def _upd(self, f):
        if self._busy: return
        s = self._sel()
        if s: self.doc.update(s["id"], f)
    def _set(self, key, ax, v):
        if self._busy: return
        self._upd(lambda s: s[key].__setitem__(ax, float(v)))
    def _pick_color(self):
        s = self._sel()
        if not s: return
        c = QColorDialog.getColor(QColor(s["color"]), self)
        if c.isValid(): self._upd(lambda x: core.set_color(x, c.name().upper()))
    _busy = False
    def refresh(self):
        self._busy = True; s = self._sel(); has = s is not None
        for w in [self.name, self.color, self.hole] + self.bool_btns + [b for d in self.spins.values() for b in d.values()]: w.setVisible(has) if w not in self.bool_btns else None
        for b in self.bool_btns: b.setEnabled(len(self.doc.selection) >= 2)
        self.text.setVisible(has and s["kind"] == "text"); self.none.setVisible(not has)
        if has:
            self.name.setText(s["name"]); self.text.setText(s.get("text") or ""); self.hole.setChecked(bool(s.get("isHole")))
            for k, d in self.spins.items():
                for ax, sp in d.items(): sp.setValue(s[k][ax])
            self.color.setStyleSheet(f"background:{s['color']}; color:{'#000' if QColor(s['color']).lightness() > 128 else '#fff'}")
        self.count.setText(T("Objektů: ", "Objects: ") + str(len(self.doc.shapes))); self._busy = False

class ChatPanel(QWidget):
    def __init__(self, win):
        super().__init__(); self.win = win; self.m = win.chat; self.setFixedWidth(340)
        lay = QVBoxLayout(self); head = QHBoxLayout(); head.addWidget(QLabel("✨ <b>Claude</b>")); head.addStretch()
        self.stop = QPushButton("Stop"); self.stop.clicked.connect(self.m.stop); self.stop.hide(); head.addWidget(self.stop); lay.addLayout(head)
        self.view = QTextBrowser(); lay.addWidget(self.view)
        row = QHBoxLayout(); self.inp = QLineEdit(); self.inp.setPlaceholderText(T("Zpráva pro Claude…", "Message Claude…")); self.inp.returnPressed.connect(self.go); row.addWidget(self.inp)
        b = QPushButton("↑"); b.clicked.connect(self.go); row.addWidget(b); lay.addLayout(row)
        self.m.changed.connect(self.render); self.m.busy_changed.connect(lambda v: self.stop.setVisible(v)); self.render()
    def go(self): t = self.inp.text(); self.inp.clear(); self.m.send(t, self.win.port)
    def render(self):
        import html
        out = []
        for x in self.m.msgs:
            t = html.escape(x["text"]).replace("\n", "<br>")
            if x["role"] == "user": out.append(f'<div align="right"><span style="background:#cfe0ff">&nbsp;{t}&nbsp;</span></div><br>')
            elif x["role"] == "claude": out.append(f'<div style="background:#eee">{t}</div><br>')
            else: out.append(f'<div style="color:gray;font-size:small">{t}</div>')
        self.view.setHtml("".join(out)); self.view.verticalScrollBar().setValue(self.view.verticalScrollBar().maximum())

class MainWindow(QMainWindow):
    def __init__(self):
        super().__init__(); self.setWindowTitle("Vertex 3D"); self.resize(1500, 900)
        self.doc = Document(); self.port = 0; self.chat = ChatModel(); self._load_autosave()
        self.timer = QTimer(self); self.timer.setSingleShot(True); self.timer.setInterval(1000); self.timer.timeout.connect(self.autosave)
        self.doc.listeners.append(self.timer.start); self.chat.changed.connect(self.timer.start)
        self.viewport = Viewport(self.doc); self.viewport.picked.connect(self.on_pick)
        self.library = Library(self); self.build_ui(); self.build_menus()
    # ---- sestavení UI (znovu při změně jazyka)
    def build_ui(self):
        c = QWidget(); h = QHBoxLayout(c); h.setContentsMargins(0, 0, 0, 0); h.setSpacing(0)
        pal = QScrollArea(); pal.setFixedWidth(160); pal.setWidgetResizable(True); pw = QWidget(); pl = QVBoxLayout(pw); pal.setWidget(pw)
        pl.addWidget(QLabel("<b>" + T("Tvary", "Shapes") + "</b>"))
        for k in KINDS:
            b = QPushButton(f"{ICONS.get(k, 'T')}  {k.capitalize() if k != 'text' else T('Text', 'Text')}"); b.setStyleSheet("text-align:left;padding:5px")
            b.clicked.connect(lambda _=False, kk=k: self.add_shape(kk)); pl.addWidget(b)
        def btn(label, fn): b = QPushButton(label); b.setStyleSheet("text-align:left;padding:5px"); b.clicked.connect(fn); pl.addWidget(b); return b
        pl.addSpacing(8)
        btn("◌  " + T("Díra ⇄ těleso", "Hole ⇄ solid"), self.toggle_hole); btn("⧉  " + T("Seskupit (sjednotit)", "Group (union)"), self.group); btn("⊟  " + T("Rozdělit skupinu", "Ungroup"), self.ungroup)
        btn("⎘  " + T("Duplikovat", "Duplicate"), lambda: self.doc.duplicate(set(self.doc.selection))); btn("🗑  " + T("Smazat", "Delete"), self.delete); pl.addSpacing(8)
        btn("💾  " + T("Uložit .cad3D", "Save .cad3D"), self.save_dialog); btn("📂  " + T("Otevřít .cad3D", "Open .cad3D"), self.open_dialog); btn("⬆  Export STL", self.export_stl); btn("▫  " + T("Nový", "New"), self.doc.clear); pl.addStretch()
        h.addWidget(pal)
        mid = QWidget(); ml = QVBoxLayout(mid); ml.setContentsMargins(0, 0, 0, 0); bar = QHBoxLayout(); bar.setContentsMargins(6, 4, 6, 4)
        stl = QPushButton("📁 STL"); stl.clicked.connect(self.show_library); bar.addWidget(stl)
        for p in ("iso", "front", "right", "top"): b = QPushButton(p); b.clicked.connect(lambda _=False, pp=p: self.set_preset(pp)); bar.addWidget(b)
        bar.addStretch(); ml.addLayout(bar); ml.addWidget(self.viewport, 1); h.addWidget(mid, 1)
        self.inspector = Inspector(self); h.addWidget(self.inspector); self.chat_panel = ChatPanel(self); h.addWidget(self.chat_panel)
        self.setCentralWidget(c)
    def build_menus(self):
        mb = self.menuBar(); mb.clear()
        f = mb.addMenu(T("Soubor", "File")); self._act(f, T("Otevřít projekt…", "Open project…"), self.open_dialog, "Ctrl+O"); self._act(f, T("Uložit projekt…", "Save project…"), self.save_dialog, "Ctrl+S")
        self._act(f, "Export STL…", self.export_stl); self._act(f, T("Konec", "Quit"), self.close, "Ctrl+Q")
        e = mb.addMenu(T("Úpravy", "Edit")); self._act(e, T("Zpět", "Undo"), self.doc.do_undo, "Ctrl+Z"); self._act(e, T("Znovu", "Redo"), self.doc.do_redo, "Ctrl+Shift+Z")
        self._act(e, T("Seskupit (sjednotit)", "Group (union)"), self.group, "Ctrl+G"); self._act(e, T("Rozdělit skupinu", "Ungroup"), self.ungroup, "Ctrl+Shift+G"); self._act(e, T("Smazat", "Delete"), self.delete, "Delete")
        lm = mb.addMenu(T("Jazyk", "Language")); grp = QActionGroup(self); grp.setExclusive(True)
        for code, native, _en in i18n.NAMES:
            a = QAction(native, self, checkable=True); a.setChecked(code == i18n.code()); a.triggered.connect(lambda _=False, c=code: self.set_language(c)); grp.addAction(a); lm.addAction(a)
    def _act(self, menu, text, fn, key=None):
        a = QAction(text, self); a.triggered.connect(lambda _=False: fn())
        if key: a.setShortcut(QKeySequence(key))
        menu.addAction(a); return a
    def set_language(self, code):
        i18n.set_code(code); sel = self.centralWidget(); self.build_ui(); self.build_menus(); self.doc._changed()
    # ---- akce
    def add_shape(self, k):
        s = new_shape(k, k if k != "text" else "text")
        if k == "text": s["text"] = "Text"; s["size"] = vec(20, 20, 4)
        self.doc.add(s)
    def on_pick(self, pid, shift):
        d = self.doc
        if pid: (d.selection.symmetric_difference_update({pid}) if shift else d.selection.__init__({pid}))
        elif not shift: d.selection = set()
        d._changed()
    def toggle_hole(self):
        self.doc.checkpoint()
        for s in self.doc.shapes:
            if s["id"] in self.doc.selection: s["isHole"] = not s.get("isHole")
        self.doc._changed()
    def group(self): self.doc.group(set(self.doc.selection))
    def ungroup(self):
        if len(self.doc.selection) == 1: self.doc.ungroup(next(iter(self.doc.selection)))
    def delete(self): self.doc.remove(set(self.doc.selection))
    def boolean(self, op): self.doc.merge(op, [s["id"] for s in self.doc.shapes if s["id"] in self.doc.selection])
    def set_preset(self, name): self.viewport.set_preset(name)
    def show_library(self):
        self.library.reload(); pos = self.viewport.mapToGlobal(self.viewport.rect().topLeft()); self.library.move(pos.x() + 6, pos.y() + 4); self.library.show()
    def export_stl(self):
        p, _ = QFileDialog.getSaveFileName(self, "STL", "model.stl", "STL (*.stl)")
        if p: Path(p).write_bytes(core.stl_bytes(core.evaluate(self.doc.shapes, False)))
    # ---- projekt
    def snapshot(self): return self.doc.snapshot(self.chat.msgs, self.chat.session)
    def save_project(self, path) -> str: core.write_project(path, self.snapshot()); return str(path)
    def load_project(self, path) -> bool:
        f = core.read_project(path)
        if not f: return False
        self.doc.apply(f); self.chat.msgs = f.get("chat") or [ChatModel.info(T("Projekt načten.", "Project loaded."))]; self.chat.session = f.get("claudeSession"); self.chat.changed.emit(); return True
    def save_dialog(self):
        p, _ = QFileDialog.getSaveFileName(self, "Vertex 3D", "projekt.cad3D", "Vertex 3D (*.cad3D)")
        if p: self.save_project(p if p.lower().endswith(".cad3d") else p + ".cad3D")
    def open_dialog(self):
        p, _ = QFileDialog.getOpenFileName(self, "Vertex 3D", "", "Vertex 3D (*.cad3D *.json)")
        if p and not self.load_project(p): QMessageBox.warning(self, "Vertex 3D", T("Soubor nelze načíst", "Cannot open file"))
    def autosave(self):
        try: self.save_project(AUTOSAVE)
        except Exception as e: print("autosave:", e)
    def _load_autosave(self):
        f = core.read_project(AUTOSAVE)
        if f: self.doc.apply(f); self.chat = ChatModel(f.get("chat"), f.get("claudeSession"))
    # ---- API
    def screenshot_png(self) -> bytes:
        img = self.viewport.snapshot(1000, 700); ba = QByteArray(); buf = QBuffer(ba); buf.open(QIODevice.WriteOnly); img.save(buf, "PNG"); return bytes(ba)
    def ask(self, text): self.chat.send(text, self.port)
    def closeEvent(self, e): self.autosave(); super().closeEvent(e)

def first_run_language(parent=None):
    if i18n.stored(): return
    names = [n[1] for n in i18n.NAMES]; cur = next((i for i, n in enumerate(i18n.NAMES) if n[0] == i18n.system_default()), 0)
    item, ok = QInputDialog.getItem(parent, "Language / Jazyk / Sprache / Langue …", "You can change it later in the Language menu.", names, cur, False)
    i18n.set_code(i18n.NAMES[names.index(item)][0] if ok else i18n.system_default())

def main():
    app = QApplication(sys.argv); app.setApplicationName("Vertex 3D")
    icon = Path(__file__).parent / "assets" / "icon.png"
    if icon.exists(): app.setWindowIcon(QIcon(str(icon)))
    first_run_language()
    w = MainWindow(); w.port = api.start_server(w); w.show(); w.set_preset("iso")
    return app.exec()
