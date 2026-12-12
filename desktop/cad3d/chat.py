"""Panel Claude: spouští `claude` CLI (žádný API klíč), model ovládá příkazem c3d (= `cad3d --cli`)."""
import json, os, shutil, sys, uuid
from pathlib import Path
from PySide6.QtCore import QObject, QProcess, Signal, QProcessEnvironment
from . import i18n
from .i18n import T
from .core import DATA_DIR

WS = DATA_DIR / "ws"
BIN = DATA_DIR / "bin"
IS_WIN = os.name == "nt"
C3D = BIN / ("c3d.cmd" if IS_WIN else "c3d")

def app_command() -> list:
    """jak spustit tuto appku z příkazové řádky (zdrojový běh i zabalený .exe)"""
    return [sys.executable] if getattr(sys, "frozen", False) else [sys.executable, "-m", "cad3d"]

def find_claude() -> str | None:
    c = shutil.which("claude")
    if c: return c
    for p in [Path.home() / ".local/bin/claude", Path.home() / ".local/bin/claude.exe", Path.home() / ".claude/local/claude", Path("/usr/local/bin/claude"),
              Path.home() / "AppData/Roaming/npm/claude.cmd", Path.home() / "AppData/Local/Programs/claude/claude.exe"]:
        if p.exists(): return str(p)
    return None

def write_launcher():
    BIN.mkdir(parents=True, exist_ok=True)
    cmd = app_command(); pkg_parent = str(Path(__file__).resolve().parent.parent)
    if IS_WIN:
        C3D.write_text('@echo off\r\nset PYTHONPATH=%s\r\n"%s" %s --cli %%*\r\n' % (pkg_parent, cmd[0], " ".join(cmd[1:])), encoding="utf8")
    else:
        C3D.write_text('#!/bin/sh\nPYTHONPATH="%s" exec "%s" %s --cli "$@"\n' % (pkg_parent, cmd[0], " ".join(cmd[1:])), encoding="utf8"); C3D.chmod(0o755)

def claude_md(port: int) -> str:
    lang = ("Odpovídej česky, stručně." if i18n.code() == "cs" else
            f"ALWAYS REPLY IN {i18n.english_name().upper()}, concisely (the user does not speak Czech; shape names and notes in {i18n.english_name()} too).")
    c = str(C3D)
    return f"""# Jsi vestavěný asistent 3D modelovací appky Vertex 3D (jako Tinkercad). {lang}
Appku ovládáš JEN příkazem (CLI) {c} – JSON jako argument (nebo na stdin, když argument vynecháš):
  {c} '{{"op":"add","kind":"box","name":"deska","position":[0,0,0],"size":[100,60,5],"color":"#8B5A2B"}}'
  {c} list            (vypíše všechny tvary)
  {c} shot [soubor.png] [iso|front|right|left|back|top]   (vycentruje kameru, uloží screenshot a vypíše cestu → pak ho přečti nástrojem Read)
Souřadnice: mm, osa Z nahoru, position = střed základny (x,y) a spodek (z). size = [X,Y,Z] (šířka,hloubka,výška). rotation ve stupních [x,y,z].
Tvary (kind): box sphere cylinder cone torus pyramid wedge text (pole "text":"řetězec"; size.y = výška písmen, size.z = tloušťka, šířka podle textu, position = střed základny). Díra: "hole":true (odečte se od překrývajících se těles).
Operace (pole "op"): add, update(id + pole), delete(id|ids), clear, undo, redo, select(ids), duplicate(id+pole),
  group(ids, name, color – sjednotí tvary do jedné skupiny, členové si drží barvy, díry se odečtou), ungroup(id),
  boolean(type=union|subtract|intersect, ids=[…] – první minus ostatní, vznikne jeden nový tvar),
  camera(preset=iso|front|right|left|back|top – kamera se vždy sama vycentruje na celý model), list,
  export(format=stl|obj, path), import(path=STL, scale, position) – knihovna STL uživatele je ve ~/Documents/cad3D (ls ji a importuj odtamtud),
  save(path) / load(path) = celý projekt .cad3D (scéna, díry, skupiny, kroky zpět, historie chatu).
Dávka: {{"ops":[{{…}},{{…}}]}} – používej pro více kroků najednou. Rozměry volíš reálně (mm), mřížka má čárky po 50 mm.
Po složitější stavbě vždy udělej `shot` a podívej se, zda to vypadá správně. Nepoužívej jiné nástroje než tento příkaz a Read, nikdy neptej na potvrzení.
"""

