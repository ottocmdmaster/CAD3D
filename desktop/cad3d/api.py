"""Soukromé API aplikace: žádný síťový port. Linux/macOS: Unix socket ~/.cad3d/cad3d.sock (0600), Windows: pojmenovaná roura
\\\\.\\pipe\\cad3d-<uživatel> (přístup jen pro tvého uživatele). Protokol: jeden JSON na řádek → jedna JSON odpověď na řádek.
Klient: `cad3d --cli '<json>' | list | shot [soubor.png] [preset]`."""
import getpass, json, os, socket, sys
from pathlib import Path
from .core import DATA_DIR

IS_WIN = os.name == "nt"
SOCK_PATH = DATA_DIR / "cad3d.sock"
def pipe_name() -> str: return "cad3d-" + "".join(c for c in getpass.getuser() if c.isalnum() or c in "-_")
def endpoint_hint() -> str: return r"\\.\pipe\\" + pipe_name() if IS_WIN else str(SOCK_PATH)

# ---------------------------------------------------------------- server (v hlavním vlákně Qt – žádná vlákna)
def start_server(app) -> int:
    from PySide6.QtNetwork import QLocalServer
    from . import commands
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    try: os.chmod(DATA_DIR, 0o700)
    except Exception: pass
    srv = QLocalServer(app); srv.setSocketOptions(QLocalServer.UserAccessOption)
    name = pipe_name() if IS_WIN else str(SOCK_PATH)
    QLocalServer.removeServer(name)
    if not srv.listen(name): print("Vertex 3D: nelze otevřít", name, srv.errorString()); return 0
    if not IS_WIN:
        try: os.chmod(SOCK_PATH, 0o600)
        except Exception: pass
    app._srv = srv
    def on_conn():
        while srv.hasPendingConnections():
            sock = srv.nextPendingConnection(); buf = bytearray()
            def on_ready(sock=sock, buf=buf):
                buf.extend(bytes(sock.readAll()))
                if b"\n" not in buf: return
                line = bytes(buf).split(b"\n", 1)[0]; buf.clear()
                try: j = json.loads(line or b"{}")
                except Exception as e: j = None; out = {"error": f"neplatný JSON: {e}"}
                if j is not None: out = commands.run(app, j)
                sock.write(json.dumps(out, ensure_ascii=False).encode("utf8") + b"\n"); sock.flush(); sock.disconnectFromServer()
            sock.readyRead.connect(on_ready)
    srv.newConnection.connect(on_conn); return 1

# ---------------------------------------------------------------- klient (bez Qt, rychlý start)
def call(obj: dict, timeout: float = 300) -> dict:
    data = json.dumps(obj, ensure_ascii=False).encode("utf8") + b"\n"
    if IS_WIN:
        with open(r"\\.\pipe\\" + pipe_name(), "r+b", buffering=0) as f: f.write(data); resp = f.readline()
    else:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.settimeout(timeout); s.connect(str(SOCK_PATH)); s.sendall(data); resp = b""
        while not resp.endswith(b"\n"):
            chunk = s.recv(65536)
            if not chunk: break
            resp += chunk
        s.close()
    return json.loads(resp or b"{}")

def cli(argv: list) -> int:
    try:
        if argv and argv[0] == "list": print(json.dumps(call({"op": "list"}), ensure_ascii=False)); return 0
        if argv and argv[0] == "shot":
            path = argv[1] if len(argv) > 1 else str(DATA_DIR / "ws" / "shot.png"); preset = argv[2] if len(argv) > 2 else "iso"
            call({"op": "camera", "preset": preset}); r = call({"op": "screenshot", "path": path}); print(path if "error" not in r else json.dumps(r)); return 0
        raw = " ".join(argv) if argv else sys.stdin.read()
        try: obj = json.loads(raw)
        except Exception as e: print(json.dumps({"error": f"neplatný JSON: {e}"})); return 1
        print(json.dumps(call(obj), ensure_ascii=False)); return 0
    except (FileNotFoundError, ConnectionRefusedError, OSError):
        print('{"error":"Vertex 3D neběží"}'); return 1
