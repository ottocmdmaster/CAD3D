"""Překlady rozhraní: T(česky, anglicky). cs/en přímo, ostatní jazyky z strings.json podle anglického textu."""
import json, locale
from pathlib import Path
from .core import DATA_DIR

_data = json.loads((Path(__file__).parent / "strings.json").read_text(encoding="utf8"))
NAMES = [tuple(x) for x in _data["names"]]            # (kód, nativní název, anglický název)
CODES = [n[0] for n in NAMES]
_FILE = DATA_DIR / "lang.txt"

def system_default() -> str:
    try: c = (locale.getlocale()[0] or locale.getdefaultlocale()[0] or "en")[:2].lower()
    except Exception: c = "en"
    return c if c in CODES else "en"
def stored() -> str | None:
    try: c = _FILE.read_text().strip(); return c if c in CODES else None
    except Exception: return None
_code = stored() or system_default()
def code() -> str: return _code
def english_name() -> str: return next((n[2] for n in NAMES if n[0] == _code), "English")
def set_code(c: str):
    global _code; _code = c; DATA_DIR.mkdir(parents=True, exist_ok=True); _FILE.write_text(c)
def T(cs: str, en: str) -> str:
    if _code == "cs": return cs
    if _code == "en": return en
    return _data["table"].get(_code, {}).get(en, en)