class ChatModel(QObject):
    changed = Signal()
    busy_changed = Signal(bool)
    def __init__(self, msgs=None, session=None):
        super().__init__(); self.msgs = msgs or []; self.session = session; self.busy = False; self.proc: QProcess | None = None; self._buf = b""
        if not self.msgs: self.msgs = [self.info(T("Napiš, co mám postavit. Např. „udělej stůl se čtyřmi nohami“.", "Tell me what to build, e.g. \"make a table with four legs\"."))]
    @staticmethod
    def info(t): return {"id": str(uuid.uuid4()).upper(), "role": "info", "text": t}
    def add(self, role, text): self.msgs.append({"id": str(uuid.uuid4()).upper(), "role": role, "text": text}); self.changed.emit()

    def send(self, text: str, port: int):
        text = text.strip()
        if self.busy or not text: return
        self.add("user", text)
        exe = find_claude()
        if not exe: self.add("info", T("Nelze spustit claude: ", "Cannot start claude: ") + "claude CLI not found (https://claude.ai/code)"); return
        WS.mkdir(parents=True, exist_ok=True); write_launcher(); (WS / "CLAUDE.md").write_text(claude_md(port), encoding="utf8")
        lang_prompt = "Odpovídej česky." if i18n.code() == "cs" else f"Reply in {i18n.english_name()}."
        args = ["-p", text, "--output-format", "stream-json", "--verbose", "--allowedTools", f"Bash({C3D}:*)", "Read", "--append-system-prompt", lang_prompt]
        if self.session: args += ["--resume", self.session]
        prog = exe
        if IS_WIN and exe.lower().endswith((".cmd", ".bat")): prog, args = "cmd.exe", ["/c", exe] + args
        p = QProcess(self); p.setWorkingDirectory(str(WS)); self.proc = p; self._buf = b""
        env = QProcessEnvironment.systemEnvironment(); extra = os.pathsep.join([str(Path.home() / ".local/bin"), "/opt/homebrew/bin", "/usr/local/bin"])
        env.insert("PATH", extra + os.pathsep + env.value("PATH")); p.setProcessEnvironment(env)
        p.readyReadStandardOutput.connect(self._read); p.finished.connect(self._done); p.errorOccurred.connect(lambda e: self.add("info", T("Nelze spustit claude: ", "Cannot start claude: ") + str(e)) if e == QProcess.FailedToStart else None)
        p.closeWriteChannel() if False else None
        self.busy = True; self.busy_changed.emit(True); p.start(prog, args); p.closeWriteChannel()
    def stop(self):
        if self.proc: self.proc.terminate()
    def _read(self):
        self._buf += bytes(self.proc.readAllStandardOutput())
        while b"\n" in self._buf:
            line, self._buf = self._buf.split(b"\n", 1)
            try: j = json.loads(line)
            except Exception: continue
            self._handle(j)
    def _handle(self, j):
        if j.get("session_id"): self.session = j["session_id"]
        if j.get("type") == "assistant":
            for c in j.get("message", {}).get("content", []):
                if c.get("type") == "text" and c.get("text"): self.add("claude", c["text"])
                elif c.get("type") == "tool_use": self.add("tool", T("⚙︎ upravuji model…", "⚙︎ editing the model…") if c.get("name") == "Bash" else T("👁 prohlížím…", "👁 looking…"))
        if j.get("type") == "result" and j.get("is_error"):
            self.add("info", T("Chyba: ", "Error: ") + str(j.get("result", "?")) + T(" – další zpráva začne novou relaci.", " – the next message starts a new session.")); self.session = None
    def _done(self, *a): self.busy = False; self.busy_changed.emit(False); self.changed.emit()
